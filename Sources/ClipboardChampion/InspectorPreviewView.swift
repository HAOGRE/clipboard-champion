import AppKit
import Luminare
import SwiftUI

struct InspectorPreviewView: View {
    let item: ClipboardItem?
    let blobCache: ImageBlobCache
    let onTogglePin: (ClipboardItem) -> Void
    let onCopyString: (String, String) -> Void
    let onCopyItem: (ClipboardItem, Bool) -> Void
    let onPastePlain: (ClipboardItem) -> Void
    let onOpenActions: () -> Void
    let onOpenOrReveal: (ClipboardItem) -> Void
    let onUpdateNote: (ClipboardItem, String) -> Void
    let onApplyTransform: (PasteTransformKind) -> Void
    var editNoteToken: UUID = UUID()
    var resignAnnotationToken: UUID = UUID()
    var onEditingAnnotationChanged: ((Bool) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isNoteFocused: Bool
    @State private var draftNote = ""
    @State private var isEditingNote = false

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        Group {
            if let item {
                inspectorContent(for: item)
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: item?.id) { _, _ in
            draftNote = item?.note ?? ""
            isEditingNote = false
            isNoteFocused = false
        }
        .onChange(of: item?.note) { _, newValue in
            let incoming = newValue ?? ""
            if incoming != draftNote {
                draftNote = incoming
            }
        }
        .onChange(of: isNoteFocused) { _, focused in
            onEditingAnnotationChanged?(focused)
            if !focused && isEditingNote {
                if let item { onUpdateNote(item, draftNote) }
                isEditingNote = false
            }
        }
        .onChange(of: editNoteToken) { _, _ in
            guard item != nil else { return }
            draftNote = item?.note ?? ""
            isEditingNote = true
            DispatchQueue.main.async {
                isNoteFocused = true
            }
        }
        .onChange(of: resignAnnotationToken) { _, _ in
            isNoteFocused = false
            isEditingNote = false
        }
        .onAppear {
            draftNote = item?.note ?? ""
        }
    }

    // MARK: - Main Content

    private func inspectorContent(for item: ClipboardItem) -> some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 11) {
                    inlineHeaderRow(for: item)

                    heroPreview(for: item)

                    metadataFooter(for: item)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }

            Divider()
                .opacity(isDark ? 0.36 : 0.60)

