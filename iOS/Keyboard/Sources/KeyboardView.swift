import UIKit
import RevCore

enum KeyboardMode {
    case letters
    case numbers
    case symbols
}

enum ShiftState {
    case off
    case once
    case locked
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
    func keyboardViewDidTouchDown(_ view: KeyboardView)
    func keyboardView(_ view: KeyboardView, didSelect suggestion: KeyboardSuggestion)
}

final class KeyboardView: UIView, UIInputViewAudioFeedback {
    weak var delegate: KeyboardViewDelegate?

    private let suggestionBar = SuggestionBarView()
    private let keyRowsStack = UIStackView()
    private var shiftState: ShiftState = .off
    private var mode: KeyboardMode = .letters
    private var showsNextKeyboard = true
    private var shiftButtons: [KeyButton] = []
    private var lastShiftTap: TimeInterval = 0
    private var heightConstraint: NSLayoutConstraint?
    private var popupView: KeyPopupView?

    /// Enables `UIDevice.playInputClick()` while this keyboard is visible.
    var enableInputClicksWhenVisible: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = KeyboardTheme.keyboardBackground
        setupSuggestionBar()
        setupKeyRows()
        rebuildKeys()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        backgroundColor = KeyboardTheme.keyboardBackground
        rebuildKeys()
        suggestionBar.refreshColors()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateHeightConstraint()
    }

    func attachHeightConstraint(to host: UIView) -> NSLayoutConstraint {
        let constraint = host.heightAnchor.constraint(
            equalToConstant: KeyboardTheme.keyboardHeight(for: bounds.size.isEmpty
                ? CGSize(width: 390, height: 844)
                : bounds.size)
        )
        constraint.priority = UILayoutPriority(999)
        constraint.isActive = true
        heightConstraint = constraint
        return constraint
    }

    func setNeedsInputModeSwitchKey(_ needs: Bool) {
        guard showsNextKeyboard != needs else { return }
        showsNextKeyboard = needs
        rebuildKeys()
    }

    func setSuggestions(_ suggestions: [KeyboardSuggestion]) {
        suggestionBar.setSuggestions(suggestions)
    }

    func setShiftState(_ state: ShiftState) {
        shiftState = state
        applyShiftAppearance()
    }

    var currentShiftState: ShiftState { shiftState }
    var currentMode: KeyboardMode { mode }

    func toggleShiftFromTap() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastShiftTap < 0.35, shiftState != .locked {
            shiftState = .locked
        } else {
            switch shiftState {
            case .off: shiftState = .once
            case .once, .locked: shiftState = .off
            }
        }
        lastShiftTap = now
        applyShiftAppearance()
    }

    func consumeOneShotShiftIfNeeded() {
        if shiftState == .once {
            shiftState = .off
            applyShiftAppearance()
        }
    }

    func setMode(_ mode: KeyboardMode) {
        self.mode = mode
        if mode != .letters { shiftState = .off }
        rebuildKeys()
    }

    private func setupSuggestionBar() {
        suggestionBar.translatesAutoresizingMaskIntoConstraints = false
        suggestionBar.onSelect = { [weak self] suggestion in
            guard let self else { return }
            self.delegate?.keyboardView(self, didSelect: suggestion)
        }
        addSubview(suggestionBar)
        NSLayoutConstraint.activate([
            suggestionBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            suggestionBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            suggestionBar.topAnchor.constraint(equalTo: topAnchor),
            suggestionBar.heightAnchor.constraint(equalToConstant: KeyboardTheme.suggestionBarHeight),
        ])
    }

    private func setupKeyRows() {
        keyRowsStack.axis = .vertical
        keyRowsStack.alignment = .fill
        keyRowsStack.distribution = .fillEqually
        keyRowsStack.spacing = KeyboardTheme.rowSpacingPortrait
        keyRowsStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(keyRowsStack)
        NSLayoutConstraint.activate([
            keyRowsStack.leadingAnchor.constraint(
                equalTo: leadingAnchor,
                constant: KeyboardTheme.sideInset
            ),
            keyRowsStack.trailingAnchor.constraint(
                equalTo: trailingAnchor,
                constant: -KeyboardTheme.sideInset
            ),
            keyRowsStack.topAnchor.constraint(
                equalTo: suggestionBar.bottomAnchor,
                constant: 6
            ),
            keyRowsStack.bottomAnchor.constraint(
                equalTo: safeAreaLayoutGuide.bottomAnchor,
                constant: -KeyboardTheme.bottomInset
            ),
        ])
    }

    private func updateHeightConstraint() {
        let target = KeyboardTheme.keyboardHeight(for: bounds.size)
        heightConstraint?.constant = target
        keyRowsStack.spacing = KeyboardTheme.rowSpacing(for: bounds.size)
    }

    private func rebuildKeys() {
        keyRowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        shiftButtons.removeAll()
        let rows = KeyboardLayout.rows(for: mode, showsNextKeyboard: showsNextKeyboard)
        for (rowIndex, row) in rows.enumerated() {
            let rowView = UIView()
            rowView.translatesAutoresizingMaskIntoConstraints = false
            var buttons: [KeyButton] = []
            for key in row {
                let button = KeyButton(key: key)
                button.addTarget(self, action: #selector(keyTouchDown(_:)), for: .touchDown)
                button.addTarget(self, action: #selector(keyTouchUp(_:)), for: .touchUpInside)
                button.addTarget(self, action: #selector(keyTouchCancel(_:)), for: [.touchUpOutside, .touchCancel, .touchDragExit])
                if case .shift = key { shiftButtons.append(button) }
                rowView.addSubview(button)
                buttons.append(button)
            }
            layout(buttons: buttons, in: rowView, rowIndex: rowIndex, row: row)
            keyRowsStack.addArrangedSubview(rowView)
        }
        applyShiftAppearance()
        updateHeightConstraint()
    }

    private func layout(buttons: [KeyButton], in rowView: UIView, rowIndex: Int, row: [KeyboardKey]) {
        let spacing = KeyboardTheme.keySpacing
        // Mid letter row (ASDF) is inset by half a key, like the system keyboard.
        let insetMultiplier: CGFloat = (mode == .letters && rowIndex == 1) ? 0.5 : 0

        let letterButtons = buttons.filter {
            if case .character = $0.key { return true }
            return false
        }

        let leadingGuide = UILayoutGuide()
        let trailingGuide = UILayoutGuide()
        rowView.addLayoutGuide(leadingGuide)
        rowView.addLayoutGuide(trailingGuide)
        leadingGuide.leadingAnchor.constraint(equalTo: rowView.leadingAnchor).isActive = true
        trailingGuide.trailingAnchor.constraint(equalTo: rowView.trailingAnchor).isActive = true

        if insetMultiplier > 0, let firstLetter = letterButtons.first {
            leadingGuide.widthAnchor.constraint(
                equalTo: firstLetter.widthAnchor,
                multiplier: insetMultiplier,
                constant: spacing * insetMultiplier
            ).isActive = true
            trailingGuide.widthAnchor.constraint(equalTo: leadingGuide.widthAnchor).isActive = true
        } else {
            leadingGuide.widthAnchor.constraint(equalToConstant: 0).isActive = true
            trailingGuide.widthAnchor.constraint(equalToConstant: 0).isActive = true
        }

        for (index, button) in buttons.enumerated() {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.heightAnchor.constraint(equalTo: rowView.heightAnchor).isActive = true
            button.centerYAnchor.constraint(equalTo: rowView.centerYAnchor).isActive = true

            if index == 0 {
                button.leadingAnchor.constraint(equalTo: leadingGuide.trailingAnchor).isActive = true
            } else {
                button.leadingAnchor.constraint(
                    equalTo: buttons[index - 1].trailingAnchor,
                    constant: spacing
                ).isActive = true
            }
            if index == buttons.count - 1 {
                button.trailingAnchor.constraint(equalTo: trailingGuide.leadingAnchor).isActive = true
            }
        }

        if let firstLetter = letterButtons.first {
            for button in letterButtons.dropFirst() {
                button.widthAnchor.constraint(equalTo: firstLetter.widthAnchor).isActive = true
            }
        }

        for button in buttons {
            switch button.key {
            case .shift, .backspace:
                if let firstLetter = letterButtons.first {
                    button.widthAnchor.constraint(
                        equalTo: firstLetter.widthAnchor,
                        multiplier: 1.4
                    ).isActive = true
                }
            case .mode, .nextKeyboard:
                break
            case .returnKey:
                break
            case .space:
                button.setContentHuggingPriority(.defaultLow, for: .horizontal)
            case .character:
                break
            }
        }

        if letterButtons.isEmpty {
            for button in buttons {
                switch button.key {
                case .space:
                    button.setContentHuggingPriority(.defaultLow, for: .horizontal)
                default:
                    button.setContentHuggingPriority(.required, for: .horizontal)
                    button.setContentCompressionResistancePriority(.required, for: .horizontal)
                }
            }
            if let modeButton = buttons.first(where: {
                if case .mode = $0.key { return true }
                return false
            }) {
                modeButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 42).isActive = true
                if let next = buttons.first(where: {
                    if case .nextKeyboard = $0.key { return true }
                    return false
                }) {
                    next.widthAnchor.constraint(equalTo: modeButton.widthAnchor).isActive = true
                }
                if let returnButton = buttons.first(where: {
                    if case .returnKey = $0.key { return true }
                    return false
                }) {
                    returnButton.widthAnchor.constraint(
                        equalTo: modeButton.widthAnchor,
                        multiplier: 2.0
                    ).isActive = true
                }
            }
        }
        _ = row
    }

    private func applyShiftAppearance() {
        for button in shiftButtons {
            button.setShiftState(shiftState)
        }
        guard mode == .letters else { return }
        for case let rowView as UIView in keyRowsStack.arrangedSubviews {
            for case let button as KeyButton in rowView.subviews {
                if case .character(let value) = button.key, value.count == 1,
                   let scalar = value.unicodeScalars.first,
                   CharacterSet.letters.contains(scalar) {
                    let upper = shiftState != .off
                    button.updateCharacter(upper ? value.uppercased() : value.lowercased())
                }
            }
        }
    }

    @objc private func keyTouchDown(_ sender: KeyButton) {
        delegate?.keyboardViewDidTouchDown(self)
        if case .character = sender.key {
            showPopup(for: sender)
        }
        sender.isHighlighted = true
    }

    @objc private func keyTouchUp(_ sender: KeyButton) {
        hidePopup()
        sender.isHighlighted = false
        var key = sender.key
        if case .character(let value) = key, mode == .letters {
            let upper = shiftState != .off
            key = .character(upper ? value.uppercased() : value.lowercased())
        }
        if case .shift = key {
            toggleShiftFromTap()
            delegate?.keyboardView(self, didTapKey: key)
            return
        }
        delegate?.keyboardView(self, didTapKey: key)
        if case .character = key {
            consumeOneShotShiftIfNeeded()
        }
    }

    @objc private func keyTouchCancel(_ sender: KeyButton) {
        hidePopup()
        sender.isHighlighted = false
    }

    private func showPopup(for button: KeyButton) {
        hidePopup()
        guard case .character(let value) = button.key else { return }
        let popup = KeyPopupView(text: displayedCharacter(value))
        addSubview(popup)
        let buttonFrame = button.convert(button.bounds, to: self)
        popup.show(over: buttonFrame, in: bounds)
        popupView = popup
    }

    private func displayedCharacter(_ value: String) -> String {
        guard mode == .letters, value.count == 1,
              let scalar = value.unicodeScalars.first,
              CharacterSet.letters.contains(scalar) else {
            return value
        }
        return shiftState != .off ? value.uppercased() : value.lowercased()
    }

    private func hidePopup() {
        popupView?.removeFromSuperview()
        popupView = nil
    }
}

// MARK: - Suggestion bar (plain labels — no UIButton.Configuration / glass)

final class SuggestionBarView: UIView {
    var onSelect: ((KeyboardSuggestion) -> Void)?

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let topLine = UIView()
    private let bottomLine = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = true

        topLine.translatesAutoresizingMaskIntoConstraints = false
        bottomLine.translatesAutoresizingMaskIntoConstraints = false
        topLine.backgroundColor = KeyboardTheme.suggestionSeparator
        bottomLine.backgroundColor = KeyboardTheme.suggestionSeparator
        addSubview(topLine)
        addSubview(bottomLine)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.backgroundColor = .clear
        addSubview(scrollView)

        stack.axis = .horizontal
        stack.alignment = .fill
        stack.distribution = .fill
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            topLine.leadingAnchor.constraint(equalTo: leadingAnchor),
            topLine.trailingAnchor.constraint(equalTo: trailingAnchor),
            topLine.topAnchor.constraint(equalTo: topAnchor),
            topLine.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),

            bottomLine.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomLine.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomLine.bottomAnchor.constraint(equalTo: bottomAnchor),
            bottomLine.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),

            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomLine.topAnchor),

            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func refreshColors() {
        topLine.backgroundColor = KeyboardTheme.suggestionSeparator
        bottomLine.backgroundColor = KeyboardTheme.suggestionSeparator
        for case let cell as SuggestionCell in stack.arrangedSubviews {
            cell.refreshColors()
        }
    }

    func setSuggestions(_ suggestions: [KeyboardSuggestion]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        isHidden = suggestions.isEmpty
        for (index, suggestion) in suggestions.enumerated() {
            if index > 0 {
                let separator = UIView()
                separator.translatesAutoresizingMaskIntoConstraints = false
                separator.backgroundColor = KeyboardTheme.suggestionSeparator
                separator.widthAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale).isActive = true
                stack.addArrangedSubview(separator)
            }
            let cell = SuggestionCell(suggestion: suggestion, isBestMatch: index == 0)
            cell.addTarget(self, action: #selector(cellTapped(_:)), for: .touchUpInside)
            stack.addArrangedSubview(cell)
        }
        scrollView.contentOffset = .zero
    }

    @objc private func cellTapped(_ sender: SuggestionCell) {
        onSelect?(sender.suggestion)
    }
}

