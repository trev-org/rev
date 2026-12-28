import Foundation
import Testing
@testable import RevCore

@Suite struct TriggerStateMachineTests {
    private func type(
        _ text: String,
        into sm: inout TriggerStateMachine
    ) -> [TriggerStateMachine.Action] {
        var actions: [TriggerStateMachine.Action] = []
        for c in text { actions.append(sm.handle(.character(c))) }
        return actions
    }

    private func run(_ text: String, exact: Set<String> = []) -> (TriggerStateMachine, [TriggerStateMachine.Action]) {
        var sm = TriggerStateMachine(isExactName: { exact.contains($0) })
        let actions = type(text, into: &sm)
        return (sm, actions)
    }

    private func everShows(_ text: String) -> Bool {
        run(text).1.contains { if case .show = $0 { return true }; return false }
    }

    @Test func testThuOpensPicker() {
        let (sm, actions) = run(":thu")
        XCTAssertEqual(sm.state, .querying("thu"))
        XCTAssertEqual(actions, [.none, .none, .show(query: "th"), .show(query: "thu")])
        XCTAssertTrue(sm.isPickerVisible)
        XCTAssertEqual(sm.deleteCountForCommit, 4)
    }

    @Test func testOneCharDoesNotOpen() {
        let (sm, _) = run("hi :t")
        XCTAssertEqual(sm.state, .querying("t"))
        XCTAssertFalse(sm.isPickerVisible)
    }

    @Test func testTimeNeverTriggers() {
        XCTAssertFalse(everShows("time: 10:30"))
        XCTAssertFalse(everShows("at 10:30 ok"))
    }

    @Test func testURLsNeverTrigger() {
        XCTAssertFalse(everShows("https://example.com/a:bc"))
        XCTAssertFalse(everShows("see :/usr/bin"))
    }

    @Test func testColonInsideWordDoesNotArm() {
        XCTAssertFalse(everShows("a:bc"))
        XCTAssertFalse(everShows("key:value"))
    }

    @Test func testBoundaries() {
        XCTAssertTrue(everShows("(:smile"))
        XCTAssertTrue(everShows("[:smile"))
        XCTAssertTrue(everShows("hello\t:smile"))
        XCTAssertTrue(everShows("line\n:smile"))
    }

    @Test func testDigitRightAfterColonCancels() {
        XCTAssertFalse(everShows(" :100"))
        // Digits later in the query are fine.
        XCTAssertTrue(everShows(" :e100"))
    }

    @Test func testSpaceCancelsAndHides() {
        let (sm, actions) = run(":thu ")
        XCTAssertEqual(sm.state, .idle)
        XCTAssertEqual(actions.last, .hide)
    }

    @Test func testPlusOneAndDash() {
        XCTAssertFalse(everShows(":+")) // only 1 char
        let (sm, _) = run(":+1")
        XCTAssertEqual(sm.currentQuery, "+1")
        XCTAssertTrue(sm.isPickerVisible)
        XCTAssertEqual(run(":t-rex").0.currentQuery, "t-rex")
    }

    @Test func testAutoReplaceExactName() {
        let (sm, actions) = run(":fire:", exact: ["fire"])
        XCTAssertEqual(actions.last, .autoReplace(name: "fire", deleteCount: 6))
        XCTAssertEqual(sm.state, .idle)
    }

    @Test func testClosingColonWithoutMatchHides() {
        let (_, actions) = run(":zzqq:", exact: ["fire"])
        XCTAssertEqual(actions.last, .hide)
    }

    @Test func testBackspaceShrinksAndPastColon() {
        var (sm, _) = run(":thu")
        XCTAssertEqual(sm.handle(.backspace), .show(query: "th"))
        XCTAssertEqual(sm.handle(.backspace), .hide)
        XCTAssertEqual(sm.state, .querying("t"))
        XCTAssertEqual(sm.handle(.backspace), .none)
        XCTAssertEqual(sm.state, .armed)
        XCTAssertEqual(sm.handle(.backspace), .none) // deleted the ':'
        XCTAssertEqual(sm.state, .idle)
    }

