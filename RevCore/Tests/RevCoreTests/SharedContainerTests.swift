import Foundation
import Testing
@testable import RevCore

@Suite struct SharedContainerTests {
    @Test func persistenceFileNamesAndFallbackDirectory() {
        let snippets = SharedContainer.snippetsFileURL()
        let usage = SharedContainer.usageFileURL()
        XCTAssertEqual(snippets.lastPathComponent, "snippets.json")
        XCTAssertEqual(usage.lastPathComponent, "usage.json")
        // Usage is always extension/app-local (writable without Full Access).
        XCTAssertTrue(usage.path.contains("/\(SharedContainer.localDirectoryName)/"))
        if SharedContainer.isUsingAppGroup {
            XCTAssertEqual(
                snippets.deletingLastPathComponent().path,
                SharedContainer.appGroupURL()?.path
            )
        } else {
            XCTAssertTrue(snippets.path.contains("/\(SharedContainer.localDirectoryName)/"))
        }
    }

    @Test func appGroupIdentifierIsStable() {
        XCTAssertEqual(SharedContainer.appGroupIdentifier, "group.com.trevorgerald.rev")
    }
}
