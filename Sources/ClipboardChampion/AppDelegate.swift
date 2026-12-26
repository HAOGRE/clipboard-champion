import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var window: NSWindow?
    private var hotKeyManager: HotKeyManager!
    private var model: ClipboardViewModel!
    private var didStart = false

    func start() {
        guard !didStart else { return }
        didStart = true
        NSApp.setActivationPolicy(.accessory)
        model = ClipboardViewModel()
        configureStatusItem()
        hotKeyManager = HotKeyManager { [weak self] in
            DispatchQueue.main.async { self?.toggleWindow() }
        }
        hotKeyManager.register()
        if model.store.items.isEmpty { showWindow() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) { start() }

    func applicationWillTerminate(_ notification: Notification) {
        model.monitor.stop()
        hotKeyManager.unregister()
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
        if window?.isVisible == true { window?.orderOut(nil) } else { showWindow() }
    }

    private func showWindow() {
        if window == nil {
            let content = ClipboardView(model: model)
            let host = NSHostingController(rootView: content)
            let newWindow = NSWindow(contentViewController: host)
            newWindow.title = "Clipboard Champion"
            newWindow.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            newWindow.setContentSize(NSSize(width: 1120, height: 730))
            newWindow.center()
            newWindow.isReleasedWhenClosed = false
            window = newWindow
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
