#if os(macOS)
import AppKit
import Carbon.HIToolbox
import Combine
import Foundation
import RevCore

@MainActor
final class KeepAwakeController: ObservableObject, KeepAwakePanelStateProviding {
    static let shared = KeepAwakeController()

    @Published private(set) var activeSession: KeepAwakeActiveSession?
    @Published private(set) var statusSummary: String?
    @Published private(set) var activeUntilLabel: String?
    @Published private(set) var noticeText: String?
    @Published private(set) var hotKeyError: String?
    @Published private(set) var isShowingPanel = false

    var isActive: Bool {
        activeSession != nil
    }

    var isCapturingKeyboard: Bool {
        isShowingPanel || untilWindow.isShowing
    }

    var isIndefiniteActive: Bool {
        activeSession?.kind == .indefinite
    }

    var isUntilActive: Bool {
        if case .until = activeSession?.kind { return true }
        return false
    }

    func isPresetActive(_ preset: KeepAwakeDurationPreset) -> Bool {
        activeSession?.kind == .preset(preset)
    }

    var shortcutDisplay: String? {
        guard settings.keepAwakeShortcutEnabled else { return nil }
        return GlobalHotKeyConfiguration(
            key: settings.keepAwakeHotKeyKey,
            modifiers: settings.keepAwakeHotKeyModifiers
        ).displayString
    }

    private let settings = AppSettings.shared
    private let driver = IOKitPowerAssertionDriver()
    private let powerMonitor = PowerSourceMonitor()
    private let globalHotKey = GlobalHotKey()
    private let panelModel = KeepAwakePanelModel()
    private let engine: KeepAwakeSessionEngine

    private var timer: Timer?
    private var previousApplication: NSRunningApplication?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var clockObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()
    private var hasStarted = false

    private lazy var untilWindow: KeepAwakeUntilWindowController = {
        let controller = KeepAwakeUntilWindowController()
        controller.onStart = { [weak self] clockTime, allowDisplaySleep in
            guard let self else { return }
            if self.settings.keepAwakeAllowDisplaySleep != allowDisplaySleep {
                self.settings.keepAwakeAllowDisplaySleep = allowDisplaySleep
                self.engine.setAllowDisplaySleep(allowDisplaySleep)
            }
            self.startUntil(clockTime)
        }
        return controller
    }()

    private lazy var panel: SearchableListPanel = {
        let panel = SearchableListPanel(size: KeepAwakePanelView.panelSize)
        panel.setRootView(KeepAwakePanelView(
            model: self.panelModel,
            onChoose: { [weak self] in self?.chooseSelectedPanelOption() }
        ))
        panel.handleKeyEvent = { [weak self] event in
            MainActor.assumeIsolated { self?.handlePanelKey(event) ?? false }
        }
        panel.onHide = { [weak self] in
            MainActor.assumeIsolated { self?.isShowingPanel = false }
        }
        return panel
    }()

