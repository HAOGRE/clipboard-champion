import AppKit
import Splash
import SwiftUI

@MainActor
public final class CodeSyntaxHighlighter {
    public static let shared = CodeSyntaxHighlighter()

    private struct CacheKey: Hashable {
        let contentHash: Int
        let length: Int
        let prefix: String
        let suffix: String
        let language: String
        let isDark: Bool
    }

    private struct Palette {
        let plain: NSColor
        let keyword: NSColor
        let string: NSColor
        let number: NSColor
        let type: NSColor
        let call: NSColor
        let comment: NSColor
        let property: NSColor
        let preprocessing: NSColor
        let key: NSColor
        let punctuation: NSColor

        static let dark = Palette(
            plain: NSColor(srgbRed: 0.83, green: 0.85, blue: 0.90, alpha: 1),          // #D4D9E6
            keyword: NSColor(srgbRed: 0.73, green: 0.60, blue: 0.97, alpha: 1),        // #BB9AF7
            string: NSColor(srgbRed: 0.62, green: 0.81, blue: 0.42, alpha: 1),         // #9ECE6A
            number: NSColor(srgbRed: 1.00, green: 0.62, blue: 0.39, alpha: 1),         // #FF9E64
            type: NSColor(srgbRed: 0.49, green: 0.81, blue: 1.00, alpha: 1),           // #7DCFFF
            call: NSColor(srgbRed: 0.48, green: 0.64, blue: 0.97, alpha: 1),           // #7AA2F7
            comment: NSColor(srgbRed: 0.44, green: 0.49, blue: 0.62, alpha: 1),        // #707D9E
            property: NSColor(srgbRed: 0.45, green: 0.85, blue: 0.79, alpha: 1),       // #73DACA
            preprocessing: NSColor(srgbRed: 0.97, green: 0.46, blue: 0.56, alpha: 1),  // #F7768E
            key: NSColor(srgbRed: 0.48, green: 0.64, blue: 0.97, alpha: 1),            // #7AA2F7
            punctuation: NSColor(srgbRed: 0.56, green: 0.60, blue: 0.70, alpha: 1)     // #8F99B3
        )

        static let light = Palette(
            plain: NSColor(srgbRed: 0.14, green: 0.16, blue: 0.18, alpha: 1),          // #24292F
            keyword: NSColor(srgbRed: 0.51, green: 0.31, blue: 0.87, alpha: 1),        // #8250DF
            string: NSColor(srgbRed: 0.04, green: 0.19, blue: 0.41, alpha: 1),         // #0A3069
            number: NSColor(srgbRed: 0.02, green: 0.31, blue: 0.68, alpha: 1),         // #0550AE
            type: NSColor(srgbRed: 0.58, green: 0.22, blue: 0.00, alpha: 1),           // #953800
            call: NSColor(srgbRed: 0.40, green: 0.22, blue: 0.73, alpha: 1),           // #6639BA
            comment: NSColor(srgbRed: 0.34, green: 0.38, blue: 0.42, alpha: 1),        // #57606A
            property: NSColor(srgbRed: 0.07, green: 0.39, blue: 0.16, alpha: 1),       // #116329
            preprocessing: NSColor(srgbRed: 0.81, green: 0.13, blue: 0.18, alpha: 1),  // #CF222E
            key: NSColor(srgbRed: 0.02, green: 0.31, blue: 0.68, alpha: 1),            // #0550AE
            punctuation: NSColor(srgbRed: 0.38, green: 0.42, blue: 0.47, alpha: 1)     // #616B78
        )
    }

    private struct SwiftUIOutputFormat: OutputFormat {
        let palette: Palette
        let font: NSFont

        func makeBuilder() -> Builder {
            Builder(palette: palette, font: font)
        }

        struct Builder: OutputBuilder {
            let palette: Palette
            let font: NSFont
            private let result = NSMutableAttributedString()

            mutating func addToken(_ token: String, ofType type: TokenType) {
                let color: NSColor = switch type {
                case .keyword: palette.keyword
                case .string: palette.string
                case .type: palette.type
                case .call: palette.call
                case .number: palette.number
                case .comment: palette.comment
                case .property: palette.property
                case .dotAccess: palette.property
                case .preprocessing: palette.preprocessing
                case .custom: palette.type
                }
                result.append(NSAttributedString(string: token, attributes: [
                    .foregroundColor: color,
                    .font: font
                ]))
            }

