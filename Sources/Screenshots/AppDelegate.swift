import AppKit

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem:          NSStatusItem!
    private var captureMenuItem:     NSMenuItem!
    private var hotkeyManager:       HotkeyManager!
    private var overlayController:   OverlayWindowController?
    private var annotationController: AnnotationWindowController?
    private var preferencesController: HotkeyPreferencesWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusBar()
        setupHotkey()
    }

    // MARK: Status bar

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "camera.viewfinder",
                                   accessibilityDescription: "Screenshots")
        }

        let menu = NSMenu()

        captureMenuItem = NSMenuItem(title: captureMenuTitle(),
                                     action: #selector(startCapture),
                                     keyEquivalent: "")
        captureMenuItem.target = self
        menu.addItem(captureMenuItem)

        let hotkeyItem = NSMenuItem(title: "Change Hotkey…",
                                    action: #selector(changeHotkey),
                                    keyEquivalent: "")
        hotkeyItem.target = self
        menu.addItem(hotkeyItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        statusItem.menu = menu
    }

    private func captureMenuTitle() -> String {
        "Capture  \(HotkeyBinding.load().displayString)"
    }

    // MARK: Hotkey

    private func setupHotkey() {
        hotkeyManager = HotkeyManager()
        hotkeyManager.onActivate = { [weak self] in
            DispatchQueue.main.async { self?.startCapture() }
        }
        hotkeyManager.register(binding: HotkeyBinding.load())
    }

    @objc private func changeHotkey() {
        if let existing = preferencesController {
            existing.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let ctl = HotkeyPreferencesWindowController(current: HotkeyBinding.load())
        ctl.onSave = { [weak self] binding in
            self?.hotkeyManager.register(binding: binding)
            self?.captureMenuItem.title = self?.captureMenuTitle() ?? ""
            self?.preferencesController = nil
        }
        preferencesController = ctl
        ctl.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Capture

    @objc func startCapture() {
        guard overlayController == nil else { return }
        let controller = OverlayWindowController()
        overlayController = controller
        controller.onCapture = { [weak self] image in
            self?.overlayController = nil
            self?.showAnnotation(image: image)
        }
        controller.onCancel = { [weak self] in
            self?.overlayController = nil
        }
        controller.show()
    }

    private func showAnnotation(image: NSImage) {
        let controller = AnnotationWindowController(image: image)
        annotationController = controller
        controller.onClose = { [weak self] in
            self?.annotationController = nil
        }
        controller.showWindow(nil)
        if #available(macOS 14.0, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps: true) }
    }
}
