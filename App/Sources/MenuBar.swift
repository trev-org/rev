#if os(macOS)
import SwiftUI
import AppKit
import RevCore

struct MenuContent: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var controller: AppController
    @EnvironmentObject var clipboardHistory: ClipboardHistoryController
    @EnvironmentObject var tools: ToolsController
    @EnvironmentObject var snippets: SnippetController
    @EnvironmentObject var keepAwake: KeepAwakeController

    var body: some View {
        Text(controller.statusText)
        Divider()
        if let keepAwakeStatus = keepAwake.statusSummary {
            Text(keepAwakeStatus)
        } else if let notice = keepAwake.noticeText {
            Text(notice)
        }
        Menu("Keep Awake") {
            Toggle("Off", isOn: Binding(
                get: { !keepAwake.isActive },
                set: { _ in keepAwake.turnOff() }
            ))
            Toggle(indefiniteTitle, isOn: Binding(
                get: { keepAwake.isIndefiniteActive },
                set: { _ in keepAwake.startIndefinitely() }
            ))
            Divider()
            ForEach(KeepAwakeDurationPreset.allCases) { preset in
                Toggle(preset.label, isOn: Binding(
                    get: { keepAwake.isPresetActive(preset) },
                    set: { _ in keepAwake.start(preset: preset) }
                ))
            }
            Toggle(untilTitle, isOn: Binding(
                get: { keepAwake.isUntilActive },
                set: { _ in keepAwake.showUntilPicker() }
            ))
            Divider()
            Toggle("Allow display to sleep", isOn: $settings.keepAwakeAllowDisplaySleep)
        }
        Divider()
        Toggle("Emoji Autocomplete", isOn: $settings.enabled)
        if let shortcut = tools.shortcutDisplay {
            Button("Tools…  \(shortcut)") {
                DispatchQueue.main.async { tools.showTools() }
            }
        } else {
            Button("Tools…") {
                DispatchQueue.main.async { tools.showTools() }
            }
        }
        Button("Clipboard History…") {
            DispatchQueue.main.async { clipboardHistory.showHistory() }
        }
        .disabled(!settings.clipboardHistoryEnabled)
        Button(settings.clipboardHistoryPaused ? "Resume Clipboard History" : "Pause Clipboard History") {
            clipboardHistory.togglePaused()
        }
        .disabled(!settings.clipboardHistoryEnabled)
        Button("Clear Clipboard History…") { clipboardHistory.confirmClearHistory() }
            .disabled(!settings.clipboardHistoryEnabled)
        Divider()
        Button("Snippets…") {
            DispatchQueue.main.async { snippets.showSnippets() }
        }
        Button("Create Snippet…") {
            DispatchQueue.main.async { snippets.createSnippet() }
        }
        Button("Import Snippets…") { snippets.importSnippets() }
        Button("Export Snippets…") { snippets.exportSnippets() }
        Divider()
        if !controller.isTrusted && controller.hasStarted {
            Button("Grant Accessibility…") { controller.showPermissionPrompt() }
        }
        Button("Run setup again…") { controller.showSetup() }
        Button("Settings…") { controller.showSettings() }
            .keyboardShortcut(",")
        Button("Clear Emoji History") { controller.clearEmojiHistory() }
        Divider()
        Button("Quit rev") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var indefiniteTitle: String {
        if let shortcut = keepAwake.shortcutDisplay {
            return "Indefinitely  \(shortcut)"
        }
        return "Indefinitely"
    }

    private var untilTitle: String {
        if let untilLabel = keepAwake.activeUntilLabel {
            return "Until \(untilLabel)…"
        }
        return "Until…"
    }
}
#endif
