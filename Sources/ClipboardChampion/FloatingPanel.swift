import AppKit
import ApplicationServices
import SwiftUI

final class BorderlessKeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class FloatingPanel: NSPanel {
    var suppressAutoDismiss: Bool = false
    var onResignKey: (() -> Void)?

    private var dismissalGeneration: UInt = 0

    init(contentRect: NSRect, rootView: some View) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        animationBehavior = .none

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: contentRect.size)
        hostingView.autoresizingMask = [.width, .height]
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.layer?.cornerRadius = 14
        hostingView.layer?.cornerCurve = .continuous
        hostingView.layer?.masksToBounds = true

        contentView = hostingView
        contentView?.wantsLayer = true
        contentView?.layer?.backgroundColor = NSColor.clear.cgColor
        contentView?.layer?.cornerRadius = 14
        contentView?.layer?.cornerCurve = .continuous
        contentView?.layer?.masksToBounds = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        if !suppressAutoDismiss {
            onResignKey?()
        }
    }

    func setPanelWidth(_ width: CGFloat, animated: Bool = true) {
        let currentFrame = frame
        guard abs(currentFrame.width - width) > 0.5 else { return }

        let targetX = currentFrame.midX - width / 2
        var newFrame = NSRect(x: targetX, y: currentFrame.origin.y, width: width, height: currentFrame.height)

        let screen = self.screen
            ?? NSScreen.screens.first { $0.frame.intersects(currentFrame) }
            ?? NSScreen.main
        if let visibleFrame = screen?.visibleFrame {
            let padding: CGFloat = 10
            let minX = visibleFrame.minX + padding
            let maxX = max(minX, visibleFrame.maxX - width - padding)
            newFrame.origin.x = min(max(newFrame.origin.x, minX), maxX)
        }

        if animated && isVisible {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.animator().setFrame(newFrame, display: true)
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.invalidateShadow()
                }
            })
        } else {
            setFrame(newFrame, display: true)
            invalidateShadow()
        }
    }

    func showOnActiveScreen() {
        dismissalGeneration &+= 1

        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first

        if let visibleFrame = screen?.visibleFrame {
            let panelSize = frame.size
            let targetX = visibleFrame.midX - panelSize.width / 2
            let targetY = visibleFrame.minY + (visibleFrame.height - panelSize.height) * 0.62

            let padding: CGFloat = 8
            let minX = visibleFrame.minX + padding
            let maxX = max(minX, visibleFrame.maxX - panelSize.width - padding)
            let minY = visibleFrame.minY + padding
            let maxY = max(minY, visibleFrame.maxY - panelSize.height - padding)

            let clampedX = min(max(targetX, minX), maxX)
            let clampedY = min(max(targetY, minY), maxY)
            setFrameOrigin(NSPoint(x: clampedX, y: clampedY))
        }

        alphaValue = 0
        makeKeyAndOrderFront(nil)
        invalidateShadow()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.animator().alphaValue = 1
        }
    }

    func dismissPanel(animated: Bool = true) {
        dismissalGeneration &+= 1
        let currentGeneration = dismissalGeneration

        guard animated, isVisible else {
            orderOut(nil)
            alphaValue = 1
            return
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.09
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.dismissalGeneration == currentGeneration else { return }
                self.orderOut(nil)
                self.alphaValue = 1
            }
        })
    }
}

@MainActor
public final class PasteCoordinator {
    public private(set) var targetApplication: NSRunningApplication?
    nonisolated(unsafe) private var activationObserver: NSObjectProtocol?

    public init() {
        captureTargetApplication()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in
                guard let self, let app, app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
                self.targetApplication = app
            }
        }
    }

    deinit {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    public func captureTargetApplication() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        if frontmost?.bundleIdentifier != Bundle.main.bundleIdentifier {
            targetApplication = frontmost
        }
    }

    public func hasAccessibilityPermission() -> Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    public func requestAccessibilityPermissionPrompt() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    public func performPaste(hidePanelImmediately: () -> Void) -> Bool {
        // Hide panel synchronously at t = 0ms so it immediately relinquishes key window status.
        hidePanelImmediately()

        guard AXIsProcessTrusted() else {
            _ = requestAccessibilityPermissionPrompt()
            return false
        }

        if NSApp.isActive {
            NSApp.deactivate()
        }

        let target = targetApplication
        target?.activate()

        Self.postWhenActive(target: target, remainingAttempts: 3, delay: 0.035)
        return true
    }

    private static func postWhenActive(target: NSRunningApplication?, remainingAttempts: Int, delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            if target == nil || target?.isActive == true || remainingAttempts <= 0 {
                postCommandV()
            } else {
                target?.activate()
                postWhenActive(target: target, remainingAttempts: remainingAttempts - 1, delay: 0.025)
            }
        }
    }

    private static func postCommandV() {
        // Use combinedSessionState + cgSessionEventTap (Maccy pattern) so synthetic ⌘V
        // cleanly avoids physical modifier bleed-through and HID tap/Karabiner interference.
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false) else {
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cgSessionEventTap)
        keyUp.post(tap: .cgSessionEventTap)
    }
}