            mutating func addPlainText(_ text: String) {
                result.append(NSAttributedString(string: text, attributes: [
                    .foregroundColor: palette.plain,
                    .font: font
                ]))
            }

            mutating func addWhitespace(_ whitespace: String) {
                result.append(NSAttributedString(string: whitespace, attributes: [
                    .foregroundColor: palette.plain,
                    .font: font
                ]))
            }

            func build() -> NSAttributedString {
                NSAttributedString(attributedString: result)
            }
        }
    }

    private let maxCacheEntries = 128
    private let maxHighlightCharacters = 24_000
    private var cache: [CacheKey: AttributedString] = [:]
    private var cacheOrder: [CacheKey] = []

    private let codeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private let darkSplashHighlighter: Splash.SyntaxHighlighter<SwiftUIOutputFormat>
    private let lightSplashHighlighter: Splash.SyntaxHighlighter<SwiftUIOutputFormat>

    private init() {
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        darkSplashHighlighter = Splash.SyntaxHighlighter(
            format: SwiftUIOutputFormat(palette: .dark, font: font)
        )
        lightSplashHighlighter = Splash.SyntaxHighlighter(
            format: SwiftUIOutputFormat(palette: .light, font: font)
        )
    }

    public func highlight(_ code: String, language: String?, colorScheme: ColorScheme) -> AttributedString {
        let isDark = colorScheme == .dark
        let lang = Self.normalizeLanguage(language)
        let key = CacheKey(
            contentHash: code.hashValue,
            length: code.count,
            prefix: String(code.prefix(32)),
            suffix: String(code.suffix(32)),
            language: lang,
            isDark: isDark
        )
        if let cached = cache[key] {
            return cached
        }

        let palette = isDark ? Palette.dark : Palette.light
        let head: String
        let tail: String?
        if code.count > maxHighlightCharacters {
            let splitIndex = code.index(code.startIndex, offsetBy: maxHighlightCharacters)
            head = String(code[..<splitIndex])
            tail = String(code[splitIndex...])
        } else {
            head = code
            tail = nil
        }

        let highlightedNS = renderNSAttributed(head, language: lang, palette: palette, isDark: isDark)
        let finalNS: NSAttributedString
        if let tail {
            let mutable = NSMutableAttributedString(attributedString: highlightedNS)
            mutable.append(NSAttributedString(string: tail, attributes: [
                .foregroundColor: palette.plain,
                .font: codeFont
            ]))
            finalNS = mutable
        } else {
            finalNS = highlightedNS
        }

        let attributed = AttributedString(finalNS)
        insertCache(key: key, value: attributed)
        return attributed
    }

