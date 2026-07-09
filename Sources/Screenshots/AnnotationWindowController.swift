import AppKit
import UniformTypeIdentifiers

// MARK: - Shape Kind

enum ShapeKind: Int {
    case borderRect = 1
    case filledRect = 2
    case arrow      = 3
    case line       = 4
}

// MARK: - Window Controller

class AnnotationWindowController: NSWindowController, NSWindowDelegate {
    var onClose: (() -> Void)?
    private var annotationView: AnnotationView!

    init(image: NSImage) {
        let screen       = NSScreen.main ?? NSScreen.screens[0]
        let maxSize      = NSSize(width:  screen.visibleFrame.width  * 0.88,
                                  height: screen.visibleFrame.height * 0.88)
        let displaySize  = image.size.fitted(in: maxSize, minimum: NSSize(width: 300, height: 200))

        let av = AnnotationView(frame: NSRect(origin: .zero, size: displaySize))
        av.image = image
        annotationView = av

        let toolbar = AnnotationToolbar(frame: NSRect(x: 0, y: 0, width: displaySize.width, height: 44))
        toolbar.onColorChange = { [weak av] color in av?.strokeColor = color }
        toolbar.onWidthChange = { [weak av] w in av?.strokeWidth = w }
        toolbar.onShapeChange = { [weak av] shape in av?.currentShape = shape }

        av.strokeColor   = toolbar.currentColor
        av.onShapeChange = { [weak toolbar] shape in toolbar?.selectShape(shape) }

        let container = NSView(frame: NSRect(origin: .zero, size: NSSize(width: displaySize.width,
                                                                          height: displaySize.height + 44)))
        toolbar.frame = NSRect(x: 0, y: displaySize.height, width: displaySize.width, height: 44)
        av.frame      = NSRect(origin: .zero, size: displaySize)
        container.addSubview(av)
        container.addSubview(toolbar)

        let windowSize = container.frame.size
        let win = NSWindow(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Screenshot — ⌘C copy  ⌘S save  ⌘Z undo  Esc close  1/2/3/4 shape"
        win.contentView = container
        win.center()
        win.isMovableByWindowBackground = false

        container.wantsLayer = true
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor

        super.init(window: win)
        win.delegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}

// MARK: - Toolbar

class AnnotationToolbar: NSView {
    var onColorChange: ((NSColor) -> Void)?
    var onWidthChange: ((CGFloat) -> Void)?
    var onShapeChange: ((ShapeKind) -> Void)?

    private let colors: [(NSColor, String)] = [
        (.systemRed,    "Red"),
        (.systemOrange, "Orange"),
        (.systemYellow, "Yellow"),
        (.systemGreen,  "Green"),
        (.systemBlue,   "Blue"),
        (.white,        "White"),
        (.black,        "Black"),
    ]
    private let widths: [CGFloat] = [1.5, 2.5, 4.0]
    private let shapes: [(ShapeKind, String)] = [
        (.borderRect, "1 — Rectangle (border)"),
        (.filledRect, "2 — Rectangle (filled)"),
        (.arrow,      "3 — Arrow"),
        (.line,       "4 — Line"),
    ]

    private var selectedColorIndex: Int
    private var selectedWidthIndex = 1
    private var selectedShapeIndex = 0

    private var colorButtons: [NSButton] = []
    private var widthButtons: [NSButton] = []
    private var shapeButtons: [NSButton] = []

    var currentColor: NSColor { colors[selectedColorIndex].0 }

    override init(frame: NSRect) {
        let saved = UserDefaults.standard.integer(forKey: "screenshotsLastColorIndex")
        selectedColorIndex = max(0, min(saved, 6))
        super.init(frame: frame)
        setupViews()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func setupViews() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.15, alpha: 1).cgColor

        var x: CGFloat = 8
        let y: CGFloat = 8
        let size: CGFloat = 28

        for (i, (color, name)) in colors.enumerated() {
            let btn = makeColorButton(color: color, name: name, tag: i)
            btn.frame = NSRect(x: x, y: y, width: size, height: size)
            addSubview(btn)
            colorButtons.append(btn)
            x += size + 4
        }

        x += 8
        addSubview(makeSeparator(at: x)); x += 9

        for (i, w) in widths.enumerated() {
            let btn = makeWidthButton(width: w, tag: i)
            btn.frame = NSRect(x: x, y: y, width: size + 8, height: size)
            addSubview(btn)
            widthButtons.append(btn)
            x += size + 12
        }

        x += 4
        addSubview(makeSeparator(at: x)); x += 9

        for (i, (kind, label)) in shapes.enumerated() {
            let btn = makeShapeButton(kind: kind, label: label, tag: i)
            btn.frame = NSRect(x: x, y: y, width: size + 8, height: size)
            addSubview(btn)
            shapeButtons.append(btn)
            x += size + 12
        }

        updateSelectionHighlight()
    }

    private func makeSeparator(at x: CGFloat) -> NSView {
        let sep = NSView(frame: NSRect(x: x, y: 4, width: 1, height: 36))
        sep.wantsLayer = true
        sep.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.2).cgColor
        return sep
    }

