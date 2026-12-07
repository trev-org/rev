import Foundation
import Testing
@testable import RevCore

@Suite struct DocumentTriggerTests {
    @Test func emojiMatchRequiresBoundaryAndMinimumQuery() {
        XCTAssertNil(DocumentTrigger.emojiMatch(in: "x:th"))
        XCTAssertNil(DocumentTrigger.emojiMatch(in: ":t"))
        XCTAssertEqual(
            DocumentTrigger.emojiMatch(in: "hi :thu"),
            DocumentTrigger.EmojiMatch(query: "thu", deleteCount: 4)
        )
        XCTAssertEqual(
            DocumentTrigger.emojiMatch(in: ":fire"),
            DocumentTrigger.EmojiMatch(query: "fire", deleteCount: 5)
        )
        XCTAssertNil(DocumentTrigger.emojiMatch(in: "http://ex"))
    }

    @Test func snippetKeywordMatchFindsExactSuffix() {
        let cal = Snippet(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000c1")!,
            name: "Calendar",
            text: "today",
            keyword: ";cal"
        )
        XCTAssertEqual(
            DocumentTrigger.snippetKeywordMatch(
                in: "see ;cal",
                snippets: [cal],
                requiresWordBoundary: true
            )?.keyword,
            ";cal"
        )
        XCTAssertNil(
            DocumentTrigger.snippetKeywordMatch(
                in: "x;cal",
                snippets: [cal],
                requiresWordBoundary: true
            )
        )
    }

    @Test func snippetKeywordSuggestionsMatchPrefixes() {
        let cal = Snippet(name: "Calendar", text: "{date}", keyword: ";cal")
        let car = Snippet(name: "Car", text: "vroom", keyword: ";car")
        let results = DocumentTrigger.snippetKeywordSuggestions(
            in: " ;c",
            snippets: [cal, car],
            requiresWordBoundary: true
        )
        XCTAssertEqual(results.map(\.keyword), [";cal", ";car"])
    }
}
