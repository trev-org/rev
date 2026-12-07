import UIKit
import RevCore

final class KeyboardViewController: UIInputViewController {
    private var keyboardView: KeyboardView!
    private var engine: KeyboardSuggestionEngine!
    private var emojiPanel: EmojiPanelView?
    private var insertedSpacePendingPeriod = false
    private let impactFeedback = UIImpactFeedbackGenerator(style: .light)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = KeyboardTheme.rootBackground
        engine = KeyboardSuggestionEngine()
        let keyboard = KeyboardView(frame: .zero)
        keyboard.translatesAutoresizingMaskIntoConstraints = false
        keyboard.delegate = self
        view.addSubview(keyboard)
        _ = keyboard.attachHeightConstraint(to: view)
        NSLayoutConstraint.activate([
            keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboard.topAnchor.constraint(equalTo: view.topAnchor),
            keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        keyboardView = keyboard
        applyDocumentTraits()
        syncAutocapitalization()
        refreshSuggestions()
        impactFeedback.prepare()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        applyDocumentTraits()
        syncAutocapitalization()
        refreshSuggestions()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        engine.reload()
        applyDocumentTraits()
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

    private func applyDocumentTraits() {
        keyboardView.setNeedsInputModeSwitchKey(needsInputModeSwitchKey)
        keyboardView.setShowsPeriodKey(shouldShowPeriodKey)
        keyboardView.setReturnAppearance(returnAppearance)
    }

    private var shouldShowPeriodKey: Bool {
        switch textDocumentProxy.keyboardType {
        case .URL, .webSearch, .emailAddress:
            return true
        default:
            return false
        }
    }

    private var returnAppearance: ReturnKeyAppearance {
        switch textDocumentProxy.returnKeyType {
        case .go, .google, .yahoo, .route, .emergencyCall:
            return .blueArrow
        case .search:
            return .blueTitle("search")
        case .send:
            return .blueTitle("send")
        case .done:
            return .blueTitle("done")
        case .join:
            return .blueTitle("join")
        case .next:
            return .blueTitle("next")
        case .continue:
            return .blueTitle("continue")
        default:
            if shouldShowPeriodKey {
                return .blueArrow
            }
            return .greyTitle("return")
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

    private func showEmojiPanel() {
        hideEmojiPanel()
        let panel = EmojiPanelView(search: engine.emojiSearchForPanel, usage: engine.usageForPanel)
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.onSelect = { [weak self] emoji in
            self?.textDocumentProxy.insertText(emoji)
            self?.engine.recordEmojiUse(emoji)
            self?.hideEmojiPanel()
            self?.refreshSuggestions()
        }
        panel.onDismiss = { [weak self] in
            self?.hideEmojiPanel()
        }
        view.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(
                equalTo: view.leadingAnchor,
                constant: KeyboardTheme.panelSideInset
            ),
            panel.trailingAnchor.constraint(
                equalTo: view.trailingAnchor,
                constant: -KeyboardTheme.panelSideInset
            ),
            panel.topAnchor.constraint(
                equalTo: view.topAnchor,
                constant: KeyboardTheme.panelTopInset
            ),
            panel.bottomAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                constant: -KeyboardTheme.panelBottomInset
            ),
        ])
        emojiPanel = panel
        keyboardView.isHidden = true
    }

    private func hideEmojiPanel() {
        emojiPanel?.removeFromSuperview()
        emojiPanel = nil
        keyboardView.isHidden = false
    }
}

extension KeyboardViewController: KeyboardViewDelegate {
    func keyboardViewDidTouchDown(_ view: KeyboardView) {
        playClick()
    }

    func keyboardViewDidRequestEmojiPanel(_ view: KeyboardView) {
        showEmojiPanel()
    }

    func keyboardView(_ view: KeyboardView, didTapKey key: KeyboardKey) {
        switch key {
        case .character(let value):
            textDocumentProxy.insertText(value)
            insertedSpacePendingPeriod = false
            maybeAutoExpandSnippet()
            DispatchQueue.main.async { [weak self] in
                self?.syncAutocapitalization()
            }

        case .space:
            handleSpace()

        case .period:
            textDocumentProxy.insertText(".")
            insertedSpacePendingPeriod = false
            syncAutocapitalization()

        case .returnKey:
            handleReturn()

        case .backspace:
            textDocumentProxy.deleteBackward()
            insertedSpacePendingPeriod = false
            syncAutocapitalization()

        case .shift:
            break

        case .mode(let mode):
            view.setMode(mode)
            insertedSpacePendingPeriod = false
            syncAutocapitalization()

        case .emoji:
            showEmojiPanel()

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

    private func handleReturn() {
        // Prefer the document’s expected insert; newline is correct for most types.
        // For URL/search “go”, hosts typically treat newline / return as submit.
        textDocumentProxy.insertText("\n")
        insertedSpacePendingPeriod = false
        syncAutocapitalization()
    }

    private func handleSpace() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        if insertedSpacePendingPeriod,
           let previous = before.dropLast().last,
           previous.isLetter || previous.isNumber {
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
