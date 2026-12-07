import Foundation

/// Power-assertion mode for a Keep Awake session.
///
/// Uses standard macOS IOKit idle-sleep assertions (`PreventUserIdleDisplaySleep` /
/// `PreventUserIdleSystemSleep`), which require no root privileges, `pmset`, or helper tools.
/// Closed-lid (clamshell) sleep prevention without an external display is intentionally not
/// supported because macOS requires privileged (`root`) configuration to override clamshell sleep.
public enum KeepAwakeAssertionMode: String, Codable, Equatable, Hashable, Sendable {
    /// Prevents both display sleep and system idle sleep (default).
    case preventDisplaySleep
    /// Prevents system idle sleep while allowing the display to turn off.
    case allowDisplaySleep

    public init(allowDisplaySleep: Bool) {
        self = allowDisplaySleep ? .allowDisplaySleep : .preventDisplaySleep
    }

    public var allowsDisplaySleep: Bool {
        self == .allowDisplaySleep
    }
}

/// Built-in duration presets shown in the Keep Awake menu.
public enum KeepAwakeDurationPreset: String, CaseIterable, Codable, Equatable, Hashable, Identifiable, Sendable {
    case fifteenMinutes
    case thirtyMinutes
    case oneHour
    case twoHours
    case fiveHours

    public var id: String { rawValue }

    public var duration: TimeInterval {
        switch self {
        case .fifteenMinutes: return 15 * 60
        case .thirtyMinutes: return 30 * 60
        case .oneHour: return 60 * 60
        case .twoHours: return 2 * 60 * 60
        case .fiveHours: return 5 * 60 * 60
        }
    }

    public var label: String {
        switch self {
        case .fifteenMinutes: return "15 min"
        case .thirtyMinutes: return "30 min"
        case .oneHour: return "1 hour"
        case .twoHours: return "2 hours"
        case .fiveHours: return "5 hours"
        }
    }
}

/// A 24-hour wall-clock time chosen by the user for an "Until…" session.
public struct KeepAwakeClockTime: Codable, Equatable, Hashable, Sendable {
    public let hour: Int
    public let minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    public init(date: Date, calendar: Calendar = .current) {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        self.init(hour: components.hour ?? 0, minute: components.minute ?? 0)
    }

    /// Resolves the next occurrence of this clock time strictly after `now`
    /// (later today if still ahead, otherwise tomorrow).
    public func nextDate(after now: Date, calendar: Calendar = .current) -> Date? {
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        components.second = 0
        return calendar.nextDate(
            after: now,
            matching: components,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        )
    }
}

/// What kind of Keep Awake session to start.
public enum KeepAwakeSessionRequest: Equatable, Hashable, Sendable {
    case indefinite
    case preset(KeepAwakeDurationPreset)
    case duration(TimeInterval)
    case until(KeepAwakeClockTime)
    case untilDate(Date, clockTime: KeepAwakeClockTime)
}

/// Persisted snapshot of the last started session, used when "Restart last session at launch" is on.
public enum KeepAwakeSavedSession: Codable, Equatable, Hashable, Sendable {
    case indefinite
    case preset(KeepAwakeDurationPreset)
    case duration(seconds: TimeInterval)
    case until(clockTime: KeepAwakeClockTime, targetDate: Date)
}

/// State of a currently active Keep Awake session.
public struct KeepAwakeActiveSession: Equatable, Sendable {
    public enum Kind: Equatable, Hashable, Sendable {
        case indefinite
        case preset(KeepAwakeDurationPreset)
        case duration(TimeInterval)
        case until(KeepAwakeClockTime)
    }

    public let kind: Kind
    public let startedAt: Date
    public let expiresAt: Date?
    public let assertionMode: KeepAwakeAssertionMode

    public init(
        kind: Kind,
        startedAt: Date,
        expiresAt: Date?,
        assertionMode: KeepAwakeAssertionMode
    ) {
        self.kind = kind
        self.startedAt = startedAt
        self.expiresAt = expiresAt
        self.assertionMode = assertionMode
    }

    /// Remaining seconds until expiry, or `nil` for an indefinite session.
    public func remainingTime(at now: Date) -> TimeInterval? {
        guard let expiresAt else { return nil }
        return max(0, expiresAt.timeIntervalSince(now))
    }

    public func isExpired(at now: Date) -> Bool {
        guard let expiresAt else { return false }
        return now >= expiresAt
    }

