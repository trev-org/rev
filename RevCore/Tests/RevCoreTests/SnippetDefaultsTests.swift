import Foundation
import Testing
@testable import RevCore

@Suite struct SnippetDefaultsTests {
    @Test func seedsEmptyStoreOnce() throws {
        let storage = MemorySnippetStorage()
        let store = SnippetStore(storage: storage)
        let suiteName = "rev.snippet-defaults.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(SnippetDefaults.seedIfNeeded(store: store, defaults: defaults), 3)
        XCTAssertEqual(store.count, 3)
        XCTAssertEqual(
            Set(store.snippetsWithKeywords().compactMap(\.keyword)),
            [";cal", ";time", ";now"]
        )
        XCTAssertEqual(SnippetDefaults.seedIfNeeded(store: store, defaults: defaults), 0)

        let empty = SnippetStore(storage: MemorySnippetStorage())
        XCTAssertEqual(SnippetDefaults.seedIfNeeded(store: empty, defaults: defaults), 0)
        XCTAssertEqual(empty.count, 0)
    }
}
