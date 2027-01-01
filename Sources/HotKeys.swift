import AppKit
import Carbon.HIToolbox

private let typeTrackSignature: OSType = 0x54545950 // TTYP
private func handleKey(_ call: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    var key = EventHotKeyID()
    let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                   MemoryLayout<EventHotKeyID>.size, nil, &key)
    guard result == noErr, key.signature == typeTrackSignature else { return OSStatus(eventNotHandledErr) }
    let id = Int(key.id)
    Task { @MainActor in Desk.shared.action(id) }
    return noErr
}

@MainActor final class HotKeys {
    nonisolated static let choices = ["Space"] + "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
    static let codes: [String: Int] = Dictionary(uniqueKeysWithValues: zip(choices, [
        kVK_Space, kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E,
        kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K,
        kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q,
        kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W,
        kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z
    ]))
    static func flags(_ modifier: String) -> NSEvent.ModifierFlags {
        switch modifier {
        case "⌃⌥": return [.control, .option]
        case "⇧⌥": return [.shift, .option]
        default: return .option
        }
    }
    static func carbonFlags(_ modifier: String) -> Int {
        let mask = flags(modifier)
        return optionKey | (mask.contains(.control) ? controlKey : 0) | (mask.contains(.shift) ? shiftKey : 0)
    }
    static func equivalent(_ options: Companion, _ index: Int) -> String {
        guard options.shortcuts.indices.contains(index) else { return "" }
        let key = options.shortcuts[index]
        return key == "Space" ? " " : key.lowercased()
    }
    // macOS routes some key events directly to a foreground window instead of
    // the Carbon dispatcher. Match only exact shortcut combinations in our own
    // windows, before an Option key sequence is interpreted as text input.
    static func localAction(keyCode: UInt16, flags: NSEvent.ModifierFlags, options: Companion) -> Int? {
        guard flags.intersection([.control,.command,.option,.shift,.function]) == Self.flags(options.modifier) else { return nil }
        return options.shortcuts.firstIndex { !$0.isEmpty && codes[$0] == Int(keyCode) }
    }
    private var refs = [EventHotKeyRef]()
    private var handler: EventHandlerRef?
    func unregister() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
    }
    func install(_ options: Companion) -> [String] {
        unregister()
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), handleKey, 1, &type, nil, &handler)
        }
        let modifiers = Self.carbonFlags(options.modifier)
        var failed = [String]()
        for (i, key) in options.shortcuts.enumerated() where !key.isEmpty {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: typeTrackSignature, id: UInt32(i))
            if handler != nil, let code = Self.codes[key],
               RegisterEventHotKey(UInt32(code), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                refs.append(ref)
            } else { failed.append(options.modifier + key) }
        }
        return failed
    }
}
