import CryptoKit
import Foundation

public enum TransformError: LocalizedError, Sendable {
    case notApplicable(String)
    case invalidInput(String)

    public var errorDescription: String? {
        switch self {
        case .notApplicable(let message):
            return message
        case .invalidInput(let message):
            return message
        }
    }
}

public enum PasteTransformKind: String, CaseIterable, Identifiable, Sendable {
    case plainText
    case prettyJSON
    case minifyJSON
    case urlEncode
    case urlDecode
    case base64Encode
    case base64Decode
    case uppercase
    case lowercase
    case titleCase
    case camelCase
    case snakeCase
    case kebabCase
    case trimLines
    case sortUniqueLines
    case extractURLs
    case copyOCR
    case colorHEX
    case colorRGB
    case colorHSL
    case colorSwiftUI
    case sha256

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .plainText: "Plain Text"
        case .prettyJSON: "Pretty Print JSON"
        case .minifyJSON: "Minify JSON"
        case .urlEncode: "URL Encode"
        case .urlDecode: "URL Decode"
        case .base64Encode: "Base64 Encode"
        case .base64Decode: "Base64 Decode"
        case .uppercase: "UPPERCASE"
        case .lowercase: "lowercase"
        case .titleCase: "Title Case"
        case .camelCase: "camelCase"
        case .snakeCase: "snake_case"
        case .kebabCase: "kebab-case"
        case .trimLines: "Trim Lines"
        case .sortUniqueLines: "Sort & Unique Lines"
        case .extractURLs: "Extract URLs"
        case .copyOCR: "Copy OCR Text"
        case .colorHEX: "Convert to HEX"
        case .colorRGB: "Convert to RGB"
        case .colorHSL: "Convert to HSL"
        case .colorSwiftUI: "Convert to SwiftUI Color"
        case .sha256: "SHA-256 Hash"
        }
    }

    public var subtitle: String {
        switch self {
        case .plainText: "Strip formatting and normalize line endings"
        case .prettyJSON: "Format JSON with indentation and sorted keys"
        case .minifyJSON: "Compact JSON onto a single line"
        case .urlEncode: "Percent-encode for URL query values"
        case .urlDecode: "Decode percent-encoded characters"
        case .base64Encode: "Encode UTF-8 text as Base64"
        case .base64Decode: "Decode Base64 string to UTF-8 text"
        case .uppercase: "Convert all characters to uppercase"
        case .lowercase: "Convert all characters to lowercase"
        case .titleCase: "Capitalize the first letter of each word"
        case .camelCase: "Convert words into camelCase identifier"
        case .snakeCase: "Convert words into snake_case identifier"
        case .kebabCase: "Convert words into kebab-case slug"
        case .trimLines: "Trim whitespace around each line"
        case .sortUniqueLines: "Sort lines alphabetically and remove duplicates"
        case .extractURLs: "Extract all unique URLs found in text"
        case .copyOCR: "Use text recognized from this image"
        case .colorHEX: "Format color as #RRGGBB or #RRGGBBAA"
        case .colorRGB: "Format color as CSS rgb() / rgba()"
        case .colorHSL: "Format color as CSS hsl() / hsla()"
        case .colorSwiftUI: "Format as SwiftUI Color(red:green:blue:)"
        case .sha256: "Compute lowercase hexadecimal SHA-256 digest"
        }
    }

    public var symbol: String {
        switch self {
        case .plainText: "doc.plaintext"
        case .prettyJSON: "curlybraces.square"
        case .minifyJSON: "arrow.down.right.and.arrow.up.left"
        case .urlEncode: "percent"
        case .urlDecode: "link.badge.plus"
        case .base64Encode: "lock.rectangle"
        case .base64Decode: "lock.open"
        case .uppercase: "textformat.size.larger"
        case .lowercase: "textformat.size.smaller"
        case .titleCase: "textformat"
        case .camelCase: "character.cursor.ibeam"
        case .snakeCase: "minus"
        case .kebabCase: "ellipsis"
        case .trimLines: "scissors"
        case .sortUniqueLines: "line.3.horizontal.decrease"
        case .extractURLs: "link"
        case .copyOCR: "text.viewfinder"
        case .colorHEX: "number"
        case .colorRGB: "paintpalette"
        case .colorHSL: "slider.horizontal.3"
        case .colorSwiftUI: "swift"
        case .sha256: "number.square"
        }
    }

    public var shortcutHint: String? {
        switch self {
        case .plainText: "⇧↩"
        case .copyOCR: "O"
        case .prettyJSON: "J"
        case .extractURLs: "U"
        case .colorHEX: "H"
        case .sha256: nil
        default: nil
        }
    }

    public func isApplicable(to item: ClipboardItem) -> Bool {
        if item.kind == .image {
            guard self == .copyOCR else { return false }
            let text = item.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return !text.isEmpty
        }

        let content = item.content
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)

        switch self {
        case .plainText:
            return true
        case .prettyJSON, .minifyJSON:
            return Self.parseJSONObject(from: trimmed) != nil
        case .urlEncode, .base64Encode:
            return !trimmed.isEmpty
        case .urlDecode:
            return trimmed.contains("%")
        case .base64Decode:
            return Self.decodeBase64UTF8(trimmed) != nil
        case .uppercase, .lowercase, .titleCase, .camelCase, .snakeCase, .kebabCase:
            return item.kind != .file && !trimmed.isEmpty
        case .trimLines:
            return !content.isEmpty
        case .sortUniqueLines:
            return content.contains("\n")
        case .extractURLs:
            return !Self.findURLs(in: content).isEmpty
        case .copyOCR:
            return false
        case .colorHEX, .colorRGB, .colorHSL, .colorSwiftUI:
            return Self.parseColor(from: trimmed) != nil
        case .sha256:
            return !content.isEmpty
        }
    }

    public func apply(to item: ClipboardItem, ocrFallback: String? = nil) -> Result<String, TransformError> {
        if self == .copyOCR {
            let primary = item.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let primary, !primary.isEmpty {
                return .success(primary)
            }
            let fallback = ocrFallback?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let fallback, !fallback.isEmpty {
                return .success(fallback)
            }
            return .failure(.notApplicable("No OCR text is available for this clip."))
        }

        guard item.kind != .image else {
            return .failure(.notApplicable("\(title) cannot be applied to an image clip."))
        }

        let source = item.content
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)

        switch self {
        case .plainText:
            if item.kind == .file {
                return .success(item.filePaths.joined(separator: "\n"))
            }
            let normalized = source
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return .success(normalized)

        case .prettyJSON:
            guard let object = Self.parseJSONObject(from: trimmed) else {
                return .failure(.invalidInput("The clip does not contain valid JSON."))
            }
            return Self.serializeJSON(object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed])

        case .minifyJSON:
            guard let object = Self.parseJSONObject(from: trimmed) else {
                return .failure(.invalidInput("The clip does not contain valid JSON."))
            }
            return Self.serializeJSON(object, options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed])

        case .urlEncode:
            guard let encoded = source.addingPercentEncoding(withAllowedCharacters: Self.urlUnreserved) else {
                return .failure(.invalidInput("Unable to URL-encode the clip content."))
            }
            return .success(encoded)

        case .urlDecode:
            guard let decoded = source.removingPercentEncoding else {
                return .failure(.invalidInput("The clip does not contain valid percent-encoding."))
            }
            return .success(decoded)

        case .base64Encode:
            return .success(Data(source.utf8).base64EncodedString())

        case .base64Decode:
            guard let decoded = Self.decodeBase64UTF8(trimmed) else {
                return .failure(.invalidInput("The clip is not valid UTF-8 Base64 data."))
            }
            return .success(decoded)

        case .uppercase:
            return .success(source.uppercased())

        case .lowercase:
            return .success(source.lowercased())

        case .titleCase:
            return .success(source.capitalized)

        case .camelCase:
            let words = Self.splitWords(from: trimmed)
            guard let first = words.first else {
                return .failure(.invalidInput("No words found to convert to camelCase."))
            }
            let head = first.lowercased()
            let tail = words.dropFirst().map { word in
                word.prefix(1).uppercased() + word.dropFirst().lowercased()
            }
            return .success(([head] + tail).joined())

        case .snakeCase:
            let words = Self.splitWords(from: trimmed)
            guard !words.isEmpty else {
                return .failure(.invalidInput("No words found to convert to snake_case."))
            }
            return .success(words.map { $0.lowercased() }.joined(separator: "_"))

        case .kebabCase:
            let words = Self.splitWords(from: trimmed)
            guard !words.isEmpty else {
                return .failure(.invalidInput("No words found to convert to kebab-case."))
            }
            return .success(words.map { $0.lowercased() }.joined(separator: "-"))

        case .trimLines:
            var lines = source
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            while let first = lines.first, first.isEmpty { lines.removeFirst() }
            while let last = lines.last, last.isEmpty { lines.removeLast() }
            return .success(lines.joined(separator: "\n"))

        case .sortUniqueLines:
            let lines = source
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let unique = Set(lines).sorted { lhs, rhs in
                let order = lhs.localizedStandardCompare(rhs)
                if order == .orderedSame { return lhs < rhs }
                return order == .orderedAscending
            }
            return .success(unique.joined(separator: "\n"))

        case .extractURLs:
            let urls = Self.findURLs(in: source)
            guard !urls.isEmpty else {
                return .failure(.notApplicable("No URLs were found in this clip."))
            }
            return .success(urls.joined(separator: "\n"))

        case .copyOCR:
            return .failure(.notApplicable("No OCR text is available for this clip."))

        case .colorHEX:
            guard let color = Self.parseColor(from: trimmed) else {
                return .failure(.invalidInput("The clip is not a recognized color format."))
            }
            return .success(color.hexString)

        case .colorRGB:
            guard let color = Self.parseColor(from: trimmed) else {
                return .failure(.invalidInput("The clip is not a recognized color format."))
            }
            return .success(color.rgbString)

        case .colorHSL:
            guard let color = Self.parseColor(from: trimmed) else {
                return .failure(.invalidInput("The clip is not a recognized color format."))
            }
            return .success(color.hslString)

        case .colorSwiftUI:
            guard let color = Self.parseColor(from: trimmed) else {
                return .failure(.invalidInput("The clip is not a recognized color format."))
            }
            return .success(color.swiftUIString)

        case .sha256:
            let digest = SHA256.hash(data: Data(source.utf8))
            return .success(digest.map { String(format: "%02x", $0) }.joined())
        }
    }

    // MARK: - Helpers

    private static let urlUnreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    private static func parseJSONObject(from text: String) -> Any? {
        guard !text.isEmpty,
              let first = text.first,
              first == "{" || first == "[" || first == "\"" || first == "-" || first.isNumber || text == "true" || text == "false" || text == "null",
              let data = text.data(using: .utf8) else {
            return nil
        }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    private static func serializeJSON(_ object: Any, options: JSONSerialization.WritingOptions) -> Result<String, TransformError> {
        guard JSONSerialization.isValidJSONObject(object) || object is String || object is NSNumber || object is NSNull else {
            return .failure(.invalidInput("Unable to serialize value as JSON."))
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: object, options: options)
            guard let string = String(data: data, encoding: .utf8) else {
                return .failure(.invalidInput("Unable to encode JSON output as UTF-8."))
            }
            return .success(string)
        } catch {
            return .failure(.invalidInput(error.localizedDescription))
        }
    }

    private static func decodeBase64UTF8(_ text: String) -> String? {
        var compact = text.filter { !$0.isWhitespace }
        guard !compact.isEmpty else { return nil }

        let remainder = compact.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 {
            compact.append(String(repeating: "=", count: 4 - remainder))
        }

        guard let data = Data(base64Encoded: compact),
              !data.isEmpty,
              let decoded = String(data: data, encoding: .utf8) else {
            return nil
        }
        return decoded
    }

    private static func splitWords(from text: String) -> [String] {
        let separators = CharacterSet.alphanumerics.inverted
        let rawChunks = text.components(separatedBy: separators).filter { !$0.isEmpty }
        var words: [String] = []

        for chunk in rawChunks {
            let scalars = Array(chunk)
            var start = 0
            guard scalars.count > 1 else {
                words.append(chunk)
                continue
            }
            for i in 1..<scalars.count {
                let prev = scalars[i - 1]
                let curr = scalars[i]
                let next: Character? = (i + 1 < scalars.count) ? scalars[i + 1] : nil

                let lowerToUpper = (prev.isLowercase || prev.isNumber) && curr.isUppercase
                let acronymEnd = prev.isUppercase && curr.isUppercase && (next?.isLowercase == true)

                if lowerToUpper || acronymEnd {
                    words.append(String(scalars[start..<i]))
                    start = i
                }
            }
            words.append(String(scalars[start..<scalars.count]))
        }

        return words.filter { !$0.isEmpty }
    }

    private static func findURLs(in text: String) -> [String] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var seen = Set<String>()
        var results: [String] = []

        detector.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
            guard let url = match?.url else { return }
            let value = url.absoluteString
            if seen.insert(value).inserted {
                results.append(value)
            }
        }
        return results
    }

    // MARK: - Standalone Color Parser

    private struct RGBAColor: Sendable {
        let r: Double // 0...1
        let g: Double // 0...1
        let b: Double // 0...1
        let a: Double // 0...1

        private var hasAlpha: Bool { a < 0.999 }

        var hexString: String {
            let ri = Int((clamped(r) * 255).rounded())
            let gi = Int((clamped(g) * 255).rounded())
            let bi = Int((clamped(b) * 255).rounded())
            if hasAlpha {
                let ai = Int((clamped(a) * 255).rounded())
                return String(format: "#%02X%02X%02X%02X", ri, gi, bi, ai)
            }
            return String(format: "#%02X%02X%02X", ri, gi, bi)
        }

        var rgbString: String {
            let ri = Int((clamped(r) * 255).rounded())
            let gi = Int((clamped(g) * 255).rounded())
            let bi = Int((clamped(b) * 255).rounded())
            if hasAlpha {
                return "rgba(\(ri), \(gi), \(bi), \(Self.formatCompact(clamped(a))))"
            }
            return "rgb(\(ri), \(gi), \(bi))"
        }

        var hslString: String {
            let cr = clamped(r)
            let cg = clamped(g)
            let cb = clamped(b)
            let maxV = max(cr, cg, cb)
            let minV = min(cr, cg, cb)
            let delta = maxV - minV

            let l = (maxV + minV) / 2.0
            let s: Double
            let h: Double

            if delta == 0 {
                h = 0
                s = 0
            } else {
                s = l > 0.5 ? delta / (2.0 - maxV - minV) : delta / (maxV + minV)
                if maxV == cr {
                    let raw = (cg - cb) / delta + (cg < cb ? 6.0 : 0.0)
                    h = raw * 60.0
                } else if maxV == cg {
                    h = ((cb - cr) / delta + 2.0) * 60.0
                } else {
                    h = ((cr - cg) / delta + 4.0) * 60.0
                }
            }

            let hi = Int(h.rounded()) % 360
            let si = Int((s * 100.0).rounded())
            let li = Int((l * 100.0).rounded())
            if hasAlpha {
                return "hsla(\(hi), \(si)%, \(li)%, \(Self.formatCompact(clamped(a))))"
            }
            return "hsl(\(hi), \(si)%, \(li)%)"
        }

        var swiftUIString: String {
            let rs = Self.formatSwiftFloat(clamped(r))
            let gs = Self.formatSwiftFloat(clamped(g))
            let bs = Self.formatSwiftFloat(clamped(b))
            if hasAlpha {
                return "Color(red: \(rs), green: \(gs), blue: \(bs), opacity: \(Self.formatSwiftFloat(clamped(a))))"
            }
            return "Color(red: \(rs), green: \(gs), blue: \(bs))"
        }

        private func clamped(_ value: Double) -> Double {
            min(max(value, 0), 1)
        }

        private static func formatCompact(_ value: Double) -> String {
            var formatted = String(format: "%.2f", value)
            while formatted.contains(".") && formatted.last == "0" { formatted.removeLast() }
            if formatted.last == "." { formatted.removeLast() }
            return formatted
        }

        private static func formatSwiftFloat(_ value: Double) -> String {
            String(format: "%.3f", value)
        }
    }

    private static func parseColor(from input: String) -> RGBAColor? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#") {
            return parseHexColor(trimmed)
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(") {
            return parseRGBFunction(lower)
        }
        if lower.hasPrefix("hsl(") || lower.hasPrefix("hsla(") {
            return parseHSLFunction(lower)
        }
        return nil
    }

    private static func parseHexColor(_ input: String) -> RGBAColor? {
        let hex = String(input.dropFirst())
        guard hex.allSatisfy(\.isHexDigit) else { return nil }

        let expanded: String
        switch hex.count {
        case 3:
            expanded = hex.map { "\($0)\($0)" }.joined() + "FF"
        case 4:
            expanded = hex.map { "\($0)\($0)" }.joined()
        case 6:
            expanded = hex + "FF"
        case 8:
            expanded = hex
        default:
            return nil
        }

        guard let value = UInt64(expanded, radix: 16) else { return nil }
        let r = Double((value >> 24) & 0xFF) / 255.0
        let g = Double((value >> 16) & 0xFF) / 255.0
        let b = Double((value >> 8) & 0xFF) / 255.0
        let a = Double(value & 0xFF) / 255.0
        return RGBAColor(r: r, g: g, b: b, a: a)
    }

    private static func extractFunctionComponents(_ input: String, prefixes: [String]) -> [String]? {
        guard let prefix = prefixes.first(where: { input.hasPrefix($0) }),
              input.hasSuffix(")") else {
            return nil
        }
        let body = input.dropFirst(prefix.count).dropLast()
        let cleaned = body
            .replacingOccurrences(of: "/", with: " ")
            .replacingOccurrences(of: ",", with: " ")
        let parts = cleaned.split(whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        return parts
    }

    private static func parseAlpha(_ raw: String) -> Double? {
        if raw.hasSuffix("%") {
            guard let pct = Double(raw.dropLast()) else { return nil }
            return min(max(pct / 100.0, 0), 1)
        }
        guard let value = Double(raw) else { return nil }
        return min(max(value, 0), 1)
    }

    private static func parseRGBFunction(_ input: String) -> RGBAColor? {
        guard let parts = extractFunctionComponents(input, prefixes: ["rgba(", "rgb("]) else {
            return nil
        }

        func parseChannel(_ raw: String) -> Double? {
            if raw.hasSuffix("%") {
                guard let pct = Double(raw.dropLast()), (0...100).contains(pct) else { return nil }
                return pct / 100.0
            }
            guard let val = Double(raw), (0...255).contains(val) else { return nil }
            return val / 255.0
        }

        guard let r = parseChannel(parts[0]),
              let g = parseChannel(parts[1]),
              let b = parseChannel(parts[2]) else {
            return nil
        }

        let a: Double
        if parts.count == 4 {
            guard let parsed = parseAlpha(parts[3]) else { return nil }
            a = parsed
        } else {
            a = 1.0
        }
        return RGBAColor(r: r, g: g, b: b, a: a)
    }

    private static func parseHSLFunction(_ input: String) -> RGBAColor? {
        guard let parts = extractFunctionComponents(input, prefixes: ["hsla(", "hsl("]) else {
            return nil
        }

        var hueRaw = parts[0]
        if hueRaw.hasSuffix("deg") {
            hueRaw = String(hueRaw.dropLast(3))
        }
        guard let rawHue = Double(hueRaw),
              parts[1].hasSuffix("%"), let rawSat = Double(parts[1].dropLast()), (0...100).contains(rawSat),
              parts[2].hasSuffix("%"), let rawLight = Double(parts[2].dropLast()), (0...100).contains(rawLight) else {
            return nil
        }

        let a: Double
        if parts.count == 4 {
            guard let parsed = parseAlpha(parts[3]) else { return nil }
            a = parsed
        } else {
            a = 1.0
        }

        let h = ((rawHue.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        let s = rawSat / 100.0
        let l = rawLight / 100.0

        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let x = c * (1.0 - abs((h / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = l - c / 2.0

        let (rp, gp, bp): (Double, Double, Double)
        switch h {
        case 0..<60: (rp, gp, bp) = (c, x, 0)
        case 60..<120: (rp, gp, bp) = (x, c, 0)
        case 120..<180: (rp, gp, bp) = (0, c, x)
        case 180..<240: (rp, gp, bp) = (0, x, c)
        case 240..<300: (rp, gp, bp) = (x, 0, c)
        default: (rp, gp, bp) = (c, 0, x)
        }

        return RGBAColor(r: rp + m, g: gp + m, b: bp + m, a: a)
    }
}
