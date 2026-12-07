#if os(macOS)
import AppKit
import Foundation

@main
struct MenuBarIconRuntimeTest {
    @MainActor
    static func main() {
        let appPath = ProcessInfo.processInfo.environment["APP_PATH"]!
        guard let bundle = Bundle(path: appPath) else {
            fatalError("Rev.app is not a readable bundle")
        }
        guard let image = MenuBarIcon.load(bundle: bundle) else {
            fatalError("Rev.app did not load MenuBarIconTemplate.svg")
        }
        precondition(image.isTemplate, "Menu bar icon is not a template")
        precondition(image.size.height == 18, "Unexpected icon height")
        precondition(image.size.width > 0, "Unexpected icon width")

        guard let activeImage = MenuBarIcon.loadActive(bundle: bundle) else {
            fatalError("Rev.app did not load MenuBarIconActiveTemplate.svg")
        }
        precondition(activeImage.isTemplate, "Active menu bar icon is not a template")
        precondition(activeImage.size.height == 18, "Unexpected active icon height")
        precondition(activeImage.size.width > 0, "Unexpected active icon width")
    }
}
#endif
