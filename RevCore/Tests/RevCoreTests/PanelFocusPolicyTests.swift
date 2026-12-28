import Testing
@testable import RevCore

@Suite struct PanelFocusPolicyTests {
    @Test func onlyKeyDownAndMouseDownCancelPendingInlineActions() {
        XCTAssertTrue(PanelFocusPolicy.shouldCancelPendingInlineAction(for: .keyDown))
        XCTAssertTrue(PanelFocusPolicy.shouldCancelPendingInlineAction(for: .mouseDown))

        // Lifting Shift after typing `:snippets:` or `:clipboard:`, or trackpad jitter, must not abort.
        XCTAssertFalse(PanelFocusPolicy.shouldCancelPendingInlineAction(for: .flagsChanged))
        XCTAssertFalse(PanelFocusPolicy.shouldCancelPendingInlineAction(for: .scrollWheel))
        XCTAssertFalse(PanelFocusPolicy.shouldCancelPendingInlineAction(for: .other))
    }

    @Test func resignKeyDismissesOnlyActiveMatchingGenerationWithoutModalOrKey() {
        XCTAssertTrue(PanelFocusPolicy.shouldDismissOnResignKey(
            isPresented: true,
            callbackGeneration: 3,
            currentGeneration: 3,
            isKeyWindow: false,
            hasModalWindow: false
        ))

        // Stale callback from a previous presentation must not dismiss a reopened panel.
        XCTAssertFalse(PanelFocusPolicy.shouldDismissOnResignKey(
            isPresented: true,
            callbackGeneration: 2,
            currentGeneration: 3,
            isKeyWindow: false,
            hasModalWindow: false
        ))

        // Already hidden, re-focused on the same runloop turn, or showing a modal alert.
        XCTAssertFalse(PanelFocusPolicy.shouldDismissOnResignKey(
            isPresented: false,
            callbackGeneration: 3,
            currentGeneration: 3,
            isKeyWindow: false,
            hasModalWindow: false
        ))
        XCTAssertFalse(PanelFocusPolicy.shouldDismissOnResignKey(
            isPresented: true,
            callbackGeneration: 3,
            currentGeneration: 3,
            isKeyWindow: true,
            hasModalWindow: false
        ))
        XCTAssertFalse(PanelFocusPolicy.shouldDismissOnResignKey(
            isPresented: true,
            callbackGeneration: 3,
            currentGeneration: 3,
            isKeyWindow: false,
            hasModalWindow: true
        ))
    }

    @Test func outsideClickDismissesOnlyWhenPresentedOutsideFrameWithoutModal() {
        XCTAssertTrue(PanelFocusPolicy.shouldDismissOnOutsideClick(
            isPresented: true,
            pointInsidePanel: false,
            hasModalWindow: false
        ))
        XCTAssertFalse(PanelFocusPolicy.shouldDismissOnOutsideClick(
            isPresented: true,
            pointInsidePanel: true,
            hasModalWindow: false
        ))
        XCTAssertFalse(PanelFocusPolicy.shouldDismissOnOutsideClick(
            isPresented: false,
            pointInsidePanel: false,
            hasModalWindow: false
        ))
        XCTAssertFalse(PanelFocusPolicy.shouldDismissOnOutsideClick(
            isPresented: true,
            pointInsidePanel: false,
            hasModalWindow: true
        ))
    }

    @Test func appActivationDismissesWhenSwitchingToDifferentApp() {
        XCTAssertTrue(PanelFocusPolicy.shouldDismissOnApplicationActivation(
            isPresented: true,
            activatedPID: 200,
            presentingFrontmostPID: 100,
            hasModalWindow: false
        ))
        XCTAssertTrue(PanelFocusPolicy.shouldDismissOnApplicationActivation(
            isPresented: true,
            activatedPID: 200,
            presentingFrontmostPID: nil,
            hasModalWindow: false
        ))
        // A delayed activation notification for the same app that was already frontmost must not dismiss.
        XCTAssertFalse(PanelFocusPolicy.shouldDismissOnApplicationActivation(
            isPresented: true,
            activatedPID: 100,
            presentingFrontmostPID: 100,
            hasModalWindow: false
        ))
        XCTAssertFalse(PanelFocusPolicy.shouldDismissOnApplicationActivation(
            isPresented: false,
            activatedPID: 200,
            presentingFrontmostPID: 100,
            hasModalWindow: false
        ))
        XCTAssertFalse(PanelFocusPolicy.shouldDismissOnApplicationActivation(
            isPresented: true,
            activatedPID: 200,
            presentingFrontmostPID: 100,
            hasModalWindow: true
        ))
    }

    @Test func searchFieldFocusConfirmationRequiresVisibleMatchingGeneration() {
        XCTAssertTrue(PanelFocusPolicy.shouldConfirmSearchFieldFocus(
            isPresented: true,
            isVisible: true,
            callbackGeneration: 4,
            currentGeneration: 4
        ))
        XCTAssertFalse(PanelFocusPolicy.shouldConfirmSearchFieldFocus(
            isPresented: false,
            isVisible: true,
            callbackGeneration: 4,
            currentGeneration: 4
        ))
        XCTAssertFalse(PanelFocusPolicy.shouldConfirmSearchFieldFocus(
            isPresented: true,
            isVisible: false,
            callbackGeneration: 4,
            currentGeneration: 4
        ))
        XCTAssertFalse(PanelFocusPolicy.shouldConfirmSearchFieldFocus(
            isPresented: true,
            isVisible: true,
            callbackGeneration: 3,
            currentGeneration: 4
        ))
    }

    @Test func targetApplicationActivationDecisionHandlesCooperativeActivationCases() {
        XCTAssertEqual(
            TargetApplicationActivationPolicy.decide(
                targetPID: 42,
                isTargetTerminated: true,
                frontmostPID: 42,
                isCurrentAppActive: false
            ),
            .abort
        )
        // Non-activating panel left the previous app frontmost; skip cooperative activate().
        XCTAssertEqual(
            TargetApplicationActivationPolicy.decide(
                targetPID: 42,
                isTargetTerminated: false,
                frontmostPID: 42,
                isCurrentAppActive: false
            ),
            .alreadyFrontmost
        )
        XCTAssertEqual(
            TargetApplicationActivationPolicy.decide(
                targetPID: 42,
                isTargetTerminated: false,
                frontmostPID: 42,
                isCurrentAppActive: true
            ),
            .alreadyFrontmost
        )
        // When Rev itself was active, cooperatively yield activation to the target app first.
        XCTAssertEqual(
            TargetApplicationActivationPolicy.decide(
                targetPID: 42,
                isTargetTerminated: false,
                frontmostPID: 99,
                isCurrentAppActive: true
            ),
            .yieldAndActivate
        )
        // When another app (or none) is frontmost while Rev is inactive, request activation directly.
        XCTAssertEqual(
            TargetApplicationActivationPolicy.decide(
                targetPID: 42,
                isTargetTerminated: false,
                frontmostPID: 99,
                isCurrentAppActive: false
            ),
            .activate
        )
        XCTAssertEqual(
            TargetApplicationActivationPolicy.decide(
                targetPID: 42,
                isTargetTerminated: false,
                frontmostPID: nil,
                isCurrentAppActive: false
            ),
            .activate
        )
    }

    @Test func timingDelaysProvideSafeWindowServerDrainMargin() {
        XCTAssertGreaterThan(PanelFocusPolicy.postDeleteFocusDelay, 0.03)
        XCTAssertGreaterThan(PanelFocusPolicy.postHideRestoreDelay, 0.03)
    }
}
