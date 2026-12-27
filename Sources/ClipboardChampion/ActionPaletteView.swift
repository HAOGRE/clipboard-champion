import SwiftUI

// MARK: - Action Palette Model

public struct ActionPaletteItem: Identifiable, Sendable {
    public enum ActionKind: Sendable {
        case paste
        case pastePlain
        case copy
        case openOrReveal
        case togglePin
        case editNote
        case addToStack
        case popAndPasteStack
        case clearStack
        case transform(PasteTransformKind)
        case copyOCR
        case delete
        case clearUnpinned
    }

    public let id: String
    public let section: String
    public let title: String
    public let subtitle: String?
    public let symbol: String
    public let shortcutHint: String?
    public let isDestructive: Bool
    public let kind: ActionKind

    public init(
        id: String,
        section: String,
        title: String,
        subtitle: String? = nil,
        symbol: String,
        shortcutHint: String? = nil,
        isDestructive: Bool = false,
        kind: ActionKind
    ) {
        self.id = id
        self.section = section
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.shortcutHint = shortcutHint
        self.isDestructive = isDestructive
        self.kind = kind
    }
}

// MARK: - Action Palette Catalog

public enum ActionPaletteCatalog {
    public static let sectionOrder: [String] = [
        "Paste & Copy",
        "Smart Transforms",
        "Organize",
        "Danger"
    ]

    public static func buildActions(
        for item: ClipboardItem?,
        pasteStackCount: Int,
        query: String
    ) -> [ActionPaletteItem] {
        var list: [ActionPaletteItem] = []

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !trimmed.isEmpty

        if let item {
            // Paste & Copy
            list.append(ActionPaletteItem(
                id: "paste",
                section: "Paste & Copy",
                title: "Paste to Active App",
                subtitle: "Insert into the frontmost window",
                symbol: "arrow.up.doc.on.clipboard",
                shortcutHint: "↩",
                kind: .paste
            ))

            if item.kind != .image && item.kind != .file {
                list.append(ActionPaletteItem(
                    id: "paste-plain",
                    section: "Paste & Copy",
                    title: "Paste as Plain Text",
                    subtitle: "Strip formatting before pasting",
                    symbol: "doc.plaintext",
                    shortcutHint: "⇧↩",
                    kind: .pastePlain
                ))
            }

            list.append(ActionPaletteItem(
                id: "copy",
                section: "Paste & Copy",
                title: "Copy to Clipboard",
                subtitle: "Copy without closing the panel",
                symbol: "doc.on.doc",
                shortcutHint: "⌘C",
                kind: .copy
            ))

            if item.kind == .link {
                list.append(ActionPaletteItem(
                    id: "open-link",
                    section: "Paste & Copy",
                    title: "Open in Browser",
                    subtitle: item.metadata?.urlHost ?? "Open URL in default browser",
                    symbol: "safari",
                    shortcutHint: "⌘O",
                    kind: .openOrReveal
                ))
            } else if item.kind == .file {
                list.append(ActionPaletteItem(
                    id: "reveal-file",
                    section: "Paste & Copy",
                    title: "Reveal in Finder",
                    subtitle: "Select file in a Finder window",
                    symbol: "folder",
                    shortcutHint: "⌘O",
                    kind: .openOrReveal
                ))
            }

            if item.kind == .image,
               let ocr = item.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines),
               !ocr.isEmpty {
                list.append(ActionPaletteItem(
                    id: "copy-ocr",
                    section: "Paste & Copy",
                    title: "Copy OCR Text",
                    subtitle: String(ocr.prefix(64)),
                    symbol: "text.viewfinder",
                    kind: .copyOCR
                ))
            }

            // Smart Transforms — pre-validated, high-signal by default; full catalog when searching.
            for transform in PasteTransformKind.allCases where transform != .copyOCR && transform != .plainText {
                guard transform.isApplicable(to: item) else { continue }
                guard shouldIncludeTransform(transform, for: item, isSearching: isSearching) else { continue }
                list.append(ActionPaletteItem(
                    id: "transform-\(transform.rawValue)",
                    section: "Smart Transforms",
                    title: transform.title,
                    subtitle: transform.subtitle,
                    symbol: transform.symbol,
                    shortcutHint: transform.shortcutHint,
                    kind: .transform(transform)
                ))
            }

            // Organize
            list.append(ActionPaletteItem(
                id: "toggle-pin",
                section: "Organize",
                title: item.isPinned ? "Unpin Clip" : "Pin Clip",
                subtitle: item.isPinned ? "Allow normal expiration" : "Keep permanently in history",
                symbol: item.isPinned ? "pin.slash" : "pin.fill",
                shortcutHint: "⌘P",
                kind: .togglePin
            ))

            list.append(ActionPaletteItem(
                id: "edit-note",
                section: "Organize",
                title: (item.note?.isEmpty == false) ? "Edit Note" : "Add Note",
                subtitle: "Attach a private note to this clip",
                symbol: "note.text",
                shortcutHint: "⌘E",
                kind: .editNote
            ))

            list.append(ActionPaletteItem(
                id: "add-stack",
                section: "Organize",
                title: "Add to Paste Stack",
                subtitle: pasteStackCount > 0 ? "\(pasteStackCount) item(s) queued" : "Queue clips for sequential pasting",
                symbol: "square.stack.3d.up.badge.plus",
                shortcutHint: "⌃S",
                kind: .addToStack
            ))
        }

