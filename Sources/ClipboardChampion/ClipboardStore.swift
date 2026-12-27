import AppKit
import Combine
import Foundation

@MainActor
public final class ClipboardStore: ObservableObject {
    @Published public private(set) var items: [ClipboardItem] = []
    @Published public var preferences: ClipboardPreferences {
        didSet {
            guard !isLoading else { return }
            let limitsChanged = oldValue.maxItems != preferences.maxItems
                || oldValue.retentionDays != preferences.retentionDays
            schedulePreferencesSave()
            if limitsChanged {
                enforceLimitsNow()
            }
        }
    }

    public let blobCache: ImageBlobCache
    public let searchIndex: SearchIndex

    private let baseURL: URL
    private let itemsURL: URL
    private let preferencesURL: URL
    private let writeQueue = DispatchQueue(label: "com.clipboardchampion.store.io", qos: .utility)

    // Sliding index over a single strictly chronological (updatedAt descending) array.
    // Pinned items stay in their chronological slot so All Clips / ⌘1…⌘9 always reflect
    // what you just copied, while remaining protected from trimming, expiration, and clearUnpinned().
    private var indexBase = 0
    private var idToSlot: [UUID: Int] = [:]
    private var fingerprintToID: [String: UUID] = [:]
    private var blobRefCounts: [String: Int] = [:]

    private var pendingSaveWorkItem: DispatchWorkItem?
    private var pendingPreferencesWorkItem: DispatchWorkItem?
    private var hasPendingItemsSave = false
    private var hasPendingPreferencesSave = false
    private var isLoading = false

    private static let saveDebounceInterval: TimeInterval = 0.15

    public init(directory: URL? = nil) {
        let root = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClipboardChampion", isDirectory: true)
        baseURL = root
        itemsURL = root.appendingPathComponent("clips.json")
        preferencesURL = root.appendingPathComponent("preferences.json")
        preferences = ClipboardPreferences()
        blobCache = ImageBlobCache(rootDirectory: root)
        searchIndex = SearchIndex()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        load()
    }

    public func add(_ item: ClipboardItem) {
        let now = Date()
        if let existingID = fingerprintToID[item.fingerprint], let existingIdx = indexOf(id: existingID) {
            var existing = items[existingIdx]
            existing.updatedAt = now
            applyUpdate(existing, at: existingIdx)
            return
        }

        guard !isExpired(item, now: now) else { return }

        fingerprintToID[item.fingerprint] = item.id
        incrementBlobRef(for: item)

        var local = items
        let target = insertionIndex(forUpdatedAt: item.updatedAt, in: 0..<local.count, in: local)
        insertChronological(item, at: target, in: &local)
        let trimmedOrphans = trimUnpinnedIfNeeded(in: &local)
        items = local

        if indexOf(id: item.id) != nil {
            searchIndex.upsert(item)
        }
        cleanupOrphanBlobs(trimmedOrphans)
        scheduleSave()
    }

    public func update(_ item: ClipboardItem) {
        guard let existingIdx = indexOf(id: item.id) else { return }
        if isExpired(item, now: Date()) {
            removeItem(at: existingIdx)
            scheduleSave()
            return
        }
        applyUpdate(item, at: existingIdx)
    }

    public func delete(_ item: ClipboardItem) {
        guard let existingIdx = indexOf(id: item.id) else { return }
        removeItem(at: existingIdx)
        scheduleSave()
    }

    public func clearUnpinned() {
        var surviving: [ClipboardItem] = []
        surviving.reserveCapacity(items.count)
        var removedKeys: [String] = []

        for item in items {
            if item.isPinned {
                surviving.append(item)
            } else if let key = item.resolvedBlobKey {
                removedKeys.append(key)
            }
        }

        guard surviving.count != items.count else { return }
        items = surviving
        reindexAll()
        searchIndex.rebuild(with: items)
        cleanupOrphanBlobs(removedKeys)
        scheduleSave()
    }

    public func clearAll() {
        items.removeAll()
        indexBase = 0
        idToSlot.removeAll()
        fingerprintToID.removeAll()
        blobRefCounts.removeAll()
        searchIndex.clear()
        blobCache.removeAllBlobs()
        scheduleSave()
    }

