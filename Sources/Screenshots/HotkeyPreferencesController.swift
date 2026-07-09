import AppKit

// MARK: - Recorder View

class HotkeyRecorderView: NSView {
    var binding: HotkeyBinding = .default { didSet { needsDisplay = true } }
    var onRecord: ((HotkeyBinding) -> Void)?

    private var isRecording = false

    // Pure-modifier key codes — pressing only these should not commit a binding
    private static let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let r    = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8)

        if isRecording {
            NSColor.controlAccentColor.withAlphaComponent(0.1).setFill()
        } else {
            NSColor.controlBackgroundColor.setFill()
        }
        path.fill()

        path.lineWidth = 1.5
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.stroke()

        let text  = isRecording ? "Press hotkey…" : binding.displayString
        let color = isRecording ? NSColor.controlAccentColor : NSColor.labelColor
        let attrs: [NSAttributedString.Key: Any] = [
            .font:            NSFont.systemFont(ofSize: 15, weight: .semibold),
            .foregroundColor: color,
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let sz  = str.size()
        str.draw(at: NSPoint(x: (bounds.width  - sz.width)  / 2,
                             y: (bounds.height - sz.height) / 2))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isRecording = true
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { super.keyDown(with: event); return }
        guard !Self.modifierKeyCodes.contains(event.keyCode) else { return }

        let relevant: NSEvent.ModifierFlags = [.command, .shift, .option, .control]
        let mods = event.modifierFlags.intersection(relevant)
        guard !mods.isEmpty else { return }

        guard let ch = event.charactersIgnoringModifiers,
              !ch.isEmpty, ch != "\u{0}" else { return }

        let new = HotkeyBinding(keyCode: event.keyCode, modifiers: mods, char: ch)
        binding    = new
        isRecording = false
        onRecord?(new)
    }

    override func resignFirstResponder() -> Bool {
        if isRecording { isRecording = false; needsDisplay = true }
        return super.resignFirstResponder()
    }
}

// MARK: - Preferences Window

class HotkeyPreferencesWindowController: NSWindowController {
    private var pending:      HotkeyBinding
    private var recorderView: HotkeyRecorderView!
    var onSave: ((HotkeyBinding) -> Void)?

    init(current: HotkeyBinding) {
        pending = current

        let win = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 148),
            styleMask:   [.titled, .closable],
            backing:     .buffered,
            defer:       false
        )
        win.title = "Global Hotkey"
        super.init(window: win)

        let content = win.contentView!

        let hint = NSTextField(labelWithString: "Click the field, then press a key combination:")
        hint.frame      = NSRect(x: 20, y: 102, width: 320, height: 18)
        hint.textColor  = .secondaryLabelColor
        hint.font       = .systemFont(ofSize: 12)
        content.addSubview(hint)

        let rv = HotkeyRecorderView(frame: NSRect(x: 20, y: 56, width: 320, height: 38))
        rv.binding  = current
        rv.onRecord = { [weak self] b in self?.pending = b }
        recorderView = rv
        content.addSubview(rv)

        let saveBtn = NSButton(title: "Save", target: self, action: #selector(save))
        saveBtn.bezelStyle    = .rounded
        saveBtn.keyEquivalent = "\r"
        saveBtn.frame         = NSRect(x: 272, y: 14, width: 68, height: 28)
        content.addSubview(saveBtn)

        let cancelBtn = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancelBtn.bezelStyle    = .rounded
        cancelBtn.keyEquivalent = "\u{1b}"
        cancelBtn.frame         = NSRect(x: 190, y: 14, width: 76, height: 28)
        content.addSubview(cancelBtn)

        let resetBtn = NSButton(title: "Reset to Default", target: self, action: #selector(resetToDefault))
        resetBtn.bezelStyle = .rounded
        resetBtn.frame      = NSRect(x: 20, y: 14, width: 140, height: 28)
        content.addSubview(resetBtn)

        win.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func save() {
        pending.save()
        onSave?(pending)
        close()
    }

    @objc private func cancel() { close() }

    @objc private func resetToDefault() {
        pending          = .default
        recorderView.binding = .default
    }
}
