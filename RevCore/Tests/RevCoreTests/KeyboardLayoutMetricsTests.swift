import Foundation
import Testing
@testable import RevCore

@Suite struct KeyboardLayoutMetricsTests {
    @Test func portraitReferenceMatchesNativeIPhone14Measurements() {
        let width = KeyboardLayoutMetrics.referenceWidth
        XCTAssertEqual(width, 390 as CGFloat)

        XCTAssertEqual(KeyboardLayoutMetrics.keyHeightPortrait, 43 as CGFloat)
        XCTAssertEqual(KeyboardLayoutMetrics.rowSpacingPortrait, 11 as CGFloat)
        XCTAssertEqual(KeyboardLayoutMetrics.keySpacing, 6.5 as CGFloat)
        XCTAssertEqual(KeyboardLayoutMetrics.panelSideInset, 3 as CGFloat)
        XCTAssertEqual(KeyboardLayoutMetrics.keysHorizontalInset, 4 as CGFloat)
        XCTAssertEqual(KeyboardLayoutMetrics.panelCornerRadius, 24 as CGFloat)
        XCTAssertEqual(KeyboardLayoutMetrics.emojiGlyphSize, 28 as CGFloat)

        let letter = KeyboardLayoutMetrics.letterKeyWidth(inputWidth: width)
        XCTAssertEqual(letter, 31.75 as CGFloat, accuracy: 0.01)

        let mid = KeyboardLayoutMetrics.midRowInset(inputWidth: width)
        XCTAssertEqual(mid, (letter + 6.5) / 2, accuracy: 0.01)

        XCTAssertEqual(KeyboardLayoutMetrics.keysStackHeightPortrait, 205 as CGFloat)
        XCTAssertEqual(KeyboardLayoutMetrics.baseKeyboardHeight(isLandscape: false), 223 as CGFloat)
        XCTAssertEqual(
            KeyboardLayoutMetrics.keyboardHeight(isLandscape: false, showingSuggestions: true),
            271 as CGFloat
        )
    }

    @Test func bottomRowGivesWideSpaceBarLikeNative() {
        let widths = KeyboardLayoutMetrics.bottomRowWidths(
            inputWidth: 390,
            showsPeriod: true,
            showsNextKeyboard: false
        )
        XCTAssertEqual(widths.mode, 42 as CGFloat, accuracy: 0.01)
        XCTAssertEqual(widths.emoji, 42 as CGFloat, accuracy: 0.01)
        XCTAssertEqual(widths.period ?? -1, 32 as CGFloat, accuracy: 0.01)
        XCTAssertEqual(widths.returnKey, 61 as CGFloat, accuracy: 0.01)
        // Native space ≈ 176pt at 390-wide; our 6.5pt gutters yield ~173.
        XCTAssertEqual(widths.space, 173 as CGFloat, accuracy: 0.5)
        XCTAssertGreaterThan(widths.space, widths.returnKey * 2)
    }

    @Test func bottomRowScalesWithWidth() {
        let narrow = KeyboardLayoutMetrics.bottomRowWidths(
            inputWidth: 320,
            showsPeriod: true,
            showsNextKeyboard: false
        )
        let wide = KeyboardLayoutMetrics.bottomRowWidths(
            inputWidth: 430,
            showsPeriod: true,
            showsNextKeyboard: false
        )
        XCTAssertLessThan(narrow.space, wide.space)
        XCTAssertLessThan(narrow.returnKey, wide.returnKey)
    }

    @Test func shiftKeyWiderThanLetter() {
        let letter = KeyboardLayoutMetrics.letterKeyWidth(inputWidth: 390)
        let shift = KeyboardLayoutMetrics.shiftKeyWidth(inputWidth: 390)
        XCTAssertEqual(shift, 44 as CGFloat, accuracy: 0.01)
        XCTAssertGreaterThan(shift, letter)
    }
}