    @Test func testResetHides() {
        var (sm, _) = run(":thu")
        XCTAssertEqual(sm.handle(.reset), .hide)
        XCTAssertEqual(sm.state, .idle)
        // After reset, context is unknown -> treated as boundary.
        sm.handle(.character(":"))
        XCTAssertEqual(sm.state, .armed)
    }

    @Test func testRepeatedBackToBackCommits() {
        var sm = TriggerStateMachine()
        for query in ["smile", "fire", "rocket"] {
            let actions = type(":\(query)", into: &sm)
            XCTAssertEqual(actions.last, .show(query: query))
            XCTAssertEqual(sm.state, .querying(query))
            sm.didCommit()
            XCTAssertEqual(sm.state, .idle)
        }
    }

    @Test func testCommitThenSpaceAllowsNextQuery() {
        var (sm, _) = run(":smile")
        sm.didCommit()
        let actions = type(" :fire", into: &sm)
        XCTAssertEqual(actions.last, .show(query: "fire"))
        XCTAssertEqual(sm.state, .querying("fire"))
    }

    @Test func testRepeatedClosingColonAutoReplace() {
        var sm = TriggerStateMachine(isExactName: { ["smile", "fire"].contains($0) })
        XCTAssertEqual(
            type(":smile:", into: &sm).last,
            .autoReplace(name: "smile", deleteCount: 7)
        )
        sm.didCommit()
        XCTAssertEqual(
            type(":fire:", into: &sm).last,
            .autoReplace(name: "fire", deleteCount: 6)
        )
    }

    @Test func testUppercaseRightAfterColonOpensPicker() {
        let (oneChar, _) = run(":F")
        XCTAssertEqual(oneChar.state, .querying("F"))
        XCTAssertFalse(oneChar.isPickerVisible)

        let (titleCase, titleActions) = run(":Fire")
        XCTAssertEqual(titleCase.state, .querying("Fire"))
        XCTAssertEqual(
            titleActions,
            [.none, .none, .show(query: "Fi"), .show(query: "Fir"), .show(query: "Fire")]
        )
        XCTAssertTrue(titleCase.isPickerVisible)
        XCTAssertEqual(titleCase.deleteCountForCommit, 5)

        let (allCaps, allCapsActions) = run(":FIRE")
        XCTAssertEqual(allCaps.state, .querying("FIRE"))
        XCTAssertEqual(
            allCapsActions,
            [.none, .none, .show(query: "FI"), .show(query: "FIR"), .show(query: "FIRE")]
        )
        XCTAssertTrue(allCaps.isPickerVisible)
        XCTAssertEqual(allCaps.deleteCountForCommit, 5)

        XCTAssertTrue(everShows("(:Fire"))
        XCTAssertTrue(everShows("[:FIRE"))
        XCTAssertTrue(everShows(" :E100"))
    }

    @Test func testMixedCaseMidQueryUpdatesPicker() {
        let (sm, actions) = run(":tHuMb")
        XCTAssertEqual(sm.state, .querying("tHuMb"))
        XCTAssertEqual(
            actions,
            [
                .none,
                .none,
                .show(query: "tH"),
                .show(query: "tHu"),
                .show(query: "tHuM"),
                .show(query: "tHuMb"),
            ]
        )
        XCTAssertTrue(sm.isPickerVisible)
        XCTAssertEqual(sm.deleteCountForCommit, 6)
    }

    @Test func testBackspaceWithMixedCaseQuery() {
        var (sm, _) = run(":Fire")
        XCTAssertEqual(sm.handle(.backspace), .show(query: "Fir"))
        XCTAssertEqual(sm.handle(.backspace), .show(query: "Fi"))
        XCTAssertEqual(sm.handle(.backspace), .hide)
        XCTAssertEqual(sm.state, .querying("F"))
        XCTAssertEqual(sm.handle(.backspace), .none)
        XCTAssertEqual(sm.state, .armed)
        XCTAssertEqual(sm.handle(.backspace), .none)
        XCTAssertEqual(sm.state, .idle)
    }

