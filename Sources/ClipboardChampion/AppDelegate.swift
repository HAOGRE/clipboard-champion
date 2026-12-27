import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var panel: FloatingPanel?
    private var settingsWindow: NSWindow?
    private var hotKeyManager: HotKeyManager!
    private var model: ClipboardViewModel!
    private let pasteCoordinator = PasteCoordinator()
    private var didStart = false
    private var localKeyMonitor: Any?
    private var previewWidthCancellable: AnyCancellable?

    private weak var statusCountMenuItem: NSMenuItem?
    private weak var stackMenuItem: NSMenuItem?
    private weak var pauseMenuItem: NSMenuItem?

    func start() {
        guard !didStart else { return }
        didStart = true
        NSApp.setActivationPolicy(.accessory)

        model = ClipboardViewModel()
        model.onRequestPaste = { [weak self] in
            guard let self else { return false }
            return self.pasteCoordinator.performPaste {
                self.hidePanelImmediately()
            }
        }
        model.onRequestHide = { [weak self] in
            self?.hidePanel()
        }
        model.onOpenAccessibilitySettings = { [weak self] in
            self?.pasteCoordinator.requestAccessibilityPermissionPrompt()
            self?.pasteCoordinator.openAccessibilitySettings()
        }

        previewWidthCancellable = model.$isPreviewExpanded
            .removeDuplicates()
            .sink { [weak self] expanded in
                self?.panel?.setPanelWidth(expanded ? 900 : 560, animated: true)
            }

        configureStatusItem()
        hotKeyManager = HotKeyManager { [weak self] in
            DispatchQueue.main.async { self?.togglePanel() }
        }
        hotKeyManager.register(
            keyCode: model.store.preferences.hotKeyCode,
            modifiers: model.store.preferences.hotKeyModifiers
        )
        installKeyboardMonitor()

        if Bundle.main.bundlePath.hasSuffix(".app") && !pasteCoordinator.hasAccessibilityPermission() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.pasteCoordinator.requestAccessibilityPermissionPrompt()
            }
        }

        if model.store.items.isEmpty {
            showPanel()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.monitor.stop()
        model.store.flushSync()
        hotKeyManager.unregister()
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
        }
    }

    // MARK: - Menu Bar

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "clipboard.fill", accessibilityDescription: "Clipboard Champion")
        statusItem.button?.image?.isTemplate = true

        let menu = NSMenu()
        menu.delegate = self

        let openItem = NSMenuItem(title: "Open Clipboard Champion", action: #selector(showPanelFromMenu), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let countItem = NSMenuItem(title: "0 clips stored", action: nil, keyEquivalent: "")
        countItem.isEnabled = false
        menu.addItem(countItem)
        statusCountMenuItem = countItem

        let stackItem = NSMenuItem(title: "Paste Next from Stack", action: #selector(pasteNextFromStack), keyEquivalent: "")
        stackItem.target = self
        stackItem.isHidden = true
        menu.addItem(stackItem)
        stackMenuItem = stackItem

        menu.addItem(.separator())

        let pauseItem = NSMenuItem(title: "Pause Monitoring", action: #selector(togglePause), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(pauseItem)
        pauseMenuItem = pauseItem

        let clearUnpinned = NSMenuItem(title: "Clear Unpinned History", action: #selector(clearUnpinned), keyEquivalent: "")
        clearUnpinned.target = self
        menu.addItem(clearUnpinned)

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.keyEquivalentModifierMask = [.command]
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Clipboard Champion", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    // MARK: - Keyboard-First Monitor

    private func installKeyboardMonitor() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel?.isKeyWindow == true else { return event }

            // Never intercept keystrokes while macOS IME (e.g. Chinese Pinyin) is composing marked text.
            if let textView = self.panel?.firstResponder as? NSTextView, textView.hasMarkedText() {
                return event
            }

            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let keyCode = event.keyCode
            let chars = event.charactersIgnoringModifiers?.lowercased()

            // Allow natural typing/Return/Tab/Arrows while editing Note or #tag annotations;
            // Escape returns focus back to the search bar instead of closing the whole panel.
            if self.model.isEditingAnnotation {
                if keyCode == 53 {
                    self.model.requestExitAnnotationEditing()
                    return nil
                }
                return event
            }

            // Action Palette modal routing
            if self.model.isActionPalettePresented {
                switch keyCode {
                case 53: // Escape
                    self.model.closeActionPalette()
                    return nil
                case 125: // Down
                    self.model.moveActionSelection(delta: 1)
                    return nil
                case 126: // Up
                    self.model.moveActionSelection(delta: -1)
                    return nil
                case 36, 76: // Return / Enter
                    let actions = self.model.availableActions
                    if actions.indices.contains(self.model.actionSelectedIndex) {
                        self.model.executeAction(actions[self.model.actionSelectedIndex])
                    }
                    return nil
                default:
                    return event
                }
            }

            // Global panel navigation
            if keyCode == 53 { // Escape: clear search first, then dismiss
                if !self.model.searchText.isEmpty {
                    self.model.searchText = ""
                } else {
                    self.hidePanel()
                }
                return nil
            }

            if keyCode == 49 && flags.isEmpty && self.model.searchText.isEmpty { // Space toggles Quick Look when search is empty
                self.model.togglePreview()
                return nil
            }

            if keyCode == 48 { // Tab / Shift-Tab cycles filter scopes
                self.model.cycleScope(forward: !flags.contains(.shift))
                return nil
            }

            if keyCode == 125 { // Down arrow
                self.model.moveSelection(delta: 1)
                return nil
            }

            if keyCode == 126 { // Up arrow
                self.model.moveSelection(delta: -1)
                return nil
            }

            if keyCode == 36 || keyCode == 76 { // Return / Shift+Return
                if let item = self.model.selectedItem {
                    self.model.copy(
                        item,
                        paste: true,
                        plainText: flags.contains(.shift),
                        dismissAfter: true
                    )
                }
                return nil
            }

            // Command shortcuts
            if flags == .command {
                if chars == "c" {
                    // Only intercept ⌘C to copy selected clip when the search field has no text selection.
                    let hasSelectedText = (self.panel?.firstResponder as? NSTextView).map { $0.selectedRange().length > 0 } ?? false
                    if !hasSelectedText, let item = self.model.selectedItem {
                        self.model.copy(item, paste: false, plainText: false, dismissAfter: false)
                        return nil
                    }
                    return event
                }
                if chars == "y" {
                    self.model.togglePreview()
                    return nil
                }
                if chars == "k" {
                    self.model.toggleActionPalette()
                    return nil
                }
                if chars == "p" {
                    if let item = self.model.selectedItem { self.model.togglePin(item) }
                    return nil
                }
                if chars == "e" {
                    self.model.requestEditNote()
                    return nil
                }
                if chars == "o" {
                    if let item = self.model.selectedItem { self.model.openOrReveal(item) }
                    return nil
                }
                if chars == "," {
                    self.showSettings()
                    return nil
                }
                if keyCode == 51 || keyCode == 117 { // ⌘⌫ / Forward Delete
                    self.model.deleteSelected()
                    return nil
                }
                if let chars, let num = Int(chars), (1...9).contains(num) {
                    let items = self.model.filteredItems
                    let idx = num - 1
                    if items.indices.contains(idx) {
                        self.model.copy(
                            items[idx],
                            paste: true,
                            dismissAfter: true
                        )
                    }
                    return nil
                }
            }

            // Paste Stack shortcuts: ⌃S to enqueue, ⌃⇧S to pop & paste next
            if flags == .control && chars == "s" {
                if let item = self.model.selectedItem {
                    self.model.pushToStack(item)
                }
                return nil
            }
            if flags == [.control, .shift] && chars == "s" {
                self.model.popAndPasteNextFromStack()
                return nil
            }

            return event
        }
    }

    // MARK: - Panel & Settings Windows

    private func ensurePanel() -> FloatingPanel {
        if let panel { return panel }
        let rootView = ClipboardView(
            model: model,
            onOpenSettings: { [weak self] in self?.showSettings() },
            onDismiss: { [weak self] in self?.hidePanel() }
        )
        let newPanel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
            rootView: rootView
        )
        newPanel.onResignKey = { [weak self] in
            guard let self else { return }
            self.hidePanel()
        }
        panel = newPanel
        return newPanel
    }

    private func togglePanel() {
        if panel?.isVisible == true {
            hidePanel()
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        pasteCoordinator.captureTargetApplication()
        model.prepareForPresentation()
        let activePanel = ensurePanel()
        activePanel.suppressAutoDismiss = (settingsWindow?.isVisible == true)
        activePanel.setPanelWidth(560, animated: false)
        activePanel.showOnActiveScreen()
    }

    private func hidePanel() {
        model.closeActionPalette()
        panel?.dismissPanel(animated: true)
    }

    private func hidePanelImmediately() {
        model.closeActionPalette()
        panel?.dismissPanel(animated: false)
    }

    private func updateShortcut(keyCode: UInt32, modifiers: UInt32) {
        model.store.preferences.hotKeyCode = keyCode
        model.store.preferences.hotKeyModifiers = modifiers
        hotKeyManager.register(keyCode: keyCode, modifiers: modifiers)
    }

    @objc private func showPanelFromMenu() {
        showPanel()
    }

    @objc private func pasteNextFromStack() {
        model.popAndPasteNextFromStack()
    }

    @objc private func togglePause(_ sender: NSMenuItem) {
        let next = !model.monitor.isPaused
        model.monitor.setPaused(next)
        sender.state = next ? .on : .off
        sender.title = next ? "Resume Monitoring" : "Pause Monitoring"
    }

    @objc private func clearUnpinned() {
        model.store.clearUnpinned()
    }

    @objc private func showSettings() {
        panel?.suppressAutoDismiss = true
        if settingsWindow == nil {
            let settingsView = SettingsWindowView(
                store: model.store,
                onShortcutChanged: { [weak self] keyCode, modifiers in
                    self?.updateShortcut(keyCode: keyCode, modifiers: modifiers)
                },
                onRecordingShortcutChanged: { [weak self] recording in
                    guard let self else { return }
                    if recording {
                        self.hotKeyManager.unregister()
                    } else {
                        self.hotKeyManager.register(
                            keyCode: self.model.store.preferences.hotKeyCode,
                            modifiers: self.model.store.preferences.hotKeyModifiers
                        )
                    }
                },
                onClose: { [weak self] in
                    self?.settingsWindow?.orderOut(nil)
                    self?.panel?.suppressAutoDismiss = false
                }
            )
            let host = NSHostingController(rootView: settingsView)
            let window = BorderlessKeyWindow(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 426),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.contentViewController = host
            window.title = "Clipboard Champion Preferences"
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.isMovableByWindowBackground = true
            window.contentView?.wantsLayer = true
            window.contentView?.layer?.cornerRadius = 16
            window.contentView?.layer?.cornerCurve = .continuous
            window.contentView?.layer?.masksToBounds = true
            window.setContentSize(NSSize(width: 460, height: 426))
            window.center()
            window.invalidateShadow()
            window.isReleasedWhenClosed = false
            window.delegate = self
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        let count = model.store.items.count
        let shortcut = KeyComboFormatter.string(
            keyCode: model.store.preferences.hotKeyCode,
            modifiers: model.store.preferences.hotKeyModifiers
        )
        statusCountMenuItem?.title = "\(count) clip\(count == 1 ? "" : "s") · Open \(shortcut)"

        if model.pasteStack.isEmpty {
            stackMenuItem?.isHidden = true
        } else {
            stackMenuItem?.isHidden = false
            stackMenuItem?.title = "Paste Next from Stack (\(model.pasteStack.count) left)"
        }

        let paused = model.monitor.isPaused
        pauseMenuItem?.state = paused ? .on : .off
        pauseMenuItem?.title = paused ? "Resume Monitoring" : "Pause Monitoring"
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === settingsWindow {
            panel?.suppressAutoDismiss = false
        }
    }
}
