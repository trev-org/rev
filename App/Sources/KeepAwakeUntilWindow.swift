#if os(macOS)
import AppKit
import RevCore
import SwiftUI

@MainActor
final class KeepAwakeUntilModel: ObservableObject {
    @Published var selectedDate: Date = Date()
    @Published var allowDisplaySleep: Bool = false

    var onStart: (@MainActor (KeepAwakeClockTime, Bool) -> Void)?
    var onCancel: (@MainActor () -> Void)?

    func configure(initialDate: Date, allowDisplaySleep: Bool) {
        self.selectedDate = initialDate
        self.allowDisplaySleep = allowDisplaySleep
    }

    var previewText: String {
        let now = Date()
        let clockTime = KeepAwakeClockTime(date: selectedDate)
        guard let target = clockTime.nextDate(after: now) else {
            return "Choose a future time."
        }
        let timeString = DateFormatter.localizedString(
            from: target,
            dateStyle: .none,
            timeStyle: .short
        )
        let dayPrefix: String
        if Calendar.current.isDateInToday(target) {
            dayPrefix = "Today"
        } else if Calendar.current.isDateInTomorrow(target) {
            dayPrefix = "Tomorrow"
        } else {
            dayPrefix = DateFormatter.localizedString(
                from: target,
                dateStyle: .medium,
                timeStyle: .none
            )
        }
        let relative = KeepAwakeFormatter.relativeDurationSummary(target.timeIntervalSince(now))
        return "\(dayPrefix) at \(timeString) (\(relative))"
    }

    func confirm() {
        let clockTime = KeepAwakeClockTime(date: selectedDate)
        onStart?(clockTime, allowDisplaySleep)
    }

    func cancel() {
        onCancel?()
    }
}

struct KeepAwakeUntilView: View {
    @ObservedObject var model: KeepAwakeUntilModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Keep Awake Until")
                .font(.title3.weight(.semibold))

            HStack {
                Text("Wake until:")
                Spacer()
                DatePicker(
                    "Wake until",
                    selection: $model.selectedDate,
                    displayedComponents: .hourAndMinute
                )
                .labelsHidden()
                .datePickerStyle(.stepperField)
            }

            Text(model.previewText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Allow display to sleep", isOn: $model.allowDisplaySleep)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button("Cancel") { model.cancel() }
                    .keyboardShortcut(.cancelAction)
                Button("Start") { model.confirm() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 340, height: 190)
    }
}

/// Retained window for selecting an "Until…" Keep Awake target time in an `LSUIElement` app.
@MainActor
final class KeepAwakeUntilWindowController: NSWindowController {
    private let model = KeepAwakeUntilModel()
    var onStart: (@MainActor (KeepAwakeClockTime, Bool) -> Void)?

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 190),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Keep Awake Until"
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.contentView = NSHostingView(rootView: KeepAwakeUntilView(model: model))
        window.center()
        super.init(window: window)
        shouldCascadeWindows = false

        model.onStart = { [weak self] clockTime, allowDisplaySleep in
            self?.close()
            self?.onStart?(clockTime, allowDisplaySleep)
        }
        model.onCancel = { [weak self] in
            self?.close()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not supported")
    }

    var isShowing: Bool {
        window?.isVisible == true
    }

    func show(initialDate: Date, allowDisplaySleep: Bool) {
        model.configure(initialDate: initialDate, allowDisplaySleep: allowDisplaySleep)
        guard let window else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
#endif
