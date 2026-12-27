import Foundation
import AppKit

public enum ClipKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case text, code, link, image, file, color

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .text: "Text"
        case .code: "Code"
        case .link: "Link"
        case .image: "Image"
        case .file: "File"
        case .color: "Color"
        }
    }

    public var symbol: String {
        switch self {
        case .text: "doc.text"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .link: "link"
        case .image: "photo"
        case .file: "folder"
        case .color: "paintpalette"
        }
    }

    public var accentToken: String {
        switch self {
        case .text: "slate"
        case .code: "violet"
        case .link: "cyan"
        case .image: "emerald"
        case .file: "amber"
        case .color: "pink"
        }
    }
}

public enum ClipSensitivity: String, Codable, CaseIterable, Sendable {
    case normal, sensitive, secret

    public var label: String {
        switch self {
        case .normal: "Normal"
        case .sensitive: "Sensitive"
        case .secret: "Secret"
        }
    }
}

public struct ClipMetadata: Codable, Hashable, Sendable {
    public var detectedLanguage: String?
    public var imageWidth: Int?
    public var imageHeight: Int?
    public var byteCount: Int?
    public var blobKey: String?
    public var thumbKey: String?
    public var characterCount: Int?
    public var lineCount: Int?
    public var urlHost: String?
    public var rgbHex: String?

    public init(
        detectedLanguage: String? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil,
        byteCount: Int? = nil,
        blobKey: String? = nil,
        thumbKey: String? = nil,
        characterCount: Int? = nil,
        lineCount: Int? = nil,
        urlHost: String? = nil,
        rgbHex: String? = nil
    ) {
        self.detectedLanguage = detectedLanguage
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.byteCount = byteCount
        self.blobKey = blobKey
        self.thumbKey = thumbKey
        self.characterCount = characterCount
        self.lineCount = lineCount
        self.urlHost = urlHost
        self.rgbHex = rgbHex
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        detectedLanguage = try container.decodeIfPresent(String.self, forKey: .detectedLanguage)
        imageWidth = try container.decodeIfPresent(Int.self, forKey: .imageWidth)
        imageHeight = try container.decodeIfPresent(Int.self, forKey: .imageHeight)
        byteCount = try container.decodeIfPresent(Int.self, forKey: .byteCount)
        blobKey = try container.decodeIfPresent(String.self, forKey: .blobKey)
        thumbKey = try container.decodeIfPresent(String.self, forKey: .thumbKey)
        characterCount = try container.decodeIfPresent(Int.self, forKey: .characterCount)
        lineCount = try container.decodeIfPresent(Int.self, forKey: .lineCount)
        urlHost = try container.decodeIfPresent(String.self, forKey: .urlHost)
        rgbHex = try container.decodeIfPresent(String.self, forKey: .rgbHex)
    }

    public var dimensionLabel: String? {
        guard let w = imageWidth, let h = imageHeight, w > 0, h > 0 else { return nil }
        return "\(w)×\(h)"
    }

    public var formattedByteCount: String? {
        guard let byteCount, byteCount >= 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file)
    }
}

