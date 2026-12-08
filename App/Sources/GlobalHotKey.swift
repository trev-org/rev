#if os(macOS)
import AppKit
import Carbon.HIToolbox
import RevCore

private let revHotKeySignature: OSType = 0x5256544C // "RVTL"

private func revHotKeyEventHandler(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    var identifier = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &identifier
    )
    guard status == noErr else { return status }
    guard identifier.signature == revHotKeySignature else {
        return OSStatus(eventNotHandledErr)
    }
    let hotKeyID = identifier.id
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            GlobalHotKey.invokeHandler(for: hotKeyID)
        }
    }
    return noErr
}

extension ToolsShortcutMode {
    var label: String {
        switch self {
        case .disabled: return "Off"
        case .modifierChord: return "Modifier chord"
        case .regularKey: return "Keyboard shortcut"
        }
    }
}

struct ModifierChordOption: Identifiable {
    let modifiers: Int
    let label: String
    var id: Int { modifiers }

    static let available: [ModifierChordOption] = [
        ModifierChordOption(
            modifiers: GlobalHotKeyConfiguration.option | GlobalHotKeyConfiguration.command,
            label: "⌥⌘"
        ),
        ModifierChordOption(
            modifiers: GlobalHotKeyConfiguration.control | GlobalHotKeyConfiguration.option,
            label: "⌃⌥"
        ),
        ModifierChordOption(
            modifiers: GlobalHotKeyConfiguration.shift | GlobalHotKeyConfiguration.command,
            label: "⇧⌘"
        ),
        ModifierChordOption(
            modifiers: GlobalHotKeyConfiguration.control | GlobalHotKeyConfiguration.command,
            label: "⌃⌘"
        ),
    ]
}

struct GlobalHotKeyConfiguration {
    static let command = Int(ShortcutModifiers.command.rawValue)
    static let option = Int(ShortcutModifiers.option.rawValue)
    static let control = Int(ShortcutModifiers.control.rawValue)
    static let shift = Int(ShortcutModifiers.shift.rawValue)
    static let availableKeys = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init) + ["SPACE"]

    let key: String
    let modifiers: Int

    var keyCode: UInt32? {
        Self.keyCodes[key.uppercased()]
    }

    var carbonModifiers: UInt32 {
        var result: UInt32 = 0
        if modifiers & Self.command != 0 { result |= UInt32(cmdKey) }
        if modifiers & Self.shift != 0 { result |= UInt32(shiftKey) }
        if modifiers & Self.option != 0 { result |= UInt32(optionKey) }
        if modifiers & Self.control != 0 { result |= UInt32(controlKey) }
        return result
    }

    var displayString: String {
        let normalizedKey = key.uppercased()
        let keyDisplay = normalizedKey == "SPACE" ? "Space" : normalizedKey
        return Self.modifierDisplay(modifiers) + keyDisplay
    }

    static func modifierDisplay(_ modifiers: Int) -> String {
        var value = ""
        if modifiers & control != 0 { value += "⌃" }
        if modifiers & option != 0 { value += "⌥" }
        if modifiers & shift != 0 { value += "⇧" }
        if modifiers & command != 0 { value += "⌘" }
        return value
    }

    static func key(for keyCode: UInt16) -> String? {
        keyCodes.first { $0.value == UInt32(keyCode) }?.key
    }

    static func modifiers(from flags: NSEvent.ModifierFlags) -> Int {
        let flags = flags.intersection(.deviceIndependentFlagsMask)
        var result = 0
        if flags.contains(.command) { result |= command }
        if flags.contains(.option) { result |= option }
        if flags.contains(.control) { result |= control }
        if flags.contains(.shift) { result |= shift }
        return result
    }

    private static let keyCodes: [String: UInt32] = [
        "A": UInt32(kVK_ANSI_A), "B": UInt32(kVK_ANSI_B), "C": UInt32(kVK_ANSI_C),
        "D": UInt32(kVK_ANSI_D), "E": UInt32(kVK_ANSI_E), "F": UInt32(kVK_ANSI_F),
        "G": UInt32(kVK_ANSI_G), "H": UInt32(kVK_ANSI_H), "I": UInt32(kVK_ANSI_I),
        "J": UInt32(kVK_ANSI_J), "K": UInt32(kVK_ANSI_K), "L": UInt32(kVK_ANSI_L),
        "M": UInt32(kVK_ANSI_M), "N": UInt32(kVK_ANSI_N), "O": UInt32(kVK_ANSI_O),
        "P": UInt32(kVK_ANSI_P), "Q": UInt32(kVK_ANSI_Q), "R": UInt32(kVK_ANSI_R),
        "S": UInt32(kVK_ANSI_S), "T": UInt32(kVK_ANSI_T), "U": UInt32(kVK_ANSI_U),
        "V": UInt32(kVK_ANSI_V), "W": UInt32(kVK_ANSI_W), "X": UInt32(kVK_ANSI_X),
        "Y": UInt32(kVK_ANSI_Y), "Z": UInt32(kVK_ANSI_Z),
        "SPACE": UInt32(kVK_Space),
    ]
}

@MainActor
final class GlobalHotKey {
    private final class WeakBox {
        weak var value: GlobalHotKey?
        init(_ value: GlobalHotKey) { self.value = value }
    }

    private struct ChordKey: Equatable {
        let keyCode: UInt32
        let carbonModifiers: UInt32
    }

    private static var sharedEventHandler: EventHandlerRef?
    private static var nextID: UInt32 = 1
    private static var registered: [UInt32: WeakBox] = [:]

    private let id: UInt32
    private var hotKey: EventHotKeyRef?
    private var registeredChord: ChordKey?
    private var action: (@MainActor () -> Void)?

    init() {
        id = Self.nextID
        Self.nextID &+= 1
        _ = Self.ensureEventHandlerInstalled()
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
    }

    @discardableResult
    func register(_ configuration: GlobalHotKeyConfiguration, action: @escaping @MainActor () -> Void) -> Bool {
        unregister()
        let safeModifiers = GlobalHotKeyConfiguration.command
            | GlobalHotKeyConfiguration.option
            | GlobalHotKeyConfiguration.control
        guard Self.ensureEventHandlerInstalled(),
              configuration.modifiers & safeModifiers != 0,
              let keyCode = configuration.keyCode else { return false }

        let chord = ChordKey(keyCode: keyCode, carbonModifiers: configuration.carbonModifiers)
        let conflictsInProcess = Self.registered.values.contains { box in
            guard let existing = box.value, existing.id != id else { return false }
            return existing.registeredChord == chord
        }
        guard !conflictsInProcess else { return false }

        var reference: EventHotKeyRef?
        let identifier = EventHotKeyID(signature: revHotKeySignature, id: id)
        let status = RegisterEventHotKey(
            keyCode,
            configuration.carbonModifiers,
            identifier,
            GetApplicationEventTarget(),
            0,
            &reference
        )
        guard status == noErr, let reference else {
            return false
        }
        hotKey = reference
        registeredChord = chord
        self.action = action
        Self.registered[id] = WeakBox(self)
        return true
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        registeredChord = nil
        action = nil
        Self.registered.removeValue(forKey: id)
    }

    private static func ensureEventHandlerInstalled() -> Bool {
        if sharedEventHandler != nil { return true }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var handler: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            revHotKeyEventHandler,
            1,
            &eventType,
            nil,
            &handler
        )
        guard status == noErr, let handler else { return false }
        sharedEventHandler = handler
        return true
    }

    fileprivate static func invokeHandler(for id: UInt32) {
        registered[id]?.value?.action?()
    }
}
#endif
