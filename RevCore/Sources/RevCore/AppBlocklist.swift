import Foundation

/// Default per-app blocklist and matching rules for apps with their own ':' emoji picker.
public enum AppBlocklist {
    public static let microsoftTeamsBundleIdentifiers = [
        "com.microsoft.teams2",        // Microsoft Teams (new)
        "com.microsoft.teams",         // Microsoft Teams (classic)
    ]

    /// Apps with their own ':' picker, disabled by default.
    public static let defaultBundleIdentifiers = [
        "com.tinyspeck.slackmacgap",   // Slack
        "com.hnc.Discord",             // Discord
        "com.hnc.DiscordPTB",
        "com.hnc.DiscordCanary",
    ] + microsoftTeamsBundleIdentifiers

    /// Returns whether `bundleIdentifier` matches any entry in `blocklist` (case-insensitively).
    public static func isBlocked(
        _ bundleIdentifier: String?,
        blocklist: [String]
    ) -> Bool {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return false }
        return blocklist.contains {
            $0.caseInsensitiveCompare(bundleIdentifier) == .orderedSame
        }
    }
}

/// One-time migrations that append newly added default-blocked apps to existing saved blocklists.
///
/// Each migration version runs at most once, so apps a user removes afterwards are never re-added.
public enum AppBlocklistMigration {
    public static let defaultsBlocklistKey = "blocklist"
    public static let defaultsVersionKey = "blocklistMigrationVersion"
    public static let currentVersion = 1

    private static let additionsByVersion: [(version: Int, bundleIdentifiers: [String])] = [
        (
            version: 1,
            bundleIdentifiers: AppBlocklist.microsoftTeamsBundleIdentifiers
        ),
    ]

    public struct Outcome: Equatable, Sendable {
        /// Updated blocklist to persist, or `nil` when no stored blocklist needed updating.
        public let updatedBlocklist: [String]?
        /// Migration version to persist under `defaultsVersionKey`.
        public let newVersion: Int

        public init(updatedBlocklist: [String]?, newVersion: Int) {
            self.updatedBlocklist = updatedBlocklist
            self.newVersion = newVersion
        }
    }

    /// Returns a migration outcome to persist, or `nil` when this migration has already run.
    public static func migrate(
        fromVersion version: Int?,
        storedBlocklist: [String]?
    ) -> Outcome? {
        let startingVersion = version ?? 0
        guard startingVersion < currentVersion else { return nil }

        guard var updated = storedBlocklist else {
            return Outcome(updatedBlocklist: nil, newVersion: currentVersion)
        }

        for step in additionsByVersion where step.version > startingVersion {
            for bundleID in step.bundleIdentifiers {
                let alreadyPresent = updated.contains {
                    $0.caseInsensitiveCompare(bundleID) == .orderedSame
                }
                if !alreadyPresent {
                    updated.append(bundleID)
                }
            }
        }

        return Outcome(
            updatedBlocklist: updated == storedBlocklist ? nil : updated,
            newVersion: currentVersion
        )
    }

    /// Runs any pending blocklist migration against `defaults` before registered defaults are read.
    @discardableResult
    public static func migrate(
        in defaults: UserDefaults,
        blocklistKey: String = defaultsBlocklistKey,
        versionKey: String = defaultsVersionKey
    ) -> Outcome? {
        let storedVersion = defaults.object(forKey: versionKey) == nil
            ? nil
            : defaults.integer(forKey: versionKey)
        let storedBlocklist = defaults.stringArray(forKey: blocklistKey)

        guard let outcome = migrate(
            fromVersion: storedVersion,
            storedBlocklist: storedBlocklist
        ) else { return nil }

        if let updatedBlocklist = outcome.updatedBlocklist {
            defaults.set(updatedBlocklist, forKey: blocklistKey)
        }
        defaults.set(outcome.newVersion, forKey: versionKey)
        return outcome
    }
}