public struct ClipboardItem: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public var updatedAt: Date
    public let kind: ClipKind
    public var content: String
    public var auxiliaryContent: String?
    public let sourceApp: String?
    public let sourceBundleID: String?
    public let fingerprint: String
    public var isPinned: Bool
    public var isFavorite: Bool
    public var tags: [String]
    public var sensitivity: ClipSensitivity
    public var ocrText: String?
    public var usageCount: Int
    public var lastUsedAt: Date?
    public var expiresAt: Date?
    public var note: String?
    public var metadata: ClipMetadata?

    public init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        updatedAt: Date = .now,
        kind: ClipKind,
        content: String,
        auxiliaryContent: String? = nil,
        sourceApp: String? = nil,
        sourceBundleID: String? = nil,
        fingerprint: String,
        isPinned: Bool = false,
        isFavorite: Bool = false,
        tags: [String] = [],
        sensitivity: ClipSensitivity = .normal,
        ocrText: String? = nil,
        usageCount: Int = 0,
        lastUsedAt: Date? = nil,
        expiresAt: Date? = nil,
        note: String? = nil,
        metadata: ClipMetadata? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.kind = kind
        self.content = content
        self.auxiliaryContent = auxiliaryContent
        self.sourceApp = sourceApp
        self.sourceBundleID = sourceBundleID
        self.fingerprint = fingerprint
        self.isPinned = isPinned
        self.isFavorite = isFavorite
        self.tags = tags
        self.sensitivity = sensitivity
        self.ocrText = ocrText
        self.usageCount = usageCount
        self.lastUsedAt = lastUsedAt
        self.expiresAt = expiresAt
        self.note = note
        self.metadata = metadata
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        kind = try c.decodeIfPresent(ClipKind.self, forKey: .kind) ?? .text
        content = try c.decode(String.self, forKey: .content)
        auxiliaryContent = try c.decodeIfPresent(String.self, forKey: .auxiliaryContent)
        sourceApp = try c.decodeIfPresent(String.self, forKey: .sourceApp)
        sourceBundleID = try c.decodeIfPresent(String.self, forKey: .sourceBundleID)
        fingerprint = try c.decode(String.self, forKey: .fingerprint)
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        sensitivity = try c.decodeIfPresent(ClipSensitivity.self, forKey: .sensitivity) ?? .normal
        ocrText = try c.decodeIfPresent(String.self, forKey: .ocrText)
        usageCount = try c.decodeIfPresent(Int.self, forKey: .usageCount) ?? 0
        lastUsedAt = try c.decodeIfPresent(Date.self, forKey: .lastUsedAt)
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        metadata = try c.decodeIfPresent(ClipMetadata.self, forKey: .metadata)
    }

    public var displayText: String {
        if kind == .image {
            if let ocrText, !ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ocrText
            }
            if let dim = metadata?.dimensionLabel {
                return "Image (\(dim))"
            }
            return "Image clip"
        }
        if kind == .file {
            let lines = content.components(separatedBy: "\n").filter { !$0.isEmpty }
            guard let first = lines.first else { return content }
            let name = URL(fileURLWithPath: first).lastPathComponent
            if lines.count > 1 {
                return "\(name) +\(lines.count - 1)"
            }
            return name.isEmpty ? first : name
        }
        return content
    }

    public var subtitle: String {
        let app = sourceApp ?? "Unknown app"
        if kind == .code, let lang = metadata?.detectedLanguage, !lang.isEmpty {
            return "\(lang.uppercased()) · \(app)"
        }
        if kind == .link, let host = metadata?.urlHost, !host.isEmpty {
            return "\(host) · \(app)"
        }
        if kind == .image, let dim = metadata?.dimensionLabel {
            return "\(dim) · \(app)"
        }
        return "\(kind.label) · \(app)"
    }

    public var isExpired: Bool {
        expiresAt.map { $0 < .now } ?? false
    }

    public var filePaths: [String] {
        guard kind == .file else { return [] }
        return content.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    public var isBlobBackedImage: Bool {
        kind == .image && (metadata?.blobKey != nil || content.hasPrefix("blob:"))
    }

    public var resolvedBlobKey: String? {
        if let key = metadata?.blobKey, !key.isEmpty { return key }
        if content.hasPrefix("blob:") {
            let key = String(content.dropFirst(5))
            return key.isEmpty ? nil : key
        }
        return nil
    }
}

public struct ClipboardPreferences: Codable, Equatable, Sendable {
    public var maxItems: Int = 5000
    public var ignoreSensitive: Bool = true
    public var retentionDays: Int = 0
    public var launchAtLogin: Bool = false
    public var hotKeyCode: UInt32 = 9 // V
    public var hotKeyModifiers: UInt32 = 0x0100 | 0x0200 // command + shift
    public var excludedBundleIDs: [String] = []
    public var showImages: Bool = true
    public var pasteByDefault: Bool = true
    public var singleClickPaste: Bool = false
    public var plainTextByDefault: Bool = false
    public var playSoundEffects: Bool = false
    public var panelCompactDensity: Bool = false

