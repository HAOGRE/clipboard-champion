import AppKit
import ApplicationServices
import Luminare
import SwiftUI

struct ClipboardView: View {
    @ObservedObject var model: ClipboardViewModel
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var searchFocused: Bool
    @State private var hoveredItemID: UUID?

    private var isDark: Bool { colorScheme == .dark }
    private var panelWidth: CGFloat { model.isPreviewExpanded ? 900 : 560 }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                CommandHeader(
                    model: model,
                    focused: $searchFocused,
                    isDark: isDark
                )

                if model.visibleScopes.count > 1 {
                    TypographicScopeStrip(
                        scopes: model.visibleScopes,
                        selectedScope: $model.scope,
                        isDark: isDark
                    )
                }

                Divider()
                    .opacity(isDark ? 0.34 : 0.55)

                HStack(spacing: 0) {
                    ClipListPane(
                        model: model,
                        isDark: isDark,
                        hoveredItemID: $hoveredItemID
                    )
                    .frame(width: model.isPreviewExpanded ? 518 : 560)

                    if model.isPreviewExpanded {
                        Divider()
                            .opacity(isDark ? 0.34 : 0.55)

                        InspectorPreviewView(
                            item: model.selectedItem,
                            blobCache: model.store.blobCache,
                            onTogglePin: { model.togglePin($0) },
                            onCopyString: { value, label in model.copyRawString(value, label: label) },
                            onCopyItem: { item, paste in
                                model.copy(item, paste: paste, dismissAfter: paste)
                            },
                            onPastePlain: { item in
                                model.copy(item, paste: true, plainText: true, dismissAfter: true)
                            },
                            onOpenActions: { model.toggleActionPalette() },
                            onOpenOrReveal: { model.openOrReveal($0) },
                            onUpdateNote: { item, note in model.setNote(note, for: item) },
                            onApplyTransform: { kind in
                                model.applyTransform(kind, paste: true)
                            },
                            editNoteToken: model.editNoteToken,
                            resignAnnotationToken: model.resignAnnotationToken,
                            onEditingAnnotationChanged: { editing in
                                model.isEditingAnnotation = editing
                            }
                        )
                        .frame(width: 381)
                        .transition(.opacity)
                    }
                }
                .frame(maxHeight: .infinity)

                Divider()
                    .opacity(isDark ? 0.34 : 0.55)

                HUDFooterBar(
                    model: model,
                    isDark: isDark,
                    onOpenSettings: onOpenSettings
                )
            }
            .glassPanelChrome(cornerRadius: 14)
            .blur(radius: model.isActionPalettePresented ? 1.5 : 0)
            .allowsHitTesting(!model.isActionPalettePresented)

            if model.isActionPalettePresented {
                Color.black.opacity(isDark ? 0.42 : 0.18)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onTapGesture {
                        model.closeActionPalette()
                    }
                    .transition(.opacity)

                ActionPaletteView(
                    actions: model.availableActions,
                    query: $model.actionQuery,
                    selectedIndex: $model.actionSelectedIndex,
                    onClose: { model.closeActionPalette() },
                    onExecute: { action in model.executeAction(action) }
                )
                .frame(width: 470, height: 390)
                .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        }
        .frame(width: panelWidth, height: 480)
        .animation(.spring(response: 0.22, dampingFraction: 0.88), value: model.isActionPalettePresented)
        .onAppear {
            searchFocused = true
            if model.selectedID == nil {
                model.selectedID = model.filteredItems.first?.id
            }
        }
        .onChange(of: model.isActionPalettePresented) { _, presented in
            if !presented {
                searchFocused = true
            }
        }
        .onChange(of: model.presentationToken) { _, _ in
            searchFocused = true
        }
        .onChange(of: model.resignAnnotationToken) { _, _ in
            searchFocused = true
        }
    }
}

// MARK: - Pure Spotlight Search Bar