    private init() {
        let batteryPolicy = KeepAwakeBatteryPolicy(
            isEnabled: settings.keepAwakeStopOnLowBattery,
            minimumPercentage: settings.keepAwakeBatteryThreshold
        )
        engine = KeepAwakeSessionEngine(
            driver: driver,
            calendar: .current,
            allowDisplaySleep: settings.keepAwakeAllowDisplaySleep,
            batteryPolicy: batteryPolicy,
            lastSavedSession: settings.keepAwakeLastSession
        )
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true

        powerMonitor.onChange = { [weak self] status in
            MainActor.assumeIsolated {
                self?.handleBatteryChange(status)
            }
        }
        powerMonitor.start()

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reconcileClock() }
            }
        )
        workspaceObservers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.willPowerOffNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.prepareForTermination() }
            }
        )
        clockObserver = NotificationCenter.default.addObserver(
            forName: .NSSystemClockDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconcileClock() }
        }

        settings.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.synchronizeSettings() }
        }.store(in: &cancellables)

        synchronizeSettings()

        if settings.keepAwakeRestartLastSessionAtLaunch,
           let savedSession = settings.keepAwakeLastSession {
            _ = engine.restoreAtLaunch(
                savedSession,
                now: Date(),
                batteryStatus: powerMonitor.currentBatteryStatus()
            )
            persistLastSession()
            publishStateAndScheduleTimer()
        }
    }

    /// Explicitly releases any active IOKit power assertion on app quit / logout while preserving
    /// the saved last session for optional launch restoration.
    func prepareForTermination() {
        invalidateTimer()
        powerMonitor.stop()
        globalHotKey.unregister()
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        if let clockObserver {
            NotificationCenter.default.removeObserver(clockObserver)
            self.clockObserver = nil
        }
        engine.prepareForTermination()
        publishState()
    }

    func turnOff() {
        engine.turnOff()
        publishStateAndScheduleTimer()
    }

    func startIndefinitely() {
        _ = engine.start(
            .indefinite,
            now: Date(),
            batteryStatus: powerMonitor.currentBatteryStatus()
        )
        persistLastSession()
        publishStateAndScheduleTimer()
    }

    func start(preset: KeepAwakeDurationPreset) {
        _ = engine.start(
            .preset(preset),
            now: Date(),
            batteryStatus: powerMonitor.currentBatteryStatus()
        )
        persistLastSession()
        publishStateAndScheduleTimer()
    }

    func startUntil(_ clockTime: KeepAwakeClockTime) {
        _ = engine.start(
            .until(clockTime),
            now: Date(),
            batteryStatus: powerMonitor.currentBatteryStatus()
        )
        persistLastSession()
        publishStateAndScheduleTimer()
    }

    func toggleIndefinitely() {
        _ = engine.toggleIndefinitely(
            now: Date(),
            batteryStatus: powerMonitor.currentBatteryStatus()
        )
        persistLastSession()
        publishStateAndScheduleTimer()
    }

    func showUntilPicker() {
        let initialDate: Date
        if case .until = activeSession?.kind, let expiresAt = activeSession?.expiresAt {
            initialDate = expiresAt
        } else {
            initialDate = Self.defaultUntilDate(from: Date())
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.untilWindow.show(
                initialDate: initialDate,
                allowDisplaySleep: self.settings.keepAwakeAllowDisplaySleep
            )
        }
    }

    func showPanel(
        previousApplication: NSRunningApplication? = nil,
        toolLaunchContext: ToolLaunchContext? = nil
    ) {
        panel.toolLaunchContext = toolLaunchContext
        let candidate = previousApplication ?? NSWorkspace.shared.frontmostApplication
        if let candidate,
           !candidate.isTerminated,
           candidate.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            self.previousApplication = candidate
        } else {
            self.previousApplication = nil
        }
        reconcileClock()
        panelModel.reset(from: self, allowDisplaySleep: settings.keepAwakeAllowDisplaySleep)
        isShowingPanel = true
        panel.showOnActiveScreen()
    }

    // MARK: - Settings & Environment Sync

    private func synchronizeSettings() {
        let allowDisplaySleep = settings.keepAwakeAllowDisplaySleep
        if engine.allowDisplaySleep != allowDisplaySleep {
            _ = engine.setAllowDisplaySleep(allowDisplaySleep)
        }

        let policy = KeepAwakeBatteryPolicy(
            isEnabled: settings.keepAwakeStopOnLowBattery,
            minimumPercentage: settings.keepAwakeBatteryThreshold
        )
        if engine.batteryPolicy != policy {
            _ = engine.setBatteryPolicy(
                policy,
                currentBatteryStatus: powerMonitor.currentBatteryStatus()
            )
        }

        synchronizeShortcut()
        publishStateAndScheduleTimer()
    }

    private func synchronizeShortcut() {
        globalHotKey.unregister()
        hotKeyError = nil
        guard settings.keepAwakeShortcutEnabled else { return }
        let configuration = GlobalHotKeyConfiguration(
            key: settings.keepAwakeHotKeyKey,
            modifiers: settings.keepAwakeHotKeyModifiers
        )
        let registered = globalHotKey.register(configuration) { [weak self] in
            self?.toggleIndefinitely()
        }
        if !registered {
            hotKeyError = "Could not register \(configuration.displayString). It may be in use."
        }
    }

    private func handleBatteryChange(_ status: KeepAwakeBatteryStatus?) {
        guard engine.evaluateBattery(status) else { return }
        publishStateAndScheduleTimer()
    }

    private func reconcileClock() {
        _ = engine.tick(now: Date())
        publishStateAndScheduleTimer()
    }

    // MARK: - Timer & Published State

    private func publishStateAndScheduleTimer() {
        publishState()
        scheduleTimer()
    }

    private func publishState() {
        let now = Date()
        activeSession = engine.activeSession
        if let session = engine.activeSession {
            statusSummary = KeepAwakeFormatter.statusSummary(for: session, now: now)
            if case .until = session.kind, let expiresAt = session.expiresAt {
                activeUntilLabel = DateFormatter.localizedString(
                    from: expiresAt,
                    dateStyle: .none,
                    timeStyle: .short
                )
            } else {
                activeUntilLabel = nil
            }
            noticeText = nil
        } else {
            statusSummary = nil
            activeUntilLabel = nil
            switch engine.lastEndReason {
            case .lowBattery(_, let threshold):
                noticeText = "Keep Awake ended — battery below \(threshold)%"
            case .assertionFailed:
                noticeText = "Keep Awake couldn’t create a power assertion"
            case .userDisabled, .expired, .applicationTerminating, nil:
                noticeText = nil
            }
        }
        if isShowingPanel {
            panelModel.reload(from: self, allowDisplaySleep: settings.keepAwakeAllowDisplaySleep)
        }
    }

    private func scheduleTimer() {
        invalidateTimer()
        let now = Date()
        guard let session = engine.activeSession,
              let expiresAt = session.expiresAt,
              let rawDelay = engine.nextTimerInterval(at: now) else {
            return
        }
        if rawDelay <= 0 {
            reconcileClock()
            return
        }
        let remaining = max(0, expiresAt.timeIntervalSince(now))
        // Step just past minute boundaries so ceil(remaining / 60) cleanly decrements,
        // while never delaying past exact expiry.
        let fireDelay = min(remaining, rawDelay + 0.05)
        let scheduled = Timer(timeInterval: fireDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconcileClock() }
        }
        RunLoop.main.add(scheduled, forMode: .common)
        timer = scheduled
    }

    private func invalidateTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func persistLastSession() {
        if let saved = engine.lastSavedSession {
            settings.keepAwakeLastSession = saved
        }
    }

    private static func defaultUntilDate(from now: Date) -> Date {
        let oneHourAhead = now.addingTimeInterval(3_600)
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: oneHourAhead)
        let minute = components.minute ?? 0
        let roundedMinute = ((minute + 14) / 15) * 15
        let base = calendar.date(from: DateComponents(
            year: components.year,
            month: components.month,
            day: components.day,
            hour: components.hour,
            minute: 0
        )) ?? oneHourAhead
        return base.addingTimeInterval(TimeInterval(roundedMinute * 60))
    }

    // MARK: - Tools Panel Handling

    private func handlePanelKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_UpArrow:
            panelModel.move(-1)
            return true
        case kVK_DownArrow:
            panelModel.move(1)
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            chooseSelectedPanelOption()
            return true
        case kVK_Escape:
            closePanelAndRestoreFocus()
            return true
        default:
            return false
        }
    }

    private func chooseSelectedPanelOption() {
        guard let option = panelModel.selected else { return }
        switch option.action {
        case .turnOff:
            turnOff()
            closePanelAndRestoreFocus()
        case .indefinite:
            startIndefinitely()
            closePanelAndRestoreFocus()
        case .preset(let preset):
            start(preset: preset)
            closePanelAndRestoreFocus()
        case .until:
            panel.hide()
            showUntilPicker()
        case .toggleAllowDisplaySleep:
            settings.keepAwakeAllowDisplaySleep.toggle()
            panelModel.reload(from: self, allowDisplaySleep: settings.keepAwakeAllowDisplaySleep)
        }
    }

    private func closePanelAndRestoreFocus() {
        let application = previousApplication
        panel.hide()
        if let application, !application.isTerminated {
            TargetApplicationActivation.ensureFrontmost(application)
        }
    }
}
#endif
