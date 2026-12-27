import AppKit
import CoreImage
import SwiftUI

// MARK: - Adaptive Color Helpers

extension Color {
    /// Creates a dynamic `Color` that automatically adapts to Aqua (Light) and Dark Aqua appearances.
    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return isDark ? dark : light
        })
    }

    /// Initializes a SwiftUI `Color` from `#RGB`, `#RGBA`, `#RRGGBB`, or `#RRGGBBAA` hex notation.
    public init?(hex: String) {
        guard let parsed = ParsedColor.parseHex(hex) else { return nil }
        self.init(
            .sRGB,
            red: parsed.red,
            green: parsed.green,
            blue: parsed.blue,
            opacity: parsed.alpha
        )
    }
}

// MARK: - ClipKind Accent Palette

extension ClipKind {
    public var accentColor: Color {
        switch self {
        case .text:
            // Cool slate-blue
            Color.adaptive(
                light: NSColor(srgbRed: 0.28, green: 0.42, blue: 0.59, alpha: 1),
                dark: NSColor(srgbRed: 0.56, green: 0.70, blue: 0.88, alpha: 1)
            )
        case .code:
            // Indigo-violet
            Color.adaptive(
                light: NSColor(srgbRed: 0.39, green: 0.30, blue: 0.84, alpha: 1),
                dark: NSColor(srgbRed: 0.65, green: 0.55, blue: 0.98, alpha: 1)
            )
        case .link:
            // Cyan-blue
            Color.adaptive(
                light: NSColor(srgbRed: 0.04, green: 0.50, blue: 0.74, alpha: 1),
                dark: NSColor(srgbRed: 0.32, green: 0.76, blue: 0.96, alpha: 1)
            )
        case .image:
            // Emerald-teal
            Color.adaptive(
                light: NSColor(srgbRed: 0.06, green: 0.54, blue: 0.42, alpha: 1),
                dark: NSColor(srgbRed: 0.29, green: 0.82, blue: 0.66, alpha: 1)
            )
        case .file:
            // Amber-orange
            Color.adaptive(
                light: NSColor(srgbRed: 0.78, green: 0.42, blue: 0.05, alpha: 1),
                dark: NSColor(srgbRed: 0.98, green: 0.68, blue: 0.28, alpha: 1)
            )
        case .color:
            // Rose-pink
            Color.adaptive(
                light: NSColor(srgbRed: 0.80, green: 0.22, blue: 0.45, alpha: 1),
                dark: NSColor(srgbRed: 0.97, green: 0.48, blue: 0.67, alpha: 1)
            )
        }
    }
}

// MARK: - Glass Window Background

public struct GlassWindowBackground: NSViewRepresentable {
    public var material: NSVisualEffectView.Material
    public var cornerRadius: CGFloat

    public init(
        material: NSVisualEffectView.Material = .popover,
        cornerRadius: CGFloat = 16
    ) {
        self.material = material
        self.cornerRadius = cornerRadius
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = true
        view.wantsLayer = true
        if let layer = view.layer {
            layer.cornerRadius = cornerRadius
            layer.cornerCurve = .continuous
            layer.masksToBounds = true
        }
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = .behindWindow
        nsView.state = .active
        nsView.isEmphasized = true
        if let layer = nsView.layer {
            layer.cornerRadius = cornerRadius
            layer.cornerCurve = .continuous
            layer.masksToBounds = true
        }
    }
}

// MARK: - Glass Panel Chrome Modifier

public struct GlassSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    public var cornerRadius: CGFloat

    public init(cornerRadius: CGFloat = 14) {
        self.cornerRadius = cornerRadius
    }

    private var isDark: Bool { colorScheme == .dark }

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                ZStack {
                    GlassWindowBackground(
                        material: isDark ? .hudWindow : .menu,
                        cornerRadius: cornerRadius
                    )

                    // High-clarity luminance wash so dark wallpapers never bleed into Light Mode as muddy gray
                    if isDark {
                        Color(red: 0.105, green: 0.112, blue: 0.132).opacity(0.95)
                    } else {
                        Color(red: 0.975, green: 0.978, blue: 0.985).opacity(0.95)
                    }
                }
            }
            .clipShape(shape)
            .overlay {
                // Inner specular hairline
                shape
                    .inset(by: 0.75)
                    .strokeBorder(
                        isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.90),
                        lineWidth: 0.85
                    )
                    .allowsHitTesting(false)
            }
            .overlay {
                // Crisp outer rim
                shape
                    .strokeBorder(
                        Color.black.opacity(isDark ? 0.55 : 0.12),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
            }
    }
}

