#if os(macOS)
import AppKit
import Carbon.HIToolbox
import Foundation
import RevCore
import SwiftUI

@MainActor
private final class MockSearchableModel: ObservableObject {
    @Published var query = ""
    @Published var selection = 0
    let items = ["Alpha", "Beta", "Gamma"]

    func move(_ delta: Int) {
        selection = (selection + delta + items.count) % items.count
    }
}

private struct MockSearchableView: View {
    @ObservedObject var model: MockSearchableModel

    var body: some View {
        VStack(spacing: 8) {
            TextField("Search", text: $model.query)
                .textFieldStyle(.plain)
            ForEach(Array(model.items.enumerated()), id: \.offset) { index, item in
                Text(item)
                    .fontWeight(index == model.selection ? .bold : .regular)
            }
        }
        .padding(16)
        .frame(width: 480, height: 320)
    }
}

@main
struct SearchableListPanelRuntimeTest {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        let model = MockSearchableModel()
        let panel = SearchableListPanel(size: NSSize(width: 480, height: 320))
        panel.setRootView(MockSearchableView(model: model))

        precondition(
            panel.styleMask.contains(.nonactivatingPanel),
            "SearchableListPanel must include .nonactivatingPanel"
        )
        precondition(
            panel.styleMask.contains(.borderless),
            "SearchableListPanel must include .borderless"
        )
        precondition(panel.canBecomeKey, "SearchableListPanel must allow becoming key")
        precondition(!panel.canBecomeMain, "SearchableListPanel must not become main")
        precondition(!panel.becomesKeyOnlyIfNeeded, "SearchableListPanel must become key unconditionally")
        precondition(!panel.hidesOnDeactivate, "SearchableListPanel must not hide on deactivate")
        precondition(panel.isFloatingPanel, "SearchableListPanel must be a floating panel")
        precondition(panel.level == .popUpMenu, "SearchableListPanel must stay at .popUpMenu level")

        var hideCount = 0
        panel.onHide = { hideCount += 1 }
        panel.handleKeyEvent = { event in
            MainActor.assumeIsolated {
                switch Int(event.keyCode) {
                case kVK_DownArrow:
                    model.move(1)
                    return true
                case kVK_UpArrow:
                    model.move(-1)
                    return true
                default:
                    return false
                }
            }
        }

        // 1. Show panel while NSApp is NOT active (mirrors inline :snip / :clip flow).
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let frontmostBefore = NSWorkspace.shared.frontmostApplication?.processIdentifier
        precondition(!app.isActive, "Expected test app to start inactive")
        precondition(
            frontmostBefore != currentPID,
            "Expected another application (not test process) to start frontmost"
        )
        panel.showOnActiveScreen()
        pump(0.15)

        let frontmostAfter = NSWorkspace.shared.frontmostApplication?.processIdentifier
        print(
            "After showOnActiveScreen: isVisible=\(panel.isVisible) "
                + "isPresented=\(panel.isPresented) isKeyWindow=\(panel.isKeyWindow) "
                + "appIsActive=\(app.isActive) frontmostBefore=\(String(describing: frontmostBefore)) "
                + "frontmostAfter=\(String(describing: frontmostAfter)) currentPID=\(currentPID)"
        )
        fflush(stdout)
        precondition(panel.isVisible, "Panel should be visible after showOnActiveScreen()")
        precondition(panel.isPresented, "Panel should be marked presented")
        precondition(
            panel.isKeyWindow,
            "Non-activating panel must become key even while NSApp started inactive"
        )
        precondition(
            frontmostAfter != currentPID,
            "Showing SearchableListPanel must not make Rev the frontmost system application"
        )
        if let frontmostBefore {
            precondition(
                frontmostAfter == frontmostBefore,
                "Previous frontmost application (\(frontmostBefore)) should remain frontmost, got \(String(describing: frontmostAfter))"
            )
        }

        guard let contentView = panel.contentView,
              let textField = findEditableTextField(in: contentView) else {
            fatalError("Expected editable NSTextField inside SearchableListPanel")
        }
        let fieldIsFocused = panel.firstResponder === textField
            || ((panel.firstResponder as? NSTextView)?.delegate as AnyObject?) === textField
        print("Search field focused=\(fieldIsFocused) firstResponder=\(String(describing: panel.firstResponder))")
        fflush(stdout)
        precondition(fieldIsFocused, "Search field should be first responder immediately after show")

