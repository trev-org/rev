import Foundation

/// Parses text before the caret for emoji shortcodes and snippet keywords.
///
/// Used by the iOS keyboard (via `documentContextBeforeInput`) and kept in RevCore so the
/// matching rules stay aligned with the macOS event-tap path.
public enum DocumentTrigger {
    public struct EmojiMatch: Equatable, Sendable {
        public let query: String
        /// Characters to delete (`:` + query) when inserting a suggestion.
        public let deleteCount: Int

        public init(query: String, deleteCount: Int) {
            self.query = query
            self.deleteCount = deleteCount
        }
    }

    /// Trailing `:query` with at least ``ShortcodeRules.minimumQueryLength`` shortcode chars,
    /// armed only after a shortcode boundary.
    public static func emojiMatch(in beforeInput: String) -> EmojiMatch? {
        guard let colonIndex = beforeInput.lastIndex(of: ":") else { return nil }
        let afterColon = beforeInput[beforeInput.index(after: colonIndex)...]
        guard !afterColon.isEmpty else { return nil }

        let query = String(afterColon)
        guard query.count >= ShortcodeRules.minimumQueryLength,
              query.allSatisfy(ShortcodeRules.isShortcodeChar) else {
            return nil
        }

        let previous: Character?
        if colonIndex > beforeInput.startIndex {
            previous = beforeInput[beforeInput.index(before: colonIndex)]
        } else {
            previous = nil
        }
        guard ShortcodeRules.isBoundary(previous) else { return nil }
        return EmojiMatch(query: query, deleteCount: query.count + 1)
    }

    /// Exact keyword suffix match against the text before the caret.
    public static func snippetKeywordMatch(
        in beforeInput: String,
        snippets: [Snippet],
        requiresWordBoundary: Bool = true
    ) -> SnippetKeywordMatch? {
        let index = SnippetKeywordIndex(snippets: snippets)
        return snippetKeywordMatch(
            in: beforeInput,
            index: index,
            requiresWordBoundary: requiresWordBoundary
        )
    }

    public static func snippetKeywordMatch(
        in beforeInput: String,
        index: SnippetKeywordIndex,
        requiresWordBoundary: Bool = true
    ) -> SnippetKeywordMatch? {
        guard !index.isEmpty, beforeInput.last != nil else { return nil }
        let retainedCount = index.longestKeywordCount + (requiresWordBoundary ? 1 : 0)
        let suffix = String(beforeInput.suffix(retainedCount))
        var buffer = SnippetKeywordBuffer()
        var match: SnippetKeywordMatch?
        for character in suffix {
            if let hit = buffer.type(
                character,
                index: index,
                requiresWordBoundary: requiresWordBoundary
            ) {
                match = hit
            }
        }
        return match
    }

    /// Prefix keyword suggestions while the user is still typing (e.g. `;c` → `;cal`).
    public static func snippetKeywordSuggestions(
        in beforeInput: String,
        snippets: [Snippet],
        requiresWordBoundary: Bool = true,
        limit: Int = 8
    ) -> [Snippet] {
        guard limit > 0 else { return [] }
        let withKeywords = snippets.compactMap { snippet -> (Snippet, String)? in
            guard let keyword = snippet.keyword, !keyword.isEmpty else { return nil }
            return (snippet, keyword)
        }
        guard !withKeywords.isEmpty else { return [] }

        let maxLen = withKeywords.map(\.1.count).max() ?? 0
        guard maxLen > 0 else { return [] }

        var matches: [(Snippet, Int)] = []
        for length in stride(from: min(beforeInput.count, maxLen), through: 1, by: -1) {
            let start = beforeInput.index(beforeInput.endIndex, offsetBy: -length)
            let candidate = String(beforeInput[start...])
            if requiresWordBoundary, start > beforeInput.startIndex {
                let preceding = beforeInput[beforeInput.index(before: start)]
                if preceding.isLetter || preceding.isNumber || preceding == "_" {
                    continue
                }
            }
            for (snippet, keyword) in withKeywords where keyword.hasPrefix(candidate) {
                matches.append((snippet, keyword.count - candidate.count))
            }
            if !matches.isEmpty { break }
        }

        let ranked = matches.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            return lhs.0.name.localizedCaseInsensitiveCompare(rhs.0.name) == .orderedAscending
        }
        var seen = Set<UUID>()
        var results: [Snippet] = []
        for (snippet, _) in ranked {
            if seen.insert(snippet.id).inserted {
                results.append(snippet)
                if results.count >= limit { break }
            }
        }
        return results
    }
}
