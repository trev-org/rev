import Foundation
import Testing
@testable import RevCore

@Suite struct AppBlocklistTests {
    @Test func defaultBlocklistIncludesSlackDiscordAndMicrosoftTeams() {
        XCTAssertEqual(
            AppBlocklist.defaultBundleIdentifiers,
            [
                "com.tinyspeck.slackmacgap",
                "com.hnc.Discord",
                "com.hnc.DiscordPTB",
                "com.hnc.DiscordCanary",
                "com.microsoft.teams2",
                "com.microsoft.teams",
            ]
        )
        let lowercased = AppBlocklist.defaultBundleIdentifiers.map { $0.lowercased() }
        XCTAssertEqual(Set(lowercased).count, lowercased.count)
    }

    @Test func isBlockedMatchesExactAndCaseInsensitiveBundleIdentifiers() {
        let defaults = AppBlocklist.defaultBundleIdentifiers

        XCTAssertTrue(AppBlocklist.isBlocked("com.tinyspeck.slackmacgap", blocklist: defaults))
        XCTAssertTrue(AppBlocklist.isBlocked("com.hnc.Discord", blocklist: defaults))
        XCTAssertTrue(AppBlocklist.isBlocked("com.hnc.discord", blocklist: defaults))
        XCTAssertTrue(AppBlocklist.isBlocked("com.microsoft.teams2", blocklist: defaults))
        XCTAssertTrue(AppBlocklist.isBlocked("COM.MICROSOFT.TEAMS2", blocklist: defaults))
        XCTAssertTrue(AppBlocklist.isBlocked("com.microsoft.teams", blocklist: defaults))
        XCTAssertTrue(AppBlocklist.isBlocked("com.microsoft.Teams", blocklist: defaults))

        XCTAssertFalse(AppBlocklist.isBlocked(nil, blocklist: defaults))
        XCTAssertFalse(AppBlocklist.isBlocked("", blocklist: defaults))
        XCTAssertFalse(AppBlocklist.isBlocked("com.apple.TextEdit", blocklist: defaults))
        XCTAssertFalse(AppBlocklist.isBlocked("com.microsoft.teams2.helper", blocklist: defaults))
        XCTAssertFalse(AppBlocklist.isBlocked("com.microsoft.team", blocklist: defaults))
        XCTAssertFalse(AppBlocklist.isBlocked("com.microsoft.teams2", blocklist: []))
    }

    @Test func migrationLeavesUnstoredBlocklistOnRegisteredDefaultsAndMarksVersion() {
        XCTAssertEqual(
            AppBlocklistMigration.migrate(fromVersion: nil, storedBlocklist: nil),
            AppBlocklistMigration.Outcome(
                updatedBlocklist: nil,
                newVersion: AppBlocklistMigration.currentVersion
            )
        )
        XCTAssertEqual(
            AppBlocklistMigration.migrate(fromVersion: 0, storedBlocklist: nil),
            AppBlocklistMigration.Outcome(
                updatedBlocklist: nil,
                newVersion: AppBlocklistMigration.currentVersion
            )
        )
    }

    @Test func migrationAppendsMicrosoftTeamsToExistingSavedBlocklists() {
        let oldDefaults = [
            "com.tinyspeck.slackmacgap",
            "com.hnc.Discord",
            "com.hnc.DiscordPTB",
            "com.hnc.DiscordCanary",
        ]
        XCTAssertEqual(
            AppBlocklistMigration.migrate(fromVersion: nil, storedBlocklist: oldDefaults),
            AppBlocklistMigration.Outcome(
                updatedBlocklist: oldDefaults + [
                    "com.microsoft.teams2",
                    "com.microsoft.teams",
                ],
                newVersion: AppBlocklistMigration.currentVersion
            )
        )

        let customized = ["com.tinyspeck.slackmacgap", "notion.id"]
        XCTAssertEqual(
            AppBlocklistMigration.migrate(fromVersion: nil, storedBlocklist: customized),
            AppBlocklistMigration.Outcome(
                updatedBlocklist: [
                    "com.tinyspeck.slackmacgap",
                    "notion.id",
                    "com.microsoft.teams2",
                    "com.microsoft.teams",
                ],
                newVersion: AppBlocklistMigration.currentVersion
            )
        )

        XCTAssertEqual(
            AppBlocklistMigration.migrate(fromVersion: nil, storedBlocklist: []),
            AppBlocklistMigration.Outcome(
                updatedBlocklist: [
                    "com.microsoft.teams2",
                    "com.microsoft.teams",
                ],
                newVersion: AppBlocklistMigration.currentVersion
            )
        )
    }

