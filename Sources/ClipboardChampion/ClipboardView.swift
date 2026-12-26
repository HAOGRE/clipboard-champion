import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ClipboardView: View {
    @ObservedObject var model: ClipboardViewModel
    @State private var isShowingImport = false
    @State private var isShowingExport = false

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } content: {
            HistoryPanel(model: model, isShowingImport: $isShowingImport, isShowingExport: $isShowingExport)
                .navigationSplitViewColumnWidth(min: 360, ideal: 430, max: 520)
        } detail: {
            DetailPanel(model: model)
                .frame(minWidth: 360)
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    Image(systemName: "clipboard.fill")
                        .foregroundStyle(.blue)
                    Text("Clipboard Champion").font(.headline)
                }
            }
        }
        .sheet(isPresented: $model.isSettingsPresented) {
            SettingsView(model: model)
        }
        .fileImporter(isPresented: $isShowingImport, allowedContentTypes: [.json]) { result in
            if case let .success(url) = result { try? model.store.importFrom(url: url) }
        }
        .fileExporter(isPresented: $isShowingExport, document: ClipboardExportDocument(items: model.store.items),
                      contentType: .json, defaultFilename: "clipboard-champion-export.json") { _ in }
        .overlay(alignment: .bottom) {
            if let toast = model.toastMessage {
                Text(toast)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(radius: 10)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(minWidth: 980, minHeight: 650)
    }
}

private struct Sidebar: View {
    @ObservedObject var model: ClipboardViewModel

