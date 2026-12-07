import UIKit

/// Colors and metrics matching the iOS 26+ floating glass keyboard on iPhone.
enum KeyboardTheme {
    /// Reserved strip so appearing suggestions don’t resize the input view.
    static let suggestionBarHeight: CGFloat = 44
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
    /// iPhone 14 portrait keyboard area (panel + suggestion strip).
    static let portraitKeyboardHeight: CGFloat = 286
    static let landscapeKeyboardHeight: CGFloat = 210
    static let returnBlue = UIColor(red: 0.04, green: 0.48, blue: 1.0, alpha: 1)

    static var isDark: Bool {
        UITraitCollection.current.userInterfaceStyle == .dark
    }

    /// Root view behind the floating panel stays clear so the host app shows through.
    static var rootBackground: UIColor { .clear }

    static var keyFill: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(0.22)
            }
            return UIColor.white.withAlphaComponent(0.92)
        }
    }

    static var highlightedKeyFill: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(0.38)
            }
            return UIColor.white.withAlphaComponent(0.7)
        }
    }

    static var shiftLockedFill: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(0.92)
            }
            return UIColor.black.withAlphaComponent(0.85)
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

    static func keyboardHeight(for size: CGSize) -> CGFloat {
        size.width > size.height ? landscapeKeyboardHeight : portraitKeyboardHeight
    }

    /// Best available chrome material; newer OS materials read more “Liquid Glass”.
    static func makePanelEffect(style: UIUserInterfaceStyle) -> UIVisualEffect {
        if style == .dark {
            return UIBlurEffect(style: .systemChromeMaterialDark)
        }
        return UIBlurEffect(style: .systemChromeMaterialLight)
    }
}
