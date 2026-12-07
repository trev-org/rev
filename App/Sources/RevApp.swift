#if os(macOS)
import SwiftUI
import AppKit
import RevCore

@main
@MainActor
struct RevApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings: AppSettings
    @StateObject private var clipboardHistory: ClipboardHistoryController
    @StateObject private var tools: ToolsController
    @StateObject private var snippets: SnippetController
    @StateObject private var keepAwake: KeepAwakeController

    init() {
        _ = MenuBarIcon.image
        _ = MenuBarIcon.activeImage
        let migration = LegacyDataMigration.migrate()
        for error in migration.errors {
            NSLog("rev: legacy data migration failed: \(error)")
        }
        _settings = StateObject(wrappedValue: AppSettings.shared)
        _clipboardHistory = StateObject(wrappedValue: ClipboardHistoryController.shared)
        _tools = StateObject(wrappedValue: ToolsController.shared)
        _snippets = StateObject(wrappedValue: SnippetController.shared)
        _keepAwake = StateObject(wrappedValue: KeepAwakeController.shared)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
                .environmentObject(settings)
                .environmentObject(AppController.shared)
                .environmentObject(clipboardHistory)
                .environmentObject(tools)
                .environmentObject(snippets)
                .environmentObject(keepAwake)
        } label: {
            // Use these exact instances; name-based loading can drop isTemplate for raw SVGs.
            Image(nsImage: MenuBarIcon.image(keepAwakeActive: keepAwake.isActive))
                .renderingMode(.template)
                .accessibilityLabel(keepAwake.isActive ? "rev (Keep Awake active)" : "rev")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppController.shared.start()
            ClipboardHistoryController.shared.start()
            ToolsController.shared.start()
            KeepAwakeController.shared.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            KeepAwakeController.shared.prepareForTermination()
            AppController.shared.flushEmojiHistory()
            ClipboardHistoryController.shared.flush()
            SnippetController.shared.flush()
        }
    }
}
#endif
