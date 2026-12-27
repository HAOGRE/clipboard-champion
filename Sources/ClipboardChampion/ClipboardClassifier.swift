import Foundation

public enum ClipboardClassifier {
    private static let allowedURLSchemes: Set<String> = ["http", "https", "mailto", "ssh", "ftp"]
    private static let urlDetector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    private static let secretRegexes: [NSRegularExpression] = [
        compile(#"\bAKIA[0-9A-Z]{16}\b"#),
        compile(#"\bgh[pousr]_[A-Za-z0-9_]{20,}\b"#),
        compile(#"\bgithub_pat_[A-Za-z0-9_]{20,}\b"#),
        compile(#"\bxox[baprs]-[A-Za-z0-9_-]{8,}\b"#),
        compile(#"\beyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b"#),
        compile(#"\bsk-[A-Za-z0-9_-]{20,}\b"#),
        compile(#"\b(sk|pk)_(live|test)_[A-Za-z0-9]{16,}\b"#),
        compile(#"(?i)^(sk|pk)_[a-z0-9_]{20,}$"#),
        compile(#"-----BEGIN (RSA |OPENSSH |EC |DSA |ENCRYPTED )?PRIVATE KEY-----"#),
        compile(#"(?i)\bbearer\s+[a-z0-9._\-]{8,}"#),
        compile(#"(?i)\b(password|passwd|secret|private[\s_]?key|api[\s_]?key)\s*[:=]\s*\S"#)
    ]

    private static let sensitiveTokenRegex = compile(#"^[A-Za-z0-9+/=_-]{24,}$"#)
    private static let uuidRegex = compile(#"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"#)
    private static let hexColorRegex = compile(#"^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$"#)
    private static let rgbColorRegex = compile(#"(?i)^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*(0?\.\d+|1(?:\.0+)?|0))?\s*\)$"#)
    private static let hslColorRegex = compile(#"(?i)^hsla?\(\s*(-?\d+(?:\.\d+)?)\s*,\s*(\d{1,3}(?:\.\d+)?)%\s*,\s*(\d{1,3}(?:\.\d+)?)%(?:\s*,\s*(0?\.\d+|1(?:\.0+)?|0))?\s*\)$"#)

    private static let htmlTagOpenRegex = compile(#"<([a-zA-Z][a-zA-Z0-9-]*)(?:\s+[^<>]*)?>"#)
    private static let htmlTagCloseRegex = compile(#"</([a-zA-Z][a-zA-Z0-9-]*)\s*>"#)
    private static let sqlRegex = compile(#"(?is)^\s*(?:--[^\n]*\n\s*)*(?:SELECT\s+.+\s+FROM\s+[a-zA-Z0-9_.\"`\[]+|INSERT\s+(?:OR\s+\w+\s+)?INTO\s+[a-zA-Z0-9_.\"`\[]+|UPDATE\s+[a-zA-Z0-9_.\"`\[]+\s+SET\s+|DELETE\s+FROM\s+[a-zA-Z0-9_.\"`\[]+|CREATE\s+(?:OR\s+REPLACE\s+)?(?:TEMP(?:ORARY)?\s+)?(?:TABLE|INDEX|VIEW|DATABASE|FUNCTION|PROCEDURE)\s+|ALTER\s+TABLE\s+|DROP\s+(?:TABLE|INDEX|VIEW|DATABASE)\s+|WITH\s+[a-zA-Z_][a-zA-Z0-9_]*\s+AS\s*\()"#)
    private static let shellShebangRegex = compile(#"^#!/(?:usr/)?bin/(?:env\s+)?(?:ba|z|da|k)?sh\b"#)
    private static let shellCommandRegex = compile(#"(?m)^\s*(?:\$\s+)?(?:sudo|brew|git|npm|pnpm|yarn|bun|cargo|docker|kubectl|curl|wget|ssh|scp|rsync|chmod|chown|mkdir|rm|cp|mv|grep|rg|awk|sed|cat|ls|cd|export|source|python3?|pip3?|terraform|helm|make|swift\s+(?:build|test|run|package))\b"#)
    private static let shellCueRegex = compile(#"(?:\s-{1,2}[a-zA-Z0-9]+(?:\s|=|$)|&&|\|\||\s\|\s|\$\(|\s2?>&1|\s>{1,2}\s|~/|/(?:usr|opt|etc|var|tmp|Volumes|Users|bin)/|\b(?:fi|done|esac)\b)"#)
    private static let cssBlockRegex = compile(#"(?s)(?:^|\n|\s)(?:@media[^{]+|@keyframes[^{]+|:root|[.#]?[a-zA-Z*][a-zA-Z0-9_.*:,\s\-\[\]="'()>+~]*)\s*\{[^}]*:[ \t]*[^};]+;[^}]*\}"#)
    private static let cssPropertyRegex = compile(#"(?i)\b(?:color|background(?:-color|-image)?|display|flex(?:-[a-z]+)?|grid(?:-[a-z]+)?|margin(?:-[a-z]+)?|padding(?:-[a-z]+)?|font(?:-[a-z]+)?|border(?:-[a-z]+)?|width|max-width|min-width|height|max-height|min-height|position|top|left|right|bottom|opacity|transform|transition|z-index|align-items|justify-content|gap|overflow|box-shadow)\s*:"#)
    private static let yamlKeyLineRegex = compile(#"^([ \t]*)([a-zA-Z_][a-zA-Z0-9_.-]*):(?:\s+(.*)|\s*)$"#)
    private static let yamlListItemRegex = compile(#"^[ \t]*-\s+\S"#)
    private static let singleLineSecretAssignmentRegex = compile(#"(?i)^[a-z0-9 _-]{2,32}\s*[:=]\s*\S+$"#)

    private static let swiftStrongPatterns: [NSRegularExpression] = [
        compile(#"(?m)^\s*(?:public |private |internal |fileprivate |open |static |final |override |mutating )*func\s+[a-zA-Z_][a-zA-Z0-9_]*\s*\([^)]*\)\s*(?:async\s*)?(?:throws\s*)?(?:->\s*[^\{]+)?\{"#),
        compile(#"(?m)^\s*guard\s+(?:let|var|case)\s+.+\belse\s*\{"#),
        compile(#"(?m)^\s*@(?:MainActor|Published|State|Binding|Observable|Environment|StateObject|ObservedObject)\b"#),
        compile(#"(?m)^\s*import\s+(?:Foundation|SwiftUI|AppKit|UIKit|Combine|CoreGraphics|Dispatch|XCTest|CryptoKit)\b"#),
        compile(#"(?m)^\s*(?:public |private |internal |final )*(?:struct|enum|protocol|actor)\s+[A-Z][a-zA-Z0-9_]*(?:\s*:\s*[^{]+)?\{"#)
    ]
    private static let swiftWeakPatterns: [NSRegularExpression] = [
        compile(#"(?m)\blet\s+[a-zA-Z_][a-zA-Z0-9_]*\s*:\s*[A-Z][a-zA-Z0-9_<>?\[\]]*"#),
        compile(#"(?m)\bvar\s+[a-zA-Z_][a-zA-Z0-9_]*\s*:\s*[A-Z][a-zA-Z0-9_<>?\[\]]*"#),
        compile(#"\bprint\("#),
        compile(#"->\s*[A-Z][a-zA-Z0-9_<>?\[\]]*"#)
    ]

    private static let rustStrongPatterns: [NSRegularExpression] = [
        compile(#"(?m)^\s*(?:pub(?:\([^)]*\))?\s+)?(?:async\s+)?fn\s+[a-zA-Z_][a-zA-Z0-9_]*\s*(?:<[^>]*>)?\s*\([^)]*\)\s*(?:->\s*[^\{]+)?\{"#),
        compile(#"(?m)^\s*use\s+(?:std|crate|super|core|alloc)::"#),
        compile(#"(?m)^\s*impl(?:\s*<[^>]*>)?\s+[A-Z][a-zA-Z0-9_<>]*(?:\s+for\s+[A-Z][a-zA-Z0-9_<>]*)?\s*\{"#),
        compile(#"\bprintln!\("#),
        compile(#"\blet\s+mut\s+[a-zA-Z_][a-zA-Z0-9_]*"#)
    ]
    private static let rustWeakPatterns: [NSRegularExpression] = [
        compile(#"(?m)^\s*(?:pub\s+)?(?:struct|enum|trait|mod)\s+[a-zA-Z_][a-zA-Z0-9_]*"#),
        compile(#"\bmatch\s+[a-zA-Z0-9_().]+\s*\{"#),
        compile(#"\b(?:Result|Option)<[^>]+>"#),
        compile(#"&(?:mut\s+)?str\b"#)
    ]

    private static let goStrongPatterns: [NSRegularExpression] = [
        compile(#"(?m)^\s*package\s+[a-z][a-z0-9_]*\s*$"#),
        compile(#"(?m)^\s*func\s+\([a-zA-Z_][a-zA-Z0-9_*\s\[\]]+\)\s*[a-zA-Z_][a-zA-Z0-9_]*\s*\([^)]*\)[^{]*\{"#),
        compile(#"\bfmt\.(?:Print|Printf|Println|Sprintf|Errorf)\("#),
        compile(#"\bif\s+err\s*!=\s*nil\s*\{"#)
    ]
    private static let goWeakPatterns: [NSRegularExpression] = [
        compile(#"\b[a-zA-Z_][a-zA-Z0-9_]*\s*:=\s*"#),
        compile(#"(?m)^\s*import\s+(?:\(|"[a-zA-Z0-9_/.-]+")"#),
        compile(#"(?m)^\s*type\s+[A-Z][a-zA-Z0-9_]*\s+(?:struct|interface)\s*\{"#),
        compile(#"\b(?:go|defer|chan)\s+[a-zA-Z_]"#),
        compile(#"(?m)^\s*func\s+[a-zA-Z_][a-zA-Z0-9_]*\s*\([^:)]*\)[^{]*\{"#)
    ]

    private static let pythonStrongPatterns: [NSRegularExpression] = [
        compile(#"^#!/(?:usr/)?bin/(?:env\s+)?python3?\b"#),
        compile(#"(?m)^\s*(?:async\s+)?def\s+[a-zA-Z_][a-zA-Z0-9_]*\s*\([^)]*\)\s*(?:->\s*[^:]+)?\s*:"#),
        compile(#"(?m)^\s*class\s+[A-Z][a-zA-Z0-9_]*(?:\s*\([^)]*\))?\s*:"#),
        compile(#"(?m)^\s*from\s+[a-zA-Z0-9_.]+\s+import\s+[a-zA-Z0-9_*, ]+"#),
        compile(#"(?m)^\s*if\s+__name__\s*==\s*['"]__main__['"]\s*:"#)
    ]
    private static let pythonWeakPatterns: [NSRegularExpression] = [
        compile(#"(?m)^\s*import\s+[a-zA-Z_][a-zA-Z0-9_.]*(?:\s+as\s+[a-zA-Z_][a-zA-Z0-9_]*)?\s*$"#),
        compile(#"(?m)^\s*(?:elif\s+.+|except(?:\s+[A-Za-z0-9_., ()]+)?|finally)\s*:"#),
        compile(#"\bself\.[a-zA-Z_][a-zA-Z0-9_]*"#),
        compile(#"(?m)^\s*return\s+\S"#)
    ]

    private static let jsStrongPatterns: [NSRegularExpression] = [
        compile(#"(?m)^\s*export\s+(?:default\s+)?(?:async\s+)?(?:function|const|let|var|class|interface|type)\s+"#),
        compile(#"(?m)^\s*import\s+(?:type\s+)?(?:\{[^}]+\}|\*\s+as\s+\w+|\w+)\s+from\s+['"][^'"]+['"]"#),
        compile(#"\bconsole\.(?:log|error|warn|info|debug)\("#),
        compile(#"(?m)^\s*(?:async\s+)?function\s+[a-zA-Z_$][a-zA-Z0-9_$]*\s*\([^)]*\)\s*\{"#),
        compile(#"\b(?:const|let|var)\s+[a-zA-Z_$][a-zA-Z0-9_$]*\s*=\s*(?:async\s*)?\([^)]*\)\s*=>"#),
        compile(#"\bmodule\.exports\s*="#),
        compile(#"\brequire\(\s*['"][^'"]+['"]\s*\)"#)
    ]
    private static let jsWeakPatterns: [NSRegularExpression] = [
        compile(#"\b(?:const|let|var)\s+[a-zA-Z_$][a-zA-Z0-9_$]*\s*="#),
        compile(#"=>\s*\{"#),
        compile(#"\b(?:async|await)\s+"#),
        compile(#"==="#)
    ]

    public static func classify(text: String) -> (kind: ClipKind, sensitivity: ClipSensitivity) {
        let result = analyze(text: text)
        return (result.kind, result.sensitivity)
    }

    public static func analyze(text: String) -> (kind: ClipKind, sensitivity: ClipSensitivity, metadata: ClipMetadata) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let detectedSensitivity = sensitivity(for: text)
        var metadata = ClipMetadata(
            characterCount: text.count,
            lineCount: countLines(in: text)
        )

        guard !trimmed.isEmpty else {
            return (.text, detectedSensitivity, metadata)
        }

        if let host = detectLinkHost(in: trimmed) {
            metadata.urlHost = host
            return (.link, detectedSensitivity, metadata)
        }

        if let rgbHex = detectColorHex(in: trimmed) {
            metadata.rgbHex = rgbHex
            return (.color, detectedSensitivity, metadata)
        }

        if let language = detectCodeLanguage(in: trimmed, sensitivity: detectedSensitivity) {
            metadata.detectedLanguage = language
            return (.code, detectedSensitivity, metadata)
        }

        return (.text, detectedSensitivity, metadata)
    }

    public static func sensitivity(for text: String) -> ClipSensitivity {
        let nsRange = NSRange(location: 0, length: (text as NSString).length)
        for regex in secretRegexes {
            if regex.firstMatch(in: text, options: [], range: nsRange) != nil {
                return .secret
            }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > 20 {
            let isFlag = trimmed.hasPrefix("--")
            let isPath = trimmed.hasPrefix("/") || trimmed.hasPrefix("~/")
            let trimmedRange = NSRange(location: 0, length: (trimmed as NSString).length)
            let isUUID = uuidRegex.firstMatch(in: trimmed, options: [], range: trimmedRange) != nil
            if !isFlag && !isPath && !isUUID,
               sensitiveTokenRegex.firstMatch(in: trimmed, options: [], range: trimmedRange) != nil {
                return .sensitive
            }
        }
        return .normal
    }

    public static func fingerprint(kind: ClipKind, content: String, auxiliary: String? = nil) -> String {
        let input = "\(kind.rawValue)|\(content)|\(auxiliary ?? "")"
        var hash: UInt64 = 1469598103934665603
        for byte in input.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }

    // MARK: - Link Detection

    private static func detectLinkHost(in trimmed: String) -> String? {
        guard !trimmed.contains(where: { $0.isWhitespace || $0.isNewline }) else {
            return nil
        }

        if let components = URLComponents(string: trimmed),
           let scheme = components.scheme?.lowercased(),
           allowedURLSchemes.contains(scheme) {
            if scheme == "mailto" {
                let path = components.path
                if let atIndex = path.lastIndex(of: "@") {
                    let domain = String(path[path.index(after: atIndex)...]).lowercased()
                    return domain.isEmpty ? nil : domain
                }
                return nil
            }
            guard let host = components.host?.lowercased(), !host.isEmpty else {
                return nil
            }
            return host
        }

        let nsLength = (trimmed as NSString).length
        guard let match = urlDetector.firstMatch(in: trimmed, options: [], range: NSRange(location: 0, length: nsLength)),
              match.range.length == nsLength,
              let url = match.url,
              let scheme = url.scheme?.lowercased(),
              allowedURLSchemes.contains(scheme) else {
            return nil
        }

        let lower = trimmed.lowercased()
        let hasExplicitScheme = lower.hasPrefix("\(scheme):")
        let hasWWWPrefix = lower.hasPrefix("www.")
        guard hasExplicitScheme || hasWWWPrefix else {
            return nil
        }
        return url.host?.lowercased()
    }

    // MARK: - Color Detection

    private static func detectColorHex(in trimmed: String) -> String? {
        let nsString = trimmed as NSString
        let fullRange = NSRange(location: 0, length: nsString.length)

        if let match = hexColorRegex.firstMatch(in: trimmed, options: [], range: fullRange) {
            let digits = nsString.substring(with: match.range(at: 1)).uppercased()
            if digits.count == 3 {
                let chars = Array(digits)
                return "#\(chars[0])\(chars[0])\(chars[1])\(chars[1])\(chars[2])\(chars[2])"
            }
            return "#\(digits)"
        }

        if let match = rgbColorRegex.firstMatch(in: trimmed, options: [], range: fullRange),
           let r = Int(nsString.substring(with: match.range(at: 1))),
           let g = Int(nsString.substring(with: match.range(at: 2))),
           let b = Int(nsString.substring(with: match.range(at: 3))),
           (0...255).contains(r), (0...255).contains(g), (0...255).contains(b) {
            let alphaRange = match.range(at: 4)
            if alphaRange.location != NSNotFound,
               let alpha = Double(nsString.substring(with: alphaRange)),
               alpha >= 0, alpha <= 1 {
                if alpha < 0.999 {
                    let a = Int((alpha * 255.0).rounded())
                    return String(format: "#%02X%02X%02X%02X", r, g, b, a)
                }
            }
            return String(format: "#%02X%02X%02X", r, g, b)
        }

        if let match = hslColorRegex.firstMatch(in: trimmed, options: [], range: fullRange),
           let hRaw = Double(nsString.substring(with: match.range(at: 1))),
           let sRaw = Double(nsString.substring(with: match.range(at: 2))),
           let lRaw = Double(nsString.substring(with: match.range(at: 3))),
           (0...100).contains(sRaw), (0...100).contains(lRaw) {
            let (r, g, b) = hslToRGB(h: hRaw, s: sRaw / 100.0, l: lRaw / 100.0)
            let alphaRange = match.range(at: 4)
            if alphaRange.location != NSNotFound,
               let alpha = Double(nsString.substring(with: alphaRange)),
               alpha >= 0, alpha <= 1, alpha < 0.999 {
                let a = Int((alpha * 255.0).rounded())
                return String(format: "#%02X%02X%02X%02X", r, g, b, a)
            }
            return String(format: "#%02X%02X%02X", r, g, b)
        }

        return nil
    }

    private static func hslToRGB(h: Double, s: Double, l: Double) -> (Int, Int, Int) {
        let hue = ((h.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let x = c * (1.0 - abs((hue / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = l - c / 2.0

        let (r1, g1, b1): (Double, Double, Double)
        switch hue {
        case 0..<60: (r1, g1, b1) = (c, x, 0)
        case 60..<120: (r1, g1, b1) = (x, c, 0)
        case 120..<180: (r1, g1, b1) = (0, c, x)
        case 180..<240: (r1, g1, b1) = (0, x, c)
        case 240..<300: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }

        let r = Int(((r1 + m) * 255.0).rounded()).clamped(to: 0...255)
        let g = Int(((g1 + m) * 255.0).rounded()).clamped(to: 0...255)
        let b = Int(((b1 + m) * 255.0).rounded()).clamped(to: 0...255)
        return (r, g, b)
    }

    // MARK: - Code Detection

    private static func detectCodeLanguage(in trimmed: String, sensitivity: ClipSensitivity) -> String? {
        if trimmed.hasPrefix("-----BEGIN ") && trimmed.contains("PRIVATE KEY-----") {
            return nil
        }

        // JSON check (cap payload size to keep classification snappy).
        if isValidJSON(trimmed) {
            return "json"
        }

        let isSingleLine = !trimmed.contains("\n")
        if sensitivity == .secret && isSingleLine {
            let fullRange = NSRange(location: 0, length: (trimmed as NSString).length)
            if singleLineSecretAssignmentRegex.firstMatch(in: trimmed, options: [], range: fullRange) != nil {
                return nil
            }
        }

        let sample: String
        if trimmed.count > 16_384 {
            sample = String(trimmed.prefix(16_384))
        } else {
            sample = trimmed
        }
        let sampleRange = NSRange(location: 0, length: (sample as NSString).length)

        // HTML
        if isHTML(sample, range: sampleRange) {
            return "html"
        }

        // Shell shebang
        if shellShebangRegex.firstMatch(in: sample, options: [], range: sampleRange) != nil {
            return "shell"
        }

        // Python shebang
        if pythonStrongPatterns[0].firstMatch(in: sample, options: [], range: sampleRange) != nil {
            return "python"
        }

        // SQL
        if sqlRegex.firstMatch(in: sample, options: [], range: sampleRange) != nil {
            return "sql"
        }

        // Strong-marker programming languages (check Go/Rust before Swift so `func main()` in Go isn't stolen by Swift)
        if matchesCode(sample, range: sampleRange, strong: rustStrongPatterns, weak: rustWeakPatterns) {
            return "rust"
        }
        if matchesCode(sample, range: sampleRange, strong: goStrongPatterns, weak: goWeakPatterns) {
            return "go"
        }
        if matchesCode(sample, range: sampleRange, strong: swiftStrongPatterns, weak: swiftWeakPatterns) {
            return "swift"
        }
        if matchesCode(sample, range: sampleRange, strong: pythonStrongPatterns, weak: pythonWeakPatterns) {
            return "python"
        }
        if matchesCode(sample, range: sampleRange, strong: jsStrongPatterns, weak: jsWeakPatterns) {
            return "javascript"
        }

        // Shell commands with structural cues
        if sensitivity != .secret,
           shellCommandRegex.firstMatch(in: sample, options: [], range: sampleRange) != nil,
           shellCueRegex.firstMatch(in: sample, options: [], range: sampleRange) != nil {
            return "shell"
        }

        // CSS
        if cssBlockRegex.firstMatch(in: sample, options: [], range: sampleRange) != nil,
           cssPropertyRegex.firstMatch(in: sample, options: [], range: sampleRange) != nil {
            return "css"
        }

        // YAML (multi-line with clear structural markers)
        if !isSingleLine && isYAML(sample) {
            return "yaml"
        }

        return nil
    }

    private static func isValidJSON(_ trimmed: String) -> Bool {
        guard trimmed.utf8.count <= 256_000 else { return false }
        guard let first = trimmed.first, let last = trimmed.last else { return false }
        let isObject = first == "{" && last == "}"
        let isArray = first == "[" && last == "]"
        guard isObject || isArray else { return false }
        if isArray && trimmed.count < 4 && trimmed != "[]" { return false }
        guard let data = trimmed.data(using: .utf8) else { return false }
        return (try? JSONSerialization.jsonObject(with: data, options: [])) != nil
    }

    private static func isHTML(_ sample: String, range: NSRange) -> Bool {
        let lower = sample.prefix(64).lowercased()
        if lower.hasPrefix("<!doctype html") || lower.hasPrefix("<html") {
            return true
        }
        guard let openMatch = htmlTagOpenRegex.firstMatch(in: sample, options: [], range: range) else {
            return false
        }
        let tagName = (sample as NSString).substring(with: openMatch.range(at: 1)).lowercased()
        if htmlTagCloseRegex.firstMatch(in: sample, options: [], range: range) != nil {
            return true
        }
        let htmlVoidTags: Set<String> = ["img", "input", "br", "hr", "meta", "link", "source"]
        return htmlVoidTags.contains(tagName) && sample.contains("/>")
    }

    private static func matchesCode(
        _ sample: String,
        range: NSRange,
        strong: [NSRegularExpression],
        weak: [NSRegularExpression]
    ) -> Bool {
        for pattern in strong {
            if pattern.firstMatch(in: sample, options: [], range: range) != nil {
                return true
            }
        }
        var weakHits = 0
        for pattern in weak {
            if pattern.firstMatch(in: sample, options: [], range: range) != nil {
                weakHits += 1
                if weakHits >= 2 { return true }
            }
        }
        return false
    }

    private static func isYAML(_ sample: String) -> Bool {
        let lines = sample.split(separator: "\n", omittingEmptySubsequences: false)
        var nonEmptyLines = 0
        var keyLines = 0
        var structuralCues = 0
        var hasDocumentStart = false

        for rawLine in lines {
            let line = String(rawLine)
            let stripped = line.trimmingCharacters(in: .whitespaces)
            if stripped.isEmpty || stripped.hasPrefix("#") { continue }
            nonEmptyLines += 1

            if stripped == "---" {
                hasDocumentStart = true
                structuralCues += 1
                continue
            }

            let lineRange = NSRange(location: 0, length: (line as NSString).length)
            if yamlListItemRegex.firstMatch(in: line, options: [], range: lineRange) != nil {
                structuralCues += 1
                continue
            }

            guard let match = yamlKeyLineRegex.firstMatch(in: line, options: [], range: lineRange) else {
                continue
            }
            let nsLine = line as NSString
            let indent = nsLine.substring(with: match.range(at: 1))
            let key = nsLine.substring(with: match.range(at: 2))
            let valueRange = match.range(at: 3)
            let value = valueRange.location != NSNotFound ? nsLine.substring(with: valueRange).trimmingCharacters(in: .whitespaces) : ""

            // Reject URL-like prefixes or sentence-style capitalized labels with prose values.
            if key == "http" || key == "https" || key == "ftp" || key == "ssh" || key == "mailto" {
                continue
            }
            if value.hasPrefix("//") { continue }

            keyLines += 1
            let isLowerOrStructuredKey = key == key.lowercased() || key.contains("_") || key.contains("-") || key.contains(".")
            if !indent.isEmpty || value.isEmpty || value.hasPrefix("\"") || value.hasPrefix("'") || value.hasPrefix("[") || value.hasPrefix("{") ||
               value == "true" || value == "false" || value == "null" || Double(value) != nil {
                structuralCues += 1
            } else if isLowerOrStructuredKey {
                structuralCues += 1
            }
        }

        if hasDocumentStart && keyLines >= 1 { return true }
        return nonEmptyLines >= 2 && keyLines >= 2 && structuralCues >= 2
    }

    // MARK: - Utilities

    private static func countLines(in text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        var lines = 1
        for byte in text.utf8 where byte == 10 { // '\n'
            lines += 1
        }
        return lines
    }

    private static func compile(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [])
    }
}

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}
