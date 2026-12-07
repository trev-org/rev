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

enum ReturnKeyAppearance: Equatable {
    case blueArrow
    case blueTitle(String)
    case greyTitle(String)
}

enum KeyboardKey: Equatable {
    case character(String)
    case space
    case period
    case returnKey
    case backspace
    case shift
    case mode(KeyboardMode)
    case emoji
    case nextKeyboard
}

protocol KeyboardViewDelegate: AnyObject {
    func keyboardView(_ view: KeyboardView, didTapKey key: KeyboardKey)
    func keyboardViewDidTouchDown(_ view: KeyboardView)
    func keyboardView(_ view: KeyboardView, didSelect suggestion: KeyboardSuggestion)
    func keyboardViewDidRequestEmojiPanel(_ view: KeyboardView)
}

final class KeyboardView: UIView, UIInputViewAudioFeedback {
    weak var delegate: KeyboardViewDelegate?

    private let panel = UIVisualEffectView(
        effect: KeyboardTheme.makePanelEffect(style: UITraitCollection.current.userInterfaceStyle)
    )
    private let suggestionBar = SuggestionBarView()
    private let keyRowsStack = UIStackView()
    private var shiftState: ShiftState = .off
    private var mode: KeyboardMode = .letters
    private var showsNextKeyboard = false
    private var showsPeriodKey = false
    private var returnAppearance: ReturnKeyAppearance = .greyTitle("return")
    private var shiftButtons: [KeyButton] = []
    private var lastShiftTap: TimeInterval = 0
    private var heightConstraint: NSLayoutConstraint?
    private var suggestionBarHeightConstraint: NSLayoutConstraint?
    private var keysTopConstraint: NSLayoutConstraint?
    private var showingSuggestions = false
    private var popupView: KeyPopupView?
    private var lastLaidOutWidth: CGFloat = 0