    public var savedSession: KeepAwakeSavedSession {
        switch kind {
        case .indefinite:
            return .indefinite
        case .preset(let preset):
            return .preset(preset)
        case .duration(let seconds):
            return .duration(seconds: seconds)
        case .until(let clockTime):
            return .until(clockTime: clockTime, targetDate: expiresAt ?? startedAt)
        }
    }
}

/// Live internal battery state supplied by the platform power-source monitor.
public struct KeepAwakeBatteryStatus: Equatable, Sendable {
    public let percentage: Int
    public let isOnBatteryPower: Bool

    public init(percentage: Int, isOnBatteryPower: Bool) {
        self.percentage = percentage
        self.isOnBatteryPower = isOnBatteryPower
    }
}

/// Policy for automatically ending a Keep Awake session on low battery.
public struct KeepAwakeBatteryPolicy: Codable, Equatable, Sendable {
    public static let defaultMinimumPercentage = 20
    public static let minimumAllowedPercentage = 5
    public static let maximumAllowedPercentage = 95

    public var isEnabled: Bool
    public var minimumPercentage: Int

    public init(
        isEnabled: Bool = false,
        minimumPercentage: Int = KeepAwakeBatteryPolicy.defaultMinimumPercentage
    ) {
        self.isEnabled = isEnabled
        self.minimumPercentage = minimumPercentage
    }

    public var clampedMinimumPercentage: Int {
        min(max(minimumPercentage, Self.minimumAllowedPercentage), Self.maximumAllowedPercentage)
    }

    /// Returns true only when enabled, running on battery power, and strictly below the threshold.
    public func shouldEndSession(for status: KeepAwakeBatteryStatus) -> Bool {
        guard isEnabled, status.isOnBatteryPower else { return false }
        return status.percentage < clampedMinimumPercentage
    }
}

/// Why the most recent session ended (or failed to start).
public enum KeepAwakeEndReason: Equatable, Sendable {
    case userDisabled
    case expired
    case lowBattery(percentage: Int, threshold: Int)
    case applicationTerminating
    case assertionFailed
}

/// Opaque handle representing a held platform power assertion.
public struct KeepAwakeAssertionHandle: Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// Platform abstraction over IOKit power assertions so session logic is unit-testable.
public protocol KeepAwakeAssertionDriver: AnyObject {
    func acquire(mode: KeepAwakeAssertionMode, reason: String) -> KeepAwakeAssertionHandle?
    func release(_ handle: KeepAwakeAssertionHandle)
}

/// Deterministic state machine owning Keep Awake session lifecycle, timer boundaries,
/// display-sleep assertion swaps, battery cutoff checks, and launch restoration.
public final class KeepAwakeSessionEngine {
    private let driver: KeepAwakeAssertionDriver
    private let calendar: Calendar

    public private(set) var activeSession: KeepAwakeActiveSession?
    public private(set) var activeHandle: KeepAwakeAssertionHandle?
    public private(set) var allowDisplaySleep: Bool
    public private(set) var batteryPolicy: KeepAwakeBatteryPolicy
    public private(set) var lastSavedSession: KeepAwakeSavedSession?
    public private(set) var lastEndReason: KeepAwakeEndReason?

    public var isActive: Bool {
        activeSession != nil
    }

    public init(
        driver: KeepAwakeAssertionDriver,
        calendar: Calendar = .current,
        allowDisplaySleep: Bool = false,
        batteryPolicy: KeepAwakeBatteryPolicy = KeepAwakeBatteryPolicy(),
        lastSavedSession: KeepAwakeSavedSession? = nil
    ) {
        self.driver = driver
        self.calendar = calendar
        self.allowDisplaySleep = allowDisplaySleep
        self.batteryPolicy = batteryPolicy
        self.lastSavedSession = lastSavedSession
    }

    deinit {
        releaseCurrentHandle()
    }

