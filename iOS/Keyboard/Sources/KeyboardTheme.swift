import UIKit

/// Colors and metrics approximating the system iPhone keyboard.
enum KeyboardTheme {
    static let suggestionBarHeight: CGFloat = 46
    static let emojiFontSize: CGFloat = 30
    static let keyHeightPortrait: CGFloat = 42
    static let keyHeightLandscape: CGFloat = 32
    static let rowSpacingPortrait: CGFloat = 11
    static let rowSpacingLandscape: CGFloat = 7
    static let keySpacing: CGFloat = 6
    static let sideInset: CGFloat = 3
    static let bottomInset: CGFloat = 3
    static let keyCornerRadius: CGFloat = 5
    static let letterFontSize: CGFloat = 22.5
    static let functionFontSize: CGFloat = 16
    static let portraitKeyboardHeight: CGFloat = 292
    static let landscapeKeyboardHeight: CGFloat = 220

    static var isDark: Bool {
        UITraitCollection.current.userInterfaceStyle == .dark
    }

    static var keyboardBackground: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 0.17, green: 0.17, blue: 0.18, alpha: 1)
            }
            return UIColor(red: 0.82, green: 0.83, blue: 0.85, alpha: 1)
        }
    }

    static var letterKeyFill: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 0.39, green: 0.39, blue: 0.40, alpha: 1)
            }
            return .white
        }
    }

    static var functionKeyFill: UIColor {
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
            return UIColor(red: 0.75, green: 0.76, blue: 0.78, alpha: 1)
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

    static var suggestionSeparator: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(0.18)
            }
            return UIColor.black.withAlphaComponent(0.18)
        }
    }

    static var suggestionHighlight: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(0.12)
            }
            return UIColor.black.withAlphaComponent(0.08)
        }
    }

    static var suggestionTextColor: UIColor {
        .label
    }

    static func keyHeight(for size: CGSize) -> CGFloat {
        size.width > size.height ? keyHeightLandscape : keyHeightPortrait
    }

    static func rowSpacing(for size: CGSize) -> CGFloat {
        size.width > size.height ? rowSpacingLandscape : rowSpacingPortrait
    }

    static func keyboardHeight(for size: CGSize) -> CGFloat {
        size.width > size.height ? landscapeKeyboardHeight : portraitKeyboardHeight
    }
}
