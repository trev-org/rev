import Foundation

/// Pure policy decisions for floating searchable-list panel focus, dismissal,
/// target-app restoration, and inline picker command cancellation.
public enum PanelFocusPolicy {
    /// Post-Backspace drain delay before a floating panel takes key focus from the
    /// target app, so synthetic HID Backspace events finish landing in the target app.
    public static let postDeleteFocusDelay: TimeInterval = 0.05

    /// Post-hide delay before restoring AX focus or pasting into the target app,
    /// so WindowServer finishes releasing key focus from a non-activating panel.
    public static let postHideRestoreDelay: TimeInterval = 0.05

    /// Events observed by the global event tap while an inline picker command
    /// or snippet keyword expansion is awaiting its short commit timer.
    public enum InlineTapEventKind: Equatable, Sendable {
        case keyDown
        case flagsChanged
        case mouseDown
        case scrollWheel
        case other
    }

    /// Whether a tap event should cancel a pending inline picker command or snippet expansion.
    ///
    /// Releasing a modifier (such as Shift right after typing the closing `:` in `:snippets:`
    /// or `:clipboard:`) or incidental scroll-wheel movement must not cancel the pending action.
    public static func shouldCancelPendingInlineAction(for event: InlineTapEventKind) -> Bool {
        switch event {
        case .keyDown, .mouseDown:
            return true
        case .flagsChanged, .scrollWheel, .other:
            return false
        }
    }

    /// Whether a deferred `resignKey` callback should hide the panel.
    public static func shouldDismissOnResignKey(
        isPresented: Bool,
        callbackGeneration: UInt64,
        currentGeneration: UInt64,
        isKeyWindow: Bool,
        hasModalWindow: Bool
    ) -> Bool {
        isPresented
            && callbackGeneration == currentGeneration
            && !isKeyWindow
            && !hasModalWindow
    }

    /// Whether a global mouse-down event should hide the panel.
    public static func shouldDismissOnOutsideClick(
        isPresented: Bool,
        pointInsidePanel: Bool,
        hasModalWindow: Bool
    ) -> Bool {
        isPresented && !pointInsidePanel && !hasModalWindow
    }

    /// Whether another application becoming active should hide the panel.
    public static func shouldDismissOnApplicationActivation(
        isPresented: Bool,
        activatedPID: Int32,
        presentingFrontmostPID: Int32?,
        hasModalWindow: Bool
    ) -> Bool {
        guard isPresented, !hasModalWindow else { return false }
        guard let presentingFrontmostPID else { return true }
        return activatedPID != presentingFrontmostPID
    }

    /// Whether a scheduled search-field focus confirmation should still run.
    public static func shouldConfirmSearchFieldFocus(
        isPresented: Bool,
        isVisible: Bool,
        callbackGeneration: UInt64,
        currentGeneration: UInt64
    ) -> Bool {
        isPresented && isVisible && callbackGeneration == currentGeneration
    }
}

/// How to ensure a previously frontmost target application has focus again after hiding
/// a floating panel under macOS 14+ cooperative app activation.
public enum TargetApplicationActivationDecision: Equatable, Sendable {
    /// Target app already exited; do not attempt to restore or paste.
    case abort
    /// Target app remained frontmost (the normal case for a `.nonactivatingPanel`);
    /// do not call `activate()`, which cooperative activation can refuse when Rev is inactive.
    case alreadyFrontmost
    /// Rev is currently active; yield activation cooperatively to the target app first.
    case yieldAndActivate
    /// Another app (or none) is frontmost while Rev is inactive; request activation directly.
    case activate
}

public enum TargetApplicationActivationPolicy {
    public static func decide(
        targetPID: Int32,
        isTargetTerminated: Bool,
        frontmostPID: Int32?,
        isCurrentAppActive: Bool
    ) -> TargetApplicationActivationDecision {
        guard !isTargetTerminated else { return .abort }
        if frontmostPID == targetPID {
            return .alreadyFrontmost
        }
        return isCurrentAppActive ? .yieldAndActivate : .activate
    }
}
