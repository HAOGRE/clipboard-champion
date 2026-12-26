import Foundation
import AppKit
import SwiftUI

@MainActor
public final class ClipboardViewModel: ObservableObject {
    @Published public var searchText = ""
    @Published public var scope: FilterScope = .all
    @Published public var selectedID: UUID?
    @Published public var isSettingsPresented = false
    @Published public var isShowingDeleteConfirmation = false
    @Published public var toastMessage: String?

    public let store: ClipboardStore
    public let monitor: ClipboardMonitor

    public init(store: ClipboardStore = ClipboardStore()) {
        self.store = store
        self.monitor = ClipboardMonitor(store: store)
        selectedID = store.items.first?.id
        monitor.start()
    }

    public var selectedItem: ClipboardItem? {
        guard let selectedID else { return filteredItems.first }
        return store.items.first(where: { $0.id == selectedID })
    }

    public var filteredItems: [ClipboardItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.items.filter { item in
            switch scope {
            case .all: true
            case .pinned: item.isPinned
            case .favorites: item.isFavorite
            case .text: item.kind == .text
            case .links: item.kind == .link
            case .images: item.kind == .image
            case .files: item.kind == .file
            case .today: Calendar.current.isDateInToday(item.createdAt)
            }
        }.filter { item in
            guard !query.isEmpty else { return true }
            let haystack = [item.content, item.ocrText ?? "", item.sourceApp ?? "", item.note ?? "", item.tags.joined(separator: " ")].joined(separator: " ")
            return haystack.localizedCaseInsensitiveContains(query)
        }
    }

    public func copy(_ item: ClipboardItem, paste: Bool = false) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch item.kind {
        case .image:
            if let data = Data(base64Encoded: item.content), let image = NSImage(data: data) { pb.writeObjects([image]) }
        case .file:
            let urls = item.content.split(separator: "\n").map { URL(fileURLWithPath: String($0)) } as [NSURL]
            pb.writeObjects(urls)
        default:
            pb.setString(item.content, forType: .string)
        }
        store.markUsed(item)
        toastMessage = paste ? "Pasted" : "Copied"
        if paste { simulatePaste() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.toastMessage = nil }
    }

    public func deleteSelected() {
        if let item = selectedItem {
            store.delete(item)
            selectedID = filteredItems.first?.id
        }
    }

    public func togglePin(_ item: ClipboardItem) { store.togglePinned(item) }
    public func toggleFavorite(_ item: ClipboardItem) { store.toggleFavorite(item) }

    public func setNote(_ note: String, for item: ClipboardItem) {
        var updated = item
        updated.note = note.isEmpty ? nil : note
        store.update(updated)
    }

    private func simulatePaste() {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false) else { return }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    public func reveal(_ item: ClipboardItem) {
        guard item.kind == .file else { return }
        let urls = item.content.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }
}