private struct CommandHeader: View {
    @ObservedObject var model: ClipboardViewModel
    var focused: FocusState<Bool>.Binding
    let isDark: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("Search…", text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 16.5, weight: .regular))
                .focused(focused)
                .frame(maxWidth: .infinity)

            if !model.searchText.isEmpty {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }

            if !model.pasteStack.isEmpty {
                Button {
                    model.popAndPasteNextFromStack()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.stack.3d.up.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("\(model.pasteStack.count)")
                            .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3)
                    .background(Color.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Paste next item from Stack (⌃⇧S)")
            }

            Button {
                model.togglePreview()
            } label: {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(model.isPreviewExpanded ? Color.accentColor : .secondary)
                    .frame(width: 26, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(
                                model.isPreviewExpanded
                                    ? Color.accentColor.opacity(isDark ? 0.20 : 0.12)
                                    : Color.primary.opacity(isDark ? 0.05 : 0.035)
                            )
                    )
            }
            .buttonStyle(.plain)
            .help("Quick Look Preview (Space / ⌘Y)")
        }
        .padding(.horizontal, 16)
        .padding(.top, 13)
        .padding(.bottom, 9)
    }
}

// MARK: - Linear-Style Typographic Scope Tabs

private struct TypographicScopeStrip: View {
    let scopes: [FilterScope]
    @Binding var selectedScope: FilterScope
    let isDark: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(scopes) { scope in
                    let isActive = selectedScope == scope
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            selectedScope = scope
                        }
                    } label: {
                        VStack(spacing: 5) {
                            Text(scope.shortLabel)
                                .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                                .foregroundStyle(isActive ? Color.primary : Color.secondary)

                            Rectangle()
                                .fill(isActive ? Color.accentColor : Color.clear)
                                .frame(height: 2)
                                .clipShape(Capsule())
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 17)
        }
    }
}

// MARK: - Focused Virtualized Stream

private struct ClipListPane: View {
    @ObservedObject var model: ClipboardViewModel
    let isDark: Bool
    @Binding var hoveredItemID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            if model.monitor.isPaused {
                HStack(spacing: 6) {
                    Circle().fill(.orange).frame(width: 6, height: 6)
                    Text("Monitoring Paused")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Resume") {
                        model.monitor.setPaused(false)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(isDark ? 0.14 : 0.09))
            }

