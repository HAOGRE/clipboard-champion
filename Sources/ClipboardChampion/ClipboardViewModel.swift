import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
public final class ClipboardViewModel: ObservableObject {
    @Published public var searchText = ""
    @Published public var scope: FilterScope = .all
    @Published public var selectedID: UUID?
    @Published public var isActionPalettePresented = false
    @Published public var isPreviewExpanded = false
    @Published public var isAccessibilityTrusted = AXIsProcessTrusted()
    @Published public var isEditingAnnotation = false
    @Published public var presentationToken = UUID()
    @Published public var resignAnnotationToken = UUID()
    @Published public var editNoteToken = UUID()
    @Published public var panelOpenedAt = Date()
    @Published public var actionQuery = ""
    @Published public var actionSelectedIndex = 0
    @Published public var toastMessage: String?
    @Published public var toastIsWarning = false
    @Published public var pasteStack: [ClipboardItem] = []

    @Published public private(set) var filteredItems: [ClipboardItem] = []
    @Published public private(set) var searchResultsByID: [UUID: SearchResult] = [:]
    @Published public private(set) var scopeCounts: [FilterScope: Int] = [:]

    public let store: ClipboardStore
    public let monitor: ClipboardMonitor

    /// Wired by `AppDelegate` to dismiss the floating panel, reactivate the previous app, and post `⌘V`.
    /// Returns `true` if synthetic paste was posted, or `false` if Accessibility permission is missing.
    public var onRequestPaste: (() -> Bool)?
    public var onRequestHide: (() -> Void)?
    public var onOpenAccessibilitySettings: (() -> Void)?

    private var cancellables: Set<AnyCancellable> = []
    private var toastClearWorkItem: DispatchWorkItem?

    public init(store: ClipboardStore = ClipboardStore()) {
        self.store = store
        self.monitor = ClipboardMonitor(store: store)
        bindSearchPipeline()
        recomputeResults()
        selectedID = filteredItems.first?.id
        monitor.start()
    }

    public var selectedItem: ClipboardItem? {
        guard let selectedID else { return filteredItems.first }
        if let match = filteredItems.first(where: { $0.id == selectedID }) {
            return match
        }
        return store.items.first(where: { $0.id == selectedID }) ?? filteredItems.first
    }

    public var availableActions: [ActionPaletteItem] {
        ActionPaletteCatalog.buildActions(
            for: selectedItem,
            pasteStackCount: pasteStack.count,
            query: actionQuery
        )
    }

    private func bindSearchPipeline() {
        store.$items
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.recomputeResults()
            }
            .store(in: &cancellables)

