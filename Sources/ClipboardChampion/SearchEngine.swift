import Foundation

public struct SearchResult: Sendable {
    public let item: ClipboardItem
    public let score: Double
    public let matchedRanges: [Range<String.Index>]

    public init(item: ClipboardItem, score: Double, matchedRanges: [Range<String.Index>] = []) {
        self.item = item
        self.score = score
        self.matchedRanges = matchedRanges
    }
}

public final class SearchIndex {
    private struct Entry {
        let updatedAt: Date
        let ocrLength: Int
        let noteLength: Int
        let tagsCount: Int
        let primaryText: String
        let ocrText: String
        let sourceApp: String
        let sourceBundleID: String
        let note: String
        let tagsText: String
        let language: String
        let host: String
        let isEmptyPrimary: Bool

        init(item: ClipboardItem) {
            updatedAt = item.updatedAt
            ocrLength = item.ocrText?.utf8.count ?? 0
            noteLength = item.note?.utf8.count ?? 0
            tagsCount = item.tags.count

            var primary: String
            if item.kind == .image {
                primary = ""
            } else {
                primary = item.content.lowercased()
            }
            primary.makeContiguousUTF8()

            var ocr = (item.ocrText ?? "").lowercased()
            ocr.makeContiguousUTF8()

            var app = (item.sourceApp ?? "").lowercased()
            app.makeContiguousUTF8()

            var bundleID = (item.sourceBundleID ?? "").lowercased()
            bundleID.makeContiguousUTF8()

            var noteLower = (item.note ?? "").lowercased()
            noteLower.makeContiguousUTF8()

            var tags = item.tags.isEmpty ? "" : item.tags.joined(separator: " ").lowercased()
            tags.makeContiguousUTF8()

            var lang = (item.metadata?.detectedLanguage ?? "").lowercased()
            lang.makeContiguousUTF8()

            var urlHost = (item.metadata?.urlHost ?? "").lowercased()
            urlHost.makeContiguousUTF8()

            self.primaryText = primary
            self.ocrText = ocr
            self.sourceApp = app
            self.sourceBundleID = bundleID
            self.note = noteLower
            self.tagsText = tags
            self.language = lang
            self.host = urlHost
            self.isEmptyPrimary = primary.isEmpty
        }

        @inline(__always)
        func isFresh(for item: ClipboardItem) -> Bool {
            updatedAt == item.updatedAt &&
            ocrLength == (item.ocrText?.utf8.count ?? 0) &&
            noteLength == (item.note?.utf8.count ?? 0) &&
            tagsCount == item.tags.count
        }
    }

    private struct ParsedQuery {
        var kinds: Set<ClipKind> = []
        var requirePinned = false
        var requireFavorite = false
        var requireSecret = false
        var requireSensitive = false
        var appFilters: [String] = []
        var tagFilters: [String] = []
        var textTokens: [String] = []

        var hasPowerFilters: Bool {
            !kinds.isEmpty || requirePinned || requireFavorite || requireSecret || requireSensitive ||
            !appFilters.isEmpty || !tagFilters.isEmpty
        }
    }

    private static let fuzzyPrimaryByteLimit = 1024
    private static let maxHighlightedResults = 250

    private var entries: [UUID: Entry] = [:]

    public init() {}

    public func rebuild(with items: [ClipboardItem]) {
        entries.removeAll(keepingCapacity: true)
        entries.reserveCapacity(items.count)
        for item in items {
            entries[item.id] = Entry(item: item)
        }
    }

    public func upsert(_ item: ClipboardItem) {
        entries[item.id] = Entry(item: item)
    }

    public func remove(id: UUID) {
        entries.removeValue(forKey: id)
    }

    public func clear() {
        entries.removeAll()
    }

