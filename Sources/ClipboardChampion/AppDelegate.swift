import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var window: NSWindow?
    private var hotKeyManager: HotKeyManager!
    private var model: ClipboardViewModel!
    private var didStart = false
    private var localKeyMonitor: Any?

    func start() {
        guard !didStart else { return }
        didStart = true
        NSApp.setActivationPolicy(.accessory)
        model = ClipboardViewModel()
        configureStatusItem()
        hotKeyManager = HotKeyManager { [weak self] in
            DispatchQueue.main.async { self?.toggleWindow() }
        }
        hotKeyManager.register(keyCode: model.store.preferences.hotKeyCode, modifiers: model.store.preferences.hotKeyModifiers)
        installItemShortcutMonitor()
        if model.store.items.isEmpty { showWindow() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) { start() }

    func applicationWillTerminate(_ notification: Notification) {
        model.monitor.stop()
        hotKeyManager.unregister()
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "clipboard.fill", accessibilityDescription: "Clipboard Champion")
        statusItem.button?.image?.isTemplate = true

        let menu = NSMenu()
        let open = NSMenuItem(title: "Open Clipboard Champion", action: #selector(showWindowFromMenu), keyEquivalent: "v")
        open.keyEquivalentModifierMask = [.command, .shift]
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        let pause = NSMenuItem(title: "Pause monitoring", action: #selector(togglePause), keyEquivalent: "")
        pause.target = self
        menu.addItem(pause)
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.keyEquivalentModifierMask = [.command]
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Clipboard Champion", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
    }

    private func installItemShortcutMonitor() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.window?.isKeyWindow == true else { return event }

            if event.keyCode == 53 {
                self.hideWindow()
                return nil
            }
            if event.keyCode == 36 || event.keyCode == 76 {
                if let item = self.model.selectedItem ?? self.model.filteredItems.first {
                    self.model.copy(item, paste: true)
                    self.hideWindow()
                }
                return nil
            }
            if event.keyCode == 125 || event.keyCode == 126 {
                let items = self.model.filteredItems
                guard !items.isEmpty else { return nil }
                let current = self.model.selectedID.flatMap { id in items.firstIndex { $0.id == id } } ?? 0
                let next = event.keyCode == 125 ? min(current + 1, items.count - 1) : max(current - 1, 0)
                self.model.selectedID = items[next].id
                return nil
            }
            guard event.modifierFlags.contains(.command),
                  !event.modifierFlags.contains(.shift),
                  !event.modifierFlags.contains(.option),
                  !event.modifierFlags.contains(.control),
                  let value = event.charactersIgnoringModifiers,
                  let number = Int(value), number >= 1, number <= 9 else { return event }
            let visibleItems = self.model.filteredItems
            let index = number - 1
            guard index < visibleItems.count else { return event }
            self.model.copy(visibleItems[index], paste: true)
            self.hideWindow()
            return nil
        }
    }

    private func updateShortcut(keyCode: UInt32, modifiers: UInt32) {
        model.store.preferences.hotKeyCode = keyCode
        model.store.preferences.hotKeyModifiers = modifiers
        hotKeyManager.register(keyCode: keyCode, modifiers: modifiers)
    }

    @objc private func showWindowFromMenu() { showWindow() }

    @objc private func togglePause(_ sender: NSMenuItem) {
        sender.state = sender.state == .on ? .off : .on
        model.monitor.setPaused(sender.state == .on)
        sender.title = sender.state == .on ? "Resume monitoring" : "Pause monitoring"
    }

    @objc private func showSettings() {
        showWindow()
        model.isSettingsPresented = true
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func toggleWindow() {
        if window?.isVisible == true { hideWindow() } else { showWindow() }
    }

    private func hideWindow() {
        window?.orderOut(nil)
    }

    private func showWindow() {
        if window == nil {
            let content = ClipboardView(model: model,
                                        onShortcutChanged: { [weak self] keyCode, modifiers in
                                            self?.updateShortcut(keyCode: keyCode, modifiers: modifiers)
                                        },
                                        onPaste: { [weak self] in self?.hideWindow() })
            let host = NSHostingController(rootView: content)
            let newWindow = NSWindow(contentViewController: host)
            newWindow.title = "Clipboard Champion"
            newWindow.styleMask = [.titled, .closable, .resizable, .utilityWindow]
            newWindow.titleVisibility = .hidden
            newWindow.titlebarAppearsTransparent = true
            newWindow.isMovableByWindowBackground = true
            newWindow.level = .floating
            newWindow.setContentSize(NSSize(width: 760, height: 520))
            newWindow.center()
            newWindow.isReleasedWhenClosed = false
            window = newWindow
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
