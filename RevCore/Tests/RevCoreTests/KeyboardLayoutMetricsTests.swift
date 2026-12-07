import XCTest
@testable import RevCore

final class KeyboardLayoutMetricsTests: XCTestCase {
    func testPortraitReferenceMatchesNativeIPhone14Measurements() {
        let width = KeyboardLayoutMetrics.referenceWidth
        XCTAssertEqual(width, 390)

        XCTAssertEqual(KeyboardLayoutMetrics.keyHeightPortrait, 43)
        XCTAssertEqual(KeyboardLayoutMetrics.rowSpacingPortrait, 11)
        XCTAssertEqual(KeyboardLayoutMetrics.keySpacing, 6.5)
        XCTAssertEqual(KeyboardLayoutMetrics.panelSideInset, 3)
        XCTAssertEqual(KeyboardLayoutMetrics.keysHorizontalInset, 4)
        XCTAssertEqual(KeyboardLayoutMetrics.panelCornerRadius, 24)
        XCTAssertEqual(KeyboardLayoutMetrics.emojiGlyphSize, 28)

        let letter = KeyboardLayoutMetrics.letterKeyWidth(inputWidth: width)
        XCTAssertEqual(letter, 31.75, accuracy: 0.01)

        let mid = KeyboardLayoutMetrics.midRowInset(inputWidth: width)
        XCTAssertEqual(mid, (letter + 6.5) / 2, accuracy: 0.01)

        XCTAssertEqual(KeyboardLayoutMetrics.keysStackHeightPortrait, 205)
        XCTAssertEqual(KeyboardLayoutMetrics.baseKeyboardHeight(isLandscape: false), 223)
        XCTAssertEqual(
            KeyboardLayoutMetrics.keyboardHeight(isLandscape: false, showingSuggestions: true),
            271
        )
    }

    func testBottomRowGivesWideSpaceBarLikeNative() {
        let widths = KeyboardLayoutMetrics.bottomRowWidths(
            inputWidth: 390,
            showsPeriod: true,
            showsNextKeyboard: false
        )
        XCTAssertEqual(widths.mode, 42, accuracy: 0.01)
        XCTAssertEqual(widths.emoji, 42, accuracy: 0.01)
        XCTAssertEqual(widths.period ?? -1, 32, accuracy: 0.01)
        XCTAssertEqual(widths.returnKey, 61, accuracy: 0.01)
        // Native space ≈ 176pt at 390-wide; our 6.5pt gutters yield ~173.
        XCTAssertEqual(widths.space, 173, accuracy: 0.5)
        XCTAssertGreaterThan(widths.space, widths.returnKey * 2)
    }

    func testBottomRowScalesWithWidth() {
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

    func testShiftKeyWiderThanLetter() {
        let letter = KeyboardLayoutMetrics.letterKeyWidth(inputWidth: 390)
        let shift = KeyboardLayoutMetrics.shiftKeyWidth(inputWidth: 390)
        XCTAssertEqual(shift, 44, accuracy: 0.01)
        XCTAssertGreaterThan(shift, letter)
    }
}