    var body: some View {
        List(selection: $model.scope) {
            Section("Library") {
                SidebarRow(scope: .all, count: model.store.items.count, model: model)
                SidebarRow(scope: .pinned, count: model.store.items.filter(\.isPinned).count, model: model)
                SidebarRow(scope: .favorites, count: model.store.items.filter(\.isFavorite).count, model: model)
                SidebarRow(scope: .today, count: model.store.items.filter { Calendar.current.isDateInToday($0.createdAt) }.count, model: model)
            }
            Section("Types") {
                SidebarRow(scope: .text, count: model.store.items.filter { $0.kind == .text }.count, model: model)
                SidebarRow(scope: .links, count: model.store.items.filter { $0.kind == .link }.count, model: model)
                SidebarRow(scope: .images, count: model.store.items.filter { $0.kind == .image }.count, model: model)
                SidebarRow(scope: .files, count: model.store.items.filter { $0.kind == .file }.count, model: model)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                HStack {
                    Image(systemName: "lock.shield.fill").foregroundStyle(.green)
                    Text("Local only").font(.caption.weight(.semibold))
                    Spacer()
                    Text("\(model.store.items.count)/\(model.store.preferences.maxItems)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Text("Your clips never leave this Mac.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
        }
    }
}

private struct SidebarRow: View {
    let scope: FilterScope
    let count: Int
    @ObservedObject var model: ClipboardViewModel

    var body: some View {
        Button {
            model.scope = scope
        } label: {
            Label {
                HStack {
                    Text(scope.label)
                    Spacer()
                    Text("\(count)").foregroundStyle(.secondary).font(.caption.monospacedDigit())
                }
            } icon: {
                Image(systemName: scope.symbol).symbolRenderingMode(.hierarchical)
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .foregroundStyle(model.scope == scope ? .primary : .secondary)
    }
}

private struct HistoryPanel: View {
    @ObservedObject var model: ClipboardViewModel
    @Binding var isShowingImport: Bool
    @Binding var isShowingExport: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search clips, apps, OCR text…", text: $model.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                if !model.searchText.isEmpty {
                    Button { model.searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
                }
                Menu {
                    Button("Import…") { isShowingImport = true }
                    Button("Export…") { isShowingExport = true }
                    Divider()
                    Button("Delete unpinned", role: .destructive) { model.store.clearUnpinned() }
                    Button("Delete all", role: .destructive) { model.store.clearAll() }
                } label: { Image(systemName: "ellipsis.circle").font(.title3) }.menuStyle(.borderlessButton)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(.bar)
            Divider()

            if model.filteredItems.isEmpty {
                EmptyState(searching: !model.searchText.isEmpty)
            } else {
                List(selection: $model.selectedID) {
                    ForEach(model.filteredItems) { item in
                        ClipboardRow(item: item, isSelected: item.id == model.selectedID)
                            .tag(item.id)
                            .contentShape(Rectangle())
                            .onTapGesture { model.selectedID = item.id }


                    }
                    .onDelete { offsets in
                        offsets.map { model.filteredItems[$0] }.forEach { model.store.delete($0) }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }
}

private struct ClipboardRow: View {
    let item: ClipboardItem
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            ClipThumbnail(item: item)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    if item.isPinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange) }
                    if item.isFavorite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow) }
                    Text(item.displayText.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    Label(item.sourceApp ?? "Unknown app", systemImage: "app")
                    Text("·")
                    Text(item.createdAt, style: .relative)
                    if item.sensitivity != .normal {
                        Image(systemName: "eye.slash.fill").foregroundStyle(.orange)
                    }
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7).padding(.horizontal, 5)
        .background(isSelected ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ClipThumbnail: View {
    let item: ClipboardItem
    var body: some View {
        Group {
            if item.kind == .image, let data = Data(base64Encoded: item.content), let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFill()
            } else if item.kind == .color, let color = Color(hex: item.content) {
                color
            } else {
                Image(systemName: item.kind.symbol).font(.title3).foregroundStyle(.secondary)
            }
        }
        .frame(width: 42, height: 42)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

private struct EmptyState: View {
    let searching: Bool
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: searching ? "magnifyingglass" : "clipboard")
                .font(.system(size: 40)).foregroundStyle(.tertiary)
            Text(searching ? "No matches" : "Your clipboard is ready")
                .font(.headline)
            Text(searching ? "Try another word or filter." : "Copy anything in another app. It will appear here instantly.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if !searching {
                Text("⌘⇧V to open anytime").font(.caption.monospaced()).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(30)
    }
}

private struct DetailPanel: View {
    @ObservedObject var model: ClipboardViewModel
    @State private var note = ""

    var body: some View {
        Group {
            if let item = model.selectedItem {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack {
                            Label(item.kind.label, systemImage: item.kind.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            Spacer()
                            Button { model.toggleFavorite(item) } label: { Image(systemName: item.isFavorite ? "star.fill" : "star").foregroundStyle(item.isFavorite ? .yellow : .secondary) }.buttonStyle(.plain)
                            Button { model.togglePin(item) } label: { Image(systemName: item.isPinned ? "pin.fill" : "pin").foregroundStyle(item.isPinned ? .orange : .secondary) }.buttonStyle(.plain)
                            Button(role: .destructive) { model.deleteSelected() } label: { Image(systemName: "trash") }.buttonStyle(.plain)
                        }
                        PreviewContent(item: item)
                        HStack(spacing: 10) {
                            Button { model.copy(item, paste: true) } label: { Label("Paste now", systemImage: "arrow.down.doc.fill") }.buttonStyle(.borderedProminent)
                            Button { model.copy(item) } label: { Label("Copy", systemImage: "doc.on.doc") }.buttonStyle(.bordered)
                            if item.kind == .file { Button { model.reveal(item) } label: { Label("Reveal", systemImage: "folder") }.buttonStyle(.bordered) }
                        }
                        Divider()
                        MetadataView(item: item)
                        VStack(alignment: .leading, spacing: 7) {
                            Text("Note").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            TextField("Add a private note", text: Binding(get: { item.note ?? note }, set: { note = $0; model.setNote($0, for: item) }))
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    .padding(24)
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "sidebar.right").font(.system(size: 38)).foregroundStyle(.tertiary)
                    Text("Select a clip to inspect it").font(.headline)
                    Text("Preview, copy, paste, or pin it from here.").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct PreviewContent: View {
    let item: ClipboardItem
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if item.kind == .image, let data = Data(base64Encoded: item.content), let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 360)
                    .frame(maxWidth: .infinity).padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                if let ocr = item.ocrText, !ocr.isEmpty {
                    Text("Detected text").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(ocr).font(.callout).textSelection(.enabled)
                }
            } else if item.kind == .color, let color = Color(hex: item.content) {
                HStack(spacing: 16) {
                    color.frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 12))
                    Text(item.content).font(.system(.title2, design: .monospaced)).textSelection(.enabled)
                }
            } else {
                Text(item.content).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(15).background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

private struct MetadataView: View {
    let item: ClipboardItem
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            InfoRow(label: "Source", value: item.sourceApp ?? "Unknown")
            InfoRow(label: "Copied", value: item.createdAt.formatted(date: .abbreviated, time: .shortened))
            if item.usageCount > 0 { InfoRow(label: "Used", value: "\(item.usageCount) times") }
            if item.sensitivity != .normal { InfoRow(label: "Privacy", value: item.sensitivity.label) }
        }
    }
}
private struct InfoRow: View {
    let label: String; let value: String
    var body: some View { HStack { Text(label).foregroundStyle(.secondary); Spacer(); Text(value).font(.callout.weight(.medium)) } }
}

private struct SettingsView: View {
    @ObservedObject var model: ClipboardViewModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack { Text("Settings").font(.title2.bold()); Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
            Divider()
            Form {
                Section("History") {
                    Stepper("Keep up to \(model.store.preferences.maxItems) clips", value: Binding(get: { model.store.preferences.maxItems }, set: { model.store.preferences.maxItems = $0 }), in: 100...10000, step: 100)
                    Toggle("Ignore likely secrets", isOn: Binding(get: { model.store.preferences.ignoreSensitive }, set: { model.store.preferences.ignoreSensitive = $0 }))
                    Toggle("Keep images", isOn: Binding(get: { model.store.preferences.showImages }, set: { model.store.preferences.showImages = $0 }))
                }
                Section("Privacy") {
                    Text("Everything is stored locally in Application Support. No account or network connection is required.")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("⌘⇧V opens the history. Pasting into another app may require Accessibility permission in System Settings.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(24).frame(width: 460, height: 360)
    }
}

private struct ClipboardExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var items: [ClipboardItem]
    init(items: [ClipboardItem] = []) { self.items = items }
    init(configuration: ReadConfiguration) throws {
        items = try JSONDecoder().decode([ClipboardItem].self, from: configuration.file.regularFileContents ?? Data())
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = try JSONEncoder().encode(items)
        return .init(regularFileWithContents: data)
    }
}

extension Color {
    init?(hex: String) {
        var value = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        if value.count == 3 { value = value.map { "\($0)\($0)" }.joined() }
        guard value.count == 6 || value.count == 8, let int = UInt64(value, radix: 16) else { return nil }
        let r = Double((int >> (value.count == 8 ? 24 : 16)) & 0xff) / 255
        let g = Double((int >> (value.count == 8 ? 16 : 8)) & 0xff) / 255
        let b = Double((int >> (value.count == 8 ? 8 : 0)) & 0xff) / 255
        let a = value.count == 8 ? Double(int & 0xff) / 255 : 1
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}
