import UIKit
import RevCore

enum KeyboardMode {
    case letters
    case numbers
    case symbols
}

enum KeyboardKey: Equatable {
    case character(String)
    case space
    case returnKey
    case backspace
    case shift
    case mode(KeyboardMode)
    case nextKeyboard
}

protocol KeyboardViewDelegate: AnyObject {
    func keyboardView(_ view: KeyboardView, didTapKey key: KeyboardKey)
    func keyboardView(_ view: KeyboardView, didSelect suggestion: KeyboardSuggestion)
}

final class KeyboardView: UIView {
    weak var delegate: KeyboardViewDelegate?

    private let suggestionScroll = UIScrollView()
    private let suggestionStack = UIStackView()
    private let keyStack = UIStackView()
    private var shiftOn = false
    private var mode: KeyboardMode = .letters
    private var shiftButton: KeyButton?
    private var showsNextKeyboard = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.secondarySystemBackground
        setupSuggestions()
        setupKeys()
        rebuildKeys()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: 280)
    }

    func setNeedsInputModeSwitchKey(_ needs: Bool) {
        guard showsNextKeyboard != needs else { return }
        showsNextKeyboard = needs
        rebuildKeys()
    }

    func setSuggestions(_ suggestions: [KeyboardSuggestion]) {
        suggestionStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for suggestion in suggestions {
            let button = SuggestionChip(suggestion: suggestion)
            button.addTarget(self, action: #selector(suggestionTapped(_:)), for: .touchUpInside)
            suggestionStack.addArrangedSubview(button)
        }
        suggestionScroll.isHidden = suggestions.isEmpty
        suggestionScroll.contentOffset = .zero
    }

    func toggleShift() {
        shiftOn.toggle()
        applyShiftState()
    }

    func setMode(_ mode: KeyboardMode) {
        self.mode = mode
        shiftOn = false
        rebuildKeys()
    }

    private func setupSuggestions() {
        suggestionScroll.translatesAutoresizingMaskIntoConstraints = false
        suggestionScroll.showsHorizontalScrollIndicator = false
        suggestionScroll.alwaysBounceHorizontal = true
        addSubview(suggestionScroll)

        suggestionStack.axis = .horizontal
        suggestionStack.spacing = 8
        suggestionStack.alignment = .center
        suggestionStack.translatesAutoresizingMaskIntoConstraints = false
        suggestionScroll.addSubview(suggestionStack)

        NSLayoutConstraint.activate([
            suggestionScroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            suggestionScroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            suggestionScroll.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            suggestionScroll.heightAnchor.constraint(equalToConstant: 36),

            suggestionStack.leadingAnchor.constraint(equalTo: suggestionScroll.contentLayoutGuide.leadingAnchor),
            suggestionStack.trailingAnchor.constraint(equalTo: suggestionScroll.contentLayoutGuide.trailingAnchor),
            suggestionStack.topAnchor.constraint(equalTo: suggestionScroll.contentLayoutGuide.topAnchor),
            suggestionStack.bottomAnchor.constraint(equalTo: suggestionScroll.contentLayoutGuide.bottomAnchor),
            suggestionStack.heightAnchor.constraint(equalTo: suggestionScroll.frameLayoutGuide.heightAnchor),
        ])
    }

    private func setupKeys() {
        keyStack.axis = .vertical
        keyStack.spacing = 8
        keyStack.distribution = .fillEqually
        keyStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(keyStack)
        NSLayoutConstraint.activate([
            keyStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            keyStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            keyStack.topAnchor.constraint(equalTo: suggestionScroll.bottomAnchor, constant: 6),
            keyStack.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -4),
        ])
    }

    private func rebuildKeys() {
        keyStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        shiftButton = nil
        let rows = KeyboardLayout.rows(for: mode, showsNextKeyboard: showsNextKeyboard)
        for row in rows {
            let rowView = UIStackView()
            rowView.axis = .horizontal
            rowView.spacing = 5
            rowView.distribution = .fill
            rowView.alignment = .fill

            var characterButtons: [KeyButton] = []
            for key in row {
                let button = KeyButton(key: key)
                button.addTarget(self, action: #selector(keyTapped(_:)), for: .touchUpInside)
                if case .shift = key { shiftButton = button }
                rowView.addArrangedSubview(button)

                switch key {
                case .character:
                    characterButtons.append(button)
                    button.setContentHuggingPriority(.defaultLow, for: .horizontal)
                case .space:
                    button.setContentHuggingPriority(.defaultLow, for: .horizontal)
                    button.widthAnchor.constraint(
                        greaterThanOrEqualTo: rowView.widthAnchor,
                        multiplier: 0.4
                    ).isActive = true
                case .shift, .backspace, .returnKey, .mode, .nextKeyboard:
                    button.setContentHuggingPriority(.required, for: .horizontal)
                    button.setContentCompressionResistancePriority(.required, for: .horizontal)
                    button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
                }
            }

            if let first = characterButtons.first {
                for button in characterButtons.dropFirst() {
                    button.widthAnchor.constraint(equalTo: first.widthAnchor).isActive = true
                }
            }
            keyStack.addArrangedSubview(rowView)
        }
        applyShiftState()
    }

    private func applyShiftState() {
        shiftButton?.isSelected = shiftOn
        guard mode == .letters else { return }
        for case let row as UIStackView in keyStack.arrangedSubviews {
            for case let button as KeyButton in row.arrangedSubviews {
                if case .character(let value) = button.key, value.count == 1,
                   let scalar = value.unicodeScalars.first,
                   CharacterSet.letters.contains(scalar) {
                    let next = shiftOn ? value.uppercased() : value.lowercased()
                    button.updateCharacter(next)
                }
            }
        }
    }

    @objc private func keyTapped(_ sender: KeyButton) {
        var key = sender.key
        if case .character(let value) = key, mode == .letters {
            key = .character(shiftOn ? value.uppercased() : value.lowercased())
            if shiftOn {
                shiftOn = false
                applyShiftState()
            }
        }
        delegate?.keyboardView(self, didTapKey: key)
    }

    @objc private func suggestionTapped(_ sender: SuggestionChip) {
        delegate?.keyboardView(self, didSelect: sender.suggestion)
    }
}

