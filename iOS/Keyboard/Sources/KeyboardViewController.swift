import UIKit
import RevCore

final class KeyboardViewController: UIInputViewController {
    private var keyboardView: KeyboardView!
    private var engine: KeyboardSuggestionEngine!

    override func viewDidLoad() {
        super.viewDidLoad()
        engine = KeyboardSuggestionEngine()
        let keyboard = KeyboardView(frame: .zero)
        keyboard.translatesAutoresizingMaskIntoConstraints = false
        keyboard.delegate = self
        view.addSubview(keyboard)
        let height = view.heightAnchor.constraint(equalToConstant: 280)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboard.topAnchor.constraint(equalTo: view.topAnchor),
            keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            height,
        ])
        keyboardView = keyboard
        keyboardView.setNeedsInputModeSwitchKey(needsInputModeSwitchKey)
        refreshSuggestions()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        refreshSuggestions()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        engine.reload()
        keyboardView.setNeedsInputModeSwitchKey(needsInputModeSwitchKey)
        refreshSuggestions()
    }

    private func refreshSuggestions() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        keyboardView.setSuggestions(engine.suggestions(beforeInput: before))
    }

    private func deleteCharacters(_ count: Int) {
        for _ in 0..<count {
            textDocumentProxy.deleteBackward()
        }
    }

    private func insertSnippet(_ snippet: Snippet, deleteCount: Int) {
        deleteCharacters(deleteCount)
        let expansion = SnippetExpansionEngine.expand(
            snippet.text,
            context: SnippetExpansionContext(clipboard: "")
        )
        textDocumentProxy.insertText(expansion.text)
        engine.recordSnippetUse(snippet.id)
        if expansion.cursorOffset > 0 {
            for _ in 0..<expansion.cursorOffset {
                textDocumentProxy.adjustTextPosition(byCharacterOffset: -1)
            }
        }
    }

    /// Expand when the typed text now ends in an exact keyword (macOS behavior).
    private func maybeAutoExpandSnippet() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        guard let match = engine.exactSnippetMatch(beforeInput: before),
              let snippet = engine.snippet(id: match.snippetID) else {
            return
        }
        insertSnippet(snippet, deleteCount: match.deleteCount)
    }
}

extension KeyboardViewController: KeyboardViewDelegate {
    func keyboardView(_ view: KeyboardView, didTapKey key: KeyboardKey) {
        switch key {
        case .character(let value):
            textDocumentProxy.insertText(value)
            maybeAutoExpandSnippet()
        case .space:
            textDocumentProxy.insertText(" ")
        case .returnKey:
            textDocumentProxy.insertText("\n")
        case .backspace:
            textDocumentProxy.deleteBackward()
        case .shift:
            view.toggleShift()
        case .mode(let mode):
            view.setMode(mode)
        case .nextKeyboard:
            advanceToNextInputMode()
        }
        refreshSuggestions()
    }

    func keyboardView(_ view: KeyboardView, didSelect suggestion: KeyboardSuggestion) {
        switch suggestion {
        case .emoji(let emoji, let deleteCount):
            deleteCharacters(deleteCount)
            textDocumentProxy.insertText(emoji)
            engine.recordEmojiUse(emoji)
        case .snippet(let snippet, let deleteCount):
            insertSnippet(snippet, deleteCount: deleteCount)
        }
        refreshSuggestions()
    }
}