    private func makeColorButton(color: NSColor, name: String, tag: Int) -> NSButton {
        let btn = NSButton(frame: .zero)
        btn.bezelStyle = .regularSquare
        btn.isBordered = false
        btn.tag = tag
        btn.toolTip = name
        btn.target = self
        btn.action = #selector(colorTapped(_:))

        let size: CGFloat = 20
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            NSColor.white.withAlphaComponent(0.4).setStroke()
            let path = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            path.lineWidth = 1
            path.stroke()
            return true
        }
        btn.image = img
        btn.imageScaling = .scaleNone
        return btn
    }

    private func makeWidthButton(width: CGFloat, tag: Int) -> NSButton {
        let btn = NSButton(frame: .zero)
        btn.bezelStyle = .regularSquare
        btn.isBordered = false
        btn.tag = tag
        btn.toolTip = "\(Int(width))pt"
        btn.target = self
        btn.action = #selector(widthTapped(_:))

        let bSize = NSSize(width: 36, height: 28)
        let img = NSImage(size: bSize, flipped: false) { rect in
            NSColor.white.setStroke()
            let path = NSBezierPath()
            path.lineWidth = width
            let midY = rect.midY
            path.move(to: NSPoint(x: 4, y: midY))
            path.line(to: NSPoint(x: rect.width - 4, y: midY))
            path.stroke()
            return true
        }
        btn.image = img
        btn.imageScaling = .scaleNone
        return btn
    }

    private func makeShapeButton(kind: ShapeKind, label: String, tag: Int) -> NSButton {
        let btn = NSButton(frame: .zero)
        btn.bezelStyle = .regularSquare
        btn.isBordered = false
        btn.tag = tag
        btn.toolTip = label
        btn.target = self
        btn.action = #selector(shapeTapped(_:))

        let bSize = NSSize(width: 36, height: 28)
        let img = NSImage(size: bSize, flipped: false) { rect in
            NSColor.white.setStroke()
            NSColor.white.setFill()
            switch kind {
            case .borderRect:
                let r = NSRect(x: 4, y: 6, width: 28, height: 16)
                let path = NSBezierPath(rect: r)
                path.lineWidth = 2
                path.stroke()
            case .filledRect:
                NSBezierPath(rect: NSRect(x: 4, y: 6, width: 28, height: 16)).fill()
            case .arrow:
                let midY = rect.midY
                let line = NSBezierPath()
                line.lineWidth = 2
                line.move(to: NSPoint(x: 4, y: midY))
                line.line(to: NSPoint(x: 24, y: midY))
                line.stroke()
                let head = NSBezierPath()
                head.move(to: NSPoint(x: 33, y: midY))
                head.line(to: NSPoint(x: 22, y: midY - 6))
                head.line(to: NSPoint(x: 22, y: midY + 6))
                head.close()
                head.fill()
            case .line:
                let path = NSBezierPath()
                path.lineWidth = 2
                path.move(to: NSPoint(x: 4, y: rect.maxY - 6))
                path.line(to: NSPoint(x: rect.width - 4, y: 6))
                path.stroke()
            }
            return true
        }
        btn.image = img
        btn.imageScaling = .scaleNone
        return btn
    }

    @objc private func colorTapped(_ sender: NSButton) {
        selectedColorIndex = sender.tag
        updateSelectionHighlight()
        UserDefaults.standard.set(selectedColorIndex, forKey: "screenshotsLastColorIndex")
        onColorChange?(colors[sender.tag].0)
    }

    @objc private func widthTapped(_ sender: NSButton) {
        selectedWidthIndex = sender.tag
        updateSelectionHighlight()
        onWidthChange?(widths[sender.tag])
    }

    @objc private func shapeTapped(_ sender: NSButton) {
        selectedShapeIndex = sender.tag
        updateSelectionHighlight()
        onShapeChange?(shapes[sender.tag].0)
    }

    func selectShape(_ shape: ShapeKind) {
        guard let idx = shapes.firstIndex(where: { $0.0 == shape }) else { return }
        selectedShapeIndex = idx
        updateSelectionHighlight()
    }

    private func updateSelectionHighlight() {
        for (i, btn) in colorButtons.enumerated() {
            btn.wantsLayer = true
            btn.layer?.borderWidth  = i == selectedColorIndex ? 2 : 0
            btn.layer?.borderColor  = NSColor.white.cgColor
            btn.layer?.cornerRadius = 14
        }
        for (i, btn) in widthButtons.enumerated() {
            btn.wantsLayer = true
            btn.layer?.borderWidth  = i == selectedWidthIndex ? 1.5 : 0
            btn.layer?.borderColor  = NSColor.white.withAlphaComponent(0.7).cgColor
            btn.layer?.cornerRadius = 4
        }
        for (i, btn) in shapeButtons.enumerated() {
            btn.wantsLayer = true
            btn.layer?.borderWidth  = i == selectedShapeIndex ? 1.5 : 0
            btn.layer?.borderColor  = NSColor.white.withAlphaComponent(0.7).cgColor
            btn.layer?.cornerRadius = 4
        }
    }
}

