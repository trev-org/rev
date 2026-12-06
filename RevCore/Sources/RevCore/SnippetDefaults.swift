import Foundation

/// Built-in snippets seeded into an empty store (macOS and iOS).
public enum SnippetDefaults {
    public static let seedFlagKey = "didSeedDefaultSnippets"

    public struct BuiltIn: Equatable, Sendable {
        public let name: String
        public let text: String
        public let keyword: String?

        public init(name: String, text: String, keyword: String?) {
            self.name = name
            self.text = text
            self.keyword = keyword
        }
    }

    public static let builtins: [BuiltIn] = [
        BuiltIn(
            name: "Today’s date",
            text: #"{date format="EEEE, MMM d, yyyy"}"#,
            keyword: ";cal"
        ),
        BuiltIn(
            name: "Current time",
            text: "{time}",
            keyword: ";time"
        ),
        BuiltIn(
            name: "Date and time",
            text: #"{datetime format="MMM d, yyyy h:mm a"}"#,
            keyword: ";now"
        ),
    ]

    /// Seeds ``builtins`` once when the store is empty. Existing installs keep an empty list
    /// until the user creates snippets; the flag prevents re-seeding after a deliberate clear.
    @discardableResult
    public static func seedIfNeeded(
        store: SnippetStore,
        defaults: UserDefaults = .standard
    ) -> Int {
        if defaults.bool(forKey: seedFlagKey) { return 0 }
        defer { defaults.set(true, forKey: seedFlagKey) }
        guard store.count == 0 else { return 0 }

        var created = 0
        for item in builtins {
            do {
                _ = try store.create(name: item.name, text: item.text, keyword: item.keyword)
                created += 1
            } catch {
                continue
            }
        }
        store.flush()
        return created
    }
}
