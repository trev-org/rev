#if os(macOS)
import AppKit
import Carbon.HIToolbox
import RevCore
import SwiftUI

/// Lets first-click interactions register without requiring app activation first.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Restores focus to a previously frontmost target app without tripping over
/// macOS 14+ cooperative app activation when a non-activating panel left it frontmost.
@MainActor
enum TargetApplicationActivation {
    @discardableResult
    static func ensureFrontmost(_ application: NSRunningApplication) -> Bool {
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let decision = TargetApplicationActivationPolicy.decide(
            targetPID: application.processIdentifier,
            isTargetTerminated: application.isTerminated,
            frontmostPID: frontmostPID,
            isCurrentAppActive: frontmostPID == ProcessInfo.processInfo.processIdentifier
        )
        switch decision {
        case .abort:
            return false
        case .alreadyFrontmost:
            return true
        case .yieldAndActivate:
            NSApp.yieldActivation(to: application)
            return application.activate()
        case .activate:
            return application.activate()
        }
    }
}

/// Reusable non-activating keyable panel shell for searchable list tools.
///
/// Using `.nonactivatingPanel` with `canBecomeKey = true` lets the panel take keyboard focus
/// directly via WindowServer even when Rev is an inactive `LSUIElement` app triggered from an
/// inline `:` picker event-tap callback, where macOS 14+ cooperative `NSApp.activate()` is
/// silently ignored. The previous app also stays frontmost so pasting/inserting back into it
/// does not require stealing and relinquishing application activation.
final class SearchableListPanel: NSPanel {
    static let panelSize = NSSize(width: 820, height: 500)
    /// Invoked when Copy/Cut inside a non-activating panel updates the general pasteboard,
    /// so ClipboardMonitor attributes the change to Rev rather than the still-frontmost app.
    static var onPasteboardWrite: (@MainActor (Int) -> Void)?

    let preferredSize: NSSize
    var handleKeyEvent: ((NSEvent) -> Bool)?
    var onHide: (() -> Void)?
    var toolLaunchContext: ToolLaunchContext?

    private(set) var isPresented = false
    private var showGeneration: UInt64 = 0
    private var presentingFrontmostPID: pid_t?
    private nonisolated(unsafe) var outsideClickMonitor: Any?
    private nonisolated(unsafe) var workspaceActivationObserver: NSObjectProtocol?

    init(size: NSSize = SearchableListPanel.panelSize) {
        preferredSize = size
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        level = .popUpMenu
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    deinit {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
        }
        if let workspaceActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceActivationObserver)
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func setRootView<Content: View>(_ content: Content) {
        contentView = FirstMouseHostingView(rootView: content)
    }

    func showOnActiveScreen() {
        showGeneration &+= 1
        let generation = showGeneration
        isPresented = true
        presentingFrontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        installDismissMonitors()

        let point = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(point) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(origin: point, size: preferredSize)
        let origin = NSPoint(
            x: visible.midX - preferredSize.width / 2,
            y: visible.midY - preferredSize.height / 2
        )
        setFrame(NSRect(origin: origin, size: preferredSize), display: true)
        contentView?.layoutSubtreeIfNeeded()
        orderFrontRegardless()
        makeKey()
        focusFirstTextField(forGeneration: generation)
    }