        // 2. Verify Up/Down arrow navigation works immediately while non-frontmost.
        panel.sendEvent(makeKeyDown(
            panel: panel,
            keyCode: UInt16(kVK_DownArrow),
            characters: ""
        ))
        precondition(model.selection == 1, "Down arrow should advance selection to 1, got \(model.selection)")
        panel.sendEvent(makeKeyDown(
            panel: panel,
            keyCode: UInt16(kVK_UpArrow),
            characters: ""
        ))
        precondition(model.selection == 0, "Up arrow should move selection back to 0, got \(model.selection)")

        // 3. Verify typing, Command-A (including with Caps Lock on), and Command-C attribution.
        panel.sendEvent(makeKeyDown(
            panel: panel,
            keyCode: UInt16(kVK_ANSI_A),
            characters: "a"
        ))
        pump(0.05)
        precondition(textField.stringValue == "a", "Expected typed character 'a', got '\(textField.stringValue)'")

        let cmdAHandled = panel.performKeyEquivalent(with: makeKeyDown(
            panel: panel,
            keyCode: UInt16(kVK_ANSI_A),
            characters: "a",
            modifiers: [.command, .capsLock]
        ))
        precondition(cmdAHandled, "Cmd+A should be handled even when Caps Lock is active")
        if let editor = panel.firstResponder as? NSTextView {
            let range = (editor as NSText).selectedRange
            precondition(
                range == NSRange(location: 0, length: 1),
                "Cmd+A should select all text in the search field, got \(range)"
            )
        } else {
            fatalError("Expected field editor NSTextView as first responder after typing")
        }

        var attributedChangeCount: Int?
        SearchableListPanel.onPasteboardWrite = { changeCount in
            attributedChangeCount = changeCount
        }
        let cmdCHandled = panel.performKeyEquivalent(with: makeKeyDown(
            panel: panel,
            keyCode: UInt16(kVK_ANSI_C),
            characters: "c",
            modifiers: [.command]
        ))
        SearchableListPanel.onPasteboardWrite = nil
        precondition(cmdCHandled, "Cmd+C should be handled by SearchableListPanel")
        precondition(
            attributedChangeCount == NSPasteboard.general.changeCount,
            "Cmd+C should report the new pasteboard changeCount for Rev source attribution"
        )

        // 4. Verify Backspace deletes query first, and returns to launcher only when empty.
        var returnedToLauncher = false
        panel.toolLaunchContext = ToolLaunchContext { returnedToLauncher = true }
        panel.sendEvent(makeKeyDown(
            panel: panel,
            keyCode: UInt16(kVK_Delete),
            characters: "\u{7F}"
        ))
        pump(0.05)
        precondition(!returnedToLauncher, "Backspace with non-empty query must not return to launcher")
        precondition(panel.isPresented, "Panel should remain presented after deleting query character")
        precondition(textField.stringValue.isEmpty, "Backspace should clear the search field text")

        panel.sendEvent(makeKeyDown(
            panel: panel,
            keyCode: UInt16(kVK_Delete),
            characters: "\u{7F}"
        ))
        pump(0.05)
        precondition(returnedToLauncher, "Plain Backspace with empty query should return to launcher")
        precondition(!panel.isPresented, "Panel should be hidden after returning to launcher")
        precondition(hideCount == 1, "Expected hideCount == 1, got \(hideCount)")

        // 5. Verify stale resignKey from a previous generation cannot dismiss a reopened panel.
        panel.showOnActiveScreen()
        pump(0.1)
        precondition(panel.isKeyWindow, "Reopened panel should be key")
        panel.resignKey()
        panel.hide()
        panel.showOnActiveScreen()
        pump(0.12)
        precondition(panel.isPresented, "Stale resignKey must not hide a reopened panel")
        precondition(panel.isVisible, "Reopened panel must remain visible")
        precondition(panel.isKeyWindow, "Reopened panel must remain key")

        // 6. Verify hide() is idempotent.
        let hidesBefore = hideCount
        panel.hide()
        panel.hide()
        pump(0.05)
        precondition(!panel.isPresented && !panel.isVisible, "Panel should be hidden")
        precondition(
            hideCount == hidesBefore + 1,
            "hide() must invoke onHide only once per presentation (expected \(hidesBefore + 1), got \(hideCount))"
        )

        print("SearchableListPanelRuntimeTest passed")
    }

    @MainActor
    private static func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    @MainActor
    private static func makeKeyDown(
        panel: NSWindow,
        keyCode: UInt16,
        characters: String,
        modifiers: NSEvent.ModifierFlags = []
    ) -> NSEvent {
        guard let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        ) else {
            fatalError("Failed to create synthetic keyDown NSEvent")
        }
        return event
    }

    @MainActor
    private static func findEditableTextField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        for subview in view.subviews {
            if let field = findEditableTextField(in: subview) { return field }
        }
        return nil
    }
}
#endif