    /// Starts (or replaces) a Keep Awake session.
    /// Acquires the replacement assertion before releasing any previous assertion so there is no gap.
    @discardableResult
    public func start(
        _ request: KeepAwakeSessionRequest,
        now: Date,
        batteryStatus: KeepAwakeBatteryStatus? = nil
    ) -> Bool {
        guard let resolved = resolve(request, now: now) else {
            return false
        }

        if let batteryStatus, batteryPolicy.shouldEndSession(for: batteryStatus) {
            releaseCurrentHandle()
            activeSession = nil
            lastEndReason = .lowBattery(
                percentage: batteryStatus.percentage,
                threshold: batteryPolicy.clampedMinimumPercentage
            )
            return false
        }

        let mode = KeepAwakeAssertionMode(allowDisplaySleep: allowDisplaySleep)
        let session = KeepAwakeActiveSession(
            kind: resolved.kind,
            startedAt: now,
            expiresAt: resolved.expiresAt,
            assertionMode: mode
        )
        let reason = KeepAwakeFormatter.assertionReason(for: session)
        guard let newHandle = driver.acquire(mode: mode, reason: reason) else {
            releaseCurrentHandle()
            activeSession = nil
            lastEndReason = .assertionFailed
            return false
        }

        let previousHandle = activeHandle
        activeHandle = newHandle
        activeSession = session
        lastSavedSession = session.savedSession
        lastEndReason = nil
        if let previousHandle {
            driver.release(previousHandle)
        }
        return true
    }

    /// Ends the current session and releases its assertion. Safe to call repeatedly.
    public func turnOff() {
        releaseCurrentHandle()
        activeSession = nil
        lastEndReason = .userDisabled
    }

    /// Toggles Keep Awake: starts indefinitely when off, or turns off when active.
    @discardableResult
    public func toggleIndefinitely(
        now: Date,
        batteryStatus: KeepAwakeBatteryStatus? = nil
    ) -> Bool {
        if isActive {
            turnOff()
            return false
        }
        return start(.indefinite, now: now, batteryStatus: batteryStatus)
    }

    /// Updates whether the display may sleep during sessions. If a session is currently active,
    /// swaps the underlying assertion without changing the session's start or expiry time.
    @discardableResult
    public func setAllowDisplaySleep(_ allow: Bool) -> Bool {
        allowDisplaySleep = allow
        guard let current = activeSession else { return true }
        let newMode = KeepAwakeAssertionMode(allowDisplaySleep: allow)
        guard current.assertionMode != newMode else { return true }

        let updated = KeepAwakeActiveSession(
            kind: current.kind,
            startedAt: current.startedAt,
            expiresAt: current.expiresAt,
            assertionMode: newMode
        )
        guard let newHandle = driver.acquire(
            mode: newMode,
            reason: KeepAwakeFormatter.assertionReason(for: updated)
        ) else {
            releaseCurrentHandle()
            activeSession = nil
            lastEndReason = .assertionFailed
            return false
        }

        let previousHandle = activeHandle
        activeHandle = newHandle
        activeSession = updated
        if let previousHandle {
            driver.release(previousHandle)
        }
        return true
    }

    /// Checks whether a timed session has reached or passed its expiry time and releases it if so.
    /// Returns true if an active session expired on this tick.
    @discardableResult
    public func tick(now: Date) -> Bool {
        guard let current = activeSession, current.isExpired(at: now) else {
            return false
        }
        releaseCurrentHandle()
        activeSession = nil
        lastEndReason = .expired
        return true
    }

    /// Evaluates current battery status against the battery cutoff policy.
    /// Returns true if an active session was ended due to low battery.
    @discardableResult
    public func evaluateBattery(_ status: KeepAwakeBatteryStatus?) -> Bool {
        guard activeSession != nil,
              let status,
              batteryPolicy.shouldEndSession(for: status) else {
            return false
        }
        releaseCurrentHandle()
        activeSession = nil
        lastEndReason = .lowBattery(
            percentage: status.percentage,
            threshold: batteryPolicy.clampedMinimumPercentage
        )
        return true
    }

    /// Updates the low-battery policy and immediately applies it to any active session.
    @discardableResult
    public func setBatteryPolicy(
        _ policy: KeepAwakeBatteryPolicy,
        currentBatteryStatus: KeepAwakeBatteryStatus? = nil
    ) -> Bool {
        batteryPolicy = policy
        return evaluateBattery(currentBatteryStatus)
    }

    /// Restores a previously saved session when "Restart last session at launch" is enabled.
    /// Expired "Until…" target dates are skipped rather than rolling forward unexpectedly.
    @discardableResult
    public func restoreAtLaunch(
        _ saved: KeepAwakeSavedSession,
        now: Date,
        batteryStatus: KeepAwakeBatteryStatus? = nil
    ) -> Bool {
        lastSavedSession = saved
        switch saved {
        case .indefinite:
            return start(.indefinite, now: now, batteryStatus: batteryStatus)
        case .preset(let preset):
            return start(.preset(preset), now: now, batteryStatus: batteryStatus)
        case .duration(let seconds):
            return start(.duration(seconds), now: now, batteryStatus: batteryStatus)
        case .until(let clockTime, let targetDate):
            guard targetDate > now else { return false }
            return start(
                .untilDate(targetDate, clockTime: clockTime),
                now: now,
                batteryStatus: batteryStatus
            )
        }
    }