        if pasteStackCount > 0 {
            list.append(ActionPaletteItem(
                id: "pop-stack",
                section: "Organize",
                title: "Paste Next from Stack",
                subtitle: "\(pasteStackCount) queued clip(s) remaining",
                symbol: "square.stack.3d.down.forward.fill",
                shortcutHint: "⌃⇧S",
                kind: .popAndPasteStack
            ))

            list.append(ActionPaletteItem(
                id: "clear-stack",
                section: "Organize",
                title: "Clear Paste Stack",
                subtitle: "Discard all \(pasteStackCount) queued clip(s)",
                symbol: "square.stack.3d.up.slash",
                kind: .clearStack
            ))
        }

        // Danger
        if item != nil {
            list.append(ActionPaletteItem(
                id: "delete",
                section: "Danger",
                title: "Delete Clip",
                subtitle: "Remove this clip from history",
                symbol: "trash",
                shortcutHint: "⌘⌫",
                isDestructive: true,
                kind: .delete
            ))
        }

        if isSearching {
            list.append(ActionPaletteItem(
                id: "clear-unpinned",
                section: "Danger",
                title: "Clear Unpinned History",
                subtitle: "Keep pinned clips and delete everything else",
                symbol: "trash.slash",
                isDestructive: true,
                kind: .clearUnpinned
            ))
        }

        guard isSearching else { return list }

        let scored: [(item: ActionPaletteItem, score: Int)] = list.compactMap { action in
            guard let score = matchScore(query: trimmed, action: action) else { return nil }
            return (action, score)
        }
        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.item.title < rhs.item.title
            }
            .map(\.item)
    }

    private static func shouldIncludeTransform(
        _ transform: PasteTransformKind,
        for item: ClipboardItem,
        isSearching: Bool
    ) -> Bool {
        if isSearching {
            // Progressive disclosure: typing in ⌘K unlocks the full applicable catalog.
            return true
        }

        switch transform {
        case .prettyJSON, .minifyJSON:
            return PasteTransformKind.prettyJSON.isApplicable(to: item)
        case .base64Decode:
            guard case .success(let decoded) = transform.apply(to: item) else { return false }
            let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && decoded != item.content
        case .urlDecode:
            guard item.content.contains("%"),
                  case .success(let decoded) = transform.apply(to: item) else { return false }
            return decoded != item.content
        case .extractURLs:
            guard item.kind != .link,
                  case .success(let urls) = transform.apply(to: item) else { return false }
            return !urls.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .sortUniqueLines, .trimLines:
            return item.content.contains("\n")
        case .colorHEX, .colorRGB, .colorHSL, .colorSwiftUI:
            return item.kind == .color
        default:
            // Keep low-value conversions (sha256, case styles, encoders) searchable on demand.
            return false
        }
    }

    private static func matchScore(query: String, action: ActionPaletteItem) -> Int? {
        let q = query.lowercased()
        let title = action.title.lowercased()
        let subtitle = (action.subtitle ?? "").lowercased()
        let section = action.section.lowercased()

        if title == q { return 1000 }
        if title.hasPrefix(q) { return 800 }
        if title.contains(q) { return 600 }
        if subtitle.contains(q) { return 380 }
        if section.contains(q) { return 260 }

        // Ordered character subsequence match (fuzzy) on title
        var searchIndex = title.startIndex
        var matched = 0
        var consecutiveBonus = 0
        var lastIndex: String.Index?
        for ch in q {
            guard let found = title[searchIndex...].firstIndex(of: ch) else {
                return nil
            }
            matched += 1
            if let last = lastIndex, title.index(after: last) == found {
                consecutiveBonus += 18
            }
            lastIndex = found
            searchIndex = title.index(after: found)
        }
        return matched > 0 ? 100 + consecutiveBonus : nil
    }
}