    var enableInputClicksWhenVisible: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = KeyboardTheme.rootBackground
        setupPanel()
        setupKeyRows()
        // Suggestion strip is a sibling ABOVE the glass panel so emoji are not
        // captured into UIVisualEffectView’s backdrop filter.
        setupSuggestionBar()
        rebuildKeys()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        panel.effect = KeyboardTheme.makePanelEffect(style: traitCollection.userInterfaceStyle)
        rebuildKeys()
        suggestionBar.refreshColors()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        if width > 0, abs(width - lastLaidOutWidth) > 0.5 {
            lastLaidOutWidth = width
            rebuildKeys()
        } else {
            updateHeightConstraint(animated: false)
        }
    }

    func attachHeightConstraint(to host: UIView) -> NSLayoutConstraint {
        let size = bounds.isEmpty ? CGSize(width: 390, height: 844) : bounds.size
        let constraint = host.heightAnchor.constraint(
            equalToConstant: KeyboardTheme.keyboardHeight(
                for: size,
                showingSuggestions: showingSuggestions
            )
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

    func setShowsPeriodKey(_ shows: Bool) {
        guard showsPeriodKey != shows else { return }
        showsPeriodKey = shows
        rebuildKeys()
    }

    func setReturnAppearance(_ appearance: ReturnKeyAppearance) {
        guard returnAppearance != appearance else { return }
        returnAppearance = appearance
        rebuildKeys()
    }

    func setSuggestions(_ suggestions: [KeyboardSuggestion]) {
        suggestionBar.setSuggestions(suggestions)
        setSuggestionBarVisible(!suggestions.isEmpty, animated: true)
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

    private func setupPanel() {
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.clipsToBounds = true
        panel.layer.cornerRadius = KeyboardTheme.panelCornerRadius
        panel.layer.cornerCurve = .continuous
        panel.layer.maskedCorners = [
            .layerMinXMinYCorner, .layerMaxXMinYCorner,
            .layerMinXMaxYCorner, .layerMaxXMaxYCorner,
        ]
        addSubview(panel)
        // Pin to the view bottom (not safe area). The home-indicator safe inset
        // was stealing vertical space and squashing keys via fillEqually.
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(
                equalTo: leadingAnchor,
                constant: KeyboardTheme.panelSideInset
            ),
            panel.trailingAnchor.constraint(
                equalTo: trailingAnchor,
                constant: -KeyboardTheme.panelSideInset
            ),
            panel.topAnchor.constraint(equalTo: topAnchor),
            panel.bottomAnchor.constraint(
                equalTo: bottomAnchor,
                constant: -KeyboardTheme.panelBottomInset
            ),
        ])
    }

    private func setupSuggestionBar() {
        suggestionBar.translatesAutoresizingMaskIntoConstraints = false
        suggestionBar.clipsToBounds = true
        suggestionBar.alpha = 0
        suggestionBar.onSelect = { [weak self] suggestion in
            guard let self else { return }
            self.delegate?.keyboardView(self, didSelect: suggestion)
        }
        // Sibling of the glass panel — drawn above it, never inside contentView.
        addSubview(suggestionBar)
        let height = suggestionBar.heightAnchor.constraint(equalToConstant: 0)
        suggestionBarHeightConstraint = height
        NSLayoutConstraint.activate([
            suggestionBar.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            suggestionBar.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            suggestionBar.topAnchor.constraint(
                equalTo: panel.topAnchor,
                constant: KeyboardTheme.panelTopInset
            ),
            height,
        ])
    }

    private func setupKeyRows() {
        keyRowsStack.axis = .vertical
        keyRowsStack.alignment = .fill
        keyRowsStack.distribution = .fill
        keyRowsStack.spacing = KeyboardTheme.rowSpacingPortrait
        keyRowsStack.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView.addSubview(keyRowsStack)
        let top = keyRowsStack.topAnchor.constraint(
            equalTo: panel.contentView.topAnchor,
            constant: KeyboardTheme.panelTopInset
        )
        keysTopConstraint = top
        NSLayoutConstraint.activate([
            keyRowsStack.leadingAnchor.constraint(
                equalTo: panel.contentView.leadingAnchor,
                constant: KeyboardTheme.keysHorizontalInset
            ),
            keyRowsStack.trailingAnchor.constraint(
                equalTo: panel.contentView.trailingAnchor,
                constant: -KeyboardTheme.keysHorizontalInset
            ),
            top,
            keyRowsStack.bottomAnchor.constraint(
                lessThanOrEqualTo: panel.contentView.bottomAnchor,
                constant: -4
            ),
        ])
    }

    private var keysTopInset: CGFloat {
        if showingSuggestions {
            return KeyboardTheme.panelTopInset
                + KeyboardTheme.suggestionBarHeight
                + KeyboardTheme.suggestionToKeysSpacing
        }
        return KeyboardTheme.panelTopInset
    }

    private func setSuggestionBarVisible(_ visible: Bool, animated: Bool) {
        guard showingSuggestions != visible else {
            updateHeightConstraint(animated: false)
            return
        }
        showingSuggestions = visible
        let apply = {
            self.suggestionBarHeightConstraint?.constant = visible
                ? KeyboardTheme.suggestionBarHeight
                : 0
            self.keysTopConstraint?.constant = self.keysTopInset
            self.suggestionBar.alpha = visible ? 1 : 0
            self.updateHeightConstraint(animated: false)
            self.superview?.layoutIfNeeded()
            self.layoutIfNeeded()
        }
        if animated {
            UIView.animate(
                withDuration: 0.2,
                delay: 0,
                options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction],
                animations: apply
            )
        } else {
            apply()
        }
    }

    private func updateHeightConstraint(animated: Bool = false) {
        let size = bounds.isEmpty ? CGSize(width: 390, height: 844) : bounds.size
        let target = KeyboardTheme.keyboardHeight(
            for: size,
            showingSuggestions: showingSuggestions
        )
        keyRowsStack.spacing = KeyboardTheme.rowSpacing(for: size)
        keysTopConstraint?.constant = keysTopInset
        guard let heightConstraint else { return }
        guard abs(heightConstraint.constant - target) > 0.5 else { return }
        let apply = { heightConstraint.constant = target }
        if animated {
            UIView.animate(
                withDuration: 0.2,
                delay: 0,
                options: [.curveEaseInOut, .beginFromCurrentState],
                animations: {
                    apply()
                    self.superview?.layoutIfNeeded()
                }
            )
        } else {
            apply()
        }
    }

    private func rebuildKeys() {
        keyRowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        shiftButtons.removeAll()
        let size = bounds.isEmpty ? CGSize(width: 390, height: 844) : bounds.size
        keyRowsStack.spacing = KeyboardTheme.rowSpacing(for: size)
        let keyHeight = KeyboardTheme.keyHeight(for: size)
        let rows = KeyboardLayout.rows(
            for: mode,
            showsNextKeyboard: showsNextKeyboard,
            showsPeriodKey: showsPeriodKey
        )
        for (rowIndex, row) in rows.enumerated() {
            let rowView = UIView()
            rowView.translatesAutoresizingMaskIntoConstraints = false
            rowView.heightAnchor.constraint(equalToConstant: keyHeight).isActive = true
            var buttons: [KeyButton] = []
            for key in row {
                let button = KeyButton(key: key, returnAppearance: returnAppearance)
                button.addTarget(self, action: #selector(keyTouchDown(_:)), for: .touchDown)
                button.addTarget(self, action: #selector(keyTouchUp(_:)), for: .touchUpInside)
                button.addTarget(
                    self,
                    action: #selector(keyTouchCancel(_:)),
                    for: [.touchUpOutside, .touchCancel, .touchDragExit]
                )
                if case .shift = key { shiftButtons.append(button) }
                rowView.addSubview(button)
                buttons.append(button)
            }
            layout(buttons: buttons, in: rowView, rowIndex: rowIndex, inputWidth: size.width)
            keyRowsStack.addArrangedSubview(rowView)
        }
        applyShiftAppearance()
        updateHeightConstraint(animated: false)
    }

    private func layout(
        buttons: [KeyButton],
        in rowView: UIView,
        rowIndex: Int,
        inputWidth: CGFloat
    ) {
        let spacing = KeyboardTheme.keySpacing
        let letterWidth = KeyboardLayoutMetrics.letterKeyWidth(inputWidth: inputWidth)
        let midInset = (mode == .letters && rowIndex == 1)
            ? KeyboardLayoutMetrics.midRowInset(inputWidth: inputWidth)
            : 0
        let shiftWidth = KeyboardLayoutMetrics.shiftKeyWidth(inputWidth: inputWidth)
        let isControlRow = buttons.contains {
            if case .space = $0.key { return true }
            return false
        }
        let hasShiftOrDelete = buttons.contains {
            switch $0.key {
            case .shift, .backspace: return true
            default: return false
            }
        }

        for button in buttons {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.heightAnchor.constraint(equalTo: rowView.heightAnchor).isActive = true
            button.centerYAnchor.constraint(equalTo: rowView.centerYAnchor).isActive = true
        }

        if isControlRow {
            let widths = KeyboardLayoutMetrics.bottomRowWidths(
                inputWidth: inputWidth,
                showsPeriod: showsPeriodKey,
                showsNextKeyboard: showsNextKeyboard
            )
            for (index, button) in buttons.enumerated() {
                if index == 0 {
                    button.leadingAnchor.constraint(equalTo: rowView.leadingAnchor).isActive = true
                } else {
                    button.leadingAnchor.constraint(
                        equalTo: buttons[index - 1].trailingAnchor,
                        constant: spacing
                    ).isActive = true
                }
                if index == buttons.count - 1 {
                    button.trailingAnchor.constraint(equalTo: rowView.trailingAnchor).isActive = true
                }
                switch button.key {
                case .mode:
                    button.widthAnchor.constraint(equalToConstant: widths.mode).isActive = true
                case .nextKeyboard:
                    button.widthAnchor.constraint(
                        equalToConstant: widths.nextKeyboard ?? widths.mode
                    ).isActive = true
                case .emoji:
                    button.widthAnchor.constraint(equalToConstant: widths.emoji).isActive = true
                case .space:
                    button.widthAnchor.constraint(equalToConstant: widths.space).isActive = true
                case .period:
                    button.widthAnchor.constraint(
                        equalToConstant: widths.period ?? spacing
                    ).isActive = true
                case .returnKey:
                    button.widthAnchor.constraint(equalToConstant: widths.returnKey).isActive = true
                default:
                    break
                }
            }
            return
        }

        if hasShiftOrDelete, let first = buttons.first, let last = buttons.last {
            // Shift/delete (or 123/delete) take fixed end widths. Remaining width
            // becomes the wider gutters native uses beside the letter cluster.
            first.leadingAnchor.constraint(equalTo: rowView.leadingAnchor).isActive = true
            last.trailingAnchor.constraint(equalTo: rowView.trailingAnchor).isActive = true
            first.widthAnchor.constraint(equalToConstant: shiftWidth).isActive = true
            last.widthAnchor.constraint(equalToConstant: shiftWidth).isActive = true

            let letters = Array(buttons.dropFirst().dropLast())
            let sideGap = UILayoutGuide()
            let sideGapTrailing = UILayoutGuide()
            rowView.addLayoutGuide(sideGap)
            rowView.addLayoutGuide(sideGapTrailing)
            sideGap.leadingAnchor.constraint(equalTo: first.trailingAnchor).isActive = true
            sideGapTrailing.trailingAnchor.constraint(equalTo: last.leadingAnchor).isActive = true
            sideGap.widthAnchor.constraint(equalTo: sideGapTrailing.widthAnchor).isActive = true
            sideGap.widthAnchor.constraint(greaterThanOrEqualToConstant: spacing).isActive = true

            for (index, button) in letters.enumerated() {
                button.widthAnchor.constraint(equalToConstant: letterWidth).isActive = true
                if index == 0 {
                    button.leadingAnchor.constraint(equalTo: sideGap.trailingAnchor).isActive = true
                } else {
                    button.leadingAnchor.constraint(
                        equalTo: letters[index - 1].trailingAnchor,
                        constant: spacing
                    ).isActive = true
                }
            }
            if let lastLetter = letters.last {
                lastLetter.trailingAnchor.constraint(
                    equalTo: sideGapTrailing.leadingAnchor
                ).isActive = true
            }
            return
        }

        for (index, button) in buttons.enumerated() {
            if index == 0 {
                button.leadingAnchor.constraint(
                    equalTo: rowView.leadingAnchor,
                    constant: midInset
                ).isActive = true
            } else {
                button.leadingAnchor.constraint(
                    equalTo: buttons[index - 1].trailingAnchor,
                    constant: spacing
                ).isActive = true
            }
            if index == buttons.count - 1 {
                button.trailingAnchor.constraint(
                    equalTo: rowView.trailingAnchor,
                    constant: -midInset
                ).isActive = true
            }
            button.widthAnchor.constraint(equalToConstant: letterWidth).isActive = true
        }
    }

    private func applyShiftAppearance() {
        for button in shiftButtons {
            button.setShiftState(shiftState)
        }
        guard mode == .letters else { return }
        for rowView in keyRowsStack.arrangedSubviews {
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
        if case .emoji = key {
            delegate?.keyboardViewDidRequestEmojiPanel(self)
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

// MARK: - Suggestion bar

final class SuggestionBarView: UIView {
    var onSelect: ((KeyboardSuggestion) -> Void)?

    private let scrollView = UIScrollView()
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = true
        isOpaque = false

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
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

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
        for case let cell as SuggestionCell in stack.arrangedSubviews {
            cell.refreshColors()
        }
    }

    func setSuggestions(_ suggestions: [KeyboardSuggestion]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, suggestion) in suggestions.enumerated() {
            let cell = SuggestionCell(suggestion: suggestion, isBestMatch: index == 0)
            cell.addTarget(self, action: #selector(cellTapped(_:)), for: .touchUpInside)
            stack.addArrangedSubview(cell)
        }
        scrollView.contentOffset = .zero
        scrollView.isUserInteractionEnabled = !suggestions.isEmpty
    }

    @objc private func cellTapped(_ sender: SuggestionCell) {
        onSelect?(sender.suggestion)
    }
}

final class SuggestionCell: UIControl {
    let suggestion: KeyboardSuggestion
    private let label = UILabel()
    private let imageView = UIImageView()
    private let isBestMatch: Bool

    init(suggestion: KeyboardSuggestion, isBestMatch: Bool) {
        self.suggestion = suggestion
        self.isBestMatch = isBestMatch
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        // Don't clip emoji images — they are sized to fit. Clipping a UILabel
        // glyph inside the glass panel was part of the old failure mode.
        clipsToBounds = true
        backgroundColor = isBestMatch ? KeyboardTheme.suggestionHighlight : .clear
        layer.cornerRadius = 8
        // Opaque enough that the glass backdrop cannot re-filter our content.
        isOpaque = false

        label.translatesAutoresizingMaskIntoConstraints = false
        label.textAlignment = .center
        label.textColor = KeyboardTheme.suggestionTextColor
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.layer.shadowOpacity = 0

        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFit
        imageView.setContentHuggingPriority(.required, for: .horizontal)
        imageView.setContentHuggingPriority(.required, for: .vertical)

        heightAnchor.constraint(equalToConstant: KeyboardTheme.suggestionBarHeight).isActive = true

        switch suggestion {
        case .emoji(let value, _):
            // Pre-rasterize: UILabel emoji inside/near UIVisualEffectView was being
            // composited into the backdrop blur (huge soft blobs, only a bottom sliver sharp).
            imageView.image = KeyboardTheme.emojiImage(value)
            addSubview(imageView)
            widthAnchor.constraint(equalToConstant: KeyboardTheme.emojiCellWidth).isActive = true
            NSLayoutConstraint.activate([
                imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
                imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: KeyboardTheme.emojiFontSize),
                imageView.heightAnchor.constraint(equalToConstant: KeyboardTheme.emojiFontSize),
            ])
            accessibilityLabel = value
        case .snippet(let snippet, _):
            let keyword = snippet.keyword ?? snippet.name
            label.text = "\(keyword)  \(snippet.name)"
            label.font = UIFont.systemFont(ofSize: 15, weight: isBestMatch ? .semibold : .regular)
            addSubview(label)
            widthAnchor.constraint(greaterThanOrEqualToConstant: 96).isActive = true
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
                label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
                label.topAnchor.constraint(equalTo: topAnchor),
                label.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
            accessibilityLabel = label.text
        }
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
    private let returnAppearance: ReturnKeyAppearance

    init(key: KeyboardKey, returnAppearance: ReturnKeyAppearance = .greyTitle("return")) {
        self.key = key
        self.returnAppearance = returnAppearance
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = KeyboardTheme.keyCornerRadius
        layer.cornerCurve = .continuous
        clipsToBounds = true
        // No bottom shadow — flat glass keys.
        layer.shadowOpacity = 0
        titleLabel?.font = Self.font(for: key)
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.baselineAdjustment = .alignCenters
        applyAppearance()
        applyContent()
        accessibilityLabel = Self.accessibility(for: key, returnAppearance: returnAppearance)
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
        applyContent()
    }

    override var isHighlighted: Bool {
        didSet { applyAppearance() }
    }

    private func applyAppearance() {
        if case .returnKey = key, Self.isBlueReturn(returnAppearance) {
            backgroundColor = isHighlighted
                ? KeyboardTheme.returnBlue.withAlphaComponent(0.85)
                : KeyboardTheme.returnBlue
            setTitleColor(.white, for: .normal)
            tintColor = .white
            return
        }
        if case .shift = key, shiftState == .locked {
            backgroundColor = isHighlighted ? KeyboardTheme.highlightedKeyFill : KeyboardTheme.shiftLockedFill
            setTitleColor(KeyboardTheme.shiftLockedTitleColor, for: .normal)
            tintColor = KeyboardTheme.shiftLockedTitleColor
            return
        }
        let fill = Self.usesSpecialFill(key)
            ? KeyboardTheme.specialKeyFill
            : KeyboardTheme.keyFill
        backgroundColor = isHighlighted ? KeyboardTheme.highlightedKeyFill : fill
        setTitleColor(KeyboardTheme.keyTitleColor, for: .normal)
        tintColor = KeyboardTheme.keyTitleColor
    }

    private static func usesSpecialFill(_ key: KeyboardKey) -> Bool {
        switch key {
        case .character:
            return false
        case .shift, .backspace, .mode, .space, .period, .emoji, .nextKeyboard, .returnKey:
            return true
        }
    }

    private func applyContent() {
        if let image = Self.symbolImage(for: key, shiftState: shiftState, returnAppearance: returnAppearance) {
            setTitle(nil, for: .normal)
            setImage(image, for: .normal)
            return
        }
        setImage(nil, for: .normal)
        setTitle(Self.title(for: key, returnAppearance: returnAppearance), for: .normal)
    }

    private static func isBlueReturn(_ appearance: ReturnKeyAppearance) -> Bool {
        switch appearance {
        case .blueArrow, .blueTitle: return true
        case .greyTitle: return false
        }
    }

    private static func font(for key: KeyboardKey) -> UIFont {
        switch key {
        case .character:
            return .systemFont(ofSize: KeyboardTheme.letterFontSize, weight: .regular)
        case .mode, .period:
            return .systemFont(ofSize: KeyboardTheme.functionFontSize, weight: .regular)
        case .returnKey:
            return .systemFont(ofSize: KeyboardTheme.functionFontSize, weight: .semibold)
        default:
            return .systemFont(ofSize: KeyboardTheme.letterFontSize, weight: .regular)
        }
    }

    private static func title(for key: KeyboardKey, returnAppearance: ReturnKeyAppearance) -> String {
        switch key {
        case .character(let value): return value
        case .space: return ""
        case .period: return "."
        case .returnKey:
            switch returnAppearance {
            case .blueArrow: return ""
            case .blueTitle(let title), .greyTitle(let title): return title
            }
        case .backspace, .shift, .emoji, .nextKeyboard: return ""
        case .mode(.letters): return "ABC"
        case .mode(.numbers): return "123"
        case .mode(.symbols): return "#+="
        }
    }

    private static func symbolImage(
        for key: KeyboardKey,
        shiftState: ShiftState,
        returnAppearance: ReturnKeyAppearance
    ) -> UIImage? {
        let config = UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)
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
        case .emoji:
            return UIImage(systemName: "face.smiling", withConfiguration: config)
        case .returnKey:
            if case .blueArrow = returnAppearance {
                return UIImage(systemName: "arrow.right", withConfiguration: config)
            }
            return nil
        default:
            return nil
        }
    }

    private static func accessibility(
        for key: KeyboardKey,
        returnAppearance: ReturnKeyAppearance
    ) -> String {
        switch key {
        case .character(let value): return value
        case .space: return "Space"
        case .period: return "Period"
        case .returnKey:
            switch returnAppearance {
            case .blueArrow: return "Go"
            case .blueTitle(let title), .greyTitle(let title): return title
            }
        case .backspace: return "Delete"
        case .shift: return "Shift"
        case .mode(.letters): return "Letters"
        case .mode(.numbers): return "Numbers"
        case .mode(.symbols): return "Symbols"
        case .emoji: return "Emoji"
        case .nextKeyboard: return "Next keyboard"
        }
    }
}

final class KeyPopupView: UIView {
    private let label = UILabel()

    init(text: String) {
        super.init(frame: .zero)
        backgroundColor = KeyboardTheme.keyFill
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.shadowOpacity = 0

        label.text = text
        label.font = .systemFont(ofSize: 34, weight: .regular)
        label.textAlignment = .center
        label.textColor = KeyboardTheme.keyTitleColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -6),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(over buttonFrame: CGRect, in bounds: CGRect) {
        let width = max(buttonFrame.width + 16, 54)
        let height: CGFloat = 54
        var x = buttonFrame.midX - width / 2
        x = max(4, min(x, bounds.width - width - 4))
        let y = max(4, buttonFrame.minY - height + 10)
        frame = CGRect(x: x, y: y, width: width, height: height)
    }
}

enum KeyboardLayout {
    static func rows(
        for mode: KeyboardMode,
        showsNextKeyboard: Bool,
        showsPeriodKey: Bool
    ) -> [[KeyboardKey]] {
        switch mode {
        case .letters:
            let top = "qwertyuiop".map { KeyboardKey.character(String($0)) }
            let mid = "asdfghjkl".map { KeyboardKey.character(String($0)) }
            let bottom: [KeyboardKey] = [.shift]
                + "zxcvbnm".map { KeyboardKey.character(String($0)) }
                + [.backspace]
            return [top, mid, bottom, controlRow(showsNextKeyboard: showsNextKeyboard, showsPeriodKey: showsPeriodKey)]
        case .numbers:
            let top = "1234567890".map { KeyboardKey.character(String($0)) }
            let mid = Array("-/:;()$&@\"").map { KeyboardKey.character(String($0)) }
            let bottom: [KeyboardKey] = [.mode(.symbols)]
                + Array(".,?!'").map { KeyboardKey.character(String($0)) }
                + [.backspace]
            return [top, mid, bottom, controlRow(showsNextKeyboard: showsNextKeyboard, showsPeriodKey: showsPeriodKey, lettersMode: true)]
        case .symbols:
            let top = Array("[]{}#%^*+=").map { KeyboardKey.character(String($0)) }
            let mid = Array("_\\|/~<>€£¥").map { KeyboardKey.character(String($0)) }
            let bottom: [KeyboardKey] = [.mode(.numbers)]
                + Array(".,?!'").map { KeyboardKey.character(String($0)) }
                + [.backspace]
            return [top, mid, bottom, controlRow(showsNextKeyboard: showsNextKeyboard, showsPeriodKey: showsPeriodKey, lettersMode: true)]
        }
    }

    private static func controlRow(
        showsNextKeyboard: Bool,
        showsPeriodKey: Bool,
        lettersMode: Bool = false
    ) -> [KeyboardKey] {
        var row: [KeyboardKey] = [lettersMode ? .mode(.letters) : .mode(.numbers)]
        if showsNextKeyboard {
            row.append(.nextKeyboard)
        }
        row.append(.emoji)
        row.append(.space)
        if showsPeriodKey {
            row.append(.period)
        }
        row.append(.returnKey)
        return row
    }
}
