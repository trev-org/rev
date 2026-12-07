import Foundation

/// Resolves shared vs local persistence for the iOS app and keyboard extension.
///
/// When the App Group entitlement is provisioned, snippets live in the group container
/// (the container app writes; a keyboard without Full Access can still read). When the
/// group is unavailable — typical on a free personal team after removing the entitlement
/// locally — both targets fall back to `UserDefaults.standard`. Emoji frecency always
/// uses UserDefaults so the keyboard can update it without Full Access.
public enum SharedContainer {
    public static let appGroupIdentifier = "group.com.trevorgerald.rev"
    public static let snippetsDefaultsKey = "rev.snippets.json"
    public static let usageDefaultsKey = "rev.usage.json"
    public static let localDirectoryName = "Rev"

    /// App Group container when the entitlement is present and the directory is usable.
    public static func appGroupURL(
        fileManager: FileManager = .default
    ) -> URL? {
        guard let url = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else {
            return nil
        }
        if fileManager.fileExists(atPath: url.path) {
            return url
        }
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        } catch {
            // Free personal teams often cannot provision App Groups; treat as unavailable.
            return nil
        }
    }

    public static var isUsingAppGroup: Bool {
        appGroupURL() != nil
    }

    /// Snippet persistence: App Group file when available, otherwise `UserDefaults.standard`.
    public static func makeSnippetStorage(
        fileManager: FileManager = .default,
        defaults: UserDefaults = .standard
    ) -> any SnippetStorage {
        if let group = appGroupURL(fileManager: fileManager) {
            return JSONFileSnippetStorage(
                fileURL: group.appendingPathComponent("snippets.json")
            )
        }
        return UserDefaultsDataStorage(defaults: defaults, key: snippetsDefaultsKey)
    }

    /// Emoji frecency: always UserDefaults (writable from the keyboard without Full Access).
    public static func makeUsageStorage(
        defaults: UserDefaults = .standard
    ) -> any UsageHistoryStorage {
        UserDefaultsDataStorage(defaults: defaults, key: usageDefaultsKey)
    }

    /// Compatibility path used by older call sites and tests.
    public static func snippetsFileURL(
        fileManager: FileManager = .default
    ) -> URL {
        if let group = appGroupURL(fileManager: fileManager) {
            return group.appendingPathComponent("snippets.json")
        }
        return localApplicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("snippets.json")
    }

    public static func usageFileURL(
        fileManager: FileManager = .default
    ) -> URL {
        localApplicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("usage.json")
    }

    public static func localApplicationSupportDirectory(
        fileManager: FileManager = .default
    ) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent(localDirectoryName, isDirectory: true)
    }
}

/// JSON blob in UserDefaults — used when App Groups are not provisioned.
public struct UserDefaultsDataStorage: SnippetStorage, UsageHistoryStorage, @unchecked Sendable {
    public let defaults: UserDefaults
    public let key: String

    public init(defaults: UserDefaults = .standard, key: String) {
        self.defaults = defaults
        self.key = key
    }

    public func load() throws -> Data? {
        defaults.data(forKey: key)
    }

    public func save(_ data: Data) throws {
        defaults.set(data, forKey: key)
    }
}