public extension View {
    func glassPanelChrome(cornerRadius: CGFloat = 14) -> some View {
        modifier(GlassSurfaceModifier(cornerRadius: cornerRadius))
    }

    /// Subtle elevated card surface that reads crisply inside translucent panels in both Light and Dark mode.
    func subtleCardSurface(cornerRadius: CGFloat = 12, isProminent: Bool = false) -> some View {
        modifier(SubtleCardSurfaceModifier(cornerRadius: cornerRadius, isProminent: isProminent))
    }
}

private struct SubtleCardSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat
    let isProminent: Bool

    private var isDark: Bool { colorScheme == .dark }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                shape.fill(
                    isDark
                        ? Color.white.opacity(isProminent ? 0.085 : 0.048)
                        : Color.white.opacity(isProminent ? 0.78 : 0.54)
                )
            }
            .overlay {
                shape.strokeBorder(
                    isDark
                        ? Color.white.opacity(isProminent ? 0.14 : 0.085)
                        : Color.black.opacity(isProminent ? 0.11 : 0.075),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
            }
    }
}

// MARK: - Keycap Badge

public struct KeycapBadge: View {
    @Environment(\.colorScheme) private var colorScheme

    public let label: String
    public var active: Bool
    public var compact: Bool

    public init(_ label: String, active: Bool = false, compact: Bool = false) {
        self.label = label
        self.active = active
        self.compact = compact
    }

    private var isDark: Bool { colorScheme == .dark }

