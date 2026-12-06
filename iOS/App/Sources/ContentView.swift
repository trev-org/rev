import SwiftUI
import RevCore

struct ContentView: View {
    @EnvironmentObject private var snippets: IOSSnippetController
    @State private var editing: SnippetDraft?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    SetupInstructionsView(usingAppGroup: snippets.usingAppGroup)
                }

                Section {
                    if snippets.snippets.isEmpty {
                        Text("No snippets yet. Add one, or reinstall to restore the built-in `;cal` defaults.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(snippets.snippets) { snippet in
                            Button {
                                editing = SnippetDraft(snippet: snippet)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(snippet.name)
                                        .foregroundStyle(.primary)
                                    if let keyword = snippet.keyword, !keyword.isEmpty {
                                        Text(keyword)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(snippet.text)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                snippets.delete(id: snippets.snippets[index].id)
                            }
                        }
                    }
                } header: {
                    Text("Snippets")
                } footer: {
                    Text(storageFooter)
                }
            }
            .navigationTitle("Rev")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editing = SnippetDraft()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add snippet")
                }
            }
            .sheet(item: $editing) { draft in
                SnippetEditorView(draft: draft) { saved in
                    save(saved)
                }
            }
            .alert(
                "Snippets",
                isPresented: Binding(
                    get: { snippets.errorMessage != nil },
                    set: { if !$0 { snippets.errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { snippets.errorMessage = nil }
            } message: {
                Text(snippets.errorMessage ?? "")
            }
        }
    }

    private var storageFooter: String {
        if snippets.usingAppGroup {
            return "Snippets are stored in the App Group and read by the Rev keyboard (no Full Access required)."
        }
        return "App Group container unavailable on this install — snippets stay in this app. The keyboard keeps its own copy of the built-in defaults. Enable the App Groups capability for both targets in Xcode (free personal teams support it) so edits sync."
    }

    private func save(_ draft: SnippetDraft) {
        let keyword = draft.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = draft.snippetID {
            snippets.update(
                id: id,
                name: draft.name,
                text: draft.text,
                keyword: keyword.isEmpty ? nil : keyword
            )
        } else {
            snippets.create(
                name: draft.name,
                text: draft.text,
                keyword: keyword.isEmpty ? nil : keyword
            )
        }
    }
}

struct SetupInstructionsView: View {
    let usingAppGroup: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Enable the keyboard")
                .font(.headline)
            instructionRow(number: 1, text: "Open Settings → General → Keyboard → Keyboards")
            instructionRow(number: 2, text: "Tap Add New Keyboard…")
            instructionRow(number: 3, text: "Choose Rev under Third-Party Keyboards")
            instructionRow(number: 4, text: "In any app, tap and hold the globe key and select Rev")

            Text("Type `:thu` for emoji suggestions, or a snippet keyword like `;cal`. Full Access is not required.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if !usingAppGroup {
                Text("Tip: In Xcode, add the App Groups capability (`group.com.trevorgerald.rev`) to both Rev iOS and Rev Keyboard so the snippet editor and keyboard share data.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func instructionRow(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number).")
                .fontWeight(.semibold)
                .frame(width: 22, alignment: .trailing)
            Text(text)
        }
        .font(.subheadline)
    }
}

struct SnippetDraft: Identifiable {
    let id: UUID
    var snippetID: UUID?
    var name: String
    var text: String
    var keyword: String

    init(
        snippetID: UUID? = nil,
        name: String = "",
        text: String = "",
        keyword: String = ""
    ) {
        self.id = snippetID ?? UUID()
        self.snippetID = snippetID
        self.name = name
        self.text = text
        self.keyword = keyword
    }

    init(snippet: Snippet) {
        self.init(
            snippetID: snippet.id,
            name: snippet.name,
            text: snippet.text,
            keyword: snippet.keyword ?? ""
        )
    }
}

struct SnippetEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SnippetDraft
    let onSave: (SnippetDraft) -> Void

    init(draft: SnippetDraft, onSave: @escaping (SnippetDraft) -> Void) {
        _draft = State(initialValue: draft)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $draft.name)
                TextField("Keyword (e.g. ;cal)", text: $draft.keyword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Text", text: $draft.text, axis: .vertical)
                    .lineLimit(4...12)
                Text("Placeholders: {date}, {time}, {datetime}, {day}, {clipboard}, {cursor}")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .navigationTitle(draft.snippetID == nil ? "New Snippet" : "Edit Snippet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(draft)
                        dismiss()
                    }
                    .disabled(
                        draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }
    }
}