    public func togglePinned(_ item: ClipboardItem) {
        guard let idx = indexOf(id: item.id) else { return }
        var changed = items[idx]
        changed.isPinned.toggle()
        // Do NOT bump updatedAt when toggling pin so item stays in its natural chronological spot.
        applyUpdate(changed, at: idx)
    }

    public func toggleFavorite(_ item: ClipboardItem) {
        guard let idx = indexOf(id: item.id) else { return }
        var changed = items[idx]
        changed.isFavorite.toggle()
        applyUpdate(changed, at: idx)
    }

    public func markUsed(_ item: ClipboardItem) {
        guard let idx = indexOf(id: item.id) else { return }
        var changed = items[idx]
        let now = Date()
        changed.usageCount += 1
        changed.lastUsedAt = now
        changed.updatedAt = now
        applyUpdate(changed, at: idx)
    }

    public func pruneExpired() {
        enforceLimitsNow()
    }

    public func enforceLimitsNow() {
        let now = Date()
        let (trimmed, removedKeys) = sortAndTrim(items, now: now)
        guard trimmed.count != items.count else { return }
        items = trimmed
        reindexAll()
        searchIndex.rebuild(with: items)
        cleanupOrphanBlobs(removedKeys)
        scheduleSave()
    }

    @discardableResult
    public func removeItems(fromBundleIDs bundleIDs: Set<String>) -> Int {
        guard !bundleIDs.isEmpty else { return 0 }
        var surviving: [ClipboardItem] = []
        surviving.reserveCapacity(items.count)
        var removedKeys: [String] = []

        for item in items {
            if let bid = item.sourceBundleID, bundleIDs.contains(bid) {
                if let key = item.resolvedBlobKey {
                    removedKeys.append(key)
                }
            } else {
                surviving.append(item)
            }
        }

        let removedCount = items.count - surviving.count
        guard removedCount > 0 else { return 0 }
        items = surviving
        reindexAll()
        searchIndex.rebuild(with: items)
        cleanupOrphanBlobs(removedKeys)
        scheduleSave()
        return removedCount
    }

    public func flushSync() {
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        pendingPreferencesWorkItem?.cancel()
        pendingPreferencesWorkItem = nil

        let itemsSnapshot: [ClipboardItem]? = hasPendingItemsSave ? items : nil
        let prefsSnapshot: ClipboardPreferences? = hasPendingPreferencesSave ? preferences : nil
        hasPendingItemsSave = false
        hasPendingPreferencesSave = false

        let itemsTarget = itemsURL
        let prefsTarget = preferencesURL

        writeQueue.sync {
            if let prefsSnapshot {
                Self.encodeAndWritePreferences(prefsSnapshot, to: prefsTarget)
            }
            if let itemsSnapshot {
                Self.encodeAndWriteItems(itemsSnapshot, to: itemsTarget)
            }
        }
    }

    public func export(to url: URL) throws {
        flushSync()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(items).write(to: url, options: .atomic)
    }

    public func importFrom(url: URL) throws {
        let decoder = JSONDecoder()
        let incoming = try decoder.decode([ClipboardItem].self, from: Data(contentsOf: url))
        let now = Date()
        var seen = Set(fingerprintToID.keys)
        var merged = items

        for rawItem in incoming {
            guard !seen.contains(rawItem.fingerprint), !isExpired(rawItem, now: now) else { continue }
            let migrated = blobCache.migrateLegacyBase64IfNeeded(rawItem).item
            merged.append(migrated)
            seen.insert(migrated.fingerprint)
        }

        let (sorted, removedKeys) = sortAndTrim(merged, now: now)
        items = sorted
        reindexAll()
        searchIndex.rebuild(with: items)
        cleanupOrphanBlobs(removedKeys)
        scheduleSave()
    }

    // MARK: - Persistence

    private func load() {
        isLoading = true
        defer { isLoading = false }

        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: preferencesURL),
           let stored = try? decoder.decode(ClipboardPreferences.self, from: data) {
            preferences = stored
        }

