import AppKit
import Carbon.HIToolbox

// MARK: - Controller

class OverlayWindowController {
    private var windows: [OverlayWindow] = []
    var onCapture: ((NSImage) -> Void)?
    var onCancel: (() -> Void)?

    func show() {
        // CGImage is a CF type: no ObjC autorelease pool involvement.
        // Storing NSImage here was the crash source — AppKit silently
        // autoreleases NSImage during window drawing, then ARC frees the
        // NSImage when windows are dismissed, causing a double-free when
        // the run-loop pool drains.
        let captures: [(NSScreen, CGImage)] = NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let cg = CGDisplayCreateImage(id) else { return nil }
            return (screen, cg)
        }
        guard !captures.isEmpty else { return }

        for (screen, cgImage) in captures {
            let win = OverlayWindow(screen: screen, cgImage: cgImage)
            win.onSelect = { [weak self] screenRect in
                self?.handleSelection(screenRect: screenRect, cgImage: cgImage, on: screen)
            }
            win.onCancel = { [weak self] in
                self?.dismiss()
                self?.onCancel?()
            }
            windows.append(win)
            win.makeKeyAndOrderFront(nil)
        }
        if #available(macOS 14.0, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps: true) }
    }

    private func handleSelection(screenRect: NSRect, cgImage: CGImage, on screen: NSScreen) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.crop(cgImage: cgImage, to: screenRect, on: screen)
        }
    }

    private func crop(cgImage: CGImage, to screenRect: NSRect, on screen: NSScreen) {
        let scale     = screen.backingScaleFactor
        let origin    = screen.frame.origin
        let imgHeight = CGFloat(cgImage.height)

        let localX = (screenRect.origin.x - origin.x) * scale
        let localY = (screenRect.origin.y - origin.y) * scale
        let pixW   = screenRect.width  * scale
        let pixH   = screenRect.height * scale

        let cgRect = CGRect(x: localX,
                            y: imgHeight - (localY + pixH),
                            width: pixW,
                            height: pixH)
        guard let cropped = cgImage.cropping(to: cgRect) else { return }

        // Only create NSImage right here, handed off immediately to the
        // annotation view — no chance for AppKit to stash it in the pool.
        let result = NSImage(cgImage: cropped, size: screenRect.size)
        onCapture?(result)
    }

    func dismiss() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }
}

// MARK: - Window

class OverlayWindow: NSWindow {
    var onSelect: ((NSRect) -> Void)?
    var onCancel: (() -> Void)?

    init(screen: NSScreen, cgImage: CGImage) {
        let selView = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
        selView.cgScreenshot = cgImage

        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)

        level           = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        backgroundColor = .clear
        isOpaque        = false
        hasShadow       = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView     = selView

        selView.onSelect = { [weak self] localRect in
            guard let self = self else { return }
            let screenRect = self.convertToScreen(localRect)
            self.onSelect?(screenRect)
        }
        selView.onCancel = { [weak self] in self?.onCancel?() }
    }

    override var canBecomeKey: Bool  { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Selection View

class SelectionView: NSView {
    // CGImage — CF-managed, never touches ObjC autorelease pool
    var cgScreenshot: CGImage?
    var onSelect: ((NSRect) -> Void)?
    var onCancel: (() -> Void)?

    private var startPt: NSPoint?
    private var curPt:   NSPoint?

    override var isFlipped: Bool           { false }
    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Draw the full-screen capture.
        // Use NSImage.draw so AppKit handles the coordinate-system mapping
        // (CTM orientation varies between macOS versions / rendering paths).
        drawCGImage(cgScreenshot, in: bounds)

        // Dim overlay everywhere.
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.45).cgColor)
        ctx.fill(bounds)

        guard let a = startPt, let b = curPt else { return }
        let sel = makeRect(a, b)

        // Re-expose the undimmed capture inside the selection.
        ctx.saveGState()
        ctx.clip(to: sel)
        drawCGImage(cgScreenshot, in: bounds)
        ctx.restoreGState()

        // Border.
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.5)
        ctx.stroke(sel)

        // Corner handles.
        let hs: CGFloat = 6
        ctx.setFillColor(NSColor.white.cgColor)
        for p in [CGPoint(x: sel.minX, y: sel.minY), CGPoint(x: sel.maxX, y: sel.minY),
                  CGPoint(x: sel.minX, y: sel.maxY), CGPoint(x: sel.maxX, y: sel.maxY)] {
            ctx.fill(CGRect(x: p.x - hs/2, y: p.y - hs/2, width: hs, height: hs))
        }

        drawLabel("\(Int(sel.width)) × \(Int(sel.height))", near: sel)
    }

    private func drawCGImage(_ image: CGImage?, in rect: NSRect) {
        guard let image = image else { return }
        // Wrap in a temporary NSImage so AppKit handles y-axis orientation
        // correctly regardless of the current CTM setup.  This NSImage is
        // ephemeral (lives only for this draw call) so it cannot trigger the
        // cross-run-loop autorelease crash that the stored NSImage caused.
        NSImage(cgImage: image, size: rect.size).draw(in: rect)
    }

    private func drawLabel(_ text: String, near sel: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let sz  = str.size()
        let pad: CGFloat = 4
        var labelY = sel.minY - sz.height - pad * 2 - 2
        if labelY < 4 { labelY = sel.maxY + 4 }

        let bg = NSRect(x: sel.minX, y: labelY, width: sz.width + pad * 2, height: sz.height + pad * 2)
        NSColor.black.withAlphaComponent(0.65).setFill()
        NSBezierPath(roundedRect: bg, xRadius: 3, yRadius: 3).fill()
        str.draw(at: NSPoint(x: bg.minX + pad, y: bg.minY + pad))
    }

    override func mouseDown(with event: NSEvent) {
        startPt = convert(event.locationInWindow, from: nil)
        curPt   = startPt
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        curPt = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let a = startPt, let b = curPt else { return }
        defer { startPt = nil; curPt = nil; needsDisplay = true }
        let r = makeRect(a, b)
        guard r.width > 5 && r.height > 5 else { return }
        // Defer past the current event-processing call stack so the window
        // can be safely dismissed without tripping the autorelease pool.
        let captured = r
        DispatchQueue.main.async { [weak self] in self?.onSelect?(captured) }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) {
            DispatchQueue.main.async { [weak self] in self?.onCancel?() }
        }
    }

    private func makeRect(_ a: NSPoint, _ b: NSPoint) -> NSRect {
        NSRect(x: min(a.x, b.x), y: min(a.y, b.y),
               width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}
