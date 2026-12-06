import Foundation

/// Resolves shared vs local persistence paths for the iOS app and keyboard extension.
///
/// App Groups are available to free Apple Developer (personal) teams. The container app can
/// write the shared group; a keyboard without Full Access may read the group but cannot write
/// it, so mutable keyboard-only state (emoji frecency) stays in the extension's own container.
public enum SharedContainer {
    public static let appGroupIdentifier = "group.com.trevorgerald.rev"

    /// Application Support subdirectory used when the App Group container is unavailable.
    public static let localDirectoryName = "Rev"

    /// Returns the App Group container when the entitlement is present and provisioned.
    public static func appGroupURL(
        fileManager: FileManager = .default
    ) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
    }

    /// Shared snippets file when an App Group is available; otherwise the caller's local file.
    public static func snippetsFileURL(
        fileManager: FileManager = .default
    ) -> URL {
        if let group = appGroupURL(fileManager: fileManager) {
            return group.appendingPathComponent("snippets.json")
        }
        return localApplicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("snippets.json")
    }

    /// Emoji usage / frecency. Always local so the keyboard can update it without Full Access.
    public static func usageFileURL(
        fileManager: FileManager = .default
    ) -> URL {
        localApplicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("usage.json")
    }

    public static var isUsingAppGroup: Bool {
        appGroupURL() != nil
    }

    public static func localApplicationSupportDirectory(
        fileManager: FileManager = .default
    ) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent(localDirectoryName, isDirectory: true)
    }
}
