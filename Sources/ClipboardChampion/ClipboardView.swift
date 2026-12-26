import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ClipboardView: View {
    @ObservedObject var model: ClipboardViewModel
    let onShortcutChanged: (UInt32, UInt32) -> Void
    let onPaste: () -> Void
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            SearchBar(model: model, focused: $searchFocused)
            Divider()
            HStack(spacing: 0) {
                QuickHistory(model: model, onPaste: onPaste)
                    .frame(minWidth: 430, idealWidth: 470)
                Divider()
                QuickPreview(model: model)
                    .frame(width: 270)
            }
            Divider()
            FooterBar(model: model)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(width: 760, height: 520)
        .onAppear {
            searchFocused = true
            if model.selectedID == nil { model.selectedID = model.filteredItems.first?.id }
        }
        .onChange(of: model.searchText) { _, _ in
            if let id = model.selectedID, model.filteredItems.contains(where: { $0.id == id }) == false {
                model.selectedID = model.filteredItems.first?.id
            }
        }
        .sheet(isPresented: $model.isSettingsPresented) {
            SettingsView(model: model, onShortcutChanged: onShortcutChanged)
        }
    }
}

private struct SearchBar: View {
    @ObservedObject var model: ClipboardViewModel
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.title3).foregroundStyle(.secondary)
            TextField("Search your clipboard", text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 18, weight: .regular))
                .focused(focused)
            if !model.searchText.isEmpty {
                Button { model.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain)
            }
            Menu {
                ForEach([FilterScope.all, .pinned, .favorites, .today, .text, .links, .images, .files]) { scope in
                    Button {
                        model.scope = scope
                    } label: {
                        Label(scope.label, systemImage: scope.symbol)
                    }
                }
            } label: {
                Label(model.scope.label, systemImage: model.scope.symbol)
                    .font(.caption.weight(.medium))
            }
            .menuStyle(.borderlessButton)
        }
        .padding(.horizontal, 18).padding(.vertical, 15)
        .glassPanel(cornerRadius: 14)
        .padding(.horizontal, 10).padding(.vertical, 8)
    }
}

private struct QuickHistory: View {
    @ObservedObject var model: ClipboardViewModel
    let onPaste: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.scope == .all ? "Recent clips" : model.scope.label)
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text("\(model.filteredItems.count)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 15).padding(.vertical, 9)

            if model.filteredItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clipboard").font(.system(size: 28)).foregroundStyle(.tertiary)
                    Text("Nothing here yet").font(.headline)
                    Text("Copy something in any app to see it here.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(model.filteredItems.enumerated()), id: \.element.id) { index, item in
                                QuickRow(item: item,
                                         selected: item.id == model.selectedID,
                                         shortcutNumber: index < 9 ? index + 1 : nil)
                                    .id(item.id)
                                    .onTapGesture {
                                        model.selectedID = item.id
                                        model.copy(item, paste: true)
                                        onPaste()
                                    }
                                    .contextMenu {
                                        Button("Copy") { model.copy(item) }
                                        Button("Paste") { model.copy(item, paste: true); onPaste() }
                                        Button(item.isPinned ? "Unpin" : "Pin") { model.togglePin(item) }
                                        Button("Delete", role: .destructive) { model.store.delete(item) }
                                    }
                            }
                        }
                        .padding(.horizontal, 8).padding(.bottom, 8)
                    }
                    .onChange(of: model.selectedID) { _, id in
                        if let id { withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id, anchor: .center) } }
                    }
                }
            }
        }
    }
}

private struct QuickRow: View {
    let item: ClipboardItem
    let selected: Bool
    let shortcutNumber: Int?
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            ClipThumbnail(item: item)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if item.isPinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange) }
                    if item.isFavorite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow) }
                    Text(item.displayText.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(2)
                }
                HStack(spacing: 5) {
                    Text(item.sourceApp ?? "Unknown app")
                    Text("·")
                    Text(item.createdAt, style: .relative)
                    if item.sensitivity != .normal { Image(systemName: "eye.slash.fill").foregroundStyle(.orange) }
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if let shortcutNumber {
                Text("⌘\(shortcutNumber)")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(selected ? Color.white.opacity(0.18) : Color.secondary.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 5))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .background(selected ? Color.accentColor.opacity(0.18) : (isHovered ? Color.primary.opacity(0.06) : .clear),
                    in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            if isHovered { RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.10), lineWidth: 1) }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