    public var body: some View {
        let radius: CGFloat = compact ? 4.5 : 5.5
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        Text(label)
            .font(.system(size: compact ? 10 : 10.5, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(foregroundColor)
            .lineLimit(1)
            .padding(.horizontal, compact ? 4.5 : 6)
            .padding(.vertical, compact ? 1.5 : 2.5)
            .frame(minWidth: compact ? 18 : 20)
            .background {
                ZStack {
                    shape.fill(
                        LinearGradient(
                            colors: topBottomColors,
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    // Subtle bottom bevel
                    shape
                        .strokeBorder(borderColor, lineWidth: 0.75)
                }
            }
            .shadow(
                color: Color.black.opacity(isDark ? (active ? 0.35 : 0.42) : 0.12),
                radius: 0,
                x: 0,
                y: 1
            )
    }

    private var foregroundColor: Color {
        if active {
            return isDark ? .white : Color.accentColor
        }
        return isDark ? Color.white.opacity(0.78) : Color.black.opacity(0.68)
    }

    private var topBottomColors: [Color] {
        if active {
            return isDark
                ? [Color.accentColor.opacity(0.42), Color.accentColor.opacity(0.28)]
                : [Color.accentColor.opacity(0.18), Color.accentColor.opacity(0.12)]
        }
        return isDark
            ? [Color.white.opacity(0.14), Color.white.opacity(0.075)]
            : [Color.white.opacity(0.95), Color.black.opacity(0.03)]
    }

    private var borderColor: Color {
        if active {
            return Color.accentColor.opacity(isDark ? 0.6 : 0.4)
        }
        return isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.14)
    }
}

// MARK: - Semantic Kind Pill

public struct SemanticKindPill: View {
    @Environment(\.colorScheme) private var colorScheme

    public let kind: ClipKind
    public let subtitle: String?

    public init(kind: ClipKind, subtitle: String? = nil) {
        self.kind = kind
        self.subtitle = subtitle
    }

    private var isDark: Bool { colorScheme == .dark }

    public var body: some View {
        let accent = kind.accentColor
        HStack(spacing: 4.5) {
            Image(systemName: kind.symbol)
                .font(.system(size: 10, weight: .semibold))
            Text(displayText)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(accent)
        .padding(.horizontal, 7.5)
        .padding(.vertical, 3)
        .background {
            Capsule(style: .continuous)
                .fill(accent.opacity(isDark ? 0.16 : 0.11))
        }
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(accent.opacity(isDark ? 0.30 : 0.22), lineWidth: 0.75)
        }
    }

    private var displayText: String {
        if let subtitle, !subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return subtitle
        }
        return kind.label
    }
}

// MARK: - Highlighted Snippet Text

public struct HighlightedSnippetText: View {
    @Environment(\.colorScheme) private var colorScheme

    public let text: String
    public let ranges: [Range<String.Index>]
    public let font: Font
    public let lineLimit: Int
    public let isSelected: Bool

    public init(
        text: String,
        ranges: [Range<String.Index>],
        font: Font = .system(size: 13, weight: .medium),
        lineLimit: Int = 2,
        isSelected: Bool = false
    ) {
        self.text = text
        self.ranges = ranges
        self.font = font
        self.lineLimit = lineLimit
        self.isSelected = isSelected
    }

    public var body: some View {
        Text(attributed)
            .font(font)
            .lineLimit(lineLimit)
            .truncationMode(.tail)
    }

    private var attributed: AttributedString {
        var result = AttributedString(text)
        let isDark = colorScheme == .dark
        let validRanges = Self.mergedValidRanges(ranges, in: text)
        guard !validRanges.isEmpty else { return result }

        for range in validRanges {
            guard
                let start = AttributedString.Index(range.lowerBound, within: result),
                let end = AttributedString.Index(range.upperBound, within: result),
                start < end
            else { continue }

            result[start..<end].inlinePresentationIntent = .stronglyEmphasized
            if isSelected {
                result[start..<end].foregroundColor = isDark
                    ? Color.white
                    : Color.accentColor
                result[start..<end].backgroundColor = isDark
                    ? Color.white.opacity(0.22)
                    : Color.accentColor.opacity(0.16)
            } else {
                result[start..<end].foregroundColor = Color.accentColor
                result[start..<end].backgroundColor = Color.accentColor.opacity(isDark ? 0.20 : 0.12)
            }
        }
        return result
    }

    private static func mergedValidRanges(
        _ rawRanges: [Range<String.Index>],
        in text: String
    ) -> [Range<String.Index>] {
        let start = text.startIndex
        let end = text.endIndex
        let clamped: [Range<String.Index>] = rawRanges.compactMap { range in
            guard range.lowerBound >= start, range.upperBound <= end, range.lowerBound < range.upperBound else {
                return nil
            }
            return range
        }
        guard !clamped.isEmpty else { return [] }

        let sorted = clamped.sorted { $0.lowerBound < $1.lowerBound }
        var merged: [Range<String.Index>] = [sorted[0]]
        for next in sorted.dropFirst() {
            if let last = merged.last, next.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, next.upperBound)
            } else {
                merged.append(next)
            }
        }
        return merged
    }
}

// MARK: - Parsed Color & WCAG Contrast