    @Test func migrationDeduplicatesExistingTeamsEntriesCaseInsensitively() {
        XCTAssertEqual(
            AppBlocklistMigration.migrate(
                fromVersion: nil,
                storedBlocklist: ["com.tinyspeck.slackmacgap", "com.microsoft.Teams2"]
            ),
            AppBlocklistMigration.Outcome(
                updatedBlocklist: [
                    "com.tinyspeck.slackmacgap",
                    "com.microsoft.Teams2",
                    "com.microsoft.teams",
                ],
                newVersion: AppBlocklistMigration.currentVersion
            )
        )

        XCTAssertEqual(
            AppBlocklistMigration.migrate(
                fromVersion: nil,
                storedBlocklist: ["com.microsoft.Teams", "COM.MICROSOFT.TEAMS2"]
            ),
            AppBlocklistMigration.Outcome(
                updatedBlocklist: nil,
                newVersion: AppBlocklistMigration.currentVersion
            )
        )
    }

    @Test func completedMigrationDoesNotReAddRemovedApps() {
        XCTAssertEqual(
            AppBlocklistMigration.migrate(
                fromVersion: AppBlocklistMigration.currentVersion,
                storedBlocklist: ["com.tinyspeck.slackmacgap"]
            ),
            nil
        )
        XCTAssertEqual(
            AppBlocklistMigration.migrate(
                fromVersion: AppBlocklistMigration.currentVersion + 1,
                storedBlocklist: []
            ),
            nil
        )
    }

    @Test func userDefaultsMigrationHandlesFreshInstallAndLaterRemoval() {
        let suiteName = "AppBlocklistTests.fresh.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            defaults.removeSuite(named: suiteName)
        }

        let first = AppBlocklistMigration.migrate(in: defaults)
        XCTAssertEqual(
            first,
            AppBlocklistMigration.Outcome(
                updatedBlocklist: nil,
                newVersion: AppBlocklistMigration.currentVersion
            )
        )
        XCTAssertEqual(
            defaults.integer(forKey: AppBlocklistMigration.defaultsVersionKey),
            AppBlocklistMigration.currentVersion
        )
        // Fresh installs keep using registered defaults rather than persisting a static copy.
        XCTAssertEqual(defaults.object(forKey: AppBlocklistMigration.defaultsBlocklistKey) == nil, true)

        defaults.register(defaults: [
            AppBlocklistMigration.defaultsBlocklistKey: AppBlocklist.defaultBundleIdentifiers,
        ])
        let loaded = defaults.stringArray(forKey: AppBlocklistMigration.defaultsBlocklistKey) ?? []
        XCTAssertTrue(AppBlocklist.isBlocked("com.microsoft.teams2", blocklist: loaded))
        XCTAssertTrue(AppBlocklist.isBlocked("com.microsoft.teams", blocklist: loaded))

        // User removes New Teams; relaunching must not re-add it.
        let withoutNewTeams = loaded.filter { $0 != "com.microsoft.teams2" }
        defaults.set(withoutNewTeams, forKey: AppBlocklistMigration.defaultsBlocklistKey)