final class SuggestionCell: UIControl {
    let suggestion: KeyboardSuggestion
    private let label = UILabel()
    private let isBestMatch: Bool

    init(suggestion: KeyboardSuggestion, isBestMatch: Bool) {
        self.suggestion = suggestion
        self.isBestMatch = isBestMatch
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        clipsToBounds = true
        isOpaque = true
        backgroundColor = isBestMatch ? KeyboardTheme.suggestionHighlight : .clear

        label.translatesAutoresizingMaskIntoConstraints = false
        label.textAlignment = .center
        label.textColor = KeyboardTheme.suggestionTextColor
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        // Plain text rendering — no shadow, blur, material, or opacity on glyphs.
        label.layer.shadowOpacity = 0
        label.clipsToBounds = false
        addSubview(label)

        switch suggestion {
        case .emoji(let value, _):
            label.text = value
            label.font = UIFont.systemFont(ofSize: KeyboardTheme.emojiFontSize)
            widthAnchor.constraint(equalToConstant: 52).isActive = true
        case .snippet(let snippet, _):
            let keyword = snippet.keyword ?? snippet.name
            label.text = "\(keyword)  \(snippet.name)"
            label.font = UIFont.systemFont(ofSize: 15, weight: isBestMatch ? .semibold : .regular)
            widthAnchor.constraint(greaterThanOrEqualToConstant: 96).isActive = true
        }

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: KeyboardTheme.suggestionBarHeight - 2),
        ])
        accessibilityLabel = label.text
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func refreshColors() {
        backgroundColor = isBestMatch ? KeyboardTheme.suggestionHighlight : .clear
        label.textColor = KeyboardTheme.suggestionTextColor
    }

    override var isHighlighted: Bool {
        didSet {
            backgroundColor = (isHighlighted || isBestMatch)
                ? KeyboardTheme.suggestionHighlight
                : .clear
        }
    }
}

