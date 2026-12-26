import Foundation
import Combine
import AppKit
@preconcurrency import Vision

@MainActor
public final class ClipboardMonitor: ObservableObject {
    private let store: ClipboardStore
    private let pasteboard = NSPasteboard.general
    private var timer: Timer?
    private var lastChangeCount: Int
    private var paused = false

    public init(store: ClipboardStore) {
        self.store = store
        self.lastChangeCount = pasteboard.changeCount
    }

    public func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkPasteboard() }
        }
        checkPasteboard()
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    public func setPaused(_ value: Bool) { paused = value }

    private func checkPasteboard() {
        guard !paused, pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        captureCurrentPasteboard()
    }

    private func captureCurrentPasteboard() {
        let source = NSWorkspace.shared.frontmostApplication
        let sourceBundle = source?.bundleIdentifier
        if let id = sourceBundle, id == Bundle.main.bundleIdentifier || store.preferences.excludedBundleIDs.contains(id) { return }

        if let text = pasteboard.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let classification = ClipboardClassifier.classify(text: text)
            if classification.sensitivity == .secret && store.preferences.ignoreSensitive { return }
            let fingerprint = ClipboardClassifier.fingerprint(kind: classification.kind, content: text)
            let item = ClipboardItem(kind: classification.kind, content: text, sourceApp: source?.localizedName,
                                     sourceBundleID: sourceBundle, fingerprint: fingerprint,
                                     sensitivity: classification.sensitivity,
                                     expiresAt: classification.sensitivity == .sensitive ? Date(timeIntervalSinceNow: 3600) : nil)
            store.add(item)
            return
        }

        if let image = NSImage(pasteboard: pasteboard), let data = image.tiffRepresentation {
            let base64 = data.base64EncodedString()
            let fingerprint = ClipboardClassifier.fingerprint(kind: .image, content: base64)
            let item = ClipboardItem(kind: .image, content: base64, sourceApp: source?.localizedName,
                                     sourceBundleID: sourceBundle, fingerprint: fingerprint)
            store.add(item)
            runOCR(for: item, image: image)
            return
        }

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !urls.isEmpty {
            let paths = urls.map(\.path).joined(separator: "\n")
            let fingerprint = ClipboardClassifier.fingerprint(kind: .file, content: paths)
            let item = ClipboardItem(kind: .file, content: paths, auxiliaryContent: urls.first?.pathExtension,
                                     sourceApp: source?.localizedName, sourceBundleID: sourceBundle,
                                     fingerprint: fingerprint)
            store.add(item)
        }
    }

    private func runOCR(for item: ClipboardItem, image: NSImage) {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let request = VNRecognizeTextRequest { [weak self] request, _ in
            let text = (request.results as? [VNRecognizedTextObservation] ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
            guard !text.isEmpty else { return }
            Task { @MainActor in
                guard let self, let current = self.store.items.first(where: { $0.id == item.id }) else { return }
                var updated = current
                updated.ocrText = text
                self.store.update(updated)
            }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        DispatchQueue.global(qos: .utility).async {
            try? VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        }
    }
}
