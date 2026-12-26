import Foundation
import AppKit

public enum ClipKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case text, link, image, file, color
    public var id: String { rawValue }
    var label: String {
        switch self { case .text: "Text"; case .link: "Link"; case .image: "Image"; case .file: "File"; case .color: "Color" }
    }
    var symbol: String {
        switch self { case .text: "doc.text"; case .link: "link"; case .image: "photo"; case .file: "folder"; case .color: "paintpalette" }
    }
}

public enum ClipSensitivity: String, Codable, CaseIterable, Sendable {
    case normal, sensitive, secret
    var label: String {
        switch self { case .normal: "Normal"; case .sensitive: "Sensitive"; case .secret: "Secret" }
    }
}

public struct ClipboardItem: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public var updatedAt: Date
    public let kind: ClipKind
    public let content: String
    public let auxiliaryContent: String?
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

    public init(id: UUID = UUID(), createdAt: Date = .now, updatedAt: Date = .now, kind: ClipKind,
                content: String, auxiliaryContent: String? = nil, sourceApp: String? = nil,
                sourceBundleID: String? = nil, fingerprint: String, isPinned: Bool = false,
                isFavorite: Bool = false, tags: [String] = [], sensitivity: ClipSensitivity = .normal,
                ocrText: String? = nil, usageCount: Int = 0, lastUsedAt: Date? = nil,
                expiresAt: Date? = nil, note: String? = nil) {
        self.id = id; self.createdAt = createdAt; self.updatedAt = updatedAt; self.kind = kind
        self.content = content; self.auxiliaryContent = auxiliaryContent; self.sourceApp = sourceApp
        self.sourceBundleID = sourceBundleID; self.fingerprint = fingerprint; self.isPinned = isPinned
        self.isFavorite = isFavorite; self.tags = tags; self.sensitivity = sensitivity; self.ocrText = ocrText
        self.usageCount = usageCount; self.lastUsedAt = lastUsedAt; self.expiresAt = expiresAt; self.note = note
    }

    var displayText: String {
        if kind == .image { return ocrText?.isEmpty == false ? ocrText! : "Image clip" }
        if kind == .file { return content.components(separatedBy: "\n").first ?? content }
        return content
    }

    var subtitle: String {
        let app = sourceApp ?? "Unknown app"
        return "\(kind.label) · \(app)"
    }

    var isExpired: Bool { expiresAt.map { $0 < .now } ?? false }
}

public struct ClipboardPreferences: Codable {
    public var maxItems: Int = 1000
    public var ignoreSensitive: Bool = true
    public var retentionDays: Int = 0
    public var launchAtLogin: Bool = false
    public var hotKeyCode: UInt32 = 9 // V
    public var hotKeyModifiers: UInt32 = 0x0100 | 0x0200 // command + shift
    public var excludedBundleIDs: [String] = []
    public var showImages: Bool = true
}

public enum FilterScope: String, CaseIterable, Identifiable {
    case all, pinned, favorites, text, links, images, files, today
    public var id: String { rawValue }
    var label: String {
        switch self { case .all: "All clips"; case .pinned: "Pinned"; case .favorites: "Favorites"; case .text: "Text"; case .links: "Links"; case .images: "Images"; case .files: "Files"; case .today: "Today" }
    }
    var symbol: String {
        switch self { case .all: "tray.full"; case .pinned: "pin.fill"; case .favorites: "star.fill"; case .text: "text.alignleft"; case .links: "link"; case .images: "photo.on.rectangle"; case .files: "doc"; case .today: "calendar" }
    }
}

public enum ShortcutPreset: String, CaseIterable, Identifiable {
    case commandShiftV, commandShiftSpace, optionSpace, controlOptionV
    public var id: String { rawValue }
    var label: String {
        switch self {
        case .commandShiftV: "⌘⇧V"
        case .commandShiftSpace: "⌘⇧Space"
        case .optionSpace: "⌥Space"
        case .controlOptionV: "⌃⌥V"
        }
    }
    var keyCode: UInt32 {
        switch self { case .commandShiftV, .controlOptionV: 9; case .commandShiftSpace, .optionSpace: 49 }
    }
    var modifiers: UInt32 {
        switch self { case .commandShiftV, .commandShiftSpace: 0x0100 | 0x0200; case .optionSpace: 0x0800; case .controlOptionV: 0x1000 | 0x0800 }
    }
    static func matching(keyCode: UInt32, modifiers: UInt32) -> ShortcutPreset {
        allCases.first { $0.keyCode == keyCode && $0.modifiers == modifiers } ?? .commandShiftV
    }
}
