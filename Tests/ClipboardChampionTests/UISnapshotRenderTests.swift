import AppKit
import SwiftUI
import XCTest
@testable import ClipboardChampion

@MainActor
final class UISnapshotRenderTests: XCTestCase {
    func testRenderVisualSnapshots() throws {
        guard let outDirPath = ProcessInfo.processInfo.environment["UI_SNAPSHOT_OUT_DIR"],
              !outDirPath.isEmpty else {
            return
        }

        let outDir = URL(fileURLWithPath: outDirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let tempStoreDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardSnapshot-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempStoreDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempStoreDir) }

        let store = ClipboardStore(directory: tempStoreDir)
        let seedItems = makeRealisticSeedItems(blobCache: store.blobCache)
        for item in seedItems.reversed() {
            store.add(item)
        }

        let model = ClipboardViewModel(store: store)
        model.monitor.stop()
        model.isAccessibilityTrusted = false // Verify high-contrast Amber Enable Auto-Paste pill!

        // 1. Default Compact Stream (560x480) — LIGHT MODE OVER DARK iTerm2 BACKDROP
        model.isPreviewExpanded = false
        model.isActionPalettePresented = false
        model.selectedID = seedItems[0].id
        try render(
            ClipboardView(model: model, onOpenSettings: {}, onDismiss: {}),
            size: NSSize(width: 560, height: 480),
            appearance: .aqua,
            backdrop: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.13, alpha: 1.0),
            to: outDir.appendingPathComponent("01_stream_light_over_dark.png")
        )

        // 2. Default Compact Stream (560x480) — DARK MODE
        model.isAccessibilityTrusted = true
        model.selectedID = seedItems[0].id
        try render(
            ClipboardView(model: model, onOpenSettings: {}, onDismiss: {}),
            size: NSSize(width: 560, height: 480),
            appearance: .darkAqua,
            backdrop: NSColor(srgbRed: 0.04, green: 0.05, blue: 0.07, alpha: 1.0),
            to: outDir.appendingPathComponent("02_stream_dark.png")
        )

        // 3. Expanded Quick Look (900x480) — DARK MODE — Swift Code
        model.isPreviewExpanded = true
        model.selectedID = seedItems[6].id
        try render(
            ClipboardView(model: model, onOpenSettings: {}, onDismiss: {}),
            size: NSSize(width: 900, height: 480),
            appearance: .darkAqua,
            backdrop: NSColor(srgbRed: 0.04, green: 0.05, blue: 0.07, alpha: 1.0),
            to: outDir.appendingPathComponent("03_quicklook_code_dark.png")
        )

        // 4. Expanded Quick Look (900x480) — LIGHT MODE — Image + OCR
        model.selectedID = seedItems[2].id
        try render(
            ClipboardView(model: model, onOpenSettings: {}, onDismiss: {}),
            size: NSSize(width: 900, height: 480),
            appearance: .aqua,
            backdrop: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.13, alpha: 1.0),
            to: outDir.appendingPathComponent("04_quicklook_image_light.png")
        )

        // 5. Expanded Quick Look (900x480) — DARK MODE — Link + QR
        model.selectedID = seedItems[5].id
        try render(
            ClipboardView(model: model, onOpenSettings: {}, onDismiss: {}),
            size: NSSize(width: 900, height: 480),
            appearance: .darkAqua,
            backdrop: NSColor(srgbRed: 0.04, green: 0.05, blue: 0.07, alpha: 1.0),
            to: outDir.appendingPathComponent("05_quicklook_link_dark.png")
        )

        // 6. Action Palette over Compact Stream (560x480) — DARK MODE
        model.isPreviewExpanded = false
        model.selectedID = seedItems[6].id
        model.isActionPalettePresented = true
        model.actionQuery = ""
        model.actionSelectedIndex = 0
        try render(
            ClipboardView(model: model, onOpenSettings: {}, onDismiss: {}),
            size: NSSize(width: 560, height: 480),
            appearance: .darkAqua,
            backdrop: NSColor(srgbRed: 0.04, green: 0.05, blue: 0.07, alpha: 1.0),
            to: outDir.appendingPathComponent("06_action_palette_dark.png")
        )

        // 7. Zero-Tab Preferences (460x426) — LIGHT MODE over dark backdrop
        store.preferences.excludedBundleIDs = ["com.apple.keychainaccess"]
        try render(
            SettingsWindowView(store: store, onShortcutChanged: { _, _ in }, onClose: {}),
            size: NSSize(width: 460, height: 426),
            appearance: .aqua,
            backdrop: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.13, alpha: 1.0),
            to: outDir.appendingPathComponent("07_preferences_light.png")
        )
    }

    private func makeRealisticSeedItems(blobCache: ImageBlobCache) -> [ClipboardItem] {
        let now = Date()

        let coords = ClipboardItem(
            createdAt: now.addingTimeInterval(-60),
            updatedAt: now.addingTimeInterval(-60),
            kind: .text,
            content: "2205 65 -1016 90",
            sourceApp: "iTerm2",
            sourceBundleID: "com.googlecode.iterm2",
            fingerprint: "real-1"
        )

        let boxRule = ClipboardItem(
            createdAt: now.addingTimeInterval(-95),
            updatedAt: now.addingTimeInterval(-95),
            kind: .text,
            content: "2167 69 -985 180 0 |\n├──────────────────────────────",
            sourceApp: "iTerm2",
            sourceBundleID: "com.googlecode.iterm2",
            fingerprint: "real-2"
        )

        let shot = NSImage(size: NSSize(width: 640, height: 360))
        shot.lockFocus()
        let bg = NSGradient(colors: [
            NSColor(srgbRed: 0.09, green: 0.13, blue: 0.22, alpha: 1),
            NSColor(srgbRed: 0.18, green: 0.27, blue: 0.45, alpha: 1),
            NSColor(srgbRed: 0.10, green: 0.45, blue: 0.56, alpha: 1)
        ])
        bg?.draw(in: NSRect(x: 0, y: 0, width: 640, height: 360), angle: 28)
        NSString(string: "Clipboard Champion").draw(
            at: NSPoint(x: 42, y: 185),
            withAttributes: [.font: NSFont.systemFont(ofSize: 36, weight: .bold), .foregroundColor: NSColor.white]
        )
        NSString(string: "Release v0.4.0 · Focused Stream").draw(
            at: NSPoint(x: 44, y: 142),
            withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 16, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.84)]
        )
        shot.unlockFocus()
        let imgInfo = blobCache.storeImage(shot)!
        let imageItem = ClipboardItem(
            createdAt: now.addingTimeInterval(-600),
            updatedAt: now.addingTimeInterval(-600),
            kind: .image,
            content: "blob:\(imgInfo.blobKey)",
            sourceApp: "iTerm2",
            sourceBundleID: "com.googlecode.iterm2",
            fingerprint: "real-3",
            ocrText: "Worked for 21m 1s · Clipboard Champion, Release v0.4.0",
            metadata: ClipMetadata(imageWidth: 3840, imageHeight: 2160, byteCount: imgInfo.byteCount, blobKey: imgInfo.blobKey, thumbKey: imgInfo.thumbKey)
        )

        let chinese = ClipboardItem(
            createdAt: now.addingTimeInterval(-620),
            updatedAt: now.addingTimeInterval(-620),
            kind: .text,
            content: "这是一条用来检查中文换行效果的示例文字，内容足够长，会在列表里自动折成两行显示",
            sourceApp: "Messages",
            sourceBundleID: "com.apple.MobileSMS",
            fingerprint: "real-4"
        )

        let flag = ClipboardItem(
            createdAt: now.addingTimeInterval(-640),
            updatedAt: now.addingTimeInterval(-640),
            kind: .text,
            content: "--conversation=00000000-0000-4000-8000-000000000000",
            sourceApp: "iTerm2",
            sourceBundleID: "com.googlecode.iterm2",
            fingerprint: "real-5",
            sensitivity: .normal
        )

        let link = ClipboardItem(
            createdAt: now.addingTimeInterval(-780),
            updatedAt: now.addingTimeInterval(-780),
            kind: .link,
            content: "https://p16-lemon8-cross-sign.tiktokcdn.com/tos-alisg-v-a3e477-sg/demo?tab=files&sig=ok",
            sourceApp: "Safari",
            sourceBundleID: "com.apple.Safari",
            fingerprint: "real-6",
            metadata: ClipMetadata(urlHost: "p16-lemon8-cross-sign.tiktokcdn.com")
        )

        let swiftCode = """
        import SwiftUI

        struct GlassBadge: View {
            let title: String
            var body: some View {
                Text(title).font(.caption.weight(.semibold))
            }
        }
        """
        let codeItem = ClipboardItem(
            createdAt: now.addingTimeInterval(-900),
            updatedAt: now.addingTimeInterval(-900),
            kind: .code,
            content: swiftCode,
            sourceApp: "Xcode",
            sourceBundleID: "com.apple.dt.Xcode",
            fingerprint: "real-7",
            isPinned: true,
            metadata: ClipMetadata(detectedLanguage: "swift", characterCount: swiftCode.count, lineCount: 8)
        )

        let colorItem = ClipboardItem(
            createdAt: now.addingTimeInterval(-1200),
            updatedAt: now.addingTimeInterval(-1200),
            kind: .color,
            content: "#6366F1",
            sourceApp: "Finder",
            sourceBundleID: "com.apple.finder",
            fingerprint: "real-8",
            metadata: ClipMetadata(rgbHex: "#6366F1")
        )

        return [coords, boxRule, imageItem, chinese, flag, link, codeItem, colorItem]
    }

    private func render<V: View>(
        _ view: V,
        size: NSSize,
        appearance name: NSAppearance.Name,
        backdrop: NSColor,
        to url: URL
    ) throws {
        let appearance = NSAppearance(named: name)!
        let colorScheme: ColorScheme = name == .darkAqua ? .dark : .light
        let wrapped = view
            .environment(\.colorScheme, colorScheme)
            .frame(width: size.width, height: size.height)

        let hosting = NSHostingView(rootView: wrapped)
        hosting.appearance = appearance
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.layer?.cornerRadius = 14
        hosting.layer?.cornerCurve = .continuous
        hosting.layer?.masksToBounds = true

        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: -5000, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = appearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = hosting
        window.displayIfNeeded()
        hosting.layoutSubtreeIfNeeded()

        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        hosting.layoutSubtreeIfNeeded()

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            throw NSError(domain: "Snapshot", code: 1, userInfo: [NSLocalizedDescriptionKey: "No bitmap rep"])
        }
        // Clip composite draw to continuous rounded rect matching WindowServer borderless mask
        let pad: CGFloat = 20
        let canvasSize = NSSize(width: size.width + pad * 2, height: size.height + pad * 2)
        let composite = NSImage(size: canvasSize)
        composite.lockFocus()
        backdrop.setFill()
        NSRect(origin: .zero, size: canvasSize).fill()
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let clipPath = NSBezierPath(roundedRect: NSRect(x: pad, y: pad, width: size.width, height: size.height), xRadius: 14, yRadius: 14)
        clipPath.addClip()
        rep.draw(in: NSRect(x: pad, y: pad, width: size.width, height: size.height))
        composite.unlockFocus()

        guard let tiff = composite.tiffRepresentation,
              let finalRep = NSBitmapImageRep(data: tiff),
              let png = finalRep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "Snapshot", code: 2, userInfo: [NSLocalizedDescriptionKey: "PNG encode failed"])
        }
        try png.write(to: url, options: .atomic)
    }
}