    func hide() {
        let shouldNotify = isPresented || isVisible
        showGeneration &+= 1
        isPresented = false
        presentingFrontmostPID = nil
        removeDismissMonitors()
        toolLaunchContext = nil
        orderOut(nil)
        if shouldNotify {
            onHide?()
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow {
            makeKey()
        }
        if event.type == .keyDown, shouldReturnToTools(for: event) {
            let returnToLauncher = toolLaunchContext?.returnToLauncher
            hide()
            returnToLauncher?()
            return
        }
        if event.type == .keyDown, handleKeyEvent?(event) == true { return }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // When Rev is inactive, AppKit does not route Command edit shortcuts through `mainMenu`.
        if event.type == .keyDown, handleStandardEditKeyEquivalent(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func resignKey() {
        super.resignKey()
        guard isPresented else { return }
        let generation = showGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  PanelFocusPolicy.shouldDismissOnResignKey(
                      isPresented: self.isPresented,
                      callbackGeneration: generation,
                      currentGeneration: self.showGeneration,
                      isKeyWindow: self.isKeyWindow,
                      hasModalWindow: NSApp.modalWindow != nil
                  ) else { return }
            self.hide()
        }
    }

    private func installDismissMonitors() {
        if outsideClickMonitor == nil {
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
            ) { [weak self] _ in
                let clickLocation = NSEvent.mouseLocation
                MainActor.assumeIsolated {
                    guard let self,
                          PanelFocusPolicy.shouldDismissOnOutsideClick(
                              isPresented: self.isPresented,
                              pointInsidePanel: self.frame.contains(clickLocation),
                              hasModalWindow: NSApp.modalWindow != nil
                          ) else { return }
                    self.hide()
                }
            }
        }
        if workspaceActivationObserver == nil {
            workspaceActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    guard let self,
                          let activatedPID = app?.processIdentifier,
                          PanelFocusPolicy.shouldDismissOnApplicationActivation(
                              isPresented: self.isPresented,
                              activatedPID: activatedPID,
                              presentingFrontmostPID: self.presentingFrontmostPID,
                              hasModalWindow: NSApp.modalWindow != nil
                          ) else { return }
                    self.hide()
                }
            }
        }
    }

    private func removeDismissMonitors() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        if let workspaceActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceActivationObserver)
            self.workspaceActivationObserver = nil
        }
    }

    private func focusFirstTextField(forGeneration generation: UInt64) {
        if confirmSearchFieldFocusNow() {
            // Confirm once on the next turn in case SwiftUI re-lays out the field on show.
            scheduleSearchFieldFocusConfirmation(forGeneration: generation, attemptsRemaining: 1)
            return
        }
        scheduleSearchFieldFocusConfirmation(forGeneration: generation, attemptsRemaining: 3)
    }

    private func scheduleSearchFieldFocusConfirmation(
        forGeneration generation: UInt64,
        attemptsRemaining: Int
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            guard let self,
                  PanelFocusPolicy.shouldConfirmSearchFieldFocus(
                      isPresented: self.isPresented,
                      isVisible: self.isVisible,
                      callbackGeneration: generation,
                      currentGeneration: self.showGeneration
                  ) else { return }
            if !self.isKeyWindow {
                self.orderFrontRegardless()
                self.makeKey()
            }
            if !self.confirmSearchFieldFocusNow(), attemptsRemaining > 1 {
                self.scheduleSearchFieldFocusConfirmation(
                    forGeneration: generation,
                    attemptsRemaining: attemptsRemaining - 1
                )
            }
        }
    }

    @discardableResult
    private func confirmSearchFieldFocusNow() -> Bool {
        guard let contentView, let field = firstTextField(in: contentView) else { return false }
        if !isTextFieldFocused(field) {
            makeFirstResponder(field)
        }
        return isTextFieldFocused(field)
    }

    private func isTextFieldFocused(_ field: NSTextField) -> Bool {
        if firstResponder === field { return true }
        if let editor = firstResponder as? NSTextView, (editor.delegate as AnyObject?) === field {
            return true
        }
        return false
    }

    private func firstTextField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        for subview in view.subviews {
            if let field = firstTextField(in: subview) { return field }
        }
        return nil
    }

    private func handleStandardEditKeyEquivalent(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        if flags == .command {
            switch key {
            case "a":
                return performResponderAction(#selector(NSResponder.selectAll(_:)))
            case "c":
                return performPasteboardEditAction(#selector(NSText.copy(_:)))
            case "v":
                return performResponderAction(#selector(NSText.paste(_:)))
            case "x":
                return performPasteboardEditAction(#selector(NSText.cut(_:)))
            case "z":
                let manager = (firstResponder as? NSTextView)?.undoManager ?? undoManager
                guard manager?.canUndo == true else { return false }
                manager?.undo()
                return true
            default:
                return false
            }
        }
        if flags == [.command, .shift], key == "z" {
            let manager = (firstResponder as? NSTextView)?.undoManager ?? undoManager
            guard manager?.canRedo == true else { return false }
            manager?.redo()
            return true
        }
        return false
    }

    private func performPasteboardEditAction(_ action: Selector) -> Bool {
        let before = NSPasteboard.general.changeCount
        let handled = performResponderAction(action)
        let after = NSPasteboard.general.changeCount
        if handled && after != before {
            Self.onPasteboardWrite?(after)
        }
        return handled
    }

    private func performResponderAction(_ action: Selector) -> Bool {
        var responder = firstResponder
        while let current = responder {
            if current.responds(to: action) {
                return NSApp.sendAction(action, to: current, from: self)
            }
            responder = current.nextResponder
        }
        return false
    }

    private func shouldReturnToTools(for event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let actionModifiers: NSEvent.ModifierFlags = [.command, .control, .option]
        let isPlainBackspace = Int(event.keyCode) == kVK_Delete
            && flags.intersection(actionModifiers).isEmpty
        let query = contentView.flatMap { firstTextField(in: $0)?.stringValue }
        return ToolBackNavigationPolicy.shouldReturnToLauncher(
            hasLauncherDestination: toolLaunchContext != nil,
            query: query,
            isPlainBackspace: isPlainBackspace
        )
    }
}
#endif
