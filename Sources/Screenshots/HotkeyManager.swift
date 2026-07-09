import AppKit
import Carbon.HIToolbox

// C-compatible callback for Carbon hot key events
private func hotKeyEventHandler(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData = userData else { return OSStatus(eventNotHandledErr) }
    let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
    DispatchQueue.main.async { manager.onActivate?() }
    return noErr
}

// MARK: - Binding

struct HotkeyBinding {
    let keyCode:   UInt16
    let modifiers: NSEvent.ModifierFlags
    let char:      String                  // stored for display; not used for registration

    static let `default` = HotkeyBinding(
        keyCode: UInt16(kVK_ANSI_1),
        modifiers: [.command, .shift],
        char: "1"
    )

    // MARK: Persistence

    static func load() -> HotkeyBinding {
        let d = UserDefaults.standard
        guard d.object(forKey: "screenshotsHotkeyKeyCode") != nil else { return .default }
        let kc  = d.integer(forKey: "screenshotsHotkeyKeyCode")
        let mod = d.integer(forKey: "screenshotsHotkeyModifiers")
        let ch  = d.string(forKey:  "screenshotsHotkeyChar") ?? "1"
        return HotkeyBinding(
            keyCode:   UInt16(kc),
            modifiers: NSEvent.ModifierFlags(rawValue: UInt(mod)),
            char:      ch
        )
    }

    func save() {
        let d = UserDefaults.standard
        d.set(Int(keyCode),            forKey: "screenshotsHotkeyKeyCode")
        d.set(Int(modifiers.rawValue), forKey: "screenshotsHotkeyModifiers")
        d.set(char,                    forKey: "screenshotsHotkeyChar")
    }

    // MARK: Display

    var displayString: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option)  { s += "⌥" }
        if modifiers.contains(.shift)   { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        s += displayChar
        return s
    }

    var displayChar: String {
        switch char {
        case " ":        return "Space"
        case "\r":       return "↩"
        case "\t":       return "⇥"
        case "\u{7f}":   return "⌫"
        case "\u{F700}": return "↑"
        case "\u{F701}": return "↓"
        case "\u{F702}": return "←"
        case "\u{F703}": return "→"
        case "\u{F704}": return "F1"
        case "\u{F705}": return "F2"
        case "\u{F706}": return "F3"
        case "\u{F707}": return "F4"
        case "\u{F708}": return "F5"
        case "\u{F709}": return "F6"
        case "\u{F70A}": return "F7"
        case "\u{F70B}": return "F8"
        case "\u{F70C}": return "F9"
        case "\u{F70D}": return "F10"
        case "\u{F70E}": return "F11"
        case "\u{F70F}": return "F12"
        default:         return char.uppercased()
        }
    }

    // MARK: Carbon conversion

    var carbonModifiers: UInt32 {
        var c: UInt32 = 0
        if modifiers.contains(.command) { c |= UInt32(cmdKey) }
        if modifiers.contains(.shift)   { c |= UInt32(shiftKey) }
        if modifiers.contains(.option)  { c |= UInt32(optionKey) }
        if modifiers.contains(.control) { c |= UInt32(controlKey) }
        return c
    }
}

// MARK: - Manager

class HotkeyManager {
    private var hotKeyRef:      EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    var onActivate: (() -> Void)?

    func register(binding: HotkeyBinding = .default) {
        if eventHandlerRef == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                    eventKind:  OSType(kEventHotKeyPressed))
            let ptr = Unmanaged.passUnretained(self).toOpaque()
            InstallEventHandler(GetApplicationEventTarget(),
                                hotKeyEventHandler, 1, &spec, ptr, &eventHandlerRef)
        }

        if let ref = hotKeyRef { UnregisterEventHotKey(ref); hotKeyRef = nil }

        var hkID = EventHotKeyID()
        hkID.signature = 0x53534352  // 'SSCR'
        hkID.id = 1

        RegisterEventHotKey(UInt32(binding.keyCode), binding.carbonModifiers,
                            hkID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    deinit {
        if let ref = hotKeyRef      { UnregisterEventHotKey(ref) }
        if let ref = eventHandlerRef { RemoveEventHandler(ref) }
    }
}