// MARK: - Annotation View

class AnnotationView: NSView {
    var image: NSImage?
    var strokeColor: NSColor = .systemRed
    var strokeWidth: CGFloat = 2.5
    var currentShape: ShapeKind = .borderRect
    var onShapeChange: ((ShapeKind) -> Void)?

    private struct Shape {
        var kind: ShapeKind
        var start: NSPoint
        var end: NSPoint
        var color: NSColor
        var width: CGFloat
    }
    private var committed: [Shape] = []
    private var selectedIndex: Int? = nil
    private var dragStart: NSPoint?
    private var dragCurrent: NSPoint?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func draw(_ dirtyRect: NSRect) {
        image?.draw(in: bounds)
        for (i, s) in committed.enumerated() {
            drawShape(s)
            if i == selectedIndex { drawSelectionIndicator(for: s) }
        }
        if let a = dragStart, let b = dragCurrent {
            drawShape(Shape(kind: currentShape, start: a, end: b, color: strokeColor, width: strokeWidth))
        }
    }

    private func drawShape(_ s: Shape) {
        switch s.kind {
        case .borderRect:
            s.color.setStroke()
            let path = NSBezierPath(rect: makeRect(s.start, s.end))
            path.lineWidth = s.width
            path.stroke()
        case .filledRect:
            s.color.setFill()
            NSBezierPath(rect: makeRect(s.start, s.end)).fill()
        case .arrow:
            drawArrow(from: s.start, to: s.end, color: s.color, width: s.width)
        case .line:
            s.color.setStroke()
            let path = NSBezierPath()
            path.lineWidth = s.width
            path.move(to: s.start)
            path.line(to: s.end)
            path.stroke()
        }
    }

