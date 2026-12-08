#if os(macOS)
import AppKit
import Foundation
import RevCore
import SwiftUI

@MainActor
private struct MockKeepAwakeState: KeepAwakePanelStateProviding {
    var isActive: Bool
    var statusSummary: String?
    var shortcutDisplay: String?
    var activeUntilLabel: String?
    var isIndefiniteActive: Bool
    var isUntilActive: Bool
    var activePreset: KeepAwakeDurationPreset?

    func isPresetActive(_ preset: KeepAwakeDurationPreset) -> Bool {
        activePreset == preset
    }
}

@main
struct KeepAwakeUIRuntimeTest {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let outDir = ProcessInfo.processInfo.environment["RENDER_OUT_DIR"]
        let assertLayout = ProcessInfo.processInfo.environment["ASSERT_LAYOUT"] != "0"

        if let outDir {
            try? FileManager.default.createDirectory(
                atPath: outDir,
                withIntermediateDirectories: true
            )
        }

        verifyKeepAwakePanel(
            state: MockKeepAwakeState(
                isActive: false,
                statusSummary: nil,
                shortcutDisplay: nil,
                activeUntilLabel: nil,
                isIndefiniteActive: false,
                isUntilActive: false,
                activePreset: nil
            ),
            label: "inactive(8 rows)",
            outputFileName: nil,
            outDir: outDir,
            assertLayout: assertLayout
        )
        verifyKeepAwakePanel(
            state: MockKeepAwakeState(
                isActive: true,
                statusSummary: "Awake · 42 min left",
                shortcutDisplay: nil,
                activeUntilLabel: nil,
                isIndefiniteActive: false,
                isUntilActive: false,
                activePreset: .oneHour
            ),
            label: "active(9 rows)",
            outputFileName: "c2-keep-awake-panel.png",
            outDir: outDir,
            assertLayout: assertLayout
        )
        verifyUntilWindow(outDir: outDir, assertLayout: assertLayout)
    }

    @MainActor
    private static func verifyKeepAwakePanel(
        state: MockKeepAwakeState,
        label: String,
        outputFileName: String?,
        outDir: String?,
        assertLayout: Bool
    ) {
        let model = KeepAwakePanelModel()
        model.reset(from: state, allowDisplaySleep: false)

        let panelSize = KeepAwakePanelView.panelSize
        let padding: CGFloat = 24
        let containerSize = NSSize(
            width: panelSize.width + padding * 2,
            height: panelSize.height + padding * 2
        )

        let container = NSView(frame: NSRect(origin: .zero, size: containerSize))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(calibratedWhite: 0.88, alpha: 1.0).cgColor

        let hosting = NSHostingView(rootView: KeepAwakePanelView(model: model, onChoose: {}))
        hosting.frame = NSRect(origin: NSPoint(x: padding, y: padding), size: panelSize)
        container.addSubview(hosting)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: containerSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .aqua)
        window.isOpaque = true
        window.backgroundColor = NSColor(calibratedWhite: 0.88, alpha: 1.0)
        window.contentView = container
        window.orderBack(nil)

        pumpLayout(window: window)

        if let scrollView = findFirst(NSScrollView.self, in: hosting),
           let documentView = scrollView.documentView {
            let viewportHeight = scrollView.contentView.bounds.height
            let documentHeight = documentView.frame.height
            print(
                String(
                    format: "KeepAwakePanel %@: panel=%.0fx%.0f viewport=%.1f document=%.1f",
                    label,
                    panelSize.width,
                    panelSize.height,
                    viewportHeight,
                    documentHeight
                )
            )
            if assertLayout {
                precondition(
                    documentHeight <= viewportHeight + 1.0,
                    "KeepAwakePanel \(label) list (\(documentHeight)pt) exceeds visible scroll viewport (\(viewportHeight)pt)"
                )
            }
        } else if assertLayout {
            fatalError("Expected NSScrollView inside KeepAwakePanelView")
        }

        if let outDir, let outputFileName {
            let pngURL = URL(fileURLWithPath: outDir)
                .appendingPathComponent(outputFileName)
            renderViewToPNG(container, to: pngURL)
        }

        window.orderOut(nil)
    }

    @MainActor
    private static func verifyUntilWindow(outDir: String?, assertLayout: Bool) {
        let controller = KeepAwakeUntilWindowController()
        let targetDate = Date().addingTimeInterval(2 * 3_600 + 15 * 60)
        controller.show(initialDate: targetDate, allowDisplaySleep: false)

        guard let window = controller.window else {
            fatalError("KeepAwakeUntilWindowController has no window")
        }
        window.appearance = NSAppearance(named: .aqua)
        pumpLayout(window: window)

        let title = window.title
        let inContentHeadings = countExactStrings(
            matching: "Keep Awake Until",
            in: window.contentView
        )
        print("KeepAwakeUntilWindow: title=\"\(title)\" inContentMatches=\(inContentHeadings)")

        if assertLayout {
            precondition(title == "Keep Awake Until", "Unexpected Until window title: \(title)")
            precondition(
                inContentHeadings == 0,
                "Duplicate 'Keep Awake Until' text found inside window content (\(inContentHeadings))"
            )
        }

        if let outDir {
            let pngURL = URL(fileURLWithPath: outDir)
                .appendingPathComponent("e-until-time-picker.png")
            let captureView = window.contentView?.superview ?? window.contentView!
            renderViewToPNG(captureView, to: pngURL)
        }

        window.orderOut(nil)
    }

    @MainActor
    private static func pumpLayout(window: NSWindow) {
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }

    @MainActor
    private static func findFirst<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for subview in view.subviews {
            if let match = findFirst(type, in: subview) { return match }
        }
        return nil
    }

    @MainActor
    private static func countExactStrings(matching target: String, in view: NSView?) -> Int {
        guard let view else { return 0 }
        var total = 0
        var visited = Set<ObjectIdentifier>()

        func inspectAccessibility(_ element: AnyObject) {
            let id = ObjectIdentifier(element)
            guard visited.insert(id).inserted else { return }

            if let textField = element as? NSTextField, textField.stringValue == target {
                total += 1
            } else if let a11y = element as? NSAccessibilityProtocol {
                if let value = a11y.accessibilityValue() as? String, value == target {
                    total += 1
                } else if let title = a11y.accessibilityTitle(), title == target {
                    total += 1
                } else if let label = a11y.accessibilityLabel(), label == target {
                    total += 1
                }
            }

            if let nsView = element as? NSView {
                for subview in nsView.subviews {
                    inspectAccessibility(subview)
                }
            }
            if let a11y = element as? NSAccessibilityProtocol,
               let children = a11y.accessibilityChildren() {
                for child in children {
                    inspectAccessibility(child as AnyObject)
                }
            }
        }

        inspectAccessibility(view)
        return total
    }

    @MainActor
    private static func renderViewToPNG(_ view: NSView, to url: URL) {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else {
            fatalError("Cannot render zero-sized view to \(url.path)")
        }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else {
            fatalError("bitmapImageRepForCachingDisplay returned nil for \(url.path)")
        }
        rep.size = bounds.size
        view.cacheDisplay(in: bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            fatalError("Failed to encode PNG for \(url.path)")
        }
        do {
            try data.write(to: url)
            print("Wrote \(url.lastPathComponent) (\(data.count) bytes, \(rep.pixelsWide)x\(rep.pixelsHigh)px)")
        } catch {
            fatalError("Failed to write \(url.path): \(error)")
        }
    }
}
#endif
