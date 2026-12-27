import AppKit
import Carbon
import Luminare
import ServiceManagement
import SwiftUI

struct SettingsWindowView: View {
    @ObservedObject var store: ClipboardStore
    let onShortcutChanged: (UInt32, UInt32) -> Void
    let onClose: () -> Void
    var onRecordingShortcutChanged: ((Bool) -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @State private var loginItemError: String?
    @State private var isLaunchAtLoginEnabled = false
    @State private var isAccessibilityTrusted = AXIsProcessTrusted()
    @State private var privacyFeedback: String?
    @State private var showClearConfirmation = false
    @State private var storageBytes: Int64 = 0
    @State private var isRecordingShortcut = false

    init(
        store: ClipboardStore,
        onShortcutChanged: @escaping (UInt32, UInt32) -> Void,
        onRecordingShortcutChanged: ((Bool) -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.store = store
        self.onShortcutChanged = onShortcutChanged
        self.onRecordingShortcutChanged = onRecordingShortcutChanged
        self.onClose = onClose
    }

    private var isDark: Bool { colorScheme == .dark }

    private var existingIgnoredClipCount: Int {
        let excluded = Set(store.preferences.excludedBundleIDs)
        guard !excluded.isEmpty else { return 0 }
        return store.items.reduce(0) { count, item in
            guard let bundleID = item.sourceBundleID, excluded.contains(bundleID) else { return count }
            return count + 1
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()
                .opacity(isDark ? 0.42 : 0.65)

            VStack(alignment: .leading, spacing: 14) {
                essentialSection
                privacySection
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 15)

            Spacer(minLength: 0)

            Divider()
                .opacity(isDark ? 0.42 : 0.65)

            footerStrip
        }
        .frame(width: 460, height: isAccessibilityTrusted ? 426 : 482)
        .tint(Color.accentColor)
        .glassPanelChrome(cornerRadius: 16)
        .luminareCornerRadius(10)
        .luminareHorizontalPadding(12)
        .luminareMinHeight(34)
        .onAppear {
            refreshSystemState()
        }
        .onChange(of: store.items.count) { _, _ in
            refreshStorageFootprint()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshSystemState()
        }
        .alert("Clear Unpinned History?", isPresented: $showClearConfirmation) {
            Button("Clear Unpinned", role: .destructive) {
                store.clearUnpinned()
                refreshStorageFootprint()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Pinned clips are kept safe. All other history will be removed.")
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.accentColor.opacity(isDark ? 0.24 : 0.14))
                Image(systemName: "doc.on.clipboard.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .frame(width: 24, height: 24)

            Text("Preferences")
                .font(.system(size: 14, weight: .semibold))

            Spacer()

            Button(action: onClose) {
                HStack(spacing: 4) {
                    KeycapBadge("Esc", compact: true)
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(isRecordingShortcut ? nil : .cancelAction)
            .help("Close Preferences")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Essential Section

    private var essentialSection: some View {
        LuminareSection("Essential") {
            LuminareCompose {
                ShortcutRecorderButton(
                    keyCode: $store.preferences.hotKeyCode,
                    modifiers: $store.preferences.hotKeyModifiers,
                    onChange: { newKeyCode, newModifiers in
                        onShortcutChanged(newKeyCode, newModifiers)
                    },
                    onRecordingChange: { recording in
                        isRecordingShortcut = recording
                        onRecordingShortcutChanged?(recording)
                    }
                )
            } label: {
                Text("Open Panel")
                    .font(.system(size: 13, weight: .medium))
            }
            .padding(.vertical, 5)

            LuminareCompose {
                GlassSwitchToggle(isOn: launchAtLoginBinding)
            } label: {
                Text("Launch at Login")
                    .font(.system(size: 13, weight: .medium))
            }
            .padding(.vertical, 5)

            if let loginItemError {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.orange)
                    Text(loginItemError)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
            }

            if !isAccessibilityTrusted {
                LuminareCompose {
                    Button {
                        openAccessibilitySettings()
                    } label: {
                        Text("Grant Accessibility…")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.orange)
                            )
                    }
                    .buttonStyle(.plain)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Auto-Paste Permission")
                            .font(.system(size: 13, weight: .medium))
                        Text("Required so Return pastes straight into your cursor")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.orange)
                    }
                }
                .padding(.vertical, 5)
            }
        }
    }

    // MARK: - Privacy Section

    private var privacySection: some View {
        LuminareSection("Privacy") {
            LuminareCompose {
                GlassSwitchToggle(isOn: $store.preferences.ignoreSensitive)
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Ignore Passwords & Secrets")
                        .font(.system(size: 13, weight: .medium))
                    Text("Skips password managers and likely API keys")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 5)

            Divider()
                .opacity(isDark ? 0.38 : 0.6)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Ignored Apps")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Menu {
                        let apps = availableRunningApps
                        if apps.isEmpty {
                            Text("No additional running apps")
                        } else {
                            ForEach(apps, id: \.bundleID) { app in
                                Button {
                                    addExcludedBundleID(app.bundleID)
                                } label: {
                                    Text(app.name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                            Text("Add App")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .background(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .strokeBorder(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08), lineWidth: 0.6)
                    )
                }

                if store.preferences.excludedBundleIDs.isEmpty {
                    Text("None — copies from all apps are remembered.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.preferences.excludedBundleIDs, id: \.self) { bundleID in
                                ignoredAppChip(bundleID)
                            }
                        }
                    }
                }

                let countToClean = existingIgnoredClipCount
                if countToClean > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.orange)
                        Text("\(countToClean) saved clip\(countToClean == 1 ? "" : "s") from ignored apps")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clean") {
                            let removed = store.removeItems(fromBundleIDs: Set(store.preferences.excludedBundleIDs))
                            refreshStorageFootprint()
                            privacyFeedback = "Removed \(removed) clip\(removed == 1 ? "" : "s")"
                        }
                        .buttonStyle(.luminareCompact)
                        .luminareMinHeight(22)
                    }
                    .padding(.top, 2)
                } else if let privacyFeedback {
                    Text(privacyFeedback)
                        .font(.system(size: 11))
                        .foregroundStyle(.green)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .luminareHasDividers(false)
    }