final class KeyButton: UIButton {
    private(set) var key: KeyboardKey

    init(key: KeyboardKey) {
        self.key = key
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(greaterThanOrEqualToConstant: 42).isActive = true
        titleLabel?.font = .systemFont(ofSize: 18, weight: .regular)
        titleLabel?.adjustsFontSizeToFitWidth = true
        layer.cornerRadius = 6
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.15
        layer.shadowRadius = 0.5
        layer.shadowOffset = CGSize(width: 0, height: 1)
        backgroundColor = UIColor.tertiarySystemBackground
        setTitleColor(.label, for: .normal)
        setTitle(Self.title(for: key), for: .normal)
        accessibilityLabel = Self.accessibility(for: key)
        if case .shift = key {
            setTitle("⇧", for: .selected)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func updateCharacter(_ value: String) {
        key = .character(value)
        setTitle(value, for: .normal)
    }

    override var isHighlighted: Bool {
        didSet { updateBackground() }
    }

    override var isSelected: Bool {
        didSet { updateBackground() }
    }

    private func updateBackground() {
        if isHighlighted {
            backgroundColor = UIColor.systemGray3
        } else if isSelected {
            backgroundColor = UIColor.systemGray2
        } else {
            backgroundColor = UIColor.tertiarySystemBackground
        }
    }

    private static func title(for key: KeyboardKey) -> String {
        switch key {
        case .character(let value): return value
        case .space: return "space"
        case .returnKey: return "return"
        case .backspace: return "⌫"
        case .shift: return "⇧"
        case .mode(.letters): return "ABC"
        case .mode(.numbers): return "123"
        case .mode(.symbols): return "#+="
        case .nextKeyboard: return "🌐"
        }
    }

    private static func accessibility(for key: KeyboardKey) -> String {
        switch key {
        case .character(let value): return value
        case .space: return "Space"
        case .returnKey: return "Return"
        case .backspace: return "Delete"
        case .shift: return "Shift"
        case .mode(.letters): return "Letters"
        case .mode(.numbers): return "Numbers"
        case .mode(.symbols): return "Symbols"
        case .nextKeyboard: return "Next keyboard"
        }
    }
}

final class SuggestionChip: UIButton {
    let suggestion: KeyboardSuggestion

    init(suggestion: KeyboardSuggestion) {
        self.suggestion = suggestion
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 32).isActive = true
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
        configuration.baseForegroundColor = .label
        configuration.background.backgroundColor = UIColor.tertiarySystemBackground
        configuration.background.cornerRadius = 8
        switch suggestion {
        case .emoji(let value, _):
            configuration.title = value
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = .systemFont(ofSize: 22)
                return outgoing
            }
        case .snippet(let snippet, _):
            let keyword = snippet.keyword ?? snippet.name
            configuration.title = "\(keyword) · \(snippet.name)"
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = .systemFont(ofSize: 14, weight: .medium)
                return outgoing
            }
        }
        self.configuration = configuration
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

enum KeyboardLayout {
    static func rows(for mode: KeyboardMode, showsNextKeyboard: Bool) -> [[KeyboardKey]] {
        switch mode {
        case .letters:
            let top = "qwertyuiop".map { KeyboardKey.character(String($0)) }
            let mid = "asdfghjkl".map { KeyboardKey.character(String($0)) }
            let bottom: [KeyboardKey] = [.shift]
                + "zxcvbnm".map { KeyboardKey.character(String($0)) }
                + [.backspace]
            var controls: [KeyboardKey] = [.mode(.numbers)]
            if showsNextKeyboard { controls.append(.nextKeyboard) }
            controls.append(contentsOf: [.space, .returnKey])
            return [top, mid, bottom, controls]
        case .numbers:
            let top = "1234567890".map { KeyboardKey.character(String($0)) }
            let mid = Array("-/:;()$&@\"").map { KeyboardKey.character(String($0)) }
            let bottom: [KeyboardKey] = [.mode(.symbols)]
                + Array(".,?!'").map { KeyboardKey.character(String($0)) }
                + [.backspace]
            var controls: [KeyboardKey] = [.mode(.letters)]
            if showsNextKeyboard { controls.append(.nextKeyboard) }
            controls.append(contentsOf: [.space, .returnKey])
            return [top, mid, bottom, controls]
        case .symbols:
            let top = Array("[]{}#%^*+=").map { KeyboardKey.character(String($0)) }
            let mid = Array("_\\|/~<>€£¥").map { KeyboardKey.character(String($0)) }
            let bottom: [KeyboardKey] = [.mode(.numbers)]
                + Array(".,?!'").map { KeyboardKey.character(String($0)) }
                + [.backspace]
            var controls: [KeyboardKey] = [.mode(.letters)]
            if showsNextKeyboard { controls.append(.nextKeyboard) }
            controls.append(contentsOf: [.space, .returnKey])
            return [top, mid, bottom, controls]
        }
    }
}
