import Combine
import Foundation
import RevCore
import SwiftUI

@MainActor
final class IOSSnippetController: ObservableObject {
    @Published private(set) var snippets: [Snippet] = []
    @Published private(set) var usingAppGroup: Bool = false
    @Published var errorMessage: String?

    private let store: SnippetStore

    init() {
        let fileURL = SharedContainer.snippetsFileURL()
        usingAppGroup = SharedContainer.isUsingAppGroup
        store = SnippetStore(storage: JSONFileSnippetStorage(fileURL: fileURL))
        _ = SnippetDefaults.seedIfNeeded(store: store)
        refresh()
    }

    func refresh() {
        usingAppGroup = SharedContainer.isUsingAppGroup
        snippets = store.search("")
        errorMessage = store.persistenceErrorDescription
    }

    func create(name: String, text: String, keyword: String?) {
        do {
            _ = try store.create(name: name, text: text, keyword: keyword)
            store.flush()
            refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func update(id: UUID, name: String, text: String, keyword: String?) {
        do {
            _ = try store.update(id: id, name: name, text: text, keyword: keyword)
            store.flush()
            refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(id: UUID) {
        _ = store.delete(id: id)
        store.flush()
        refresh()
    }
}
