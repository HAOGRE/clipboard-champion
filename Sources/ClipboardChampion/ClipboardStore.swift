import Foundation
import Combine
import AppKit

@MainActor
public final class ClipboardStore: ObservableObject {
    @Published public private(set) var items: [ClipboardItem] = []
    @Published public var preferences: ClipboardPreferences { didSet { savePreferences() } }

    private let baseURL: URL
    private let itemsURL: URL
    private let preferencesURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(directory: URL? = nil) {
        let root = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClipboardChampion", isDirectory: true)
        baseURL = root
        itemsURL = root.appendingPathComponent("clips.json")
        preferencesURL = root.appendingPathComponent("preferences.json")
        preferences = ClipboardPreferences()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        load()
    }

    public func add(_ item: ClipboardItem) {
        guard !items.contains(where: { $0.fingerprint == item.fingerprint }) else {
            if let index = items.firstIndex(where: { $0.fingerprint == item.fingerprint }) {
                var existing = items[index]
                existing.updatedAt = .now
                items[index] = existing
                sortAndTrim()
                save()
            }
            return
        }
        items.insert(item, at: 0)
        sortAndTrim()
        save()
    }

    public func update(_ item: ClipboardItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index] = item
        sortAndTrim()
        save()
    }

    public func delete(_ item: ClipboardItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    public func clearUnpinned() {
        items.removeAll { !$0.isPinned }
        save()
    }

    public func clearAll() {
        items.removeAll()
        save()
    }

    public func togglePinned(_ item: ClipboardItem) {
        var changed = item
        changed.isPinned.toggle()
        changed.updatedAt = .now
        update(changed)
    }

    public func toggleFavorite(_ item: ClipboardItem) {
        var changed = item
        changed.isFavorite.toggle()
        changed.updatedAt = .now
        update(changed)
    }

    public func markUsed(_ item: ClipboardItem) {
        var changed = item
        changed.usageCount += 1
        changed.lastUsedAt = .now
        changed.updatedAt = .now
        update(changed)
    }

    public func export(to url: URL) throws {
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(items).write(to: url, options: .atomic)
    }

    public func importFrom(url: URL) throws {
        let incoming = try decoder.decode([ClipboardItem].self, from: Data(contentsOf: url))
        var fingerprints = Set(items.map(\.fingerprint))
        for item in incoming where !fingerprints.contains(item.fingerprint) {
            items.append(item)
            fingerprints.insert(item.fingerprint)
        }
        sortAndTrim()
        save()
    }

    private func sortAndTrim() {
        items = items.filter { !$0.isExpired }
        items.sort {
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            return $0.updatedAt > $1.updatedAt
        }
        let pinned = items.filter(\.isPinned)
        let unpinned = items.filter { !$0.isPinned }.prefix(max(0, preferences.maxItems - pinned.count))
        items = pinned + unpinned
    }

    private func load() {
        if let data = try? Data(contentsOf: preferencesURL), let stored = try? decoder.decode(ClipboardPreferences.self, from: data) {
            preferences = stored
        }
        if let data = try? Data(contentsOf: itemsURL), let stored = try? decoder.decode([ClipboardItem].self, from: data) {
            items = stored
            sortAndTrim()
        }
    }

    private func save() {
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: itemsURL, options: .atomic)
    }

    private func savePreferences() {
        guard let data = try? encoder.encode(preferences) else { return }
        try? data.write(to: preferencesURL, options: .atomic)
    }
}

public enum ClipboardClassifier {
    private static let urlDetector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let sensitivePatterns = [
        #"(?i)^(sk|pk)_[a-z0-9]{20,}$"#,
        #"(?i)bearer\s+[a-z0-9._\-]+"#,
        #"(?i)(password|passwd|secret|private key|api key)\s*[:=]"#,
        #"-----BEGIN (RSA |OPENSSH |EC )?PRIVATE KEY-----"#
    ]

    public static func classify(text: String) -> (kind: ClipKind, sensitivity: ClipSensitivity) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = urlDetector.firstMatch(in: trimmed, options: [], range: NSRange(location: 0, length: (trimmed as NSString).length)), match.range.length == (trimmed as NSString).length {
            return (.link, sensitivity(for: trimmed))
        }
        if trimmed.range(of: #"^#[0-9a-fA-F]{6,8}$"#, options: .regularExpression) != nil {
            return (.color, sensitivity(for: trimmed))
        }
        return (.text, sensitivity(for: trimmed))
    }

    public static func sensitivity(for text: String) -> ClipSensitivity {
        for pattern in sensitivePatterns where text.range(of: pattern, options: .regularExpression) != nil { return .secret }
        if text.count > 20 && text.range(of: #"^[A-Za-z0-9+/=_-]{24,}$"#, options: .regularExpression) != nil { return .sensitive }
        return .normal
    }

    public static func fingerprint(kind: ClipKind, content: String, auxiliary: String? = nil) -> String {
        let input = "\(kind.rawValue)|\(content)|\(auxiliary ?? "")"
        var hash: UInt64 = 1469598103934665603
        for byte in input.utf8 { hash ^= UInt64(byte); hash &*= 1099511628211 }
        return String(hash, radix: 16)
    }
}