public struct ParsedColor: Sendable, Hashable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
        self.alpha = min(max(alpha, 0), 1)
    }

    public init?(string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hex = Self.parseHex(trimmed) {
            self = hex
            return
        }
        if let rgb = Self.parseRGB(trimmed) {
            self = rgb
            return
        }
        if let hsl = Self.parseHSL(trimmed) {
            self = hsl
            return
        }
        return nil
    }

    public var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    public var hexString: String {
        let r = Int((red * 255).rounded())
        let g = Int((green * 255).rounded())
        let b = Int((blue * 255).rounded())
        if alpha < 0.999 {
            let a = Int((alpha * 255).rounded())
            return String(format: "#%02X%02X%02X%02X", r, g, b, a)
        }
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    public var rgbString: String {
        let r = Int((red * 255).rounded())
        let g = Int((green * 255).rounded())
        let b = Int((blue * 255).rounded())
        if alpha < 0.999 {
            return String(format: "rgba(%d, %d, %d, %.2f)", r, g, b, alpha)
        }
        return "rgb(\(r), \(g), \(b))"
    }

    public var hslString: String {
        let maxC = max(red, green, blue)
        let minC = min(red, green, blue)
        let delta = maxC - minC
        let l = (maxC + minC) / 2
        var h: Double = 0
        var s: Double = 0
        if delta > 0.00001 {
            s = l > 0.5 ? delta / (2 - maxC - minC) : delta / (maxC + minC)
            if maxC == red {
                h = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxC == green {
                h = (blue - red) / delta + 2
            } else {
                h = (red - green) / delta + 4
            }
            h *= 60
            if h < 0 { h += 360 }
        }
        let hInt = Int(h.rounded()) % 360
        let sInt = Int((s * 100).rounded())
        let lInt = Int((l * 100).rounded())
        if alpha < 0.999 {
            return String(format: "hsla(%d, %d%%, %d%%, %.2f)", hInt, sInt, lInt, alpha)
        }
        return "hsl(\(hInt), \(sInt)%, \(lInt)%)"
    }

    public var swiftUILiteral: String {
        if alpha < 0.999 {
            return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f, opacity: %.2f)", red, green, blue, alpha)
        }
        return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", red, green, blue)
    }

    /// Relative luminance per WCAG 2.1 (sRGB linearized).
    public var relativeLuminance: Double {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(red) + 0.7152 * linearize(green) + 0.0722 * linearize(blue)
    }

    public var contrastAgainstWhite: Double {
        let l = relativeLuminance
        return (1.0 + 0.05) / (l + 0.05)
    }

    public var contrastAgainstBlack: Double {
        let l = relativeLuminance
        return (l + 0.05) / (0.0 + 0.05)
    }

    public func wcagRating(for ratio: Double) -> String {
        if ratio >= 7.0 { return "AAA" }
        if ratio >= 4.5 { return "AA" }
        if ratio >= 3.0 { return "AA+" }
        return "Fail"
    }

    public var preferredForeground: Color {
        if contrastAgainstWhite >= 3.5 && contrastAgainstWhite >= contrastAgainstBlack - 0.5 {
            return .white
        }
        return contrastAgainstWhite >= contrastAgainstBlack ? .white : .black
    }

    // MARK: Parsers

    static func parseHex(_ input: String) -> ParsedColor? {
        var hex = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard [3, 4, 6, 8].contains(hex.count),
              hex.allSatisfy({ $0.isHexDigit })
        else { return nil }

        let expanded: String
        if hex.count == 3 || hex.count == 4 {
            expanded = hex.map { "\($0)\($0)" }.joined()
        } else {
            expanded = hex
        }

        guard let value = UInt64(expanded, radix: 16) else { return nil }
        if expanded.count == 6 {
            return ParsedColor(
                red: Double((value >> 16) & 0xFF) / 255.0,
                green: Double((value >> 8) & 0xFF) / 255.0,
                blue: Double(value & 0xFF) / 255.0,
                alpha: 1.0
            )
        } else {
            return ParsedColor(
                red: Double((value >> 24) & 0xFF) / 255.0,
                green: Double((value >> 16) & 0xFF) / 255.0,
                blue: Double((value >> 8) & 0xFF) / 255.0,
                alpha: Double(value & 0xFF) / 255.0
            )
        }
    }

    private static func parseRGB(_ input: String) -> ParsedColor? {
        let pattern = #"^(?i)rgba?\(\s*([0-9.]+%?)\s*[,\s]\s*([0-9.]+%?)\s*[,\s]\s*([0-9.]+%?)\s*(?:[,/]\s*([0-9.]+%?)\s*)?\)$"#
        guard let groups = matchGroups(pattern: pattern, in: input), groups.count >= 3 else { return nil }

        func parseChannel(_ raw: String) -> Double? {
            if raw.hasSuffix("%") {
                guard let v = Double(raw.dropLast()) else { return nil }
                return v / 100.0
            }
            guard let v = Double(raw) else { return nil }
            return v / 255.0
        }

        guard let r = parseChannel(groups[0]),
              let g = parseChannel(groups[1]),
              let b = parseChannel(groups[2])
        else { return nil }

        let a: Double
        if groups.count >= 4, let rawA = groups[3].isEmpty ? nil : groups[3] {
            guard let parsed = parseAlpha(rawA) else { return nil }
            a = parsed
        } else {
            a = 1.0
        }
        return ParsedColor(red: r, green: g, blue: b, alpha: a)
    }

    private static func parseHSL(_ input: String) -> ParsedColor? {
        let pattern = #"^(?i)hsla?\(\s*([0-9.]+)(?:deg)?\s*[,\s]\s*([0-9.]+)%?\s*[,\s]\s*([0-9.]+)%?\s*(?:[,/]\s*([0-9.]+%?)\s*)?\)$"#
        guard let groups = matchGroups(pattern: pattern, in: input), groups.count >= 3 else { return nil }
        guard let hDeg = Double(groups[0]),
              let sPct = Double(groups[1]),
              let lPct = Double(groups[2])
        else { return nil }

        let a: Double
        if groups.count >= 4, !groups[3].isEmpty {
            guard let parsed = parseAlpha(groups[3]) else { return nil }
            a = parsed
        } else {
            a = 1.0
        }

        let h = ((hDeg.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360) / 360.0
        let s = min(max(sPct / 100.0, 0), 1)
        let l = min(max(lPct / 100.0, 0), 1)

        if s == 0 {
            return ParsedColor(red: l, green: l, blue: l, alpha: a)
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q

        func hue2rgb(_ tRaw: Double) -> Double {
            var t = tRaw
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6.0 { return p + (q - p) * 6 * t }
            if t < 1.0 / 2.0 { return q }
            if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6 }
            return p
        }

        return ParsedColor(
            red: hue2rgb(h + 1.0 / 3.0),
            green: hue2rgb(h),
            blue: hue2rgb(h - 1.0 / 3.0),
            alpha: a
        )
    }

    private static func parseAlpha(_ raw: String) -> Double? {
        if raw.hasSuffix("%") {
            guard let v = Double(raw.dropLast()) else { return nil }
            return min(max(v / 100.0, 0), 1)
        }
        guard let v = Double(raw) else { return nil }
        return min(max(v, 0), 1)
    }

    private static func matchGroups(pattern: String, in input: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: input, range: NSRange(input.startIndex..., in: input))
        else { return nil }

        var result: [String] = []
        for idx in 1..<match.numberOfRanges {
            let range = match.range(at: idx)
            if range.location != NSNotFound, let swiftRange = Range(range, in: input) {
                result.append(String(input[swiftRange]))
            } else {
                result.append("")
            }
        }
        return result
    }
}