            bottomActionStrip(for: item)
        }
    }

    // MARK: - Lightweight Inline Header

    private func inlineHeaderRow(for item: ClipboardItem) -> some View {
        HStack(spacing: 8) {
            SemanticKindPill(
                kind: item.kind,
                subtitle: item.kind == .code ? (item.metadata?.detectedLanguage?.uppercased() ?? "CODE") : nil
            )

            if item.sensitivity != .normal {
                sensitivityBadge(for: item)
            }

            Spacer(minLength: 4)

            Button {
                onTogglePin(item)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10.5, weight: .semibold))
                    if item.isPinned {
                        Text("Pinned")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                }
                .foregroundStyle(item.isPinned ? Color.orange : Color.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(item.isPinned ? Color.orange.opacity(isDark ? 0.16 : 0.11) : Color.primary.opacity(isDark ? 0.05 : 0.04))
                )
            }
            .buttonStyle(.plain)
            .help(item.isPinned ? "Unpin (⌘P)" : "Pin (⌘P)")
        }
    }

    private func sensitivityBadge(for item: ClipboardItem) -> some View {
        let tint: Color = item.sensitivity == .secret ? .red : .orange
        return HStack(spacing: 4) {
            Image(systemName: item.sensitivity == .secret ? "lock.shield.fill" : "exclamationmark.shield.fill")
                .font(.system(size: 9.5, weight: .semibold))
            Text(sensitivityLabel(for: item))
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule(style: .continuous).fill(tint.opacity(isDark ? 0.17 : 0.12)))
        .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.28), lineWidth: 0.75))
    }

    private func sensitivityLabel(for item: ClipboardItem) -> String {
        if let expires = item.expiresAt {
            let remaining = max(0, Int(expires.timeIntervalSinceNow))
            if remaining >= 3600 {
                return "\(item.sensitivity.label) · \(remaining / 3600)h"
            } else if remaining >= 60 {
                return "\(item.sensitivity.label) · \(remaining / 60)m"
            } else {
                return "\(item.sensitivity.label) · <1m"
            }
        }
        return item.sensitivity.label
    }

    // MARK: - Semantic Hero Cards

    @ViewBuilder
    private func heroPreview(for item: ClipboardItem) -> some View {
        switch item.kind {
        case .code:
            codeHeroCard(for: item)
        case .color:
            colorHeroCard(for: item)
        case .link:
            linkHeroCard(for: item)
        case .image:
            imageHeroCard(for: item)
        case .file:
            fileHeroCard(for: item)
        case .text:
            textHeroCard(for: item)
        }
    }

    // 1. Code Hero
    private func codeHeroCard(for item: ClipboardItem) -> some View {
        let language = item.metadata?.detectedLanguage
        let isJSON = (language?.lowercased() == "json") || PasteTransformKind.prettyJSON.isApplicable(to: item)
        let lines = item.content.components(separatedBy: "\n")
        let gutterLines = min(lines.count, 180)
        let highlighted = CodeSyntaxHighlighter.shared.highlight(
            item.content,
            language: language,
            colorScheme: colorScheme
        )

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text((language?.uppercased() ?? "SOURCE"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(ClipKind.code.accentColor)

                Text("\(lines.count) line\(lines.count == 1 ? "" : "s")")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)

                Spacer()

                if isJSON {
                    Button {
                        onApplyTransform(.prettyJSON)
                    } label: {
                        Label("Format JSON", systemImage: "curlybraces.square")
                            .font(.system(size: 10.5, weight: .medium))
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(.luminareCompact)
                    .luminareCompactButtonCornerRadius(5)
                    .luminareHorizontalPadding(6)
                    .luminareMinHeight(20)
                }

                Button {
                    onCopyString(item.content, "Copied code")
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.vertical, 2)
                }
                .buttonStyle(.luminareCompact)
                .luminareCompactButtonCornerRadius(5)
                .luminareHorizontalPadding(6)
                .luminareMinHeight(20)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.035))

            Divider()
                .opacity(isDark ? 0.35 : 0.6)

            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .trailing, spacing: 0) {
                        ForEach(1...max(1, gutterLines), id: \.self) { num in
                            Text("\(num)")
                                .font(.system(size: 10.2, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .frame(height: 15.0)
                        }
                    }
                    .padding(.vertical, 10)
                    .padding(.leading, 9)
                    .padding(.trailing, 3)

                    Rectangle()
                        .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                        .frame(width: 0.75)
                        .padding(.vertical, 6)

                    Text(highlighted)
                        .font(.system(size: 10.8, design: .monospaced))
                        .lineSpacing(2.0)
                        .textSelection(.enabled)
                        .padding(.vertical, 10)
                        .padding(.trailing, 18)
                }
            }
            .frame(maxHeight: 270)
            .background(isDark ? Color(red: 0.085, green: 0.095, blue: 0.13).opacity(0.88) : Color.white.opacity(0.88))
            .overlay(alignment: .trailing) {
                LinearGradient(
                    colors: [
                        .clear,
                        isDark ? Color(red: 0.085, green: 0.095, blue: 0.13).opacity(0.92) : Color.white.opacity(0.92)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 16)
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.09),
                    lineWidth: 0.75
                )
        }
    }

    // 2. Color Hero
    @ViewBuilder
    private func colorHeroCard(for item: ClipboardItem) -> some View {
        if let parsed = ParsedColor(string: item.content) ?? item.metadata?.rgbHex.flatMap(ParsedColor.init(string:)) {
            let fg = parsed.preferredForeground
            let whiteRatio = parsed.contrastAgainstWhite
            let blackRatio = parsed.contrastAgainstBlack

            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .bottomLeading) {
                    CheckeredBackground(cellSize: 10)
                        .frame(height: 94)

                    parsed.swiftUIColor
                        .frame(height: 94)

                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(parsed.hexString)
                                .font(.system(size: 24, weight: .bold, design: .monospaced))
                                .foregroundStyle(fg)
                            if parsed.alpha < 0.999 {
                                Text("Opacity \(Int((parsed.alpha * 100).rounded()))%")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(fg.opacity(0.78))
                            }
                        }
                        Spacer()
                        Button {
                            onCopyString(parsed.hexString, "Copied \(parsed.hexString)")
                        } label: {
                            Image(systemName: "doc.on.doc.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(fg)
                                .padding(7)
                                .background(Circle().fill(fg.opacity(0.16)))
                        }
                        .buttonStyle(.plain)
                        .help("Copy HEX")
                    }
                    .padding(14)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.12), lineWidth: 0.75)
                }

                // WCAG 2.1 Contrast Badges
                HStack(spacing: 8) {
                    contrastBadge(
                        label: "vs White",
                        ratio: whiteRatio,
                        rating: parsed.wcagRating(for: whiteRatio),
                        sampleBG: .white,
                        sampleFG: parsed.swiftUIColor
                    )
                    contrastBadge(
                        label: "vs Black",
                        ratio: blackRatio,
                        rating: parsed.wcagRating(for: blackRatio),
                        sampleBG: .black,
                        sampleFG: parsed.swiftUIColor
                    )
                }

                // 4 One-Click Copy Chips
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                    colorCopyChip(title: "HEX", value: parsed.hexString)
                    colorCopyChip(title: "RGB", value: parsed.rgbString)
                    colorCopyChip(title: "HSL", value: parsed.hslString)
                    colorCopyChip(
                        title: "SwiftUI",
                        displayValue: String(format: "(%.2f, %.2f, %.2f)", parsed.red, parsed.green, parsed.blue),
                        value: parsed.swiftUILiteral
                    )
                }
            }
        } else {
            textHeroCard(for: item)
        }
    }

    private func contrastBadge(label: String, ratio: Double, rating: String, sampleBG: Color, sampleFG: Color) -> some View {
        let ratingColor: Color = switch rating {
        case "AAA": .green
        case "AA": .blue
        case "AA+": .teal
        default: .orange
        }
        return HStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(sampleBG)
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.gray.opacity(0.35), lineWidth: 0.5))
                Text("Aa")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(sampleFG)
            }
            .frame(width: 24, height: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(String(format: "%.2f:1", ratio))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
            }

            Spacer()

            Text(rating)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(ratingColor)
                .padding(.horizontal, 5.5)
                .padding(.vertical, 2)
                .background(Capsule().fill(ratingColor.opacity(isDark ? 0.18 : 0.13)))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .subtleCardSurface(cornerRadius: 9)
    }

    private func colorCopyChip(title: String, displayValue: String? = nil, value: String) -> some View {
        Button {
            onCopyString(value, "Copied \(title)")
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(ClipKind.color.accentColor)
                    Spacer()
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
                Text(displayValue ?? value)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .subtleCardSurface(cornerRadius: 9)
        }
        .buttonStyle(.plain)
        .help("Copy \(value)")
    }

    // 3. Link Hero
    private func linkHeroCard(for item: ClipboardItem) -> some View {
        let trimmed = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
        let components = URLComponents(string: trimmed)
        let host = components?.host ?? item.metadata?.urlHost ?? "URL"
        let path = components?.path ?? ""
        let queryItems = components?.queryItems ?? []
        let qrImage = QRCodeGenerator.image(from: trimmed, scale: 6)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: (components?.scheme == "https") ? "lock.fill" : "globe")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle((components?.scheme == "https") ? Color.green : ClipKind.link.accentColor)
                        Text(host)
                            .font(.system(size: 15, weight: .bold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Text(trimmed)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .textSelection(.enabled)

                    HStack(spacing: 6) {
                        Button {
                            onOpenOrReveal(item)
                        } label: {
                            Label("Open in Browser", systemImage: "arrow.up.right.square")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.vertical, 3)
                        }
                        .buttonStyle(.luminareCompact)
                        .luminareCompactButtonCornerRadius(6)
                        .luminareHorizontalPadding(8)
                        .luminareMinHeight(24)

                        Button {
                            onCopyString(trimmed, "Copied URL")
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11, weight: .medium))
                                .frame(width: 24, height: 22)
                        }
                        .buttonStyle(.luminareCompact)
                        .luminareCompactButtonCornerRadius(6)
                        .luminareHorizontalPadding(2)
                        .luminareMinHeight(24)
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 4)

                if let qrImage {
                    VStack(spacing: 3) {
                        Image(nsImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 82, height: 82)
                            .padding(5)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.75)
                            )
                        Text("Scan")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(12)
            .subtleCardSurface(cornerRadius: 12, isProminent: true)

            if (!path.isEmpty && path != "/") || !queryItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if !path.isEmpty && path != "/" {
                        HStack(alignment: .top, spacing: 8) {
                            Text("PATH")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .leading)
                            Text(path)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                            Spacer()
                        }
                    }

                    if !queryItems.isEmpty {
                        Divider().opacity(0.45)
                        Text("QUERY PARAMETERS")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)

                        ForEach(Array(queryItems.prefix(10).enumerated()), id: \.offset) { _, param in
                            HStack(alignment: .top, spacing: 8) {
                                Text(param.name)
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(ClipKind.link.accentColor)
                                    .frame(minWidth: 64, maxWidth: 110, alignment: .leading)
                                Text(param.value ?? "")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                                    .lineLimit(2)
                                Spacer()
                            }
                        }
                    }
                }
                .padding(10)
                .subtleCardSurface(cornerRadius: 10)
            }
        }
    }

    // 4. Image Hero
    private func imageHeroCard(for item: ClipboardItem) -> some View {
        let image = blobCache.fullImage(for: item)
        let ocr = item.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 10) {
            ZStack {
                CheckeredBackground(cellSize: 8)
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(8)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "photo")
                            .font(.system(size: 26))
                            .foregroundStyle(.secondary)
                        Text("Preview unavailable")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 156)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.09), lineWidth: 0.75)
            }

            HStack(spacing: 6) {
                if let dim = item.metadata?.dimensionLabel {
                    infoPill(symbol: "aspectratio", text: dim)
                }
                if let size = item.metadata?.formattedByteCount {
                    infoPill(symbol: "externaldrive", text: size)
                }
                Spacer()
            }

            if let ocr, !ocr.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Recognized Text (OCR)", systemImage: "text.viewfinder")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(ClipKind.image.accentColor)
                        Spacer()
                        Button {
                            onCopyString(ocr, "Copied OCR text")
                        } label: {
                            Label("Copy OCR", systemImage: "doc.on.doc")
                                .font(.system(size: 10.5, weight: .medium))
                                .padding(.vertical, 2)
                        }
                        .buttonStyle(.luminareCompact)
                        .luminareCompactButtonCornerRadius(5)
                        .luminareHorizontalPadding(6)
                        .luminareMinHeight(20)
                    }

                    Text(ocr)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .lineLimit(6)
                }
                .padding(10)
                .subtleCardSurface(cornerRadius: 10)
            }
        }
    }

    // 5. File Hero
    private func fileHeroCard(for item: ClipboardItem) -> some View {
        let paths = item.filePaths
        let firstPath = paths.first ?? item.content
        let firstURL = URL(fileURLWithPath: firstPath)
        let exists = FileManager.default.fileExists(atPath: firstPath)
        let attrs = try? FileManager.default.attributesOfItem(atPath: firstPath)
        let byteSize = (attrs?[.size] as? NSNumber)?.int64Value

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(nsImage: blobCache.fileIcon(forPath: firstPath))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 3) {
                    Text(firstURL.lastPathComponent.isEmpty ? firstPath : firstURL.lastPathComponent)
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(2)

                    Text(firstURL.deletingLastPathComponent().path)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.head)

                    HStack(spacing: 6) {
                        infoPill(
                            symbol: exists ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                            text: exists ? "Exists" : "Missing",
                            tint: exists ? .green : .orange
                        )
                        if let byteSize {
                            infoPill(
                                symbol: "doc",
                                text: ByteCountFormatter.string(fromByteCount: byteSize, countStyle: .file)
                            )
                        }
                    }
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .subtleCardSurface(cornerRadius: 12, isProminent: true)

            if paths.count > 1 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(paths.count) FILES")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)

                    ForEach(Array(paths.enumerated()), id: \.offset) { _, path in
                        HStack(spacing: 8) {
                            Image(nsImage: blobCache.fileIcon(forPath: path))
                                .resizable()
                                .frame(width: 18, height: 18)
                            Text(URL(fileURLWithPath: path).lastPathComponent)
                                .font(.system(size: 11.5, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            if !FileManager.default.fileExists(atPath: path) {
                                Text("Missing")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
                .padding(10)
                .subtleCardSurface(cornerRadius: 10)
            }

            Button {
                onOpenOrReveal(item)
            } label: {
                Label(paths.count > 1 ? "Reveal Files in Finder" : "Reveal in Finder", systemImage: "folder")
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.luminareCompact)
            .luminareCompactButtonCornerRadius(8)
            .luminareMinHeight(28)
        }
    }

    // 6. Text Hero
    private func textHeroCard(for item: ClipboardItem) -> some View {
        let text = item.content
        let lines = text.isEmpty ? 0 : text.components(separatedBy: "\n").count
        let looksStructured = text.contains("\t") || (lines >= 3 && (text.contains("  ") || text.contains(": ")))

        return ScrollView(.vertical, showsIndicators: true) {
            Text(text)
                .font(
                    looksStructured
                        ? .system(size: 12, design: .monospaced)
                        : .system(size: 13.5, design: .default)
                )
                .lineSpacing(4)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
        }
        .frame(minHeight: 120, maxHeight: 300)
        .subtleCardSurface(cornerRadius: 12, isProminent: true)
    }

    private func infoPill(symbol: String, text: String, tint: Color = .secondary) -> some View {
        HStack(spacing: 3.5) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .semibold))
            Text(text)
                .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 3)
        .background(Capsule(style: .continuous).fill(isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.045)))
    }

    // MARK: - Calm Provenance & Conditional Note

    private func metadataFooter(for item: ClipboardItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Single calm provenance line
            HStack(spacing: 7) {
                if let appIcon = blobCache.appIcon(forBundleID: item.sourceBundleID) {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 17, height: 17)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                } else {
                    Image(systemName: "app.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 17, height: 17)
                }

                Text(item.sourceApp ?? "Clipboard")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text("·")
                    .foregroundStyle(.quaternary)

                Text(Self.dateFormatter.string(from: item.updatedAt))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if item.usageCount > 1 {
                    Text("Used \(item.usageCount)×")
                        .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 2)

            // Note card shown only when a note exists or user invokes ⌘E
            if isEditingNote || (item.note?.isEmpty == false) {
                HStack(spacing: 7) {
                    Image(systemName: "note.text")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    if isEditingNote {
                        TextField("Write a note… (Return to save, Esc to cancel)", text: $draftNote)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5))
                            .focused($isNoteFocused)
                            .onSubmit {
                                onUpdateNote(item, draftNote)
                                isEditingNote = false
                                isNoteFocused = false
                            }
                    } else if let note = item.note, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.primary.opacity(0.88))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                draftNote = note
                                isEditingNote = true
                                DispatchQueue.main.async {
                                    isNoteFocused = true
                                }
                            }
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .subtleCardSurface(cornerRadius: 8)
            }
        }
    }

    // MARK: - Bottom Action Strip (Paste + ONE Contextual Superpower + More ⌘K)

    private func bottomActionStrip(for item: ClipboardItem) -> some View {
        HStack(spacing: 8) {
            Button {
                onCopyItem(item, true)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.doc.on.clipboard")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Paste")
                        .font(.system(size: 12, weight: .semibold))
                    Text("↩")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.24)))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.accentColor, Color.accentColor.opacity(0.84)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                )
                .shadow(color: Color.accentColor.opacity(isDark ? 0.35 : 0.25), radius: 5, y: 2)
            }
            .buttonStyle(.plain)

            contextualSuperpowerButton(for: item)

            Spacer(minLength: 6)

            Button(action: onOpenActions) {
                HStack(spacing: 5) {
                    Text("More")
                        .font(.system(size: 11.5, weight: .medium))
                    KeycapBadge("⌘K", compact: true)
                }
                .frame(height: 28)
            }
            .buttonStyle(.luminareCompact)
            .luminareCompactButtonCornerRadius(8)
            .luminareHorizontalPadding(8)
            .luminareMinHeight(28)
            .fixedSize(horizontal: true, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func contextualSuperpowerButton(for item: ClipboardItem) -> some View {
        if item.kind == .code, PasteTransformKind.prettyJSON.isApplicable(to: item) {
            superpowerPill(title: "Format JSON", symbol: "curlybraces.square") {
                onApplyTransform(.prettyJSON)
            }
        } else if item.kind == .image, let ocr = item.ocrText, !ocr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            superpowerPill(title: "Paste Text", symbol: "text.viewfinder", keyHint: "⇧↩") {
                onPastePlain(item)
            }
        } else if item.kind == .link {
            superpowerPill(title: "Open Link", symbol: "safari", keyHint: "⌘O") {
                onOpenOrReveal(item)
            }
        } else if item.kind == .file {
            superpowerPill(title: "Show in Finder", symbol: "folder", keyHint: "⌘O") {
                onOpenOrReveal(item)
            }
        } else if item.kind == .color, let parsed = ParsedColor(string: item.content) {
            superpowerPill(title: "Copy HEX", symbol: "doc.on.doc") {
                onCopyString(parsed.hexString, "Copied \(parsed.hexString)")
            }
        } else {
            superpowerPill(title: "Copy", symbol: "doc.on.doc", keyHint: "⌘C") {
                onCopyItem(item, false)
            }
        }
    }

    private func superpowerPill(title: String, symbol: String, keyHint: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                if let keyHint {
                    KeycapBadge(keyHint, compact: true)
                }
            }
            .frame(height: 28)
        }
        .buttonStyle(.luminareCompact)
        .luminareCompactButtonCornerRadius(8)
        .luminareHorizontalPadding(9)
        .luminareMinHeight(28)
        .fixedSize(horizontal: true, vertical: true)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(isDark ? 0.14 : 0.09))
                    .frame(width: 58, height: 58)
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(Color.accentColor.opacity(0.85))
            }

            VStack(spacing: 4) {
                Text("Select a clip to inspect")
                    .font(.system(size: 14, weight: .semibold))
                Text("Preview code with syntax highlighting, color WCAG contrast, link QR codes, OCR text, and file metadata.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 250)
            }

            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    KeycapBadge("↑↓", compact: true)
                    Text("Select")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 4) {
                    KeycapBadge("⌘K", compact: true)
                    Text("Actions")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 4)
        }
        .padding(24)
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()
}
