import Foundation

/// Portrait iPhone keyboard geometry measured from a native iOS 27 keyboard
/// screenshot on iPhone 14 (390×844 pt, 3×). Values are hard points — do not
/// trust Mac Catalyst previews, which scale the interface (~0.77×).
public enum KeyboardLayoutMetrics {
    public static let referenceWidth: CGFloat = 390

    public static let keyHeightPortrait: CGFloat = 43
    public static let keyHeightLandscape: CGFloat = 33
    public static let rowSpacingPortrait: CGFloat = 11
    public static let rowSpacingLandscape: CGFloat = 8
    public static let keySpacing: CGFloat = 6.5

    /// Distance from screen edge to the floating glass panel.
    public static let panelSideInset: CGFloat = 3
    /// Padding inside the panel around the key grid.
    public static let keysHorizontalInset: CGFloat = 4
    public static let panelTopInset: CGFloat = 8
    public static let panelBottomInset: CGFloat = 10
    public static let panelCornerRadius: CGFloat = 24
    public static let keyCornerRadius: CGFloat = 8.5

    public static let suggestionBarHeight: CGFloat = 44
    public static let suggestionToKeysSpacing: CGFloat = 4
    /// Crisp suggestion glyphs; Apple Color Emoji bitmaps stay fully inside the bar.
    public static let emojiGlyphSize: CGFloat = 28
    public static let emojiCellWidth: CGFloat = 44

    /// Bottom-row key widths at `referenceWidth` (inside the key grid).
    public static let modeKeyWidth: CGFloat = 42
    public static let emojiKeyWidth: CGFloat = 42
    public static let periodKeyWidth: CGFloat = 32
    public static let returnKeyWidth: CGFloat = 61
    public static let shiftKeyWidth: CGFloat = 44

    public static let letterFontSize: CGFloat = 22.5
    public static let functionFontSize: CGFloat = 16

    public static var keysStackHeightPortrait: CGFloat {
        4 * keyHeightPortrait + 3 * rowSpacingPortrait
    }

    public static var keysStackHeightLandscape: CGFloat {
        4 * keyHeightLandscape + 3 * rowSpacingLandscape
    }

    /// Input-view height with the suggestion strip collapsed.
    public static func baseKeyboardHeight(isLandscape: Bool) -> CGFloat {
        let stack = isLandscape ? keysStackHeightLandscape : keysStackHeightPortrait
        return panelTopInset + stack + panelBottomInset
    }

    public static func keyboardHeight(isLandscape: Bool, showingSuggestions: Bool) -> CGFloat {
        let base = baseKeyboardHeight(isLandscape: isLandscape)
        guard showingSuggestions else { return base }
        return base + suggestionBarHeight + suggestionToKeysSpacing
    }

    public static func keyGridWidth(inputWidth: CGFloat) -> CGFloat {
        inputWidth - 2 * panelSideInset - 2 * keysHorizontalInset
    }

    public static func letterKeyWidth(inputWidth: CGFloat) -> CGFloat {
        let inner = keyGridWidth(inputWidth: inputWidth)
        return (inner - 9 * keySpacing) / 10
    }

    /// Mid-row leading/trailing inset so 9 letter keys center under the 10-key top row.
    public static func midRowInset(inputWidth: CGFloat) -> CGFloat {
        (letterKeyWidth(inputWidth: inputWidth) + keySpacing) / 2
    }

    public struct BottomRowWidths: Equatable {
        public var mode: CGFloat
        public var nextKeyboard: CGFloat?
        public var emoji: CGFloat
        public var space: CGFloat
        public var period: CGFloat?
        public var returnKey: CGFloat
    }

    public static func bottomRowWidths(
        inputWidth: CGFloat,
        showsPeriod: Bool,
        showsNextKeyboard: Bool
    ) -> BottomRowWidths {
        let inner = keyGridWidth(inputWidth: inputWidth)
        let scale = inner / keyGridWidth(inputWidth: referenceWidth)
        let mode = modeKeyWidth * scale
        let emoji = emojiKeyWidth * scale
        let period = showsPeriod ? periodKeyWidth * scale : 0
        let returnKey = returnKeyWidth * scale
        let next = showsNextKeyboard ? mode : 0
        let gapCount = 3
            + (showsPeriod ? 1 : 0)
            + (showsNextKeyboard ? 1 : 0)
        let gaps = CGFloat(gapCount) * keySpacing
        let fixed = mode + next + emoji + period + returnKey + gaps
        let space = max(inner - fixed, letterKeyWidth(inputWidth: inputWidth) * 3)
        return BottomRowWidths(
            mode: mode,
            nextKeyboard: showsNextKeyboard ? next : nil,
            emoji: emoji,
            space: space,
            period: showsPeriod ? period : nil,
            returnKey: returnKey
        )
    }

    public static func shiftKeyWidth(inputWidth: CGFloat) -> CGFloat {
        let scale = keyGridWidth(inputWidth: inputWidth) / keyGridWidth(inputWidth: referenceWidth)
        return shiftKeyWidth * scale
    }
}