    public func search(query: String, scope: FilterScope, items: [ClipboardItem]) -> [SearchResult] {
        guard !items.isEmpty else { return [] }

        let now = Date()
        let (startOfToday, startOfTomorrow) = Self.dayBounds(for: now)
        let parsed = Self.parseQuery(query)

        // Fast path: empty text query (and optionally scope/power filters) preserves input order without sorting.
        if parsed.textTokens.isEmpty {
            var results: [SearchResult] = []
            results.reserveCapacity(scope == .all && !parsed.hasPowerFilters ? items.count : min(items.count, 128))
            for item in items {
                guard Self.matchesScope(item, scope: scope, startOfToday: startOfToday, startOfTomorrow: startOfTomorrow) else {
                    continue
                }
                if parsed.hasPowerFilters {
                    let entry = entryFor(item)
                    guard Self.matchesPowerFilters(item, entry: entry, query: parsed) else { continue }
                }
                results.append(SearchResult(item: item, score: 0, matchedRanges: []))
            }
            return results
        }

        // Precompute contiguous UTF-8 needle buffers once outside the inner loop.
        var tokenBytesList: [[UInt8]] = []
        tokenBytesList.reserveCapacity(parsed.textTokens.count)
        for token in parsed.textTokens {
            tokenBytesList.append(Array(token.utf8))
        }

        let nowTimestamp = now.timeIntervalSinceReferenceDate
        var scored: [(itemIndex: Int, score: Double, updatedAt: TimeInterval)] = []
        scored.reserveCapacity(min(items.count, 256))

        for itemIdx in 0..<items.count {
            let item = items[itemIdx]
            guard Self.matchesScope(item, scope: scope, startOfToday: startOfToday, startOfTomorrow: startOfTomorrow) else {
                continue
            }

            let entry = entryFor(item)
            if parsed.hasPowerFilters && !Self.matchesPowerFilters(item, entry: entry, query: parsed) {
                continue
            }

            var totalScore = 0.0
            var allMatched = true

            for tokenBytes in tokenBytesList {
                let tokenScore = Self.scoreToken(tokenBytes, in: entry)
                if tokenScore <= 0 {
                    allMatched = false
                    break
                }
                totalScore += tokenScore
            }

            guard allMatched else { continue }

            // Frecency and metadata boosts.
            if item.isPinned { totalScore += 15.0 }
            if item.isFavorite { totalScore += 8.0 }
            if item.usageCount > 0 {
                totalScore += min(18.0, log2(Double(item.usageCount + 1)) * 5.0)
            }
            let updatedRef = item.updatedAt.timeIntervalSinceReferenceDate
            let ageDays = max(0.0, nowTimestamp - updatedRef) / 86_400.0
            totalScore += 12.0 / (1.0 + ageDays)

            scored.append((itemIndex: itemIdx, score: totalScore, updatedAt: updatedRef))
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.updatedAt > rhs.updatedAt
        }

        var results: [SearchResult] = []
        results.reserveCapacity(scored.count)
        let highlightLimit = min(scored.count, Self.maxHighlightedResults)
        for idx in 0..<scored.count {
            let item = items[scored[idx].itemIndex]
            let ranges = idx < highlightLimit
                ? Self.computeMatchedRanges(in: item.displayText, tokens: parsed.textTokens)
                : []
            results.append(SearchResult(item: item, score: scored[idx].score, matchedRanges: ranges))
        }
        return results
    }

    public func scopeCounts(for items: [ClipboardItem]) -> [FilterScope: Int] {
        let (startOfToday, startOfTomorrow) = Self.dayBounds(for: Date())
        let startRef = startOfToday.timeIntervalSinceReferenceDate
        let endRef = startOfTomorrow.timeIntervalSinceReferenceDate

        var pinned = 0
        var favorites = 0
        var code = 0
        var text = 0
        var links = 0
        var images = 0
        var files = 0
        var colors = 0
        var today = 0

        for item in items {
            if item.isPinned { pinned += 1 }
            if item.isFavorite { favorites += 1 }
            switch item.kind {
            case .code: code += 1
            case .text: text += 1
            case .link: links += 1
            case .image: images += 1
            case .file: files += 1
            case .color: colors += 1
            }
            let createdRef = item.createdAt.timeIntervalSinceReferenceDate
            if createdRef >= startRef && createdRef < endRef {
                today += 1
            }
        }

        return [
            .all: items.count,
            .pinned: pinned,
            .favorites: favorites,
            .code: code,
            .text: text,
            .links: links,
            .images: images,
            .files: files,
            .colors: colors,
            .today: today
        ]
    }

    // MARK: - Cache Access

    @inline(__always)
    private func entryFor(_ item: ClipboardItem) -> Entry {
        if let existing = entries[item.id], existing.isFresh(for: item) {
            return existing
        }
        let fresh = Entry(item: item)
        entries[item.id] = fresh
        return fresh
    }

    // MARK: - Query Parsing