    private func insertCache(key: CacheKey, value: AttributedString) {
        if cache[key] != nil {
            cacheOrder.removeAll { $0 == key }
        }
        cache[key] = value
        cacheOrder.append(key)
        while cacheOrder.count > maxCacheEntries {
            let oldest = cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    private static func normalizeLanguage(_ raw: String?) -> String {
        let lower = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "js", "jsx", "mjs", "cjs", "javascript": return "javascript"
        case "ts", "tsx", "typescript": return "typescript"
        case "py", "python": return "python"
        case "sh", "bash", "zsh", "shell": return "shell"
        case "json", "jsonc": return "json"
        case "sql", "postgres", "sqlite": return "sql"
        case "html", "htm", "xml", "svg": return "html"
        case "css", "scss", "sass", "less": return "css"
        case "yaml", "yml", "toml": return "yaml"
        case "rs", "rust": return "rust"
        case "go", "golang": return "go"
        case "swift": return "swift"
        default: return lower
        }
    }

    private func renderNSAttributed(
        _ code: String,
        language: String,
        palette: Palette,
        isDark: Bool
    ) -> NSAttributedString {
        switch language {
        case "json":
            return applyRegexRules(code, palette: palette, rules: Self.jsonRules(palette))
        case "shell":
            return applyRegexRules(code, palette: palette, rules: Self.shellRules(palette))
        case "sql":
            return applyRegexRules(code, palette: palette, rules: Self.sqlRules(palette))
        case "python":
            return applyRegexRules(code, palette: palette, rules: Self.pythonRules(palette))
        case "javascript", "typescript":
            return applyRegexRules(code, palette: palette, rules: Self.jsRules(palette))
        case "html":
            return applyRegexRules(code, palette: palette, rules: Self.htmlRules(palette))
        case "css":
            return applyRegexRules(code, palette: palette, rules: Self.cssRules(palette))
        case "yaml":
            return applyRegexRules(code, palette: palette, rules: Self.yamlRules(palette))
        case "rust":
            return applyRegexRules(code, palette: palette, rules: Self.rustRules(palette))
        case "go":
            return applyRegexRules(code, palette: palette, rules: Self.goRules(palette))
        default:
            // Splash handles Swift and C-like languages cleanly using SF Mono via SwiftUIOutputFormat.
            let highlighter = isDark ? darkSplashHighlighter : lightSplashHighlighter
            return highlighter.highlight(code)
        }
    }

    // MARK: - Fast Ordered Regex Highlighter

    private struct Rule {
        let regex: NSRegularExpression
        let color: NSColor
        let captureGroup: Int

        init(_ pattern: String, _ color: NSColor, options: NSRegularExpression.Options = [], group: Int = 0) {
            self.regex = (try? NSRegularExpression(pattern: pattern, options: options)) ?? (try! NSRegularExpression(pattern: "(?!)"))
            self.color = color
            self.captureGroup = group
        }
    }

    private func applyRegexRules(_ code: String, palette: Palette, rules: [Rule]) -> NSAttributedString {
        let mutable = NSMutableAttributedString(string: code, attributes: [
            .foregroundColor: palette.plain,
            .font: codeFont
        ])
        let length = (code as NSString).length
        let fullRange = NSRange(location: 0, length: length)
        guard length > 0 else { return mutable }

        // Track claimed ranges via a compact byte bitmap so earlier rules (comments/strings) always win.
        var claimed = [Bool](repeating: false, count: length)

        for rule in rules {
            rule.regex.enumerateMatches(in: code, options: [], range: fullRange) { match, _, _ in
                guard let match else { return }
                let range = match.range(at: rule.captureGroup)
                guard range.location != NSNotFound, range.length > 0,
                      range.location + range.length <= length
                else { return }

                for idx in range.location..<(range.location + range.length) where claimed[idx] {
                    return
                }
                for idx in range.location..<(range.location + range.length) {
                    claimed[idx] = true
                }
                mutable.addAttribute(.foregroundColor, value: rule.color, range: range)
            }
        }
        return mutable
    }

    // MARK: - Language Rule Sets

    private static func jsonRules(_ p: Palette) -> [Rule] {
        [
            Rule(#""(?:\\.|[^"\\])*"(?=\s*:)"#, p.key),
            Rule(#""(?:\\.|[^"\\])*""#, p.string),
            Rule(#"\b(true|false|null)\b"#, p.keyword),
            Rule(#"-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b"#, p.number),
            Rule(#"[{}\[\]:,]"#, p.punctuation)
        ]
    }

    private static func shellRules(_ p: Palette) -> [Rule] {
        [
            Rule(#"(?m)#.*$"#, p.comment),
            Rule(#""(?:\\.|[^"\\])*""#, p.string),
            Rule(#"'[^']*'"#, p.string),
            Rule(#"\$(?:\{[A-Za-z_][A-Za-z0-9_]*\}|[A-Za-z_][A-Za-z0-9_]*|\?|@|\*|\d)"#, p.property),
            Rule(#"(?<!\w)--?[A-Za-z0-9][A-Za-z0-9\-]*"#, p.preprocessing),
            Rule(#"\b(if|then|else|elif|fi|for|in|do|done|while|until|case|esac|function|export|local|return|exit|set|unset|source|sudo|cd|ls|cp|mv|rm|mkdir|chmod|chown|grep|rg|sed|awk|curl|git|npm|pnpm|yarn|swift|xcodebuild|docker|kubectl|cat|echo|printf|find|xargs|pipe|true|false)\b"#, p.keyword),
            Rule(#"\b\d+\b"#, p.number),
            Rule(#"[|&;><]+"#, p.punctuation)
        ]
    }

    private static func sqlRules(_ p: Palette) -> [Rule] {
        [
            Rule(#"(?m)--.*$"#, p.comment),
            Rule(#"/\*[\s\S]*?\*/"#, p.comment),
            Rule(#"'(?:''|[^'])*'"#, p.string),
            Rule(#"\b(SELECT|FROM|WHERE|INSERT|INTO|VALUES|UPDATE|SET|DELETE|CREATE|ALTER|DROP|TABLE|INDEX|VIEW|JOIN|INNER|LEFT|RIGHT|OUTER|FULL|CROSS|ON|AS|AND|OR|NOT|NULL|IS|IN|LIKE|ILIKE|BETWEEN|ORDER|BY|GROUP|HAVING|LIMIT|OFFSET|DISTINCT|UNION|ALL|CASE|WHEN|THEN|ELSE|END|PRIMARY|KEY|FOREIGN|REFERENCES|UNIQUE|DEFAULT|BEGIN|COMMIT|ROLLBACK|EXISTS|TRUE|FALSE)\b"#, p.keyword, options: [.caseInsensitive]),
            Rule(#"\b(INT|INTEGER|BIGINT|SMALLINT|TEXT|VARCHAR|CHAR|BOOLEAN|BOOL|FLOAT|DOUBLE|DECIMAL|NUMERIC|DATE|TIMESTAMP|TIMESTAMPTZ|UUID|JSON|JSONB|BLOB)\b"#, p.type, options: [.caseInsensitive]),
            Rule(#"\b([A-Za-z_][A-Za-z0-9_]*)\s*(?=\()"#, p.call, group: 1),
            Rule(#"\b\d+(?:\.\d+)?\b"#, p.number)
        ]
    }

    private static func pythonRules(_ p: Palette) -> [Rule] {
        [
            Rule(#"(?m)#.*$"#, p.comment),
            Rule(#"\"\"\"[\s\S]*?\"\"\"|'''[\s\S]*?'''"#, p.string),
            Rule(#"[furbFURB]?"(?:\\.|[^"\\])*""#, p.string),
            Rule(#"[furbFURB]?'(?:\\.|[^'\\])*'"#, p.string),
            Rule(#"(?m)^\s*@[A-Za-z_][A-Za-z0-9_.]*"#, p.preprocessing),
            Rule(#"\b(def|class|if|elif|else|for|while|break|continue|return|yield|import|from|as|pass|try|except|finally|raise|with|lambda|and|or|not|in|is|async|await|nonlocal|global|assert|del|True|False|None|match|case)\b"#, p.keyword),
            Rule(#"\b(self|cls|int|str|float|bool|list|dict|set|tuple|bytes|Any|Optional|List|Dict|Tuple|Callable)\b"#, p.type),
            Rule(#"\b([A-Za-z_][A-Za-z0-9_]*)\s*(?=\()"#, p.call, group: 1),
            Rule(#"\b0[xXoObB][0-9a-fA-F_]+\b|\b\d+(?:\.\d+)?\b"#, p.number)
        ]
    }

    private static func jsRules(_ p: Palette) -> [Rule] {
        [
            Rule(#"(?m)//.*$"#, p.comment),
            Rule(#"/\*[\s\S]*?\*/"#, p.comment),
            Rule(#"`(?:\\.|[^`\\])*`"#, p.string),
            Rule(#""(?:\\.|[^"\\])*""#, p.string),
            Rule(#"'(?:\\.|[^'\\])*'"#, p.string),
            Rule(#"\b(const|let|var|function|return|if|else|for|of|in|while|do|switch|case|break|continue|try|catch|finally|throw|new|class|extends|super|this|import|export|default|from|as|async|await|yield|typeof|instanceof|void|delete|interface|type|enum|implements|public|private|protected|readonly|abstract|declare|satisfies|true|false|null|undefined)\b"#, p.keyword),
            Rule(#"\b(string|number|boolean|any|unknown|never|object|Promise|Array|Record|Map|Set|Partial|Required|Readonly|HTMLElement|Error)\b|\b[A-Z][A-Za-z0-9_]*\b"#, p.type),
            Rule(#"\b([A-Za-z_$][A-Za-z0-9_$]*)\s*(?=\()"#, p.call, group: 1),
            Rule(#"\b0[xXbBoO][0-9a-fA-F_]+\b|\b\d+(?:\.\d+)?n?\b"#, p.number)
        ]
    }

    private static func htmlRules(_ p: Palette) -> [Rule] {
        [
            Rule(#"<!--[\s\S]*?-->"#, p.comment),
            Rule(#"<!DOCTYPE[^>]*>"#, p.preprocessing, options: [.caseInsensitive]),
            Rule(#"</?([A-Za-z][A-Za-z0-9:\-]*)"#, p.keyword, group: 1),
            Rule(#"\b([A-Za-z_:][A-Za-z0-9_.:-]*)\s*="#, p.property, group: 1),
            Rule(#""(?:\\.|[^"\\])*""#, p.string),
            Rule(#"'[^']*'"#, p.string),
            Rule(#"&[A-Za-z0-9#]+;"#, p.number),
            Rule(#"</?|/?>"#, p.punctuation)
        ]
    }

    private static func cssRules(_ p: Palette) -> [Rule] {
        [
            Rule(#"/\*[\s\S]*?\*/"#, p.comment),
            Rule(#""(?:\\.|[^"\\])*""#, p.string),
            Rule(#"'[^']*'"#, p.string),
            Rule(#"@[a-z\-]+"#, p.preprocessing),
            Rule(#"#[0-9a-fA-F]{3,8}\b"#, p.number),
            Rule(#"([a-zA-Z\-]+)\s*(?=:)"#, p.property, group: 1),
            Rule(#"-?\b\d+(?:\.\d+)?(?:px|rem|em|vh|vw|%|s|ms|deg|fr)?\b"#, p.number),
            Rule(#"([.#][A-Za-z_][A-Za-z0-9_\-]*)"#, p.keyword, group: 1),
            Rule(#"[{}:;,]"#, p.punctuation)
        ]
    }

    private static func yamlRules(_ p: Palette) -> [Rule] {
        [
            Rule(#"(?m)#.*$"#, p.comment),
            Rule(#""(?:\\.|[^"\\])*""#, p.string),
            Rule(#"'[^']*'"#, p.string),
            Rule(#"(?m)^\s*([A-Za-z0-9_.\-/]+)\s*(?=:)"#, p.key, group: 1),
            Rule(#"(?m)^\[[^\]]+\]"#, p.type),
            Rule(#"\b(true|false|yes|no|null|~)\b"#, p.keyword, options: [.caseInsensitive]),
            Rule(#"[&*][A-Za-z0-9_\-]+"#, p.preprocessing),
            Rule(#"-?\b\d+(?:\.\d+)?\b"#, p.number)
        ]
    }

    private static func rustRules(_ p: Palette) -> [Rule] {
        [
            Rule(#"(?m)//.*$"#, p.comment),
            Rule(#"/\*[\s\S]*?\*/"#, p.comment),
            Rule(#""(?:\\.|[^"\\])*""#, p.string),
            Rule(#"#[!?]?\[[^\]]*\]"#, p.preprocessing),
            Rule(#"\b([A-Za-z_][A-Za-z0-9_]*!)"#, p.preprocessing, group: 1),
            Rule(#"'[a-z_][a-z0-9_]*"#, p.property),
            Rule(#"\b(fn|let|mut|const|static|struct|enum|trait|impl|for|in|while|loop|if|else|match|return|break|continue|pub|crate|mod|use|where|as|ref|move|async|await|unsafe|extern|dyn|type|true|false|Self)\b"#, p.keyword),
            Rule(#"\b(u8|u16|u32|u64|u128|usize|i8|i16|i32|i64|i128|isize|f32|f64|bool|char|str|String|Option|Result|Vec|Box|Arc|Rc)\b|\b[A-Z][A-Za-z0-9_]*\b"#, p.type),
            Rule(#"\b([A-Za-z_][A-Za-z0-9_]*)\s*(?=\()"#, p.call, group: 1),
            Rule(#"\b\d+(?:\.\d+)?(?:_[a-z0-9]+)?\b"#, p.number)
        ]
    }

    private static func goRules(_ p: Palette) -> [Rule] {
        [
            Rule(#"(?m)//.*$"#, p.comment),
            Rule(#"/\*[\s\S]*?\*/"#, p.comment),
            Rule(#"`[^`]*`"#, p.string),
            Rule(#""(?:\\.|[^"\\])*""#, p.string),
            Rule(#"\b(package|import|func|var|const|type|struct|interface|map|chan|go|defer|return|if|else|for|range|switch|case|default|select|break|continue|fallthrough|goto|true|false|nil|iota)\b"#, p.keyword),
            Rule(#"\b(string|bool|int|int8|int16|int32|int64|uint|uint8|uint16|uint32|uint64|uintptr|byte|rune|float32|float64|complex64|complex128|error|any)\b"#, p.type),
            Rule(#"\b([A-Za-z_][A-Za-z0-9_]*)\s*(?=\()"#, p.call, group: 1),
            Rule(#"\b0[xXoObB][0-9a-fA-F_]+\b|\b\d+(?:\.\d+)?\b"#, p.number)
        ]
    }
}