        XCTAssertEqual(AppBlocklistMigration.migrate(in: defaults), nil)
        let afterRelaunch = defaults.stringArray(forKey: AppBlocklistMigration.defaultsBlocklistKey) ?? []
        XCTAssertFalse(AppBlocklist.isBlocked("com.microsoft.teams2", blocklist: afterRelaunch))
        XCTAssertTrue(AppBlocklist.isBlocked("com.microsoft.teams", blocklist: afterRelaunch))
    }

    @Test func userDefaultsMigrationUpdatesSavedAndEmptyBlocklistsOnce() {
        let customSuite = "AppBlocklistTests.custom.\(UUID().uuidString)"
        let customDefaults = UserDefaults(suiteName: customSuite)!
        let emptySuite = "AppBlocklistTests.empty.\(UUID().uuidString)"
        let emptyDefaults = UserDefaults(suiteName: emptySuite)!
        defer {
            customDefaults.removePersistentDomain(forName: customSuite)
            customDefaults.removeSuite(named: customSuite)
            emptyDefaults.removePersistentDomain(forName: emptySuite)
            emptyDefaults.removeSuite(named: emptySuite)
        }

        customDefaults.set(
            ["com.tinyspeck.slackmacgap", "notion.id"],
            forKey: AppBlocklistMigration.defaultsBlocklistKey
        )
        let customOutcome = AppBlocklistMigration.migrate(in: customDefaults)
        XCTAssertEqual(
            customOutcome,
            AppBlocklistMigration.Outcome(
                updatedBlocklist: [
                    "com.tinyspeck.slackmacgap",
                    "notion.id",
                    "com.microsoft.teams2",
                    "com.microsoft.teams",
                ],
                newVersion: AppBlocklistMigration.currentVersion
            )
        )
        XCTAssertEqual(
            customDefaults.stringArray(forKey: AppBlocklistMigration.defaultsBlocklistKey),
            [
                "com.tinyspeck.slackmacgap",
                "notion.id",
                "com.microsoft.teams2",
                "com.microsoft.teams",
            ]
        )

        customDefaults.set(
            ["com.tinyspeck.slackmacgap", "notion.id"],
            forKey: AppBlocklistMigration.defaultsBlocklistKey
        )
        XCTAssertEqual(AppBlocklistMigration.migrate(in: customDefaults), nil)
        XCTAssertEqual(
            customDefaults.stringArray(forKey: AppBlocklistMigration.defaultsBlocklistKey),
            ["com.tinyspeck.slackmacgap", "notion.id"]
        )

        emptyDefaults.set([String](), forKey: AppBlocklistMigration.defaultsBlocklistKey)
        let emptyOutcome = AppBlocklistMigration.migrate(in: emptyDefaults)
        XCTAssertEqual(
            emptyOutcome,
            AppBlocklistMigration.Outcome(
                updatedBlocklist: [
                    "com.microsoft.teams2",
                    "com.microsoft.teams",
                ],
                newVersion: AppBlocklistMigration.currentVersion
            )
        )
        XCTAssertEqual(
            emptyDefaults.stringArray(forKey: AppBlocklistMigration.defaultsBlocklistKey),
            ["com.microsoft.teams2", "com.microsoft.teams"]
        )
    }

    @Test func legacyMacmojiBlocklistGetsMicrosoftTeamsAfterImport() {
        let suiteName = "AppBlocklistTests.legacy.\(UUID().uuidString)"
        let legacyDomain = suiteName + ".legacy"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: legacyDomain)
            defaults.removePersistentDomain(forName: suiteName)
            defaults.removeSuite(named: suiteName)
        }

        defaults.setPersistentDomain(
            ["blocklist": ["com.tinyspeck.slackmacgap", "com.example.custom"]],
            forName: legacyDomain
        )
        let imported = LegacyDataMigration.migrateDefaults(
            userDefaults: defaults,
            legacyDomainName: legacyDomain,
            currentDomainName: suiteName
        )
        XCTAssertEqual(imported, ["blocklist"])

        let outcome = AppBlocklistMigration.migrate(in: defaults)
        XCTAssertEqual(
            outcome,
            AppBlocklistMigration.Outcome(
                updatedBlocklist: [
                    "com.tinyspeck.slackmacgap",
                    "com.example.custom",
                    "com.microsoft.teams2",
                    "com.microsoft.teams",
                ],
                newVersion: AppBlocklistMigration.currentVersion
            )
        )
        XCTAssertEqual(
            defaults.stringArray(forKey: AppBlocklistMigration.defaultsBlocklistKey),
            [
                "com.tinyspeck.slackmacgap",
                "com.example.custom",
                "com.microsoft.teams2",
                "com.microsoft.teams",
            ]
        )
    }
}
