import Foundation
import Testing
@testable import RevCore

@Suite struct SharedContainerTests {
    @Test func userDefaultsStorageRoundTrips() throws {
        let suiteName = "rev.shared-container.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let storage = UserDefaultsDataStorage(defaults: defaults, key: "payload")
        try XCTAssertNil(storage.load())
        let payload = Data("hello".utf8)
        try storage.save(payload)
        try XCTAssertEqual(storage.load(), payload)
    }

    @Test func snippetStorageFallsBackToUserDefaultsWithoutAppGroup() throws {
        let suiteName = "rev.shared-container.snippets.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // When App Group is unavailable in this process, makeSnippetStorage uses defaults.
        let storage = SharedContainer.makeSnippetStorage(defaults: defaults)
        if SharedContainer.isUsingAppGroup {
            XCTAssertTrue(storage is JSONFileSnippetStorage)
        } else {
            XCTAssertTrue(storage is UserDefaultsDataStorage)
            let store = SnippetStore(storage: storage)
            _ = try store.create(name: "Test", text: "Hi", keyword: ";t")
            store.flush()
            XCTAssertNotNil(defaults.data(forKey: SharedContainer.snippetsDefaultsKey))
        }
    }

    @Test func usageStorageUsesUserDefaults() {
        let storage = SharedContainer.makeUsageStorage()
        XCTAssertTrue(storage is UserDefaultsDataStorage)
    }

    @Test func appGroupIdentifierIsStable() {
        XCTAssertEqual(SharedContainer.appGroupIdentifier, "group.com.trevorgerald.rev")
    }
}