    private func drawSelectionIndicator(for s: Shape) {
        let pad: CGFloat = 5
        let r = shapeBounds(s).insetBy(dx: -pad, dy: -pad)

        let path = NSBezierPath(rect: r)
        path.lineWidth = 1.5
        path.setLineDash([5, 3], count: 2, phase: 0)
        NSColor.systemBlue.withAlphaComponent(0.85).setStroke()
        path.stroke()

        let hs: CGFloat = 5
        NSColor.systemBlue.setFill()
        for corner in [NSPoint(x: r.minX, y: r.minY), NSPoint(x: r.maxX, y: r.minY),
                       NSPoint(x: r.minX, y: r.maxY), NSPoint(x: r.maxX, y: r.maxY)] {
            NSBezierPath(rect: NSRect(x: corner.x - hs/2, y: corner.y - hs/2,
                                     width: hs, height: hs)).fill()
        }
    }

    private func shapeBounds(_ s: Shape) -> NSRect {
        switch s.kind {
        case .borderRect, .filledRect:
            return makeRect(s.start, s.end)
        case .arrow, .line:
            return NSRect(x: min(s.start.x, s.end.x), y: min(s.start.y, s.end.y),
                          width: abs(s.start.x - s.end.x), height: abs(s.start.y - s.end.y))
        }
    }

    private func drawArrow(from start: NSPoint, to end: NSPoint, color: NSColor, width: CGFloat) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = sqrt(dx * dx + dy * dy)
        guard length > 4 else { return }

        let headLength: CGFloat = max(16, width * 5)
        let headWidth:  CGFloat = headLength * 0.55
        let ux = dx / length
        let uy = dy / length
        let px = -uy
        let py =  ux

        color.setStroke()
        color.setFill()

        let bodyEnd = NSPoint(x: end.x - ux * headLength * 0.65,
                              y: end.y - uy * headLength * 0.65)
        let line = NSBezierPath()
        line.lineWidth = width
        line.move(to: start)
        line.line(to: bodyEnd)
        line.stroke()