// MARK: - QR Code Generator

public enum QRCodeGenerator {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    public static func image(from string: String, scale: CGFloat = 6) -> NSImage? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator")
        else { return nil }

        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")

        guard let ciImage = filter.outputImage else { return nil }
        let clampedScale = max(1, scale)
        let transformed = ciImage.transformed(by: CGAffineTransform(scaleX: clampedScale, y: clampedScale))
        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else { return nil }

        let targetSize = NSSize(width: cgImage.width, height: cgImage.height)
        let image = NSImage(size: targetSize)
        image.lockFocus()
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.interpolationQuality = .none
            ctx.draw(cgImage, in: CGRect(origin: .zero, size: targetSize))
        }
        image.unlockFocus()
        return image
    }
}

// MARK: - Transparency Checkered Background

public struct CheckeredBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    public var cellSize: CGFloat

    public init(cellSize: CGFloat = 8) {
        self.cellSize = cellSize
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let base = isDark ? Color(white: 0.14) : Color(white: 0.97)
        let tile = isDark ? Color(white: 0.21) : Color(white: 0.88)

        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            let rows = Int(ceil(size.height / cellSize))
            let cols = Int(ceil(size.width / cellSize))
            var path = Path()
            for row in 0..<rows {
                for col in 0..<cols where (row + col) % 2 == 0 {
                    path.addRect(CGRect(
                        x: CGFloat(col) * cellSize,
                        y: CGFloat(row) * cellSize,
                        width: cellSize,
                        height: cellSize
                    ))
                }
            }
            context.fill(path, with: .color(tile))
        }
    }
}

// MARK: - Compact Relative Timestamp Formatter

public enum RelativeTimeFormatter {
    private static let monthDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    public static func compact(from date: Date, now: Date = .now) -> String {
        let elapsed = Int(now.timeIntervalSince(date))
        if elapsed < 10 { return "now" }
        if elapsed < 60 { return "\(elapsed)s" }
        let minutes = elapsed / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        let days = hours / 24
        if days < 7 { return "\(days)d" }
        return monthDayFormatter.string(from: date)
    }
}