    private static func parseQuery(_ query: String) -> ParsedQuery {
        var parsed = ParsedQuery()
        guard !query.isEmpty else { return parsed }

        let parts = query.split(whereSeparator: { $0.isWhitespace })
        for rawPart in parts {
            let lower = rawPart.lowercased()
            if lower.hasPrefix("type:") {
                let value = String(lower.dropFirst(5))
                if value.isEmpty { continue }
                switch value {
                case "text", "txt": parsed.kinds.insert(.text)
                case "code", "snippet": parsed.kinds.insert(.code)
                case "link", "links", "url", "urls": parsed.kinds.insert(.link)
                case "image", "images", "img", "photo": parsed.kinds.insert(.image)
                case "file", "files", "path": parsed.kinds.insert(.file)
                case "color", "colors", "hex": parsed.kinds.insert(.color)
                default:
                    // Unrecognized type filter matches nothing by adding a sentinel via impossible text token.
                    parsed.textTokens.append("\u{0}\(value)")
                }
            } else if lower.hasPrefix("app:") {
                let value = String(lower.dropFirst(4))
                if !value.isEmpty { parsed.appFilters.append(value) }
            } else if lower.hasPrefix("tag:") {
                let value = String(lower.dropFirst(4))
                if !value.isEmpty { parsed.tagFilters.append(value) }
            } else if lower.hasPrefix("is:") {
                let value = String(lower.dropFirst(3))
                switch value {
                case "pinned", "pin": parsed.requirePinned = true
                case "fav", "favorite", "starred", "star": parsed.requireFavorite = true
                case "secret": parsed.requireSecret = true
                case "sensitive": parsed.requireSensitive = true
                case "": continue
                default:
                    parsed.textTokens.append(lower)
                }
            } else {
                parsed.textTokens.append(lower)
            }
        }
        return parsed
    }

    // MARK: - Scope & Power Filtering

    @inline(__always)
    private static func dayBounds(for date: Date) -> (Date, Date) {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return (start, end)
    }

    @inline(__always)
    private static func matchesScope(
        _ item: ClipboardItem,
        scope: FilterScope,
        startOfToday: Date,
        startOfTomorrow: Date
    ) -> Bool {
        switch scope {
        case .all: true
        case .pinned: item.isPinned
        case .favorites: item.isFavorite
        case .code: item.kind == .code
        case .text: item.kind == .text
        case .links: item.kind == .link
        case .images: item.kind == .image
        case .files: item.kind == .file
        case .colors: item.kind == .color
        case .today:
            item.createdAt >= startOfToday && item.createdAt < startOfTomorrow
        }
    }

    private static func matchesPowerFilters(_ item: ClipboardItem, entry: Entry, query: ParsedQuery) -> Bool {
        if !query.kinds.isEmpty && !query.kinds.contains(item.kind) { return false }
        if query.requirePinned && !item.isPinned { return false }
        if query.requireFavorite && !item.isFavorite { return false }
        if query.requireSecret && item.sensitivity != .secret { return false }
        if query.requireSensitive && item.sensitivity == .normal { return false }

        if !query.appFilters.isEmpty {
            for filter in query.appFilters {
                let bytes = Array(filter.utf8)
                let matchesApp = findSubstring(in: entry.sourceApp, needle: bytes) >= 0
                let matchesBundle = !matchesApp && findSubstring(in: entry.sourceBundleID, needle: bytes) >= 0
                if !matchesApp && !matchesBundle { return false }
            }
        }

        if !query.tagFilters.isEmpty {
            for filter in query.tagFilters {
                let bytes = Array(filter.utf8)
                if findSubstring(in: entry.tagsText, needle: bytes) < 0 { return false }
            }
        }

        return true
    }

    // MARK: - Scoring