            if model.filteredItems.isEmpty {
                emptyListState
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(model.filteredItems.enumerated()), id: \.element.id) { index, item in
                                ClipRowView(
                                    item: item,
                                    matchedRanges: model.matchedRanges(for: item),
                                    searchQuery: model.searchText,
                                    panelOpenedAt: model.panelOpenedAt,
                                    blobCache: model.store.blobCache,
                                    isSelected: item.id == model.selectedID,
                                    isHovered: hoveredItemID == item.id,
                                    isQueuedInStack: model.pasteStack.contains(where: { $0.id == item.id }),
                                    shortcutNumber: index < 9 ? index + 1 : nil,
                                    isDark: isDark,
                                    onSelect: {
                                        model.selectedID = item.id
                                    },
                                    onPaste: {
                                        model.selectedID = item.id
                                        model.copy(item, paste: true, dismissAfter: true)
                                    },
                                    onPreview: {
                                        model.selectedID = item.id
                                        model.togglePreview()
                                    },
                                    onTogglePin: {
                                        model.togglePin(item)
                                    }
                                )
                                .id(item.id)
                                .onHover { hovering in
                                    hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
                                }
                                .contextMenu {
                                    Button("Paste") { model.copy(item, paste: true, dismissAfter: true) }
                                    Button("Paste as Plain Text") { model.copy(item, paste: true, plainText: true, dismissAfter: true) }
                                    Button("Copy") { model.copy(item, paste: false, dismissAfter: false) }
                                    Button("Quick Look") {
                                        model.selectedID = item.id
                                        model.isPreviewExpanded = true
                                    }
                                    Divider()
                                    Button(item.isPinned ? "Unpin" : "Pin") { model.togglePin(item) }
                                    Button("Edit Note") {
                                        model.selectedID = item.id
                                        model.isPreviewExpanded = true
                                        model.requestEditNote()
                                    }
                                    Button("Add to Paste Stack") { model.pushToStack(item) }
                                    if item.kind == .file {
                                        Button("Show in Finder") { model.reveal(item) }
                                    } else if item.kind == .link {
                                        Button("Open Link") { model.openOrReveal(item) }
                                    }
                                    Divider()
                                    Button("Delete", role: .destructive) { model.store.delete(item) }
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                    }
                    .onChange(of: model.selectedID) { _, id in
                        if let id {
                            withAnimation(.easeOut(duration: 0.12)) {
                                proxy.scrollTo(id, anchor: .center)
                            }
                        }
                    }
                    .onChange(of: model.presentationToken) { _, _ in
                        if let first = model.filteredItems.first?.id {
                            proxy.scrollTo(first, anchor: .top)
                        }
                    }
                }
            }
        }
    }

    private var emptyListState: some View {
        VStack(spacing: 8) {
            Image(systemName: model.searchText.isEmpty ? "clipboard" : "magnifyingglass")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.tertiary)
            Text(model.searchText.isEmpty ? "Nothing copied yet" : "No matches")
                .font(.system(size: 13.5, weight: .semibold))
            Text(model.searchText.isEmpty
                 ? "Copy anything in any app and it will appear here."
                 : "Try a shorter keyword or press Tab to switch filter.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 230)
            if !model.searchText.isEmpty || model.scope != .all {
                Button("Clear Filter") {
                    model.searchText = ""
                    model.scope = .all
                }
                .buttonStyle(.luminareCompact)
                .luminareHorizontalPadding(10)
                .luminareMinHeight(24)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

// MARK: - First-Principles Information-Bearing Row

private struct ClipRowView: View {
    let item: ClipboardItem
    let matchedRanges: [Range<String.Index>]
    let searchQuery: String
    let panelOpenedAt: Date
    let blobCache: ImageBlobCache
    let isSelected: Bool
    let isHovered: Bool
    let isQueuedInStack: Bool
    let shortcutNumber: Int?
    let isDark: Bool
    let onSelect: () -> Void
    let onPaste: () -> Void
    let onPreview: () -> Void
    let onTogglePin: () -> Void

    private static let boxRuleRegex = try! NSRegularExpression(pattern: #"[─━═—_]{5,}"#)

    var body: some View {
        HStack(spacing: 11) {
            leadingAnchor

            contentColumn
                .frame(maxWidth: .infinity, alignment: .leading)

            trailingMeta
        }
        .padding(.horizontal, 10)
        .padding(.vertical, item.kind == .image ? 6 : 8)
        .background(rowBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isSelected
                        ? Color.accentColor.opacity(isDark ? 0.45 : 0.32)
                        : Color.clear,
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                onPaste()
            } else {
                onSelect()
            }
        }
    }

    // MARK: Leading Anchor (Information-Bearing Only!)

    @ViewBuilder
    private var leadingAnchor: some View {
        switch item.kind {
        case .image:
            Group {
                if let thumb = blobCache.thumbnail(for: item) {
                    Image(nsImage: thumb)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    ZStack {
                        ClipKind.image.accentColor.opacity(isDark ? 0.16 : 0.10)
                        Image(systemName: "photo")
                            .font(.system(size: 13))
                            .foregroundStyle(ClipKind.image.accentColor)
                    }
                }
            }
            .frame(width: 60, height: 38)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isDark ? 0.16 : 0.11), lineWidth: 0.5)
            )

        case .color:
            ZStack {
                CheckeredBackground(cellSize: 4)
                if let parsed = ParsedColor(string: item.content) {
                    parsed.swiftUIColor
                }
            }
            .frame(width: 24, height: 24)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isDark ? 0.22 : 0.14), lineWidth: 0.6)
            )

        case .file:
            if let firstPath = item.filePaths.first {
                Image(nsImage: blobCache.fileIcon(forPath: firstPath))
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 24, height: 24)
            } else {
                Image(systemName: "doc")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }

        case .text, .code, .link:
            if let appIcon = blobCache.appIcon(forBundleID: item.sourceBundleID) {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(item.kind == .link ? ClipKind.link.accentColor : .secondary)
                    .frame(width: 22, height: 22)
            }
        }
    }

    private var fallbackSymbol: String {
        switch item.kind {
        case .link: "link"
        case .code: "chevron.left.forwardslash.chevron.right"
        default: "doc.plaintext"
        }
    }

    // MARK: Center Content (Clean Single-Stream Typography)

    @ViewBuilder
    private var contentColumn: some View {
        HStack(spacing: 6) {
            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
            if isQueuedInStack {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.accentColor)
            }

            switch item.kind {
            case .color:
                if let parsed = ParsedColor(string: item.content) {
                    HStack(spacing: 8) {
                        Text(parsed.hexString.uppercased())
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.primary)
                        Text(parsed.rgbString)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text(item.content)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                }

            case .file:
                let firstPath = item.filePaths.first ?? item.content
                let fileName = URL(fileURLWithPath: firstPath).lastPathComponent
                let parent = (URL(fileURLWithPath: firstPath).deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
                HStack(spacing: 7) {
                    Text(fileName.isEmpty ? firstPath : fileName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(item.filePaths.count > 1 ? "+\(item.filePaths.count - 1) · \(parent)" : parent)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }

            case .link:
                let cleanURL = displayURLString(item.content)
                HStack(spacing: 6) {
                    Image(systemName: "link")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(ClipKind.link.accentColor)
                    HighlightedSnippetText(
                        text: cleanURL,
                        ranges: computeRanges(in: cleanURL),
                        font: .system(size: 12.75, weight: .medium),
                        lineLimit: 1,
                        isSelected: isSelected
                    )
                    .foregroundStyle(.primary)
                }

            case .image:
                VStack(alignment: .leading, spacing: 2) {
                    if let ocr = item.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty {
                        HighlightedSnippetText(
                            text: normalizeSnippet(ocr),
                            ranges: computeRanges(in: normalizeSnippet(ocr)),
                            font: .system(size: 12.5, weight: .medium),
                            lineLimit: 2,
                            isSelected: isSelected
                        )
                        .foregroundStyle(.primary)
                    } else {
                        Text("Screenshot")
                            .font(.system(size: 12.75, weight: .medium))
                            .foregroundStyle(.primary)
                    }
                    if let dim = item.metadata?.dimensionLabel {
                        Text(dim)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }

            case .code:
                let snippet = normalizeSnippet(item.displayText)
                HStack(spacing: 6) {
                    HighlightedSnippetText(
                        text: snippet,
                        ranges: computeRanges(in: snippet),
                        font: .system(size: 12.25, weight: .medium, design: .monospaced),
                        lineLimit: 1,
                        isSelected: isSelected
                    )
                    .foregroundStyle(.primary)
                    if let lang = item.metadata?.detectedLanguage {
                        Text(lang.uppercased())
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(ClipKind.code.accentColor)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1.5)
                            .background(
                                ClipKind.code.accentColor.opacity(isDark ? 0.17 : 0.11),
                                in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                            )
                            .fixedSize()
                    }
                }

            case .text:
                let snippet = normalizeSnippet(item.displayText)
                let isMono = isTechnicalSnippet(snippet)
                HighlightedSnippetText(
                    text: snippet,
                    ranges: computeRanges(in: snippet),
                    font: isMono
                        ? .system(size: 12.5, weight: .medium, design: .monospaced)
                        : .system(size: 13, weight: .medium),
                    lineLimit: 2,
                    isSelected: isSelected
                )
                .foregroundStyle(.primary)
            }

            if item.sensitivity != .normal {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.orange)
                    .help("Sensitive clip (auto-expires)")
            }
        }
    }

    // MARK: Trailing Meta

    @ViewBuilder
    private var trailingMeta: some View {
        if isHovered {
            HStack(spacing: 3.5) {
                Button(action: onPreview) {
                    Image(systemName: "eye")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(isDark ? 0.08 : 0.06), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("Quick Look (Space / ⌘Y)")

                Button(action: onTogglePin) {
                    Image(systemName: item.isPinned ? "pin.slash.fill" : "pin")
                        .font(.system(size: 10))
                        .foregroundStyle(item.isPinned ? .orange : .secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(isDark ? 0.08 : 0.06), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help(item.isPinned ? "Unpin (⌘P)" : "Pin (⌘P)")

                Button(action: onPaste) {
                    Image(systemName: "return")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 22, height: 22)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("Paste (↩)")
            }
        } else {
            HStack(spacing: 7) {
                Text(RelativeTimeFormatter.compact(from: item.updatedAt, now: panelOpenedAt))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .fixedSize()

                if let shortcutNumber {
                    KeycapBadge("⌘\(shortcutNumber)", active: isSelected, compact: true)
                }
            }
        }
    }

    // MARK: Formatting Helpers

    private func normalizeSnippet(_ raw: String) -> String {
        let collapsed = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        let range = NSRange(location: 0, length: (collapsed as NSString).length)
        let ruleCleaned = Self.boxRuleRegex.stringByReplacingMatches(
            in: collapsed,
            options: [],
            range: range,
            withTemplate: "───"
        )
        return ruleCleaned
            .split(omittingEmptySubsequences: true, whereSeparator: { $0 == " " })
            .joined(separator: " ")
    }

    private func displayURLString(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("https://") { s.removeFirst(8) }
        else if s.hasPrefix("http://") { s.removeFirst(7) }
        return s
    }

    private func isTechnicalSnippet(_ snippet: String) -> Bool {
        snippet.hasPrefix("--") || snippet.hasPrefix("/") || snippet.hasPrefix("~/")
    }

    private func computeRanges(in text: String) -> [Range<String.Index>] {
        if text == item.displayText {
            return matchedRanges
        }
        let tokens = searchQuery
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !$0.contains(":") }
        guard !tokens.isEmpty else { return [] }
        var ranges: [Range<String.Index>] = []
        for token in tokens {
            var searchStart = text.startIndex
            while searchStart < text.endIndex,
                  let found = text.range(of: token, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<text.endIndex) {
                ranges.append(found)
                searchStart = found.upperBound
            }
        }
        return ranges
    }

    private var rowBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(
                isSelected
                    ? Color.accentColor.opacity(isDark ? 0.24 : 0.12)
                    : (isHovered ? Color.primary.opacity(isDark ? 0.055 : 0.04) : Color.clear)
            )
    }
}