    public init(
        maxItems: Int = 5000,
        ignoreSensitive: Bool = true,
        retentionDays: Int = 0,
        launchAtLogin: Bool = false,
        hotKeyCode: UInt32 = 9,
        hotKeyModifiers: UInt32 = 0x0100 | 0x0200,
        excludedBundleIDs: [String] = [],
        showImages: Bool = true,
        pasteByDefault: Bool = true,
        singleClickPaste: Bool = false,
        plainTextByDefault: Bool = false,
        playSoundEffects: Bool = false,
        panelCompactDensity: Bool = false
    ) {
        self.maxItems = maxItems
        self.ignoreSensitive = ignoreSensitive
        self.retentionDays = retentionDays
        self.launchAtLogin = launchAtLogin
        self.hotKeyCode = hotKeyCode
        self.hotKeyModifiers = hotKeyModifiers
        self.excludedBundleIDs = excludedBundleIDs
        self.showImages = showImages
        self.pasteByDefault = pasteByDefault
        self.singleClickPaste = singleClickPaste
        self.plainTextByDefault = plainTextByDefault
        self.playSoundEffects = playSoundEffects
        self.panelCompactDensity = panelCompactDensity
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maxItems = try c.decodeIfPresent(Int.self, forKey: .maxItems) ?? 5000
        ignoreSensitive = try c.decodeIfPresent(Bool.self, forKey: .ignoreSensitive) ?? true
        retentionDays = try c.decodeIfPresent(Int.self, forKey: .retentionDays) ?? 0
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        hotKeyCode = try c.decodeIfPresent(UInt32.self, forKey: .hotKeyCode) ?? 9
        hotKeyModifiers = try c.decodeIfPresent(UInt32.self, forKey: .hotKeyModifiers) ?? (0x0100 | 0x0200)
        excludedBundleIDs = try c.decodeIfPresent([String].self, forKey: .excludedBundleIDs) ?? []
        showImages = try c.decodeIfPresent(Bool.self, forKey: .showImages) ?? true
        pasteByDefault = try c.decodeIfPresent(Bool.self, forKey: .pasteByDefault) ?? true
        singleClickPaste = try c.decodeIfPresent(Bool.self, forKey: .singleClickPaste) ?? false
        plainTextByDefault = try c.decodeIfPresent(Bool.self, forKey: .plainTextByDefault) ?? false
        playSoundEffects = try c.decodeIfPresent(Bool.self, forKey: .playSoundEffects) ?? false
        panelCompactDensity = try c.decodeIfPresent(Bool.self, forKey: .panelCompactDensity) ?? false
    }
}

public enum FilterScope: String, CaseIterable, Identifiable, Sendable {
    case all, pinned, favorites, code, text, links, images, files, colors, today

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: "All clips"
        case .pinned: "Pinned"
        case .favorites: "Favorites"
        case .code: "Code"
        case .text: "Text"
        case .links: "Links"
        case .images: "Images"
        case .files: "Files"
        case .colors: "Colors"
        case .today: "Today"
        }
    }

    public var shortLabel: String {
        switch self {
        case .all: "All"
        case .pinned: "Pinned"
        case .favorites: "Starred"
        case .code: "Code"
        case .text: "Text"
        case .links: "Links"
        case .images: "Images"
        case .files: "Files"
        case .colors: "Colors"
        case .today: "Today"
        }
    }

    public var symbol: String {
        switch self {
        case .all: "tray.full"
        case .pinned: "pin.fill"
        case .favorites: "star.fill"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .text: "text.alignleft"
        case .links: "link"
        case .images: "photo.on.rectangle"
        case .files: "doc"
        case .colors: "paintpalette"
        case .today: "calendar"
        }
    }

    public func matches(_ item: ClipboardItem) -> Bool {
        switch self {
        case .all: true
        case .pinned: item.isPinned
        case .favorites: item.isFavorite
        case .code: item.kind == .code
        case .text: item.kind == .text
        case .links: item.kind == .link
        case .images: item.kind == .image
        case .files: item.kind == .file
        case .colors: item.kind == .color
        case .today: Calendar.current.isDateInToday(item.createdAt)
        }
    }
}

public enum ShortcutPreset: String, CaseIterable, Identifiable, Sendable {
    case commandShiftV, commandShiftSpace, optionSpace, controlOptionV

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .commandShiftV: "⌘⇧V"
        case .commandShiftSpace: "⌘⇧Space"
        case .optionSpace: "⌥Space"
        case .controlOptionV: "⌃⌥V"
        }
    }

    public var keyCode: UInt32 {
        switch self {
        case .commandShiftV, .controlOptionV: 9
        case .commandShiftSpace, .optionSpace: 49
        }
    }

    public var modifiers: UInt32 {
        switch self {
        case .commandShiftV, .commandShiftSpace: 0x0100 | 0x0200
        case .optionSpace: 0x0800
        case .controlOptionV: 0x1000 | 0x0800
        }
    }

    public static func matching(keyCode: UInt32, modifiers: UInt32) -> ShortcutPreset {
        allCases.first { $0.keyCode == keyCode && $0.modifiers == modifiers } ?? .commandShiftV
    }

    public static func exactMatch(keyCode: UInt32, modifiers: UInt32) -> ShortcutPreset? {
        allCases.first { $0.keyCode == keyCode && $0.modifiers == modifiers }
    }
}
