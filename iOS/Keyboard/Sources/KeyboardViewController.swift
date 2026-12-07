import UIKit
import RevCore

final class KeyboardViewController: UIInputViewController {
    private var keyboardView: KeyboardView!
    private var engine: KeyboardSuggestionEngine!
    private var insertedSpacePendingPeriod = false
    private let impactFeedback = UIImpactFeedbackGenerator(style: .light)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = KeyboardTheme.keyboardBackground
        engine = KeyboardSuggestionEngine()
        let keyboard = KeyboardView(frame: .zero)
        keyboard.translatesAutoresizingMaskIntoConstraints = false
        keyboard.delegate = self
        // Key click audio is gated by UIInputViewAudioFeedback on the keyboard view.
        view.addSubview(keyboard)
        _ = keyboard.attachHeightConstraint(to: view)
        NSLayoutConstraint.activate([
            keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboard.topAnchor.constraint(equalTo: view.topAnchor),
            keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        keyboardView = keyboard
        keyboardView.setNeedsInputModeSwitchKey(needsInputModeSwitchKey)
        syncAutocapitalization()
        refreshSuggestions()
        impactFeedback.prepare()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        syncAutocapitalization()
        refreshSuggestions()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        engine.reload()
        keyboardView.setNeedsInputModeSwitchKey(needsInputModeSwitchKey)
        syncAutocapitalization()
        refreshSuggestions()
    }

    override func viewWillTransition(
        to size: CGSize,
        with coordinator: any UIViewControllerTransitionCoordinator
    ) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate { _ in
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
        }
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
        insertedSpacePendingPeriod = false
        syncAutocapitalization()
    }

    private func maybeAutoExpandSnippet() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        guard let match = engine.exactSnippetMatch(beforeInput: before),
              let snippet = engine.snippet(id: match.snippetID) else {
            return
        }
        insertSnippet(snippet, deleteCount: match.deleteCount)
    }

    private func syncAutocapitalization() {
        guard keyboardView.currentMode == .letters else { return }
        guard keyboardView.currentShiftState != .locked else { return }
        // Only auto-enable shift at a sentence/word boundary. Never force-off `.once` here —
        // that would cancel a mid-word shift tap before the capital letter is typed.
        if shouldAutocapitalize(), keyboardView.currentShiftState == .off {
            keyboardView.setShiftState(.once)
        }
    }

    private func shouldAutocapitalize() -> Bool {
        switch textDocumentProxy.autocapitalizationType ?? .sentences {
        case .none:
            return false
        case .words:
            return isWordStart()
        case .allCharacters:
            return true
        case .sentences:
            return isSentenceStart()
        @unknown default:
            return isSentenceStart()
        }
    }

    private func isSentenceStart() -> Bool {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let trimmed = before.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if let last = trimmed.last, ".!?".contains(last) { return true }
        return false
    }

    private func isWordStart() -> Bool {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        if before.isEmpty { return true }
        guard let last = before.last else { return true }
        return last.isWhitespace || last.isNewline
    }

    private func playClick() {
        UIDevice.current.playInputClick()
        if UIDevice.current.userInterfaceIdiom == .phone {
            impactFeedback.impactOccurred(intensity: 0.55)
        }
    }
}

extension KeyboardViewController: KeyboardViewDelegate {
    func keyboardViewDidTouchDown(_ view: KeyboardView) {
        playClick()
    }

    func keyboardView(_ view: KeyboardView, didTapKey key: KeyboardKey) {
        switch key {
        case .character(let value):
            textDocumentProxy.insertText(value)
            insertedSpacePendingPeriod = false
            maybeAutoExpandSnippet()
            // After a letter, one-shot shift is consumed by KeyboardView; resync for next char.
            DispatchQueue.main.async { [weak self] in
                self?.syncAutocapitalization()
            }

        case .space:
            handleSpace()

        case .returnKey:
            textDocumentProxy.insertText("\n")
            insertedSpacePendingPeriod = false
            syncAutocapitalization()

        case .backspace:
            textDocumentProxy.deleteBackward()
            insertedSpacePendingPeriod = false
            syncAutocapitalization()

        case .shift:
            // State already toggled inside KeyboardView.
            break

        case .mode(let mode):
            view.setMode(mode)
            insertedSpacePendingPeriod = false
            syncAutocapitalization()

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
            insertedSpacePendingPeriod = false
        case .snippet(let snippet, let deleteCount):
            insertSnippet(snippet, deleteCount: deleteCount)
        }
        syncAutocapitalization()
        refreshSuggestions()
    }

    private func handleSpace() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        if insertedSpacePendingPeriod,
           let previous = before.dropLast().last,
           previous.isLetter || previous.isNumber {
            // Double-space → period + space (system keyboard behavior).
            textDocumentProxy.deleteBackward()
            textDocumentProxy.insertText(". ")
            insertedSpacePendingPeriod = false
            syncAutocapitalization()
            return
        }

        textDocumentProxy.insertText(" ")
        if let last = before.last, last.isLetter || last.isNumber {
            insertedSpacePendingPeriod = true
        } else {
            insertedSpacePendingPeriod = false
        }
        syncAutocapitalization()
    }
}
