import UIKit
import RevCore

/// Colors for the floating glass keyboard; geometry lives in `KeyboardLayoutMetrics`.
enum KeyboardTheme {
    static let suggestionBarHeight = KeyboardLayoutMetrics.suggestionBarHeight
    static let suggestionToKeysSpacing = KeyboardLayoutMetrics.suggestionToKeysSpacing
    static let emojiFontSize = KeyboardLayoutMetrics.emojiGlyphSize
    static let emojiCellWidth = KeyboardLayoutMetrics.emojiCellWidth
    static let keyHeightPortrait = KeyboardLayoutMetrics.keyHeightPortrait
    static let keyHeightLandscape = KeyboardLayoutMetrics.keyHeightLandscape
    static let rowSpacingPortrait = KeyboardLayoutMetrics.rowSpacingPortrait
    static let rowSpacingLandscape = KeyboardLayoutMetrics.rowSpacingLandscape
    static let keySpacing = KeyboardLayoutMetrics.keySpacing
    static let panelSideInset = KeyboardLayoutMetrics.panelSideInset
    static let panelTopInset = KeyboardLayoutMetrics.panelTopInset
    static let panelBottomInset = KeyboardLayoutMetrics.panelBottomInset
    static let keysHorizontalInset = KeyboardLayoutMetrics.keysHorizontalInset
    static let panelCornerRadius = KeyboardLayoutMetrics.panelCornerRadius
    static let keyCornerRadius = KeyboardLayoutMetrics.keyCornerRadius
    static let letterFontSize = KeyboardLayoutMetrics.letterFontSize
    static let functionFontSize = KeyboardLayoutMetrics.functionFontSize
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

    static func keyboardHeight(for size: CGSize, showingSuggestions: Bool) -> CGFloat {
        KeyboardLayoutMetrics.keyboardHeight(
            isLandscape: size.width > size.height,
            showingSuggestions: showingSuggestions
        )
    }

    /// Best available chrome material; newer OS materials read more “Liquid Glass”.
    static func makePanelEffect(style: UIUserInterfaceStyle) -> UIVisualEffect {
        if style == .dark {
            return UIBlurEffect(style: .systemChromeMaterialDark)
        }
        return UIBlurEffect(style: .systemChromeMaterialLight)
    }

    /// Rasterize emoji so they never participate in the glass backdrop filter.
    static func emojiImage(_ string: String, pointSize: CGFloat = emojiFontSize) -> UIImage {
        let font = UIFont.systemFont(ofSize: pointSize)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let textSize = (string as NSString).size(withAttributes: attributes)
        let size = CGSize(
            width: max(ceil(textSize.width), pointSize),
            height: max(ceil(textSize.height), pointSize)
        )
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let origin = CGPoint(
                x: (size.width - textSize.width) / 2,
                y: (size.height - textSize.height) / 2
            )
            (string as NSString).draw(at: origin, withAttributes: attributes)
        }.withRenderingMode(.alwaysOriginal)
    }
}
