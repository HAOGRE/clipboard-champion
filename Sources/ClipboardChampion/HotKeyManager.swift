import AppKit
import Carbon.HIToolbox
import Luminare
import SwiftUI

public final class HotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    public init(action: @escaping () -> Void) {
        self.action = action
    }

    public func register(
        keyCode: UInt32 = UInt32(kVK_ANSI_V),
        modifiers: UInt32 = UInt32(cmdKey | shiftKey)
    ) {
        unregister()

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let pointer = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())

        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return noErr }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                if status == noErr, hotKeyID.id == 1 {
                    manager.action()
                }
                return noErr
            },
            1,
            &eventSpec,
            pointer,
            &handlerRef
        )

        guard installStatus == noErr else { return }

        let id = EventHotKeyID(signature: OSType(0x4343564B), id: 1)
        let registerStatus = RegisterEventHotKey(
            keyCode,
            modifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if registerStatus != noErr {
            unregister()
        }
    }

    public func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRef = nil

        if let handlerRef {
            RemoveEventHandler(handlerRef)
        }
        handlerRef = nil
    }

    deinit {
        unregister()
    }
}

public enum KeyComboFormatter {
    public static func string(keyCode: UInt32, modifiers: UInt32) -> String {
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        result += keyName(for: keyCode)
        return result
    }