private struct QuickPreview: View {
    @ObservedObject var model: ClipboardViewModel

    var body: some View {
        if let item = model.selectedItem {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Label(item.kind.label, systemImage: item.kind.symbol)
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Button { model.toggleFavorite(item) } label: {
                            Image(systemName: item.isFavorite ? "star.fill" : "star")
                                .foregroundStyle(item.isFavorite ? .yellow : .secondary)
                        }.buttonStyle(.plain)
                        Button { model.togglePin(item) } label: {
                            Image(systemName: item.isPinned ? "pin.fill" : "pin")
                                .foregroundStyle(item.isPinned ? .orange : .secondary)
                        }.buttonStyle(.plain)
                    }
                    if item.kind == .image,
                       let data = Data(base64Encoded: item.content),
                       let image = NSImage(data: data) {
                        Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 170)
                            .frame(maxWidth: .infinity).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    } else {
                        Text(item.displayText)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                            .lineLimit(12)
                    }
                    Text(item.sourceApp ?? "Unknown app")
                        .font(.caption).foregroundStyle(.secondary)
                    if let ocr = item.ocrText, !ocr.isEmpty {
                        Divider()
                        Text("OCR").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(ocr).font(.caption).textSelection(.enabled)
                    }
                }
                .padding(15)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "arrow.left").font(.title2).foregroundStyle(.tertiary)
                Text("Select a clip").font(.headline)
                Text("Press a number or Return to paste.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct FooterBar: View {
    @ObservedObject var model: ClipboardViewModel
    var body: some View {
        HStack(spacing: 13) {
            Text("↑↓ select").font(.caption2)
            Text("⌘1–9 paste").font(.caption2)
            Text("↩ paste").font(.caption2)
            Spacer()
            Text("Local only").font(.caption2.weight(.medium)).foregroundStyle(.green)
            Button { model.isSettingsPresented = true } label: {
                Image(systemName: "gearshape").font(.caption)
            }.buttonStyle(.plain)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 15).padding(.vertical, 9)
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
        .frame(width: 34, height: 34)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }
}

private struct SettingsView: View {
    @ObservedObject var model: ClipboardViewModel
    let onShortcutChanged: (UInt32, UInt32) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Settings").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Divider()
            Form {
                Section("Open history") {
                    Picker("Keyboard shortcut", selection: Binding(
                        get: { ShortcutPreset.matching(keyCode: model.store.preferences.hotKeyCode,
                                                       modifiers: model.store.preferences.hotKeyModifiers) },
                        set: { preset in
                            model.store.preferences.hotKeyCode = preset.keyCode
                            model.store.preferences.hotKeyModifiers = preset.modifiers
                            onShortcutChanged(preset.keyCode, preset.modifiers)
                        })) {
                        ForEach(ShortcutPreset.allCases) { preset in Text(preset.label).tag(preset) }
                    }
                    Text("The shortcut opens this focused paste panel.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("History") {
                    Stepper("Keep up to \(model.store.preferences.maxItems) clips",
                            value: Binding(get: { model.store.preferences.maxItems },
                                          set: { model.store.preferences.maxItems = $0 }),
                            in: 100...10000, step: 100)
                    Toggle("Ignore likely secrets",
                           isOn: Binding(get: { model.store.preferences.ignoreSensitive },
                                         set: { model.store.preferences.ignoreSensitive = $0 }))
                    Toggle("Keep images",
                           isOn: Binding(get: { model.store.preferences.showImages },
                                         set: { model.store.preferences.showImages = $0 }))
                }
                Section("Privacy") {
                    Text("Everything stays on this Mac. No account or network connection is required.")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("Pasting into another app may require Accessibility permission.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(24).frame(width: 470, height: 390)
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
        .init(regularFileWithContents: try JSONEncoder().encode(items))
    }
}

private extension View {
    @ViewBuilder
    func glassPanel(cornerRadius: CGFloat) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
        }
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