// MARK: - Bottom HUD Footer

private struct HUDFooterBar: View {
    @ObservedObject var model: ClipboardViewModel
    let isDark: Bool
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            hint("↩", "Paste")
            hint(model.searchText.isEmpty ? "Space" : "⌘Y", "Preview")
            hint("⌘K", "Actions")
            hint("⌘P", "Pin")

            Spacer()

            if let toast = model.toastMessage {
                Button {
                    if model.toastIsWarning {
                        model.onOpenAccessibilitySettings?()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: model.toastIsWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 10.5))
                        Text(toast)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(model.toastIsWarning ? (isDark ? Color(red: 0.99, green: 0.90, blue: 0.54) : Color(red: 0.47, green: 0.21, blue: 0.06)) : .green)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(
                        model.toastIsWarning
                            ? (isDark ? Color(red: 0.47, green: 0.21, blue: 0.06).opacity(0.65) : Color(red: 1.0, green: 0.953, blue: 0.78))
                            : Color.green.opacity(isDark ? 0.18 : 0.12),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                model.toastIsWarning ? Color(red: 0.96, green: 0.62, blue: 0.04).opacity(isDark ? 0.55 : 0.85) : .clear,
                                lineWidth: 0.75
                            )
                    )
                }
                .buttonStyle(.plain)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
            } else if !model.isAccessibilityTrusted {
                Button {
                    model.onOpenAccessibilitySettings?()
                } label: {
                    HStack(spacing: 4.5) {
                        Image(systemName: "hand.raised.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("Enable Auto-Paste")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(isDark ? Color(red: 0.99, green: 0.90, blue: 0.54) : Color(red: 0.47, green: 0.21, blue: 0.06))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(
                        isDark
                            ? Color(red: 0.47, green: 0.21, blue: 0.06).opacity(0.65)
                            : Color(red: 1.0, green: 0.953, blue: 0.78),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color(red: 0.96, green: 0.62, blue: 0.04).opacity(isDark ? 0.55 : 0.85), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 22)
                    .background(Color.primary.opacity(isDark ? 0.06 : 0.045), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help("Preferences (⌘,)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            KeycapBadge(key, compact: true)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
    }
}
