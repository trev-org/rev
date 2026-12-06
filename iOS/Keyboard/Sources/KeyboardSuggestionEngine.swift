import Foundation
import RevCore

enum KeyboardSuggestion: Equatable {
    case emoji(String, deleteCount: Int)
    case snippet(Snippet, deleteCount: Int)

    var id: String {
        switch self {
        case .emoji(let value, _): return "e:\(value)"
        case .snippet(let snippet, _): return "s:\(snippet.id.uuidString)"
        }
    }
}

/// Owns emoji search, snippet store, and frecency for the keyboard extension.
final class KeyboardSuggestionEngine {
    private var emojiSearch: EmojiSearch
    private var snippetStore: SnippetStore
    private var usage: UsageStore
    private var skinTone: SkinTone = .none
    /// False when snippets are read from the App Group (writable only with Full Access).
    private var snippetsAreLocal = true

    init() {
        let usageStore = UsageStore(fileURL: SharedContainer.usageFileURL())
        usage = usageStore
        let emojiStore = (try? EmojiStore.bundled()) ?? EmojiStore(emoji: [])
        emojiSearch = EmojiSearch(store: emojiStore, usage: usageStore)
        snippetStore = Self.makeSnippetStore(snippetsAreLocal: &snippetsAreLocal)
    }

    func reload() {
        snippetStore = Self.makeSnippetStore(snippetsAreLocal: &snippetsAreLocal)
        emojiSearch = EmojiSearch(store: emojiSearch.store, usage: usage)
    }

    func suggestions(beforeInput: String, limit: Int = 24) -> [KeyboardSuggestion] {
        var results: [KeyboardSuggestion] = []

        if let emoji = DocumentTrigger.emojiMatch(in: beforeInput) {
            let matches = emojiSearch.search(emoji.query, limit: limit)
            results.append(contentsOf: matches.map {
                .emoji($0.emoji.rendered(tone: skinTone), deleteCount: emoji.deleteCount)
            })
        }

        let snippets = snippetStore.allSnippets()
        if let exact = DocumentTrigger.snippetKeywordMatch(
            in: beforeInput,
            snippets: snippets,
            requiresWordBoundary: true
        ), let snippet = snippetStore.snippet(id: exact.snippetID) {
            results.insert(.snippet(snippet, deleteCount: exact.deleteCount), at: 0)
        } else {
            for (snippet, typedLength) in Self.partialSnippetMatches(
                beforeInput: beforeInput,
                snippets: snippets
            ) {
                results.append(.snippet(snippet, deleteCount: typedLength))
            }
        }

        return results
    }

    func exactSnippetMatch(beforeInput: String) -> SnippetKeywordMatch? {
        DocumentTrigger.snippetKeywordMatch(
            in: beforeInput,
            snippets: snippetStore.allSnippets(),
            requiresWordBoundary: true
        )
    }

    func snippet(id: UUID) -> Snippet? {
        snippetStore.snippet(id: id)
    }

    func recordEmojiUse(_ emoji: String) {
        usage.record(emoji)
        usage.flush()
    }

    func recordSnippetUse(_ id: UUID) {
        guard snippetsAreLocal else { return }
        _ = snippetStore.recordUse(id: id)
        snippetStore.flush()
    }

    private static func partialSnippetMatches(
        beforeInput: String,
        snippets: [Snippet],
        limit: Int = 6
    ) -> [(Snippet, Int)] {
        let suggestions = DocumentTrigger.snippetKeywordSuggestions(
            in: beforeInput,
            snippets: snippets,
            requiresWordBoundary: true,
            limit: limit
        )
        return suggestions.compactMap { snippet in
            guard let keyword = snippet.keyword else { return nil }
            for length in stride(from: min(beforeInput.count, keyword.count), through: 1, by: -1) {
                if keyword.hasPrefix(String(beforeInput.suffix(length))) {
                    return (snippet, length)
                }
            }
            return nil
        }
    }

    private static func makeSnippetStore(snippetsAreLocal: inout Bool) -> SnippetStore {
        // Prefer App Group snippets written by the container app (readable without Full Access).
        // Without Full Access the keyboard cannot write the group, so seeding and use-counts
        // stay in the extension-local container when the shared file is empty or unavailable.
        if let group = SharedContainer.appGroupURL() {
            let sharedURL = group.appendingPathComponent("snippets.json")
            let shared = SnippetStore(storage: JSONFileSnippetStorage(fileURL: sharedURL))
            if shared.count > 0 {
                snippetsAreLocal = false
                return shared
            }
        }

        snippetsAreLocal = true
        let localURL = SharedContainer.localApplicationSupportDirectory()
            .appendingPathComponent("snippets.json")
        let local = SnippetStore(storage: JSONFileSnippetStorage(fileURL: localURL))
        _ = SnippetDefaults.seedIfNeeded(store: local)
        return local
    }
}