// MARK: - Action Palette View

struct ActionPaletteView: View {
    let actions: [ActionPaletteItem]
    @Binding var query: String
    @Binding var selectedIndex: Int
    let onClose: () -> Void
    let onExecute: (ActionPaletteItem) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isSearchFocused: Bool

    private var isDark: Bool { colorScheme == .dark }

    private var groupedSections: [(section: String, items: [(globalIndex: Int, action: ActionPaletteItem)])] {
        var buckets: [String: [(Int, ActionPaletteItem)]] = [:]
        for (idx, action) in actions.enumerated() {
            buckets[action.section, default: []].append((idx, action))
        }
        let orderedKeys = ActionPaletteCatalog.sectionOrder.filter { buckets[$0] != nil }
        let extraKeys = buckets.keys.filter { !ActionPaletteCatalog.sectionOrder.contains($0) }.sorted()
        return (orderedKeys + extraKeys).compactMap { key in
            buckets[key].map { (key, $0) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchHeader

            Divider()
                .opacity(isDark ? 0.45 : 0.7)

            if actions.isEmpty {
                emptyState
            } else {
                resultsList
            }

            Divider()
                .opacity(isDark ? 0.4 : 0.65)

            footerBar
        }
        .frame(width: 470)
        .frame(maxHeight: 410)
        .glassPanelChrome(cornerRadius: 14)
        .shadow(
            color: Color.black.opacity(isDark ? 0.60 : 0.24),
            radius: 30,
            x: 0,
            y: 16
        )
        .onAppear {
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "command")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.accentColor.opacity(isDark ? 0.20 : 0.12))
                )

            TextField("Search actions, transforms, organize…", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, weight: .medium))
                .focused($isSearchFocused)
                .onSubmit {
                    guard actions.indices.contains(selectedIndex) else { return }
                    onExecute(actions[selectedIndex])
                }
                .onChange(of: query) { _, _ in
                    selectedIndex = 0
                }

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Button(action: onClose) {
                KeycapBadge("Esc", compact: true)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(groupedSections, id: \.section) { group in
                        Text(group.section.uppercased())
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.top, 9)
                            .padding(.bottom, 3)

                        ForEach(group.items, id: \.action.id) { entry in
                            actionRow(entry.action, isSelected: entry.globalIndex == selectedIndex)
                                .id(entry.globalIndex)
                                .onTapGesture {
                                    selectedIndex = entry.globalIndex
                                    onExecute(entry.action)
                                }
                                .onHover { hovering in
                                    if hovering {
                                        selectedIndex = entry.globalIndex
                                    }
                                }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            .onChange(of: selectedIndex) { _, newValue in
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private func actionRow(_ action: ActionPaletteItem, isSelected: Bool) -> some View {
        let iconColor: Color = action.isDestructive
            ? .red
            : (isSelected ? Color.accentColor : .secondary)

        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .fill(
                        action.isDestructive
                            ? Color.red.opacity(isSelected ? 0.22 : 0.11)
                            : (isSelected
                                ? Color.accentColor.opacity(isDark ? 0.26 : 0.14)
                                : (isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.045)))
                    )
                Image(systemName: action.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(iconColor)
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(action.title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(action.isDestructive ? Color.red : Color.primary)
                    .lineLimit(1)

                if let subtitle = action.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if let hint = action.shortcutHint {
                KeycapBadge(hint, active: isSelected, compact: true)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        action.isDestructive
                            ? Color.red.opacity(isDark ? 0.18 : 0.10)
                            : (isDark ? Color.white.opacity(0.11) : Color.accentColor.opacity(0.10))
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                action.isDestructive
                                    ? Color.red.opacity(0.35)
                                    : Color.accentColor.opacity(isDark ? 0.40 : 0.28),
                                lineWidth: 0.75
                            )
                    }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.secondary)
            Text("No matching actions")
                .font(.system(size: 13, weight: .semibold))
            Text("Try searching for \"JSON\", \"pin\", \"URL\", or \"copy\".")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                KeycapBadge("↑↓", compact: true)
                Text("Navigate")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                KeycapBadge("↩", compact: true)
                Text("Run")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                KeycapBadge("Esc", compact: true)
                Text("Close")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(actions.count) action\(actions.count == 1 ? "" : "s")")
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