    private static func scoreToken(_ needle: [UInt8], in entry: Entry) -> Double {
        guard !needle.isEmpty else { return 0 }
        var best = 0.0

        // 1. Primary text substring
        if !entry.isEmptyPrimary {
            let idx = findSubstring(in: entry.primaryText, needle: needle)
            if idx >= 0 {
                if idx == 0 && entry.primaryText.utf8.count == needle.count {
                    best = max(best, 120.0)
                } else if idx == 0 {
                    best = max(best, 90.0)
                } else if isWordBoundary(at: idx, in: entry.primaryText) {
                    best = max(best, 65.0)
                } else {
                    best = max(best, 45.0)
                }
            }
        }

        // 2. Tags
        if !entry.tagsText.isEmpty {
            let idx = findSubstring(in: entry.tagsText, needle: needle)
            if idx >= 0 {
                if entry.tagsText.utf8.count == needle.count {
                    best = max(best, 85.0)
                } else if isWordBoundary(at: idx, in: entry.tagsText) {
                    best = max(best, 70.0)
                } else {
                    best = max(best, 55.0)
                }
            }
        }

        // 3. Note
        if !entry.note.isEmpty {
            let idx = findSubstring(in: entry.note, needle: needle)
            if idx >= 0 {
                best = max(best, idx == 0 ? 68.0 : 52.0)
            }
        }

        // 4. OCR text (images)
        if !entry.ocrText.isEmpty {
            let idx = findSubstring(in: entry.ocrText, needle: needle)
            if idx >= 0 {
                if idx == 0 {
                    best = max(best, 75.0)
                } else if isWordBoundary(at: idx, in: entry.ocrText) {
                    best = max(best, 58.0)
                } else {
                    best = max(best, 44.0)
                }
            }
        }

        // 5. URL Host
        if !entry.host.isEmpty {
            let idx = findSubstring(in: entry.host, needle: needle)
            if idx >= 0 {
                best = max(best, idx == 0 ? 60.0 : 45.0)
            }
        }

        // 6. Detected language
        if !entry.language.isEmpty {
            let idx = findSubstring(in: entry.language, needle: needle)
            if idx >= 0 {
                best = max(best, entry.language.utf8.count == needle.count ? 50.0 : 35.0)
            }
        }

        // 7. Source App
        if !entry.sourceApp.isEmpty {
            let idx = findSubstring(in: entry.sourceApp, needle: needle)
            if idx >= 0 {
                best = max(best, idx == 0 ? 40.0 : 26.0)
            }
        }

        if best > 0 { return best }

        // 8. Fuzzy subsequence fallback (only when exact substring failed on every field).
        guard needle.count >= 2 && needle.count <= 32 else { return 0 }

        var fuzzy = 0.0
        if !entry.isEmptyPrimary {
            fuzzy = fuzzySubsequenceScore(in: entry.primaryText, needle: needle, byteLimit: fuzzyPrimaryByteLimit)
        }
        if fuzzy <= 0 && !entry.ocrText.isEmpty {
            fuzzy = fuzzySubsequenceScore(in: entry.ocrText, needle: needle, byteLimit: fuzzyPrimaryByteLimit)
        }
        if fuzzy <= 0 && !entry.tagsText.isEmpty {
            fuzzy = fuzzySubsequenceScore(in: entry.tagsText, needle: needle, byteLimit: 512)
        }
        if fuzzy <= 0 && !entry.note.isEmpty {
            fuzzy = fuzzySubsequenceScore(in: entry.note, needle: needle, byteLimit: 512)
        }
        if fuzzy <= 0 && !entry.host.isEmpty {
            fuzzy = fuzzySubsequenceScore(in: entry.host, needle: needle, byteLimit: 256)
        }
        if fuzzy <= 0 && !entry.sourceApp.isEmpty {
            fuzzy = fuzzySubsequenceScore(in: entry.sourceApp, needle: needle, byteLimit: 256)
        }
        return fuzzy
    }

    @inline(__always)
    private static func findSubstring(in haystack: String, needle: [UInt8]) -> Int {
        let needleCount = needle.count
        guard needleCount > 0 else { return -1 }

        return haystack.utf8.withContiguousStorageIfAvailable { hayBuf -> Int in
            let hayCount = hayBuf.count
            guard hayCount >= needleCount, let hayBase = hayBuf.baseAddress else { return -1 }
            let first = needle[0]

            return needle.withUnsafeBufferPointer { needleBuf -> Int in
                guard let needleBase = needleBuf.baseAddress else { return -1 }
                if needleCount == 1 {
                    guard let hit = memchr(hayBase, Int32(first), hayCount) else { return -1 }
                    return hayBase.distance(to: hit.assumingMemoryBound(to: UInt8.self))
                }
                var offset = 0
                let lastStart = hayCount - needleCount
                while offset <= lastStart {
                    let remaining = lastStart - offset + 1
                    guard let rawHit = memchr(hayBase.advanced(by: offset), Int32(first), remaining) else {
                        return -1
                    }
                    let pos = hayBase.distance(to: rawHit.assumingMemoryBound(to: UInt8.self))
                    if memcmp(hayBase.advanced(by: pos + 1), needleBase.advanced(by: 1), needleCount - 1) == 0 {
                        return pos
                    }
                    offset = pos + 1
                }
                return -1
            }
        } ?? -1
    }