        $searchText
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.recomputeResults()
            }
            .store(in: &cancellables)

        $scope
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.recomputeResults()
            }
            .store(in: &cancellables)

        $actionQuery
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.actionSelectedIndex = 0
            }
            .store(in: &cancellables)
    }

    public func prepareForPresentation() {
        panelOpenedAt = Date()
        isAccessibilityTrusted = AXIsProcessTrusted()
        isPreviewExpanded = false
        isActionPalettePresented = false
        isEditingAnnotation = false
        actionQuery = ""
        actionSelectedIndex = 0
        recomputeResults()
        selectedID = filteredItems.first?.id
        presentationToken = UUID()
    }

    public func togglePreview() {
        isPreviewExpanded.toggle()
    }

    public var visibleScopes: [FilterScope] {
        let candidates: [FilterScope] = [.all, .pinned, .code, .images, .links, .files]
        return candidates.filter { candidate in
            candidate == .all || candidate == scope || (scopeCounts[candidate] ?? 0) > 0
        }
    }

    public func requestEditNote() {
        guard selectedItem != nil else { return }
        closeActionPalette()
        isEditingAnnotation = true
        editNoteToken = UUID()
    }

    public func requestExitAnnotationEditing() {
        isEditingAnnotation = false
        resignAnnotationToken = UUID()
    }

    public func recomputeResults() {
        let items = store.items
        scopeCounts = store.searchIndex.scopeCounts(for: items)
        let results = store.searchIndex.search(query: searchText, scope: scope, items: items)

        var map: [UUID: SearchResult] = [:]
        map.reserveCapacity(results.count)
        for result in results {
            map[result.item.id] = result
        }

        searchResultsByID = map
        filteredItems = results.map(\.item)

        if let current = selectedID, !map.keys.contains(current) {
            selectedID = filteredItems.first?.id
        } else if selectedID == nil {
            selectedID = filteredItems.first?.id
        }

        // Sync paste stack items with deletions / updates
        let storeMap = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        pasteStack = pasteStack.compactMap { storeMap[$0.id] }
    }

    public func matchedRanges(for item: ClipboardItem) -> [Range<String.Index>] {
        searchResultsByID[item.id]?.matchedRanges ?? []
    }

    // MARK: - Selection & Navigation

    public func moveSelection(delta: Int) {
        let items = filteredItems
        guard !items.isEmpty else { return }
        let currentIndex = selectedID.flatMap { id in items.firstIndex(where: { $0.id == id }) } ?? 0
        let nextIndex = max(0, min(items.count - 1, currentIndex + delta))
        selectedID = items[nextIndex].id
    }

    public func cycleScope(forward: Bool) {
        let scopes = visibleScopes
        guard scopes.count > 1, let idx = scopes.firstIndex(of: scope) else { return }
        let count = scopes.count
        let next = (idx + (forward ? 1 : count - 1)) % count
        scope = scopes[next]
    }

    public func moveActionSelection(delta: Int) {
        let count = availableActions.count
        guard count > 0 else {
            actionSelectedIndex = 0
            return
        }
        actionSelectedIndex = max(0, min(count - 1, actionSelectedIndex + delta))
    }

    public func toggleActionPalette() {
        isActionPalettePresented.toggle()
        if isActionPalettePresented {
            actionQuery = ""
            actionSelectedIndex = 0
        }
    }

    public func closeActionPalette() {
        isActionPalettePresented = false
        actionQuery = ""
        actionSelectedIndex = 0
    }

    // MARK: - Copy & Paste

    public func copy(_ item: ClipboardItem, paste: Bool = false, plainText: Bool = false, dismissAfter: Bool = false) {
        let pb = NSPasteboard.general
        pb.clearContents()

        switch item.kind {
        case .image:
            if plainText, let ocr = item.ocrText, !ocr.isEmpty {
                pb.setString(ocr, forType: .string)
            } else if let image = store.blobCache.fullImage(for: item) {
                pb.writeObjects([image])
            } else if let data = Data(base64Encoded: item.content), let image = NSImage(data: data) {
                pb.writeObjects([image])
            }
        case .file:
            if plainText {
                pb.setString(item.filePaths.joined(separator: "\n"), forType: .string)
            } else {
                let urls = item.filePaths.map { URL(fileURLWithPath: $0) as NSURL }
                pb.writeObjects(urls)
            }
        default:
            let output = plainText ? sanitizePlainText(item.content) : item.content
            pb.setString(output, forType: .string)
        }

        monitor.recordInternalWrite(changeCount: pb.changeCount)
        store.markUsed(item)

        if store.preferences.playSoundEffects {
            NSSound(named: "Tink")?.play()
        }

        if paste {
            if let onRequestPaste {
                let posted = onRequestPaste()
                if posted {
                    showToast(plainText ? "Pasted plain text" : "Pasted")
                } else {
                    showToast("Copied · Enable Accessibility to auto-paste", warning: true, duration: 2.8)
                }
            } else {
                onRequestHide?()
                showToast(plainText ? "Copied plain text" : "Copied")
            }
        } else {
            if dismissAfter {
                onRequestHide?()
            }
            showToast(plainText ? "Copied plain text" : "Copied")
        }
    }

    public func copyRawString(_ value: String, label: String = "Copied", paste: Bool = false) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(value, forType: .string)
        monitor.recordInternalWrite(changeCount: pb.changeCount)

        if paste, let onRequestPaste {
            let posted = onRequestPaste()
            showToast(posted ? "\(label) & pasted" : "\(label) · Enable Accessibility to auto-paste", warning: !posted)
        } else {
            showToast(label)
        }
    }

    private func sanitizePlainText(_ text: String) -> String {
        let zeroWidth: Set<Character> = ["\u{200B}", "\u{200C}", "\u{200D}", "\u{FEFF}", "\u{00A0}"]
        return String(text.map { $0 == "\u{00A0}" ? " " : $0 }.filter { !zeroWidth.contains($0) || $0 == " " })
    }

    // MARK: - Smart Transforms & Action Palette

    public func applyTransform(_ kind: PasteTransformKind, to item: ClipboardItem? = nil, paste: Bool = false) {
        guard let target = item ?? selectedItem else { return }
        switch kind.apply(to: target, ocrFallback: target.ocrText) {
        case .success(let transformed):
            copyRawString(transformed, label: kind.title, paste: paste)
            if paste { closeActionPalette() }
        case .failure(let error):
            showToast(error.localizedDescription, warning: true)
        }
    }

    public func executeAction(_ action: ActionPaletteItem) {
        closeActionPalette()
        let item = selectedItem

        switch action.kind {
        case .paste:
            if let item { copy(item, paste: true, plainText: false) }
        case .pastePlain:
            if let item { copy(item, paste: true, plainText: true) }
        case .copy:
            if let item { copy(item, paste: false, plainText: false) }
        case .openOrReveal:
            if let item { openOrReveal(item) }
        case .togglePin:
            if let item { togglePin(item) }
        case .editNote:
            requestEditNote()
        case .addToStack:
            if let item { pushToStack(item) }
        case .popAndPasteStack:
            popAndPasteNextFromStack()
        case .clearStack:
            clearStack()
        case .transform(let kind):
            applyTransform(kind, to: item, paste: true)
        case .copyOCR:
            if let ocr = item?.ocrText, !ocr.isEmpty {
                copyRawString(ocr, label: "Copied OCR text", paste: false)
            }
        case .delete:
            if let item {
                store.delete(item)
                showToast("Clip deleted")
            }
        case .clearUnpinned:
            store.clearUnpinned()
            showToast("Cleared unpinned history")
        }
    }

    // MARK: - Paste Stack

    public func pushToStack(_ item: ClipboardItem) {
        guard !pasteStack.contains(where: { $0.id == item.id }) else {
            showToast("Already in Paste Stack")
            return
        }
        pasteStack.append(item)
        showToast("Queued in Stack (\(pasteStack.count))")
    }

    public func removeFromStack(_ item: ClipboardItem) {
        pasteStack.removeAll { $0.id == item.id }
    }

    public func popAndPasteNextFromStack() {
        guard !pasteStack.isEmpty else { return }
        let next = pasteStack.removeFirst()
        copy(next, paste: true, plainText: false)
    }

    public func clearStack() {
        pasteStack.removeAll()
        showToast("Paste Stack cleared")
    }

    // MARK: - Item Mutations

    public func deleteSelected() {
        guard let item = selectedItem else { return }
        let currentIndex = filteredItems.firstIndex(where: { $0.id == item.id }) ?? 0
        store.delete(item)
        if !filteredItems.isEmpty {
            selectedID = filteredItems[min(currentIndex, filteredItems.count - 1)].id
        } else {
            selectedID = nil
        }
        showToast("Clip deleted")
    }

    public func togglePin(_ item: ClipboardItem) {
        store.togglePinned(item)
        showToast(item.isPinned ? "Unpinned" : "Pinned")
    }

    public func toggleFavorite(_ item: ClipboardItem) {
        store.toggleFavorite(item)
        showToast(item.isFavorite ? "Removed star" : "Starred")
    }

    public func setNote(_ note: String, for item: ClipboardItem) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = store.items.first(where: { $0.id == item.id }) ?? item
        guard (current.note ?? "") != trimmed else { return }
        var updated = current
        updated.note = trimmed.isEmpty ? nil : trimmed
        updated.updatedAt = .now
        store.update(updated)
    }

    public func addTag(_ tag: String, for item: ClipboardItem) {
        let clean = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
            .lowercased()
        guard !clean.isEmpty else { return }
        let current = store.items.first(where: { $0.id == item.id }) ?? item
        guard !current.tags.contains(clean) else { return }
        var updated = current
        updated.tags.append(clean)
        updated.updatedAt = .now
        store.update(updated)
    }

    public func removeTag(_ tag: String, for item: ClipboardItem) {
        let current = store.items.first(where: { $0.id == item.id }) ?? item
        var updated = current
        updated.tags.removeAll { $0 == tag }
        updated.updatedAt = .now
        store.update(updated)
    }

    public func openOrReveal(_ item: ClipboardItem) {
        if item.kind == .file {
            reveal(item)
        } else if item.kind == .link,
                  let url = URL(string: item.content.trimmingCharacters(in: .whitespacesAndNewlines)) {
            NSWorkspace.shared.open(url)
            onRequestHide?()
        }
    }

    public func reveal(_ item: ClipboardItem) {
        guard item.kind == .file else { return }
        let urls = item.filePaths.map { URL(fileURLWithPath: $0) }
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
        onRequestHide?()
    }

    public func showToast(_ message: String, warning: Bool = false, duration: TimeInterval = 1.6) {
        toastClearWorkItem?.cancel()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            toastMessage = message
            toastIsWarning = warning
        }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.2)) {
                self?.toastMessage = nil
                self?.toastIsWarning = false
            }
        }
        toastClearWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