    private func ignoredAppChip(_ bundleID: String) -> some View {
        let info = resolveAppInfo(for: bundleID)
        return HStack(spacing: 5) {
            if let icon = info.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 15, height: 15)
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Text(info.name)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
            Button {
                store.preferences.excludedBundleIDs.removeAll { $0 == bundleID }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Stop ignoring \(info.name)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.08), lineWidth: 0.6)
        )
    }

    // MARK: - Quiet Footer Strip

    private var footerStrip: some View {
        HStack {
            Text("\(store.items.count) clip\(store.items.count == 1 ? "" : "s") · \(ByteCountFormatter.string(fromByteCount: storageBytes, countStyle: .file))")
                .font(.system(size: 11, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                showClearConfirmation = true
            } label: {
                Text("Clear Unpinned…")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(store.items.contains(where: { !$0.isPinned }) ? Color.red.opacity(0.9) : Color.secondary)
            }
            .buttonStyle(.plain)
            .disabled(!store.items.contains(where: { !$0.isPinned }))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
    }

    // MARK: - Helpers

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { isLaunchAtLoginEnabled },
            set: { newValue in
                loginItemError = nil
                do {
                    if newValue {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                    let actual = (SMAppService.mainApp.status == .enabled)
                    isLaunchAtLoginEnabled = actual
                    store.preferences.launchAtLogin = actual
                } catch {
                    loginItemError = "Requires a Developer ID signed app in /Applications."
                    isLaunchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
                    store.preferences.launchAtLogin = isLaunchAtLoginEnabled
                }
            }
        )
    }

    private func refreshSystemState() {
        isAccessibilityTrusted = AXIsProcessTrusted()
        let actualLogin = (SMAppService.mainApp.status == .enabled)
        isLaunchAtLoginEnabled = actualLogin
        if store.preferences.launchAtLogin != actualLogin {
            store.preferences.launchAtLogin = actualLogin
        }
        refreshStorageFootprint()
    }

    private func refreshStorageFootprint() {
        storageBytes = store.blobCache.totalStorageBytes()
    }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func addExcludedBundleID(_ bundleID: String) {
        guard !store.preferences.excludedBundleIDs.contains(bundleID) else { return }
        store.preferences.excludedBundleIDs.append(bundleID)
        store.preferences.excludedBundleIDs.sort()
        privacyFeedback = nil
    }

    private var availableRunningApps: [(name: String, bundleID: String)] {
        let existing = Set(store.preferences.excludedBundleIDs)
        let ownBundle = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> (String, String)? in
                guard let id = app.bundleIdentifier,
                      id != ownBundle,
                      !existing.contains(id),
                      seen.insert(id).inserted
                else { return nil }
                return (app.localizedName ?? id, id)
            }
            .sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
    }

    private func resolveAppInfo(for bundleID: String) -> (name: String, icon: NSImage?) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let name = FileManager.default.displayName(atPath: url.path)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            return (name.replacingOccurrences(of: ".app", with: ""), icon)
        }
        return (bundleID.split(separator: ".").last.map(String.init) ?? bundleID, nil)
    }
}

private struct GlassSwitchToggle: View {
    @Binding var isOn: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(
                        isOn
                            ? Color.accentColor
                            : (isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.14))
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                isOn
                                    ? Color.white.opacity(0.18)
                                    : (isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)),
                                lineWidth: 0.6
                            )
                    )

                Circle()
                    .fill(Color.white)
                    .padding(2)
                    .shadow(color: .black.opacity(0.22), radius: 1.5, y: 0.8)
            }
            .frame(width: 34, height: 19)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
    }
}