    @inline(__always)
    private static func isWordBoundary(at byteIndex: Int, in text: String) -> Bool {
        if byteIndex == 0 { return true }
        return text.utf8.withContiguousStorageIfAvailable { buf -> Bool in
            guard byteIndex > 0, byteIndex <= buf.count else { return false }
            return isDelimiter(buf[byteIndex - 1])
        } ?? false
    }

    @inline(__always)
    private static func isDelimiter(_ byte: UInt8) -> Bool {
        switch byte {
        case 32, 9, 10, 13, // space, \t, \n, \r
             47, 92, 45, 95, 46, 58, 59, 44, // / \ - _ . : ; ,
             40, 41, 91, 93, 123, 125, 60, 62, // ( ) [ ] { } < >
             34, 39, 61, 63, 38, 124: // " ' = ? & |
            return true
        default:
            return false
        }
    }

    private static func fuzzySubsequenceScore(in haystack: String, needle: [UInt8], byteLimit: Int) -> Double {
        let needleCount = needle.count
        return haystack.utf8.withContiguousStorageIfAvailable { buf -> Double in
            let limit = min(buf.count, byteLimit)
            guard limit >= needleCount else { return 0 }

            var nIdx = 0
            var firstPos = -1
            var lastPos = -1
            var prevMatchPos = -2
            var consecutive = 0
            var boundaryHits = 0
            let maxSpan = needleCount * 6

            var hIdx = 0
            while hIdx < limit {
                if buf[hIdx] == needle[nIdx] {
                    if firstPos < 0 { firstPos = hIdx }
                    if hIdx == prevMatchPos + 1 { consecutive += 1 }
                    if hIdx == 0 || isDelimiter(buf[hIdx - 1]) { boundaryHits += 1 }
                    prevMatchPos = hIdx
                    lastPos = hIdx
                    nIdx += 1
                    if nIdx == needleCount { break }
                    hIdx += 1
                } else if firstPos >= 0 && (hIdx - firstPos) > maxSpan {
                    // Reset without rewinding so worst-case scanning stays strictly O(limit).
                    nIdx = 0
                    firstPos = -1
                    lastPos = -1
                    prevMatchPos = -2
                    consecutive = 0
                    boundaryHits = 0
                    if buf[hIdx] == needle[0] {
                        firstPos = hIdx
                        prevMatchPos = hIdx
                        lastPos = hIdx
                        if hIdx == 0 || isDelimiter(buf[hIdx - 1]) { boundaryHits = 1 }
                        nIdx = 1
                    }
                    hIdx += 1
                } else {
                    hIdx += 1
                }
            }

            guard nIdx == needleCount else { return 0 }
            let span = lastPos - firstPos + 1
            let compactness = Double(needleCount) / Double(max(span, 1))
            let score = 10.0 + compactness * 10.0 + Double(consecutive) * 2.5 + Double(boundaryHits) * 2.0
            return min(28.0, score)
        } ?? 0
    }

    // MARK: - Matched Ranges (computed only for returned results)

    private static func computeMatchedRanges(in text: String, tokens: [String]) -> [Range<String.Index>] {
        guard !text.isEmpty, !tokens.isEmpty else { return [] }
        var ranges: [Range<String.Index>] = []
        let end = text.endIndex

        for token in tokens {
            guard !token.isEmpty, !token.hasPrefix("\u{0}") else { continue }
            var searchStart = text.startIndex
            var hitsForToken = 0
            while searchStart < end,
                  hitsForToken < 5,
                  let range = text.range(of: token, options: [.caseInsensitive], range: searchStart..<end) {
                ranges.append(range)
                hitsForToken += 1
                searchStart = range.upperBound
            }
        }

        guard ranges.count > 1 else { return ranges }
        ranges.sort { $0.lowerBound < $1.lowerBound }

        var merged: [Range<String.Index>] = []
        merged.reserveCapacity(ranges.count)
        for range in ranges {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                if range.upperBound > last.upperBound {
                    merged[merged.count - 1] = last.lowerBound..<range.upperBound
                }
            } else {
                merged.append(range)
            }
        }
        return merged
    }
}