    public static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var carbon: UInt32 = 0
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        return carbon
    }

    private static func keyName(for keyCode: UInt32) -> String {
        if let mapped = keyMap[Int(keyCode)] {
            return mapped
        }
        return "Key \(keyCode)"
    }

    private static let keyMap: [Int: String] = [
        // Letters
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
        kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
        kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
        kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        // Numbers
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
        kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        // Punctuation
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[",
        kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";",
        kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
        kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`",
        // Whitespace / Editing / Navigation
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
        kVK_ForwardDelete: "⌦", kVK_Escape: "⎋", kVK_LeftArrow: "←",
        kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_ANSI_KeypadEnter: "⌤", kVK_ANSI_KeypadClear: "⌧",
        // Keypad digits & operators
        kVK_ANSI_Keypad0: "Num0", kVK_ANSI_Keypad1: "Num1", kVK_ANSI_Keypad2: "Num2",
        kVK_ANSI_Keypad3: "Num3", kVK_ANSI_Keypad4: "Num4", kVK_ANSI_Keypad5: "Num5",
        kVK_ANSI_Keypad6: "Num6", kVK_ANSI_Keypad7: "Num7", kVK_ANSI_Keypad8: "Num8",
        kVK_ANSI_Keypad9: "Num9", kVK_ANSI_KeypadDecimal: "Num.",
        kVK_ANSI_KeypadMultiply: "Num*", kVK_ANSI_KeypadPlus: "Num+",
        kVK_ANSI_KeypadDivide: "Num/", kVK_ANSI_KeypadMinus: "Num-",
        kVK_ANSI_KeypadEquals: "Num=",
        // Function keys
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4",
        kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16",
        kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20"
    ]
}

public struct ShortcutRecorderButton: View {
    @Binding private var keyCode: UInt32
    @Binding private var modifiers: UInt32
    private let onChange: (UInt32, UInt32) -> Void
    private let onRecordingChange: ((Bool) -> Void)?

    @State private var isRecording = false
    @State private var liveModifiers: NSEvent.ModifierFlags = []
    @State private var keyMonitor: Any?

    private static let defaultKeyCode = UInt32(kVK_ANSI_V)
    private static let defaultModifiers = UInt32(cmdKey | shiftKey)

    private static let modifierOnlyKeyCodes: Set<UInt16> = [
        UInt16(kVK_Command), UInt16(kVK_RightCommand),
        UInt16(kVK_Shift), UInt16(kVK_RightShift),
        UInt16(kVK_Option), UInt16(kVK_RightOption),
        UInt16(kVK_Control), UInt16(kVK_RightControl),
        UInt16(kVK_CapsLock), UInt16(kVK_Function)
    ]

    private static let functionKeyCodes: Set<UInt16> = [
        UInt16(kVK_F1), UInt16(kVK_F2), UInt16(kVK_F3), UInt16(kVK_F4),
        UInt16(kVK_F5), UInt16(kVK_F6), UInt16(kVK_F7), UInt16(kVK_F8),
        UInt16(kVK_F9), UInt16(kVK_F10), UInt16(kVK_F11), UInt16(kVK_F12),
        UInt16(kVK_F13), UInt16(kVK_F14), UInt16(kVK_F15), UInt16(kVK_F16),
        UInt16(kVK_F17), UInt16(kVK_F18), UInt16(kVK_F19), UInt16(kVK_F20)
    ]

    public init(
        keyCode: Binding<UInt32>,
        modifiers: Binding<UInt32>,
        onChange: @escaping (UInt32, UInt32) -> Void,
        onRecordingChange: ((Bool) -> Void)? = nil
    ) {
        self._keyCode = keyCode
        self._modifiers = modifiers
        self.onChange = onChange
        self.onRecordingChange = onRecordingChange
    }

    private var isCustomized: Bool {
        keyCode != Self.defaultKeyCode || modifiers != Self.defaultModifiers
    }

    private var displayText: String {
        if isRecording {
            let preview = Self.modifierPreview(for: liveModifiers)
            return preview.isEmpty ? "Press shortcut…" : "\(preview)…"
        }
        return KeyComboFormatter.string(keyCode: keyCode, modifiers: modifiers)
    }

    private static func modifierPreview(for flags: NSEvent.ModifierFlags) -> String {
        var out = ""
        if flags.contains(.control) { out += "⌃" }
        if flags.contains(.option) { out += "⌥" }
        if flags.contains(.shift) { out += "⇧" }
        if flags.contains(.command) { out += "⌘" }
        return out
    }

    public var body: some View {
        HStack(spacing: 6) {
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                HStack(spacing: 6) {
                    if isRecording {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 6, height: 6)
                    } else {
                        Image(systemName: "keyboard")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Text(displayText)
                        .font(.system(size: 12.5, weight: .semibold, design: isRecording && liveModifiers.isEmpty ? .default : .rounded))
                        .tracking(isRecording && liveModifiers.isEmpty ? 0 : 0.6)
                        .foregroundStyle(isRecording ? Color.accentColor : Color.primary)
                        .lineLimit(1)
                }
                .padding(.vertical, 3)
                .frame(height: 26)
            }
            .buttonStyle(.luminareCompact)
            .luminareCompactButtonCornerRadius(7)
            .luminareHorizontalPadding(10)
            .luminareMinHeight(26)
            .luminareBordered(true)
            .overlay {
                if isRecording {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.85), lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityLabel(isRecording ? "Recording global shortcut. Press Escape to cancel." : "Global shortcut \(displayText). Click to record a new shortcut.")

            if isCustomized && !isRecording {
                Button {
                    keyCode = Self.defaultKeyCode
                    modifiers = Self.defaultModifiers
                    onChange(Self.defaultKeyCode, Self.defaultModifiers)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.luminareCompact)
                .luminareCompactButtonCornerRadius(7)
                .luminareHorizontalPadding(0)
                .luminareMinHeight(24)
                .luminareBordered(true)
                .help("Reset to default shortcut (⌘⇧V)")
                .accessibilityLabel("Reset shortcut to Command Shift V")
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    @MainActor
    private func startRecording() {
        stopRecording()
        isRecording = true
        liveModifiers = []
        onRecordingChange?(true)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            let eventType = event.type
            let pressedKeyCode = event.keyCode
            let pressedFlags = event.modifierFlags
            let consumed = MainActor.assumeIsolated { () -> Bool in
                let relevantFlags = pressedFlags.intersection([.command, .option, .control, .shift])

                if eventType == .flagsChanged {
                    liveModifiers = relevantFlags
                    return false
                }

                if pressedKeyCode == UInt16(kVK_Escape) {
                    stopRecording()
                    return true
                }

                if Self.modifierOnlyKeyCodes.contains(pressedKeyCode) {
                    liveModifiers = relevantFlags
                    return true
                }

                let isFunctionKey = Self.functionKeyCodes.contains(pressedKeyCode)
                let hasRequiredModifier = !relevantFlags.intersection([.command, .option, .control]).isEmpty
                guard isFunctionKey || hasRequiredModifier else {
                    NSSound.beep()
                    return true
                }

                let newKeyCode = UInt32(pressedKeyCode)
                let newModifiers = KeyComboFormatter.carbonModifiers(from: relevantFlags)
                keyCode = newKeyCode
                modifiers = newModifiers
                stopRecording()
                onChange(newKeyCode, newModifiers)
                return true
            }
            return consumed ? nil : event
        }
    }

    @MainActor
    private func stopRecording() {
        let wasRecording = isRecording
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
        liveModifiers = []
        isRecording = false
        if wasRecording {
            onRecordingChange?(false)
        }
    }
}