// MARK: - Keys

final class KeyButton: UIButton {
    private(set) var key: KeyboardKey
    private var shiftState: ShiftState = .off
    private let bottomEdge = UIView()

    init(key: KeyboardKey) {
        self.key = key
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = KeyboardTheme.keyCornerRadius
        clipsToBounds = true
        adjustsImageWhenHighlighted = false
        titleLabel?.font = Self.font(for: key)
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.baselineAdjustment = .alignCenters
        setTitleColor(KeyboardTheme.keyTitleColor, for: .normal)
        tintColor = KeyboardTheme.keyTitleColor
        applyAppearance()
        applyContent()
        accessibilityLabel = Self.accessibility(for: key)

        bottomEdge.translatesAutoresizingMaskIntoConstraints = false
        bottomEdge.isUserInteractionEnabled = false
        bottomEdge.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        addSubview(bottomEdge)
        NSLayoutConstraint.activate([
            bottomEdge.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomEdge.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomEdge.bottomAnchor.constraint(equalTo: bottomAnchor),
            bottomEdge.heightAnchor.constraint(equalToConstant: 1),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func updateCharacter(_ value: String) {
        key = .character(value)
        setTitle(value, for: .normal)
        setImage(nil, for: .normal)
    }

    func setShiftState(_ state: ShiftState) {
        shiftState = state
        applyAppearance()
        applyContent(shiftState: state)
    }

    override var isHighlighted: Bool {
        didSet { applyAppearance() }
    }

    private func applyAppearance() {
        if case .shift = key, shiftState == .locked {
            backgroundColor = isHighlighted ? KeyboardTheme.highlightedKeyFill : KeyboardTheme.shiftLockedFill
            setTitleColor(KeyboardTheme.shiftLockedTitleColor, for: .normal)
            tintColor = KeyboardTheme.shiftLockedTitleColor
            return
        }
        let fill: UIColor
        if isHighlighted {
            fill = KeyboardTheme.highlightedKeyFill
        } else if case .shift = key, shiftState == .once {
            fill = KeyboardTheme.letterKeyFill
        } else if Self.isFunctionKey(key) {
            fill = KeyboardTheme.functionKeyFill
        } else {
            fill = KeyboardTheme.letterKeyFill
        }
        backgroundColor = fill
        setTitleColor(KeyboardTheme.keyTitleColor, for: .normal)
        tintColor = KeyboardTheme.keyTitleColor
    }

    private func applyContent(shiftState: ShiftState = .off) {
        if let image = Self.symbolImage(for: key, shiftState: shiftState) {
            setTitle(nil, for: .normal)
            setImage(image, for: .normal)
        } else {
            setImage(nil, for: .normal)
            setTitle(Self.title(for: key), for: .normal)
        }
    }

    private static func isFunctionKey(_ key: KeyboardKey) -> Bool {
        switch key {
        case .character: return false
        case .space: return false
        default: return true
        }
    }

    private static func font(for key: KeyboardKey) -> UIFont {
        switch key {
        case .character:
            return .systemFont(ofSize: KeyboardTheme.letterFontSize, weight: .regular)
        case .space, .returnKey, .mode:
            return .systemFont(ofSize: KeyboardTheme.functionFontSize, weight: .regular)
        default:
            return .systemFont(ofSize: KeyboardTheme.letterFontSize, weight: .regular)
        }
    }

    private static func title(for key: KeyboardKey) -> String {
        switch key {
        case .character(let value): return value
        case .space: return "space"
        case .returnKey: return "return"
        case .backspace: return ""
        case .shift: return ""
        case .mode(.letters): return "ABC"
        case .mode(.numbers): return "123"
        case .mode(.symbols): return "#+="
        case .nextKeyboard: return ""
        }
    }

    private static func symbolImage(for key: KeyboardKey, shiftState: ShiftState) -> UIImage? {
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
        switch key {
        case .shift:
            let name: String
            switch shiftState {
            case .off: name = "shift"
            case .once: name = "shift.fill"
            case .locked: name = "capslock.fill"
            }
            return UIImage(systemName: name, withConfiguration: config)
        case .backspace:
            return UIImage(systemName: "delete.left", withConfiguration: config)
        case .nextKeyboard:
            return UIImage(systemName: "globe", withConfiguration: config)
        default:
            return nil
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

final class KeyPopupView: UIView {
    private let label = UILabel()

    init(text: String) {
        super.init(frame: .zero)
        backgroundColor = KeyboardTheme.letterKeyFill
        layer.cornerRadius = 8
        layer.borderWidth = 1 / UIScreen.main.scale
        layer.borderColor = UIColor.black.withAlphaComponent(0.2).cgColor
        // Soft key shadow only on the popup chrome, not on the glyph.
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 1)

        label.text = text
        label.font = .systemFont(ofSize: 36, weight: .light)
        label.textAlignment = .center
        label.textColor = KeyboardTheme.keyTitleColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -8),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(over buttonFrame: CGRect, in bounds: CGRect) {
        let width = max(buttonFrame.width + 14, 52)
        let height: CGFloat = 56
        var x = buttonFrame.midX - width / 2
        x = max(4, min(x, bounds.width - width - 4))
        let y = max(4, buttonFrame.minY - height + 8)
        frame = CGRect(x: x, y: y, width: width, height: height)
    }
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