        let base1 = NSPoint(x: end.x - ux * headLength + px * headWidth * 0.5,
                            y: end.y - uy * headLength + py * headWidth * 0.5)
        let base2 = NSPoint(x: end.x - ux * headLength - px * headWidth * 0.5,
                            y: end.y - uy * headLength - py * headWidth * 0.5)
        let head = NSBezierPath()
        head.move(to: end)
        head.line(to: base1)
        head.line(to: base2)
        head.close()
        head.fill()
    }

    // MARK: Hit testing

    private func hitTest(point: NSPoint, shape: Shape) -> Bool {
        let tol: CGFloat = 8
        switch shape.kind {
        case .borderRect:
            let r = makeRect(shape.start, shape.end)
            let outer = r.insetBy(dx: -tol, dy: -tol)
            let innerW = max(0, r.width  - tol * 2)
            let innerH = max(0, r.height - tol * 2)
            let inner  = NSRect(x: r.midX - innerW / 2, y: r.midY - innerH / 2,
                                width: innerW, height: innerH)
            return outer.contains(point) && !inner.contains(point)
        case .filledRect:
            return makeRect(shape.start, shape.end).insetBy(dx: -tol, dy: -tol).contains(point)
        case .arrow, .line:
            return pointToSegmentDistance(point, shape.start, shape.end) < tol
        }
    }

    private func pointToSegmentDistance(_ p: NSPoint, _ a: NSPoint, _ b: NSPoint) -> CGFloat {
        let dx = b.x - a.x; let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        guard lenSq > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)

        // Check topmost shape first
        for i in (0..<committed.count).reversed() {
            if hitTest(point: pt, shape: committed[i]) {
                selectedIndex = i
                needsDisplay = true
                return
            }
        }

        // Missed all shapes — deselect and start a new annotation
        selectedIndex = nil
        dragStart   = pt
        dragCurrent = pt
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        var pt = convert(event.locationInWindow, from: nil)
        if event.modifierFlags.contains(.shift), currentShape == .arrow || currentShape == .line {
            let dx = abs(pt.x - start.x)
            let dy = abs(pt.y - start.y)
            if dx >= dy { pt.y = start.y } else { pt.x = start.x }
        }
        dragCurrent = pt
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragStart = nil; dragCurrent = nil; needsDisplay = true }
        guard let a = dragStart, let b = dragCurrent else { return }
        guard isLargeEnough(from: a, to: b) else { return }
        committed.append(Shape(kind: currentShape, start: a, end: b,
                               color: strokeColor, width: strokeWidth))
    }

    private func isLargeEnough(from a: NSPoint, to b: NSPoint) -> Bool {
        switch currentShape {
        case .borderRect, .filledRect:
            let r = makeRect(a, b)
            return r.width > 3 && r.height > 3
        case .arrow, .line:
            let dx = b.x - a.x
            let dy = b.y - a.y
            return sqrt(dx * dx + dy * dy) > 5
        }
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            window?.close()
            return
        }
        if event.modifierFlags.contains(.command) {
            switch event.keyCode {
            case 8: copyToClipboard(); return  // Cmd+C
            case 1: saveToFile();      return  // Cmd+S
            case 6:                            // Cmd+Z
                if !committed.isEmpty {
                    let last = committed.count - 1
                    committed.removeLast()
                    if selectedIndex == last { selectedIndex = nil }
                    needsDisplay = true
                }
                return
            default: break
            }
        }
        // Delete / Backspace — remove selected shape
        if event.keyCode == 51 || event.keyCode == 117 {
            if let idx = selectedIndex {
                committed.remove(at: idx)
                selectedIndex = nil
                needsDisplay = true
                return
            }
        }
        switch event.characters {
        case "1": switchShape(.borderRect); return
        case "2": switchShape(.filledRect); return
        case "3": switchShape(.arrow);      return
        case "4": switchShape(.line);       return
        default:  break
        }
        super.keyDown(with: event)
    }

    private func switchShape(_ shape: ShapeKind) {
        currentShape = shape
        onShapeChange?(shape)
    }

    func copyToClipboard() {
        guard let rendered = render() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([rendered])
        window?.close()
    }

    func saveToFile() {
        guard let rendered = render() else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.png]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = defaultScreenshotName()

        guard panel.runModal() == .OK, let url = panel.url else { return }

        guard let tiff   = rendered.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png    = bitmap.representation(using: .png, properties: [:]) else { return }

        try? png.write(to: url)
        window?.close()
    }

    private func defaultScreenshotName() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Screenshot \(f.string(from: Date()))"
    }

    private func render() -> NSImage? {
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep)
        let out = NSImage(size: bounds.size)
        out.addRepresentation(rep)
        return out
    }

    private func makeRect(_ a: NSPoint, _ b: NSPoint) -> NSRect {
        NSRect(x: min(a.x, b.x), y: min(a.y, b.y),
               width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

// MARK: - NSSize helper

private extension NSSize {
    func fitted(in max: NSSize, minimum: NSSize) -> NSSize {
        let wRatio    = max.width  / width
        let hRatio    = max.height / height
        let downScale = Swift.min(wRatio, hRatio, 1.0)

        let wMinRatio = minimum.width  / width
        let hMinRatio = minimum.height / height
        let upScale   = Swift.max(wMinRatio, hMinRatio)

        // Cap upScale so we never exceed the max bounds.
        let maxAllowed = Swift.min(wRatio, hRatio)
        let scale      = Swift.min(Swift.max(downScale, upScale), maxAllowed)

        return NSSize(width: width * scale, height: height * scale)
    }
}
