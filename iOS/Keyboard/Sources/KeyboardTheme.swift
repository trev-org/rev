import UIKit

/// Colors and metrics matching the iOS 26+ floating glass keyboard on iPhone.
enum KeyboardTheme {
    static let suggestionBarHeight: CGFloat = 44
    /// Gap between suggestion strip and first key row when the strip is visible.
    static let suggestionToKeysSpacing: CGFloat = 4
    static let emojiFontSize: CGFloat = 30
    static let keyHeightPortrait: CGFloat = 42
    static let keyHeightLandscape: CGFloat = 32
    static let rowSpacingPortrait: CGFloat = 12
    static let rowSpacingLandscape: CGFloat = 8
    static let keySpacing: CGFloat = 7
    static let panelSideInset: CGFloat = 8
    static let panelTopInset: CGFloat = 6
    static let panelBottomInset: CGFloat = 8
    static let keysHorizontalInset: CGFloat = 6
    static let panelCornerRadius: CGFloat = 30
    /// Capsule-like keys: large radius relative to key height.
    static let keyCornerRadius: CGFloat = 10
    static let letterFontSize: CGFloat = 21
    static let functionFontSize: CGFloat = 15
    /// Compact height with the suggestion strip collapsed (iPhone 14 portrait).
    static let portraitKeyboardHeight: CGFloat = 242
    static let landscapeKeyboardHeight: CGFloat = 180
    static let returnBlue = UIColor(red: 0.04, green: 0.48, blue: 1.0, alpha: 1)

    static var isDark: Bool {
        UITraitCollection.current.userInterfaceStyle == .dark
    }

    /// Root view behind the floating panel stays clear so the host app shows through.
    static var rootBackground: UIColor { .clear }

    /// Opaque letter-key fill so wallpaper doesn’t show through.
    static var keyFill: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 0.42, green: 0.42, blue: 0.43, alpha: 1)
            }
            return .white
        }
    }

    /// Darker opaque fill for shift/delete/123/emoji/space/period (native special keys).
    static var specialKeyFill: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 0.28, green: 0.28, blue: 0.29, alpha: 1)
            }
            return UIColor(red: 0.68, green: 0.70, blue: 0.73, alpha: 1)
        }
    }

    static var highlightedKeyFill: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 0.55, green: 0.55, blue: 0.56, alpha: 1)
            }
            return UIColor(red: 0.82, green: 0.83, blue: 0.85, alpha: 1)
        }
    }

    static var shiftLockedFill: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return .white
            }
            return UIColor(red: 0.15, green: 0.15, blue: 0.16, alpha: 1)
        }
    }

    static var keyTitleColor: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark ? .white : .black
        }
    }

    static var shiftLockedTitleColor: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark ? .black : .white
        }
    }

    static var suggestionHighlight: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(0.14)
            }
            return UIColor.black.withAlphaComponent(0.08)
        }
    }

    static var suggestionTextColor: UIColor { .label }

    static func keyHeight(for size: CGSize) -> CGFloat {
        size.width > size.height ? keyHeightLandscape : keyHeightPortrait
    }

    static func rowSpacing(for size: CGSize) -> CGFloat {
        size.width > size.height ? rowSpacingLandscape : rowSpacingPortrait
    }

    static func baseKeyboardHeight(for size: CGSize) -> CGFloat {
        size.width > size.height ? landscapeKeyboardHeight : portraitKeyboardHeight
    }

    static func keyboardHeight(for size: CGSize, showingSuggestions: Bool) -> CGFloat {
        let base = baseKeyboardHeight(for: size)
        guard showingSuggestions else { return base }
        return base + suggestionBarHeight + suggestionToKeysSpacing
    }

    /// Best available chrome material; newer OS materials read more “Liquid Glass”.
    static func makePanelEffect(style: UIUserInterfaceStyle) -> UIVisualEffect {
        if style == .dark {
            return UIBlurEffect(style: .systemChromeMaterialDark)
        }
        return UIBlurEffect(style: .systemChromeMaterialLight)
    }
}