    /// Releases any active assertion during app termination while preserving `lastSavedSession`.
    public func prepareForTermination() {
        let wasActive = activeSession != nil
        releaseCurrentHandle()
        activeSession = nil
        if wasActive {
            lastEndReason = .applicationTerminating
        }
    }

    /// Delay until the next UI minute-display change or exact session expiry.
    /// Returns `nil` when inactive or indefinite, and `0` when already expired.
    public func nextTimerInterval(at now: Date) -> TimeInterval? {
        guard let session = activeSession,
              let remaining = session.remainingTime(at: now) else {
            return nil
        }
        if remaining <= 0 {
            return 0
        }
        if remaining <= 60 {
            return remaining
        }
        let displayedMinutes = Int(ceil(remaining / 60.0))
        let nextBoundaryRemaining = Double(displayedMinutes - 1) * 60.0
        let delay = remaining - nextBoundaryRemaining
        return delay > 0 ? delay : min(60, remaining)
    }

    private func resolve(
        _ request: KeepAwakeSessionRequest,
        now: Date
    ) -> (kind: KeepAwakeActiveSession.Kind, expiresAt: Date?)? {
        switch request {
        case .indefinite:
            return (.indefinite, nil)
        case .preset(let preset):
            return (.preset(preset), now.addingTimeInterval(preset.duration))
        case .duration(let seconds):
            guard seconds.isFinite, seconds > 0 else { return nil }
            return (.duration(seconds), now.addingTimeInterval(seconds))
        case .until(let clockTime):
            guard let target = clockTime.nextDate(after: now, calendar: calendar),
                  target > now else {
                return nil
            }
            return (.until(clockTime), target)
        case .untilDate(let target, let clockTime):
            guard target > now else { return nil }
            return (.until(clockTime), target)
        }
    }

    private func releaseCurrentHandle() {
        guard let handle = activeHandle else { return }
        activeHandle = nil
        driver.release(handle)
    }
}

/// Human-readable formatting for Keep Awake status lines, durations, and IOKit assertion reasons.
public enum KeepAwakeFormatter {
    /// Formats remaining duration like "42 min left", "1 hr 30 min left", or "< 1 min left".
    public static func remainingTimeLabel(_ remaining: TimeInterval) -> String {
        guard remaining >= 60 else {
            return "< 1 min left"
        }
        return "\(durationLabel(remaining)) left"
    }

    /// Formats a positive duration rounded up to whole minutes: "42 min", "1 hr", "1 hr 30 min".
    public static func durationLabel(_ interval: TimeInterval) -> String {
        guard interval >= 60 else {
            return "< 1 min"
        }
        let totalMinutes = Int(ceil(interval / 60.0))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 {
            return "\(minutes) min"
        }
        if minutes == 0 {
            return "\(hours) hr"
        }
        return "\(hours) hr \(minutes) min"
    }

    /// Formats the active session status line shown in the menu bar, e.g. "Awake · 42 min left".
    public static func statusSummary(for session: KeepAwakeActiveSession, now: Date) -> String {
        let base: String
        switch session.kind {
        case .indefinite:
            base = "Awake · Indefinitely"
        case .preset, .duration, .until:
            let remaining = session.remainingTime(at: now) ?? 0
            base = "Awake · \(remainingTimeLabel(remaining))"
        }
        if session.assertionMode == .allowDisplaySleep {
            return "\(base) · Display may sleep"
        }
        return base
    }

    /// Formats the preview subtitle for the "Until…" picker, e.g. "2 hr 15 min from now".
    public static func relativeDurationSummary(_ interval: TimeInterval) -> String {
        "\(durationLabel(interval)) from now"
    }

    /// Human-readable reason passed to `IOPMAssertionCreateWithName` (visible in `pmset -g assertions`).
    public static func assertionReason(for session: KeepAwakeActiveSession) -> String {
        switch session.kind {
        case .indefinite:
            return "Rev Keep Awake (Indefinitely)"
        case .preset(let preset):
            return "Rev Keep Awake (\(preset.label))"
        case .duration(let seconds):
            return "Rev Keep Awake (\(durationLabel(seconds)))"
        case .until:
            return "Rev Keep Awake (Until scheduled time)"
        }
    }
}