    @Test func testAutoReplaceIsCaseInsensitive() {
        for input in [":Fire:", ":FIRE:", ":fIrE:"] {
            let (sm, actions) = run(input, exact: ["fire"])
            XCTAssertEqual(actions.last, .autoReplace(name: "fire", deleteCount: 6), input)
            XCTAssertEqual(sm.state, .idle, input)
        }

        let (single, singleActions) = run(":X:", exact: ["x"])
        XCTAssertEqual(singleActions.last, .autoReplace(name: "x", deleteCount: 3))
        XCTAssertEqual(single.state, .idle)

        let (unmatched, unmatchedActions) = run(":ZZQQ:", exact: ["fire"])
        XCTAssertEqual(unmatchedActions.last, .hide)
        XCTAssertEqual(unmatched.state, .idle)
    }

    @Test func testRepeatedMixedCaseClosingColonAutoReplace() {
        var sm = TriggerStateMachine(isExactName: { ["smile", "fire"].contains($0) })
        XCTAssertEqual(
            type(":Smile:", into: &sm).last,
            .autoReplace(name: "smile", deleteCount: 7)
        )
        sm.didCommit()
        XCTAssertEqual(
            type(":FIRE:", into: &sm).last,
            .autoReplace(name: "fire", deleteCount: 6)
        )
    }

    @Test func testUppercaseBoundariesAndFalsePositives() {
        XCTAssertFalse(everShows("A:BC"))
        XCTAssertFalse(everShows("Key:Value"))
        XCTAssertFalse(everShows("TODO:Fix"))
        XCTAssertFalse(everShows("https://Example.com/A:BC"))
        XCTAssertFalse(everShows("::Fire"))
        XCTAssertFalse(everShows(":/Users"))
    }

    @Test func testNonASCIIUppercaseStillCancels() {
        XCTAssertFalse(ShortcodeRules.isShortcodeChar("É"))
        XCTAssertFalse(ShortcodeRules.isShortcodeChar("@"))
        XCTAssertFalse(ShortcodeRules.isShortcodeChar("["))
        XCTAssertTrue(ShortcodeRules.isShortcodeChar("A"))
        XCTAssertTrue(ShortcodeRules.isShortcodeChar("Z"))

        XCTAssertFalse(everShows(":Éclair"))
        let (sm, actions) = run(":smÉ")
        XCTAssertEqual(sm.state, .idle)
        XCTAssertEqual(actions.last, .hide)
    }

    @Test func testCaseInsensitiveIntegrationWithBundledStoreAndCommands() throws {
        let store = try EmojiStore.bundled()
        let clipboard = PickerCommand(
            id: "clipboard-history",
            name: "Clipboard History",
            aliases: ["clipboard"],
            keywords: ["clipboard", "history", "paste"],
            systemImageName: "clipboard"
        )
        let pickerSearch = PickerSearch(
            emojiSearch: EmojiSearch(store: store),
            commands: [clipboard]
        )
        var sm = TriggerStateMachine(isExactName: {
            store.emoji(named: $0) != nil || pickerSearch.exactCommand(named: $0) != nil
        })

        let fireActions = type(":Fire:", into: &sm)
        XCTAssertEqual(fireActions.last, .autoReplace(name: "fire", deleteCount: 6))
        XCTAssertEqual(store.emoji(named: "fire")?.emoji, "🔥")
        sm.didCommit()

        let singleActions = type(":X:", into: &sm)
        XCTAssertEqual(singleActions.last, .autoReplace(name: "x", deleteCount: 3))
        XCTAssertEqual(store.emoji(named: "x")?.emoji, "❌")
        sm.didCommit()

        let commandActions = type(":Clipboard:", into: &sm)
        XCTAssertEqual(commandActions.last, .autoReplace(name: "clipboard", deleteCount: 11))
        XCTAssertEqual(pickerSearch.exactCommand(named: "clipboard")?.id, "clipboard-history")
    }

    @Test func testDoubleColonDoesNotArm() {
        XCTAssertFalse(everShows("::smile"))
    }
}
