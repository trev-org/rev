import SwiftUI
import RevCore

@main
struct ReviOSApp: App {
    @StateObject private var snippets = IOSSnippetController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(snippets)
        }
    }
}