        if let data = try? Data(contentsOf: itemsURL),
           let stored = try? decoder.decode([ClipboardItem].self, from: data) {
            let now = Date()
            var didMutate = false
            var candidates: [ClipboardItem] = []
            candidates.reserveCapacity(stored.count)
            var removedKeys: [String] = []

            for item in stored {
                if isExpired(item, now: now) {
                    didMutate = true
                    if let key = item.resolvedBlobKey {
                        removedKeys.append(key)
                    }
                    continue
                }
                let result = blobCache.migrateLegacyBase64IfNeeded(item)
                if result.migrated { didMutate = true }
                candidates.append(result.item)
            }

            let (sorted, trimmedKeys) = sortAndTrim(candidates, now: now)
            if sorted.count != stored.count { didMutate = true }
            removedKeys.append(contentsOf: trimmedKeys)

            items = sorted
            reindexAll()
            searchIndex.rebuild(with: items)
            cleanupOrphanBlobs(removedKeys)

            if didMutate {
                scheduleSave()
            }
        }
    }

    private func scheduleSave() {
        hasPendingItemsSave = true
        pendingSaveWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.hasPendingItemsSave else { return }
                self.pendingSaveWorkItem = nil
                self.hasPendingItemsSave = false
                let snapshot = self.items
                let url = self.itemsURL
                self.writeQueue.async {
                    Self.encodeAndWriteItems(snapshot, to: url)
                }
            }
        }
        pendingSaveWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDebounceInterval, execute: workItem)
    }

    private func schedulePreferencesSave() {
        hasPendingPreferencesSave = true
        pendingPreferencesWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.hasPendingPreferencesSave else { return }
                self.pendingPreferencesWorkItem = nil
                self.hasPendingPreferencesSave = false
                let snapshot = self.preferences
                let url = self.preferencesURL
                self.writeQueue.async {
                    Self.encodeAndWritePreferences(snapshot, to: url)
                }
            }
        }
        pendingPreferencesWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDebounceInterval, execute: workItem)
    }

    private nonisolated static func encodeAndWriteItems(_ items: [ClipboardItem], to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private nonisolated static func encodeAndWritePreferences(_ preferences: ClipboardPreferences, to url: URL) {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(preferences) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: - Expiration & Chronological Ordering

    @inline(__always)
    private func isExpired(_ item: ClipboardItem, now: Date) -> Bool {
        if let expiresAt = item.expiresAt, expiresAt < now {
            return true
        }
        if preferences.retentionDays > 0 && !item.isPinned {
            let cutoff = now.addingTimeInterval(-Double(preferences.retentionDays) * 86_400.0)
            if item.updatedAt < cutoff {
                return true
            }
        }
        return false
    }

    private func sortAndTrim(_ input: [ClipboardItem], now: Date) -> (items: [ClipboardItem], removedBlobKeys: [String]) {
        var surviving: [ClipboardItem] = []
        surviving.reserveCapacity(input.count)
        var removedKeys: [String] = []
        var pinnedCount = 0

        for item in input {
            if isExpired(item, now: now) {
                if let key = item.resolvedBlobKey {
                    removedKeys.append(key)
                }
                continue
            }
            if item.isPinned { pinnedCount += 1 }
            surviving.append(item)
        }

        surviving.sort { $0.updatedAt > $1.updatedAt }

        var unpinnedRemaining = surviving.count - pinnedCount
        let unpinnedLimit = max(0, preferences.maxItems - pinnedCount)
        if unpinnedRemaining > unpinnedLimit {
            var toDrop = unpinnedRemaining - unpinnedLimit
            var kept: [ClipboardItem] = []
            kept.reserveCapacity(surviving.count - toDrop)
            for idx in stride(from: surviving.count - 1, through: 0, by: -1) {
                let candidate = surviving[idx]
                if !candidate.isPinned && toDrop > 0 {
                    toDrop -= 1
                    unpinnedRemaining -= 1
                    if let key = candidate.resolvedBlobKey {
                        removedKeys.append(key)
                    }
                } else {
                    kept.append(candidate)
                }
            }
            kept.reverse()
            return (kept, removedKeys)
        }

        return (surviving, removedKeys)
    }

    private func applyUpdate(_ updated: ClipboardItem, at existingIdx: Int) {
        let old = items[existingIdx]
        var orphanKeys: [String] = []

        if old.fingerprint != updated.fingerprint {
            if fingerprintToID[old.fingerprint] == old.id {
                fingerprintToID.removeValue(forKey: old.fingerprint)
            }
            fingerprintToID[updated.fingerprint] = updated.id
        }

        let oldBlobKey = old.resolvedBlobKey
        let newBlobKey = updated.resolvedBlobKey
        if oldBlobKey != newBlobKey {
            if let oldKey = decrementBlobRef(key: oldBlobKey) {
                orphanKeys.append(oldKey)
            }
            incrementBlobRef(key: newBlobKey)
        }

        if old.updatedAt == updated.updatedAt || staysInOrder(updated.updatedAt, at: existingIdx) {
            items[existingIdx] = updated
        } else {
            var local = items
            let target = targetIndexAfterExcluding(existingIdx, forUpdatedAt: updated.updatedAt, in: local)
            local[existingIdx] = updated
            moveChronological(from: existingIdx, to: target, in: &local)
            items = local
        }

        if old.isPinned && !updated.isPinned {
            var local = items
            let trimmed = trimUnpinnedIfNeeded(in: &local)
            if !trimmed.isEmpty {
                items = local
                orphanKeys.append(contentsOf: trimmed)
            }
        }

        if indexOf(id: updated.id) != nil {
            searchIndex.upsert(updated)
        } else {
            searchIndex.remove(id: updated.id)
        }
        cleanupOrphanBlobs(orphanKeys)
        scheduleSave()
    }

    private func removeItem(at idx: Int) {
        var local = items
        let removed = local[idx]
        removeChronological(at: idx, in: &local)
        items = local
        if fingerprintToID[removed.fingerprint] == removed.id {
            fingerprintToID.removeValue(forKey: removed.fingerprint)
        }
        searchIndex.remove(id: removed.id)
        if let orphanKey = decrementBlobRef(for: removed) {
            blobCache.removeBlob(key: orphanKey)
        }
    }

    private func trimUnpinnedIfNeeded(in buffer: inout [ClipboardItem]) -> [String] {
        guard buffer.count > preferences.maxItems else { return [] }

        var removedKeys: [String] = []
        var idx = buffer.count - 1
        while buffer.count > preferences.maxItems && idx >= 0 {
            if !buffer[idx].isPinned {
                let removed = buffer[idx]
                removeChronological(at: idx, in: &buffer)
                if fingerprintToID[removed.fingerprint] == removed.id {
                    fingerprintToID.removeValue(forKey: removed.fingerprint)
                }
                searchIndex.remove(id: removed.id)
                if let key = decrementBlobRef(for: removed) {
                    removedKeys.append(key)
                }
            }
            idx -= 1
        }
        return removedKeys
    }

    // MARK: - O(1) Sliding Index Maintenance

    @inline(__always)
    private func indexOf(id: UUID) -> Int? {
        guard let slot = idToSlot[id] else { return nil }
        return indexBase - slot
    }

    private func reindexAll() {
        idToSlot.removeAll(keepingCapacity: true)
        fingerprintToID.removeAll(keepingCapacity: true)
        blobRefCounts.removeAll(keepingCapacity: true)
        indexBase = 0

        for i in 0..<items.count {
            let item = items[i]
            idToSlot[item.id] = indexBase - i
            fingerprintToID[item.fingerprint] = item.id
            incrementBlobRef(for: item)
        }
    }

    @inline(__always)
    private func staysInOrder(_ date: Date, at idx: Int) -> Bool {
        if idx > 0 && date > items[idx - 1].updatedAt {
            return false
        }
        if idx + 1 < items.count && date < items[idx + 1].updatedAt {
            return false
        }
        return true
    }

    private func insertionIndex(forUpdatedAt date: Date, in range: Range<Int>, in buffer: [ClipboardItem]) -> Int {
        var low = range.lowerBound
        var high = range.upperBound
        while low < high {
            let mid = (low + high) >> 1
            if buffer[mid].updatedAt <= date {
                high = mid
            } else {
                low = mid + 1
            }
        }
        return low
    }

    private func targetIndexAfterExcluding(_ excludedIdx: Int, forUpdatedAt date: Date, in buffer: [ClipboardItem]) -> Int {
        if excludedIdx > 0 && date > buffer[excludedIdx - 1].updatedAt {
            return insertionIndex(forUpdatedAt: date, in: 0..<excludedIdx, in: buffer)
        }
        if excludedIdx + 1 < buffer.count && date < buffer[excludedIdx + 1].updatedAt {
            return insertionIndex(forUpdatedAt: date, in: (excludedIdx + 1)..<buffer.count, in: buffer) - 1
        }
        return excludedIdx
    }

    private func insertChronological(_ item: ClipboardItem, at target: Int, in buffer: inout [ClipboardItem]) {
        buffer.insert(item, at: target)
        let leftCount = target
        let rightCount = (buffer.count - 1) - target
        if leftCount <= rightCount {
            indexBase += 1
            for i in 0...target {
                idToSlot[buffer[i].id] = indexBase - i
            }
        } else {
            for i in target..<buffer.count {
                idToSlot[buffer[i].id] = indexBase - i
            }
        }
    }

    private func removeChronological(at idx: Int, in buffer: inout [ClipboardItem]) {
        let removed = buffer.remove(at: idx)
        idToSlot.removeValue(forKey: removed.id)
        let leftCount = idx
        let rightCount = buffer.count - idx
        if leftCount < rightCount {
            indexBase -= 1
            for i in 0..<idx {
                idToSlot[buffer[i].id] = indexBase - i
            }
        } else {
            for i in idx..<buffer.count {
                idToSlot[buffer[i].id] = indexBase - i
            }
        }
    }

    private func moveChronological(from oldIdx: Int, to newIdx: Int, in buffer: inout [ClipboardItem]) {
        guard oldIdx != newIdx else { return }
        let moved = buffer.remove(at: oldIdx)
        buffer.insert(moved, at: newIdx)

        if newIdx < oldIdx {
            let insideCount = oldIdx - newIdx + 1
            let outsideCount = (newIdx + 1) + (buffer.count - 1 - oldIdx)
            if insideCount <= outsideCount {
                for i in newIdx...oldIdx {
                    idToSlot[buffer[i].id] = indexBase - i
                }
            } else {
                indexBase += 1
                for i in 0...newIdx {
                    idToSlot[buffer[i].id] = indexBase - i
                }
                if oldIdx + 1 < buffer.count {
                    for i in (oldIdx + 1)..<buffer.count {
                        idToSlot[buffer[i].id] = indexBase - i
                    }
                }
            }
        } else {
            let insideCount = newIdx - oldIdx + 1
            let outsideCount = oldIdx + (buffer.count - newIdx)
            if insideCount <= outsideCount {
                for i in oldIdx...newIdx {
                    idToSlot[buffer[i].id] = indexBase - i
                }
            } else {
                indexBase -= 1
                if oldIdx > 0 {
                    for i in 0..<oldIdx {
                        idToSlot[buffer[i].id] = indexBase - i
                    }
                }
                for i in newIdx..<buffer.count {
                    idToSlot[buffer[i].id] = indexBase - i
                }
            }
        }
    }

    // MARK: - Blob Reference Counting

    private func incrementBlobRef(for item: ClipboardItem) {
        incrementBlobRef(key: item.resolvedBlobKey)
    }

    private func incrementBlobRef(key: String?) {
        guard let key, !key.isEmpty else { return }
        blobRefCounts[key, default: 0] += 1
    }

    private func decrementBlobRef(for item: ClipboardItem) -> String? {
        decrementBlobRef(key: item.resolvedBlobKey)
    }

    private func decrementBlobRef(key: String?) -> String? {
        guard let key, !key.isEmpty else { return nil }
        guard let current = blobRefCounts[key] else { return key }
        if current <= 1 {
            blobRefCounts.removeValue(forKey: key)
            return key
        }
        blobRefCounts[key] = current - 1
        return nil
    }

    private func cleanupOrphanBlobs(_ candidateKeys: [String]) {
        guard !candidateKeys.isEmpty else { return }
        var seen: Set<String> = []
        for key in candidateKeys where !key.isEmpty && seen.insert(key).inserted {
            if (blobRefCounts[key] ?? 0) <= 0 {
                blobCache.removeBlob(key: key)
            }
        }
    }
}
