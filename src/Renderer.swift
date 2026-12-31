import AppKit
import CoreText
import ImageIO

// All coordinates here are in the physical landscape panel's 960 × 360 space.
enum PanelPage { case dashboard, hardware, power }

// Themes are selectable and persistent; each theme still follows the system's
// light/dark appearance. `tech` is the original built-in look, `sketch` is the
// hand-drawn Van Gogh starry-sky theme, `nebula`, `rog`, `pulse`, `silver` and `eye` are ROG
// animated themes sharing the hand-drawn UI with different bundled GIF backdrops.
enum PanelTheme: String, CaseIterable { case tech = "tech", sketch = "sketch", nebula = "nebula", rog = "rog", pulse = "pulse", silver = "silver", eye = "eye" }

extension PanelTheme {
    var isHandDrawn: Bool { self == .sketch || self == .nebula || self == .rog || self == .pulse || self == .silver || self == .eye }
    var animatedGIFName: String? {
        switch self {
        case .nebula: return "vk03-animated-bg"
        case .rog: return "vk03-rog-bg"
        case .pulse: return "vk03-rog-pulse"
        case .silver: return "vk03-rog-silver"
        case .eye: return "vk03-rog-eye"
        default: return nil
        }
    }
}
enum PanelAppearance: String, CaseIterable { case auto = "auto", light = "light", dark = "dark" }

enum PanelLayout {
    // Dashboard — media and metrics
    static let media = CGRect(x: 22, y: 140, width: 214, height: 100)
    static let cpuCard = CGRect(x: 248, y: 20, width: 266, height: 212)
    static let memoryCard = CGRect(x: 532, y: 20, width: 194, height: 212)
    static let gpuCard = CGRect(x: 744, y: 20, width: 194, height: 212)
    static let hardwareButton = CGRect(x: 862, y: 12, width: 76, height: 34)
    // Dashboard — bottom control rail
    static let mute = CGRect(x: 22, y: 250, width: 86, height: 90)
    static let quieter = CGRect(x: 108, y: 250, width: 84, height: 90)
    static let volume = CGRect(x: 192, y: 250, width: 160, height: 90)
    static let louder = CGRect(x: 352, y: 250, width: 100, height: 90)
    static let previous = CGRect(x: 468, y: 250, width: 78, height: 90)
    static let play = CGRect(x: 546, y: 250, width: 92, height: 90)
    static let next = CGRect(x: 638, y: 250, width: 78, height: 90)
    static let lock = CGRect(x: 732, y: 250, width: 102, height: 90)
    static let power = CGRect(x: 850, y: 250, width: 88, height: 90)
    static let slider = CGRect(x: 204, y: 288, width: 140, height: 10)
    // Secondary pages
    static let back = CGRect(x: 22, y: 12, width: 104, height: 36)
    static let sleep = CGRect(x: 22, y: 108, width: 216, height: 168)
    static let restart = CGRect(x: 250, y: 108, width: 216, height: 168)
    static let shutdown = CGRect(x: 478, y: 108, width: 216, height: 168)
    static let cancel = CGRect(x: 706, y: 108, width: 232, height: 168)
}

final class PanelRenderer {
    var darkMode = false
    var theme: PanelTheme = .tech
    var system = SystemSnapshot()
    var page: PanelPage = .dashboard
    var lockProgress = 0.0
    var holdProgress = 0.0
    var holdRect: CGRect?
    var pressedRect: CGRect?
    var version = "1.3.4"
    // Optional override for deterministic frame capture in --demo mode.
    var animationTime: Date?
    private var symbols = [String: CGImage]()
    private var backgrounds: [Bool: CGImage] = [:]
    private var gifCache: [PanelTheme: ([(CGImage, Double)], Double)] = [:]
    private lazy var sketchFontRegular: CGFont? = {
        for name in ["MarkerFelt-Thin", "ChalkboardSE-Regular", "ComicSansMS", "ArialRoundMT-Bold"] {
            if let font = CGFont(name as CFString) { return font }
        }
        return nil
    }()
    private func background(_ dark: Bool) -> CGImage? {
        if let cached = self.backgrounds[dark] { return cached }
        let name = dark ? "vk03-dark-bg-960" : "vk03-light-bg-960"
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        self.backgrounds[dark] = img
        return img
    }
    // Decode each bundled animated GIF once and keep its frames in memory.
    private func animatedBackground(for theme: PanelTheme) -> ([(CGImage, Double)], Double)? {
        if let cached = self.gifCache[theme] { return cached }
        guard let name = theme.animatedGIFName,
              let url = Bundle.main.url(forResource: name, withExtension: "gif"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var frames: [(CGImage, Double)] = []
        var total = 0.0
        for index in 0..<CGImageSourceGetCount(source) {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            var delay = (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.07
            if delay <= 0 || delay > 1 { delay = 0.07 }
            frames.append((image, delay))
            total += delay
        }
        guard !frames.isEmpty, total > 0 else { return nil }
        let result = (frames, total)
        self.gifCache[theme] = result
        return result
    }
    private func animatedFrame(at date: Date, for theme: PanelTheme) -> CGImage? {
        guard let (frames, duration) = self.animatedBackground(for: theme) else { return nil }
        let elapsed = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: duration)
        var acc = 0.0
        for (image, delay) in frames {
            acc += delay
            if elapsed < acc { return image }
        }
        return frames.last?.0
    }
    private var cpuHistory = [Double]()
    private var gpuHistory = [Double]()
    private var memoryHistory = [Double]()
    private let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
    private let seconds: DateFormatter = { let f = DateFormatter(); f.dateFormat = "ss"; return f }()
    private let date: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M月d日 EEEE"; return f }()

    func render(_ data: Metrics, rotation: Int) -> (CGImage, [UInt8]) {
        if let value = data.cpu { self.cpuHistory.append(value); if self.cpuHistory.count > 48 { self.cpuHistory.removeFirst() } }
        if let value = data.gpu { self.gpuHistory.append(value); if self.gpuHistory.count > 48 { self.gpuHistory.removeFirst() } }
        if let used = data.memoryUsed, let total = data.memoryTotal, total > 0 {
            self.memoryHistory.append(used / total); if self.memoryHistory.count > 48 { self.memoryHistory.removeFirst() }
        }
        let landscape = rotation == 90 || rotation == 270
        let width = landscape ? 960 : 360, height = landscape ? 360 : 960
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
        context.translateBy(x: 0, y: CGFloat(height)); context.scaleBy(x: 1, y: -1)
        if !landscape { context.translateBy(x: 360, y: 0); context.rotate(by: .pi / 2) }
        self.draw(data, in: context)
        let image = context.makeImage()!
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        var bgr = [UInt8](repeating: 0, count: 360 * 960 * 3)
        for y in 0..<960 { for x in 0..<360 {
            let sx: Int, sy: Int
            switch rotation {
            case 90: sx = y; sy = 359 - x
            case 180: sx = 359 - x; sy = 959 - y
            case 270: sx = 959 - y; sy = x
            default: sx = x; sy = y
            }
            let s = (sy * width + sx) * 4, d = (y * 360 + x) * 3
            bgr[d] = pixels[s + 2]; bgr[d + 1] = pixels[s + 1]; bgr[d + 2] = pixels[s]
        } }
        return (image, bgr)
    }

    private struct Palette {
        let dark: Bool
        let theme: PanelTheme
        let ink: CGColor, secondary: CGColor, muted: CGColor
        let accent: CGColor, cyan: CGColor, purple: CGColor, orange: CGColor
        let card: CGColor, cardStroke: CGColor, track: CGColor, divider: CGColor
        let backdrop: [CGColor]

        init(dark: Bool, theme: PanelTheme) {
            func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
                NSColor(srgbRed: r, green: g, blue: b, alpha: a).cgColor
            }
            self.dark = dark
            self.theme = theme
            if theme.isHandDrawn {
                // Both day and night modes keep the backdrop transparent: the
                // animated/painted sky shows through, leaving only outlines,
                // icons and readouts. Light cream ink stays legible over it.
                if dark {
                    ink = c(0.99, 0.96, 0.87); secondary = c(0.86, 0.88, 0.83); muted = c(0.66, 0.70, 0.68)
                    accent = c(1.0, 0.84, 0.38); cyan = c(0.54, 0.89, 0.91); purple = c(0.84, 0.72, 0.97); orange = c(1.0, 0.70, 0.40)
                    card = c(0.06, 0.10, 0.20, 0.04); cardStroke = c(1, 0.90, 0.68, 0.36)
                    track = c(1, 1, 1, 0.11); divider = c(1, 1, 1, 0.10)
                    backdrop = [c(0.02, 0.04, 0.10), c(0.05, 0.09, 0.18), c(0.02, 0.05, 0.12)]
                } else {
                    ink = c(1.0, 0.98, 0.93); secondary = c(0.91, 0.92, 0.88); muted = c(0.74, 0.78, 0.76)
                    accent = c(1.0, 0.87, 0.46); cyan = c(0.62, 0.92, 0.94); purple = c(0.86, 0.76, 0.98); orange = c(1.0, 0.73, 0.44)
                    card = c(1, 0.98, 0.92, 0.16); cardStroke = c(1, 0.96, 0.88, 0.50)
                    track = c(1, 1, 1, 0.13); divider = c(1, 1, 1, 0.11)
                    backdrop = [c(0.80, 0.87, 0.94), c(0.90, 0.92, 0.94), c(0.82, 0.88, 0.92)]
                }
            } else {
                // Original built-in tech theme (restored), follows system light/dark.
                if dark {
                    ink = c(0.97, 0.98, 1.0); secondary = c(0.62, 0.70, 0.82); muted = c(0.40, 0.48, 0.60)
                    accent = c(0.35, 0.72, 1.0); cyan = c(0.24, 0.88, 0.83); purple = c(0.73, 0.60, 1.0); orange = c(1.0, 0.63, 0.35)
                    card = c(0.075, 0.105, 0.165, 0.88); cardStroke = c(1, 1, 1, 0.10)
                    track = c(1, 1, 1, 0.09); divider = c(1, 1, 1, 0.08)
                    backdrop = [c(0.018, 0.030, 0.060), c(0.045, 0.072, 0.125), c(0.022, 0.038, 0.072)]
                } else {
                    ink = c(0.09, 0.13, 0.21); secondary = c(0.34, 0.41, 0.52); muted = c(0.50, 0.56, 0.65)
                    accent = c(0.03, 0.42, 0.90); cyan = c(0.01, 0.55, 0.57); purple = c(0.47, 0.32, 0.86); orange = c(0.86, 0.42, 0.13)
                    card = c(1, 1, 1, 0.74); cardStroke = c(1, 1, 1, 0.92)
                    track = c(0.25, 0.34, 0.48, 0.11); divider = c(0.25, 0.34, 0.48, 0.10)
                    backdrop = [c(0.76, 0.83, 0.92), c(0.88, 0.91, 0.96), c(0.78, 0.85, 0.91)]
                }
            }
        }
    }

    private func draw(_ data: Metrics, in c: CGContext) {
        let p = Palette(dark: self.darkMode, theme: self.theme)
        let sketch = self.theme.isHandDrawn
        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
            NSColor(srgbRed: r, green: g, blue: b, alpha: a).cgColor
        }
        func round(_ rect: CGRect, _ radius: CGFloat, _ fill: CGColor) {
            c.setFillColor(fill); c.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)); c.fillPath()
        }
        func card(_ rect: CGRect, _ radius: CGFloat = 24, _ tint: CGColor? = nil) {
            let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            if sketch {
                // Cardboard tag: soft drop shadow, warm paper fill, hand-drawn double outline.
                c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: 4), blur: 10,
                    color: color(0.05, 0.04, 0.02, self.darkMode ? 0.18 : 0.14))
                c.setFillColor(p.card); c.addPath(path); c.fillPath(); c.restoreGState()
                c.setStrokeColor(tint?.copy(alpha: self.darkMode ? 0.55 : 0.55) ?? p.cardStroke)
                c.setLineWidth(2); c.setLineJoin(.round); c.addPath(path); c.strokePath()
                let inner = rect.insetBy(dx: 4, dy: 4)
                c.setStrokeColor(tint?.copy(alpha: self.darkMode ? 0.22 : 0.22) ?? p.cardStroke.copy(alpha: 0.55)!)
                c.setLineWidth(1)
                c.addPath(CGPath(roundedRect: inner, cornerWidth: radius - 3, cornerHeight: radius - 3, transform: nil)); c.strokePath()
                c.saveGState(); c.addPath(path); c.clip()
                let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                    colors: [color(1, 1, 1, self.darkMode ? 0.02 : 0.10), color(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
                c.drawLinearGradient(g, start: rect.origin, end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
                c.restoreGState()
            } else {
                // Original tech theme glass card.
                c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: 4), blur: 16,
                    color: color(0, 0, 0, self.darkMode ? 0.32 : 0.07))
                c.setFillColor(p.card); c.addPath(path); c.fillPath(); c.restoreGState()
                c.setStrokeColor(tint?.copy(alpha: self.darkMode ? 0.28 : 0.18) ?? p.cardStroke)
                c.setLineWidth(1); c.addPath(path); c.strokePath()
                c.saveGState(); c.addPath(path); c.clip()
                let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                    colors: [color(1, 1, 1, self.darkMode ? 0.05 : 0.32), color(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
                c.drawLinearGradient(g, start: rect.origin, end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
                c.restoreGState()
            }
        }
        // Interactive buttons use a lighter fill and softer outlines than data
        // cards so the illustrated/animated backdrop shows through.
        func button(_ rect: CGRect, _ radius: CGFloat = 26, _ tint: CGColor? = nil) {
            let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            if sketch {
                c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: 2), blur: 6,
                    color: color(0.05, 0.04, 0.02, self.darkMode ? 0.08 : 0.08))
                c.setFillColor(p.card.copy(alpha: self.darkMode ? 0.08 : 0.18)!)
                c.addPath(path); c.fillPath(); c.restoreGState()
                c.setStrokeColor(tint?.copy(alpha: self.darkMode ? 0.32 : 0.36) ??
                    p.cardStroke.copy(alpha: self.darkMode ? 0.55 : 0.66)!)
                c.setLineWidth(1.5); c.setLineJoin(.round); c.addPath(path); c.strokePath()
                let inner = rect.insetBy(dx: 4, dy: 4)
                c.setStrokeColor(tint?.copy(alpha: self.darkMode ? 0.12 : 0.12) ??
                    p.cardStroke.copy(alpha: 0.5)!)
                c.setLineWidth(0.8)
                c.addPath(CGPath(roundedRect: inner, cornerWidth: radius - 3, cornerHeight: radius - 3, transform: nil)); c.strokePath()
                c.saveGState(); c.addPath(path); c.clip()
                let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                    colors: [color(1, 1, 1, self.darkMode ? 0.01 : 0.06), color(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
                c.drawLinearGradient(g, start: rect.origin, end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
                c.restoreGState()
            } else {
                c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: 2), blur: 10,
                    color: color(0, 0, 0, self.darkMode ? 0.16 : 0.04))
                c.setFillColor(p.card.copy(alpha: self.darkMode ? 0.52 : 0.45)!)
                c.addPath(path); c.fillPath(); c.restoreGState()
                c.setStrokeColor(tint?.copy(alpha: self.darkMode ? 0.22 : 0.14) ?? p.cardStroke.copy(alpha: 0.7)!)
                c.setLineWidth(1); c.addPath(path); c.strokePath()
            }
        }
        func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ tint: CGColor? = nil,
                  _ weight: NSFont.Weight = .regular, _ mono: Bool = false, _ maxWidth: CGFloat = 1000) {
            let font = mono ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(cgColor: tint ?? p.ink)!]
            var line = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attrs))
            if CTLineGetTypographicBounds(line, nil, nil, nil) > Double(maxWidth) {
                let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attrs))
                line = CTLineCreateTruncatedLine(line, Double(maxWidth), .end, ellipsis) ?? line
            }
            c.saveGState()
            if sketch { c.setShadow(offset: .zero, blur: 3, color: color(0, 0, 0, self.darkMode ? 0.55 : 0.45)) }
            c.translateBy(x: x, y: y + font.ascender); c.scaleBy(x: 1, y: -1)
            c.textMatrix = .identity; c.textPosition = .zero; CTLineDraw(line, c); c.restoreGState()
        }
        func image(_ image: CGImage, _ rect: CGRect) {
            c.saveGState(); c.translateBy(x: rect.minX, y: rect.maxY); c.scaleBy(x: 1, y: -1)
            c.draw(image, in: CGRect(origin: .zero, size: rect.size)); c.restoreGState()
        }
        func symbol(_ name: String, _ center: CGPoint, _ size: CGFloat, _ tint: CGColor) {
            let key = "\(name)-\(size)"
            var cached = self.symbols[key]
            if cached == nil, let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size, weight: .medium)),
                let raw = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                self.symbols[key] = raw; cached = raw
            }
            guard let raw = cached else { return }
            let ratio = CGFloat(raw.width) / CGFloat(raw.height)
            let w = ratio > 1 ? size : size * ratio, h = ratio > 1 ? size / ratio : size
            c.saveGState(); c.translateBy(x: center.x - w / 2, y: center.y + h / 2); c.scaleBy(x: 1, y: -1)
            c.clip(to: CGRect(x: 0, y: 0, width: w, height: h), mask: raw)
            c.setFillColor(tint); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.restoreGState()
        }
        func capsule(_ name: String, _ center: CGPoint, _ size: CGFloat, _ tint: CGColor) {
            let box = CGRect(x: center.x - 17, y: center.y - 17, width: 34, height: 34)
            round(box, 11, tint.copy(alpha: sketch ? (self.darkMode ? 0.06 : 0.11) : (self.darkMode ? 0.20 : 0.13))!)
            c.setStrokeColor(tint.copy(alpha: sketch ? 0.32 : (self.darkMode ? 0.30 : 0.20))!); c.setLineWidth(1)
            c.addPath(CGPath(roundedRect: box, cornerWidth: 11, cornerHeight: 11, transform: nil)); c.strokePath()
            symbol(name, center, size, tint)
        }
        func bar(_ fraction: Double, _ rect: CGRect, _ tint: CGColor) {
            round(rect, rect.height / 2, p.track)
            var filled = rect; filled.size.width *= min(1, max(0, fraction))
            if filled.width > 0 { round(filled, rect.height / 2, tint) }
        }
        func sparkline(_ values: [Double], _ rect: CGRect, _ tint: CGColor) {
            guard values.count > 1 else { return }
            let step = rect.width / CGFloat(values.count - 1)
            let path = CGMutablePath()
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: rect.minX + CGFloat(index) * step,
                                    y: rect.maxY - CGFloat(min(1, max(0, value))) * rect.height)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            c.saveGState(); c.setStrokeColor(tint.copy(alpha: self.darkMode ? 0.85 : 0.9)!)
            c.setLineWidth(2); c.setLineJoin(.round); c.setLineCap(.round); c.addPath(path); c.strokePath()
            let fill = path
            fill.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY)); fill.addLine(to: CGPoint(x: rect.minX, y: rect.maxY)); fill.closeSubpath()
            c.addPath(fill); c.clip()
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: [tint.copy(alpha: self.darkMode ? 0.28 : 0.20)!, tint.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(gradient, start: rect.origin, end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
            c.restoreGState()
        }
        func pressed(_ rect: CGRect, _ tint: CGColor) {
            round(rect.insetBy(dx: 5, dy: 5), 22, tint.copy(alpha: sketch ? (self.darkMode ? 0.08 : 0.11) : (self.darkMode ? 0.14 : 0.10))!)
        }

        if self.theme.animatedGIFName != nil, let frame = self.animatedFrame(at: self.animationTime ?? Date(), for: self.theme) {
            // Animated starry light-flow backdrop under the hand-drawn UI:
            // aspect-fill the GIF onto 960x360 (no distortion), with a veil
            // tuned to the hand-drawn palette for legibility.
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: p.backdrop as CFArray,
                locations: [0, 0.5, 1])!
            c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 960, y: 360), options: [])
            c.saveGState(); c.translateBy(x: 0, y: 360); c.scaleBy(x: 1, y: -1)
            let scale = max(960 / CGFloat(frame.width), 360 / CGFloat(frame.height))
            let w = CGFloat(frame.width) * scale, h = CGFloat(frame.height) * scale
            c.draw(frame, in: CGRect(x: (960 - w) / 2, y: (360 - h) / 2, width: w, height: h))
            c.restoreGState()
            if self.darkMode {
                let veil = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                    colors: [color(0.02, 0.04, 0.10, 0), color(0.02, 0.04, 0.10, 0.18)] as CFArray, locations: [0, 1])!
                c.drawLinearGradient(veil, start: CGPoint(x: 0, y: 140), end: CGPoint(x: 0, y: 360), options: [])
            } else {
                c.setFillColor(color(1, 0.98, 0.94, 0.20))
                c.fill(CGRect(x: 0, y: 0, width: 960, height: 360))
            }
        } else if sketch {
            // Hand-drawn Van Gogh sky (dark/light variant follows appearance),
            // with a gentle veil so the readouts stay legible over the brushwork.
            if let bg = self.background(self.darkMode) {
                c.saveGState(); c.translateBy(x: 0, y: 360); c.scaleBy(x: 1, y: -1)
                c.draw(bg, in: CGRect(x: 0, y: 0, width: 960, height: 360)); c.restoreGState()
            } else {
                let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: p.backdrop as CFArray,
                    locations: [0, 0.5, 1])!
                c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 960, y: 360), options: [])
            }
            let veil = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: [color(0, 0, 0, 0), color(0, 0, 0, self.darkMode ? 0.16 : 0.03)] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(veil, start: CGPoint(x: 0, y: 250), end: CGPoint(x: 0, y: 360), options: [])
        } else {
            // Original tech theme: deep-space gradient, soft light pools, faint scan grid.
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: p.backdrop as CFArray,
                locations: [0, 0.5, 1])!
            c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 960, y: 360), options: [])
            for (center, tint) in [(CGPoint(x: 250, y: -40), p.accent), (CGPoint(x: 880, y: 400), p.cyan)] {
                let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                    colors: [tint.copy(alpha: self.darkMode ? 0.16 : 0.10)!, tint.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
                c.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: 440, options: [])
            }
            c.setStrokeColor(color(1, 1, 1, self.darkMode ? 0.022 : 0.06)); c.setLineWidth(1)
            for y in stride(from: 60, to: 360, by: 60) {
                c.move(to: CGPoint(x: 0, y: CGFloat(y))); c.addLine(to: CGPoint(x: 960, y: CGFloat(y))); c.strokePath()
            }
        }

        let temperature = data.temperature.map { String(format: "%.0f°", $0) } ?? "—"
        let frequency = data.frequency.map { String(format: "%.2f", $0) } ?? "—"
        let cpu = data.cpu.map { String(format: "%.0f%%", $0 * 100) } ?? "—"
        let gpu = data.gpu.map { String(format: "%.0f%%", $0 * 100) } ?? "—"
        let used = data.memoryUsed.map { String(format: "%.1f", $0) } ?? "—"
        let capacity = data.memoryTotal.map { String(format: "%.0f", $0) } ?? "—"
        let memoryFraction = (data.memoryUsed ?? 0) / max(1, data.memoryTotal ?? 1)
        let connected = data.hasStats

        switch self.page {
        case .dashboard: self.drawDashboard(data, c: c, p: p, helpers: (round, card, button, text, image, symbol, capsule, bar, sparkline, pressed),
            values: (temperature, frequency, cpu, gpu, used, capacity, memoryFraction, connected))
        case .hardware: self.drawHardware(data, c: c, p: p, helpers: (round, card, button, text, symbol, capsule, bar, sparkline, pressed),
            values: (cpu, gpu, used, capacity, memoryFraction))
        case .power: self.drawPower(c: c, p: p, helpers: (round, card, button, text, symbol, capsule, bar, sparkline, pressed))
        }
    }

    // MARK: - Dashboard

    private typealias DashboardHelpers = (round: (CGRect, CGFloat, CGColor) -> Void,
                                         card: (CGRect, CGFloat, CGColor?) -> Void,
                                         button: (CGRect, CGFloat, CGColor?) -> Void,
                                         text: (String, CGFloat, CGFloat, CGFloat, CGColor?, NSFont.Weight, Bool, CGFloat) -> Void,
                                         image: (CGImage, CGRect) -> Void,
                                         symbol: (String, CGPoint, CGFloat, CGColor) -> Void,
                                         capsule: (String, CGPoint, CGFloat, CGColor) -> Void,
                                         bar: (Double, CGRect, CGColor) -> Void,
                                         sparkline: ([Double], CGRect, CGColor) -> Void,
                                         pressed: (CGRect, CGColor) -> Void)

    private func drawDashboard(_ data: Metrics, c: CGContext, p: Palette, helpers: DashboardHelpers,
                               values: (String, String, String, String, String, String, Double, Bool)) {
        let h = helpers
        func round(_ rect: CGRect, _ radius: CGFloat, _ fill: CGColor) { h.round(rect, radius, fill) }
        func card(_ rect: CGRect, _ radius: CGFloat = 24, _ tint: CGColor? = nil) { h.card(rect, radius, tint) }
        func button(_ rect: CGRect, _ radius: CGFloat = 26, _ tint: CGColor? = nil) { h.button(rect, radius, tint) }
        func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ tint: CGColor? = nil,
                  _ weight: NSFont.Weight = .regular, _ mono: Bool = false, _ maxWidth: CGFloat = 1000) {
            h.text(value, x, y, size, tint, weight, mono, maxWidth)
        }
        func image(_ img: CGImage, _ rect: CGRect) { h.image(img, rect) }
        func symbol(_ name: String, _ center: CGPoint, _ size: CGFloat, _ tint: CGColor) { h.symbol(name, center, size, tint) }
        func capsule(_ name: String, _ center: CGPoint, _ size: CGFloat, _ tint: CGColor) { h.capsule(name, center, size, tint) }
        func bar(_ fraction: Double, _ rect: CGRect, _ tint: CGColor) { h.bar(fraction, rect, tint) }
        func sparkline(_ values: [Double], _ rect: CGRect, _ tint: CGColor) { h.sparkline(values, rect, tint) }
        func pressed(_ rect: CGRect, _ tint: CGColor) { h.pressed(rect, tint) }
        let (temperature, frequency, cpu, gpu, used, capacity, memoryFraction, connected) = values

        capsule("desktopcomputer", CGPoint(x: 38, y: 29), 15, p.secondary)
        text("VK03", 56, 20, 13, p.ink, .bold)
        round(CGRect(x: 108, y: 24, width: 6, height: 6), 3, connected ? p.cyan : p.orange)
        text(connected ? "实时" : "等待数据", 121, 19, 11, p.secondary)
        text("v" + self.version, 168, 20, 10, p.muted, .medium, true)

        text(self.time.string(from: data.date), 22, 48, 58, p.ink, .light, true)
        text(self.seconds.string(from: data.date), 201, 84, 16, p.secondary, .regular, true)
        text(self.date.string(from: data.date), 26, 120, 13, p.secondary)

        // Now playing — Audirvana Studio direct feed, with a Now Playing fallback
        card(PanelLayout.media, 22, p.accent)
        let art = CGRect(x: 32, y: 152, width: 64, height: 64)
        c.saveGState(); c.addPath(CGPath(roundedRect: art, cornerWidth: 13, cornerHeight: 13, transform: nil)); c.clip()
        if let artwork = self.system.artwork { image(artwork, art) }
        else { round(art, 13, p.accent.copy(alpha: 0.16)!); symbol("music.note", CGPoint(x: 64, y: 184), 28, p.accent) }
        c.restoreGState()
        let media = self.system
        func clock(_ seconds: Double) -> String {
            let value = Int(max(0, seconds))
            return String(format: "%d:%02d", value / 60, value % 60)
        }
        symbol(media.playing ? "play.fill" : "pause.fill", CGPoint(x: 108, y: 150), 8, p.accent)
        text(media.source.isEmpty ? "暂无播放" : media.source, 118, 146, 9, p.accent, .medium, false, 112)
        text(media.title.isEmpty ? "未在播放" : media.title, 104, 162, 13, p.ink, .semibold, false, 122)
        text(media.artist.isEmpty ? "—" : media.artist, 104, 182, 10, p.secondary, .regular, false, 122)
        text(media.album.isEmpty ? "Audirvana Studio" : media.album, 104, 197, 9, p.muted, .regular, false, 122)
        bar(media.duration > 0 ? media.elapsed / media.duration : 0,
            CGRect(x: 104, y: 216, width: 122, height: 3), p.accent)
        text(media.duration > 0 ? clock(media.elapsed) + " / " + clock(media.duration) : "--:--",
             104, 224, 9, p.muted, .medium, true, 122)

        // CPU
        card(PanelLayout.cpuCard, 24, p.accent)
        capsule("cpu", CGPoint(x: 273, y: 44), 16, p.accent)
        text("CPU", 294, 34, 12, p.ink, .semibold)
        text("›", 490, 30, 17, p.muted, .light)
        text(connected ? data.cpuModel : "等待 Stats", 268, 62, 17, p.ink, .semibold, false, 224)
        if let cores = data.physicalCores, let threads = data.logicalCores {
            text("\(cores) 核 · \(threads) 线程", 269, 88, 11, p.secondary)
        }
        text(temperature, 267, 103, 48, p.ink, .light, true)
        text(frequency, 405, 118, 23, p.accent, .medium, true)
        text("GHz", 452, 149, 11, p.secondary)
        sparkline(self.cpuHistory, CGRect(x: 269, y: 160, width: 224, height: 24), p.accent)
        text("负载", 269, 194, 11, p.secondary)
        text(cpu, 458, 193, 13, p.ink, .medium, true)
        bar(data.cpu ?? 0, CGRect(x: 306, y: 199, width: 140, height: 5), p.accent)

        // Memory
        card(PanelLayout.memoryCard, 24, p.purple)
        capsule("memorychip", CGPoint(x: 557, y: 44), 15, p.purple)
        text("内存", 578, 34, 12, p.ink, .semibold)
        text("›", 700, 30, 17, p.muted, .light)
        text(capacity, 552, 63, 42, p.ink, .light, true)
        text("GB", 618, 88, 14, p.secondary)
        text(data.memoryModules, 555, 117, 12, p.secondary, .medium, false, 150)
        text(data.memorySpeed, 555, 139, 12, p.secondary)
        sparkline(self.memoryHistory, CGRect(x: 555, y: 158, width: 148, height: 22), p.purple)
        text("已用 \(used) GB", 555, 190, 12, p.ink, .medium)
        bar(memoryFraction, CGRect(x: 555, y: 212, width: 148, height: 5), p.purple)

        // GPU
        card(PanelLayout.gpuCard, 24, p.cyan)
        capsule("display", CGPoint(x: 769, y: 44), 15, p.cyan)
        text("GPU", 790, 34, 12, p.ink, .semibold)
        text("›", 912, 30, 17, p.muted, .light)
        let model = data.gpuModel
            .replacingOccurrences(of: "NVIDIA ", with: "")
            .replacingOccurrences(of: "AMD Radeon Pro ", with: "")
            .replacingOccurrences(of: "GeForce ", with: "")
        text(connected ? "显卡" : "等待 Stats", 767, 66, 11, p.secondary)
        text(model.isEmpty ? "—" : model, 765, 86, 18, p.ink, .semibold, false, 154)
        text(gpu, 764, 118, 36, p.ink, .light, true)
        if let temperatureGPU = data.gpuTemperature {
            text(String(format: "%.0f°C", temperatureGPU), 850, 140, 12, p.orange, .medium, true)
        }
        sparkline(self.gpuHistory, CGRect(x: 767, y: 162, width: 148, height: 22), p.cyan)
        text("利用率", 767, 194, 11, p.secondary)
        bar(data.gpu ?? 0, CGRect(x: 767, y: 212, width: 148, height: 5), p.cyan)

        // Bottom rail
        button(CGRect(x: 22, y: 250, width: 430, height: 90), 28)
        button(CGRect(x: 468, y: 250, width: 248, height: 90), 28)
        button(PanelLayout.lock, 26)
        button(PanelLayout.power, 26, p.orange)
        if let pressedRect = self.pressedRect { pressed(pressedRect, p.accent) }
        if self.lockProgress > 0 {
            var progress = PanelLayout.lock; progress.size.width *= CGFloat(min(1, self.lockProgress))
            c.saveGState(); c.addPath(CGPath(roundedRect: PanelLayout.lock, cornerWidth: 26, cornerHeight: 26, transform: nil)); c.clip()
            round(progress, 0, p.accent.copy(alpha: 0.14)!); c.restoreGState()
        }

        symbol(self.system.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
               CGPoint(x: 65, y: 284), 26, self.system.muted ? p.accent : p.ink)
        text(self.system.muted ? "已静音" : "静音", 49, 316, 11, p.secondary)
        round(CGRect(x: 116, y: 260, width: 68, height: 68), 22,
              p.theme.isHandDrawn ? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: self.darkMode ? 0.02 : 0.09).cgColor :
                (self.darkMode ? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.035).cgColor : NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.30).cgColor))
        symbol("minus", CGPoint(x: 150, y: 294), 26, p.ink)
        bar(self.system.muted ? 0 : (self.system.volume ?? 0), PanelLayout.slider, p.accent)
        if let volume = self.system.volume {
            let x = 204 + CGFloat(self.system.muted ? 0 : volume) * 140
            round(CGRect(x: x - 9, y: 284, width: 18, height: 18), 9,
                  self.darkMode ? NSColor(srgbRed: 0.92, green: 0.96, blue: 1, alpha: 1).cgColor : NSColor.white.cgColor)
        }
        text(self.system.volume.map { String(format: "音量 %.0f%%", $0 * 100) } ?? "音量 —", 244, 315, 11, p.secondary, .medium, true)
        round(CGRect(x: 372, y: 260, width: 68, height: 68), 22,
              p.theme.isHandDrawn ? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: self.darkMode ? 0.02 : 0.09).cgColor :
                (self.darkMode ? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.035).cgColor : NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.30).cgColor))
        symbol("plus", CGPoint(x: 406, y: 294), 26, p.ink)
        symbol("backward.end.fill", CGPoint(x: 507, y: 294), 25, p.ink)
        round(CGRect(x: 560, y: 260, width: 68, height: 68), 24, p.accent.copy(alpha: p.theme.isHandDrawn ? (self.darkMode ? 0.07 : 0.14) : (self.darkMode ? 0.14 : 0.08))!)
        symbol(self.system.playing ? "pause.fill" : "play.fill", CGPoint(x: 594, y: 294), 30, p.accent)
        symbol("forward.end.fill", CGPoint(x: 677, y: 294), 25, p.ink)
        symbol("lock.fill", CGPoint(x: 783, y: 280), 25, self.system.canLock ? p.ink : p.secondary)
        text("按住锁屏", 750, 313, 12, self.system.canLock ? p.ink : p.secondary, .medium)
        symbol("power", CGPoint(x: 894, y: 280), 26, p.orange)
        text("电源", 874, 313, 12, p.ink, .medium)
    }

    // MARK: - Hardware information page

    private typealias PageHelpers = (round: (CGRect, CGFloat, CGColor) -> Void,
                                    card: (CGRect, CGFloat, CGColor?) -> Void,
                                    button: (CGRect, CGFloat, CGColor?) -> Void,
                                    text: (String, CGFloat, CGFloat, CGFloat, CGColor?, NSFont.Weight, Bool, CGFloat) -> Void,
                                    symbol: (String, CGPoint, CGFloat, CGColor) -> Void,
                                    capsule: (String, CGPoint, CGFloat, CGColor) -> Void,
                                    bar: (Double, CGRect, CGColor) -> Void,
                                    sparkline: ([Double], CGRect, CGColor) -> Void,
                                    pressed: (CGRect, CGColor) -> Void)

    private func header(_ title: String, p: Palette, helpers: PageHelpers, subtitle: String) {
        let h = helpers
        func round(_ rect: CGRect, _ radius: CGFloat, _ fill: CGColor) { h.round(rect, radius, fill) }
        func card(_ rect: CGRect, _ radius: CGFloat = 24, _ tint: CGColor? = nil) { h.card(rect, radius, tint) }
        func button(_ rect: CGRect, _ radius: CGFloat = 26, _ tint: CGColor? = nil) { h.button(rect, radius, tint) }
        func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ tint: CGColor? = nil,
                  _ weight: NSFont.Weight = .regular, _ mono: Bool = false, _ maxWidth: CGFloat = 1000) {
            h.text(value, x, y, size, tint, weight, mono, maxWidth)
        }
        func symbol(_ name: String, _ center: CGPoint, _ size: CGFloat, _ tint: CGColor) { h.symbol(name, center, size, tint) }
        func pressed(_ rect: CGRect, _ tint: CGColor) { h.pressed(rect, tint) }
        button(PanelLayout.back, 18, p.accent)
        symbol("chevron.left", CGPoint(x: 42, y: 30), 14, p.accent)
        text("返回", 54, 21, 12, p.ink, .medium)
        text(title, 144, 18, 22, p.ink, .bold)
        text(subtitle, 340, 26, 11, p.secondary)
        text("v" + self.version, 862, 22, 10, p.muted, .medium, true)
        if let pressedRect = self.pressedRect, PanelLayout.back.contains(pressedRect.origin) { pressed(PanelLayout.back, p.accent) }
    }

    private func drawHardware(_ data: Metrics, c: CGContext, p: Palette, helpers: PageHelpers,
                              values: (String, String, String, String, Double)) {
        let h = helpers
        func round(_ rect: CGRect, _ radius: CGFloat, _ fill: CGColor) { h.round(rect, radius, fill) }
        func card(_ rect: CGRect, _ radius: CGFloat = 24, _ tint: CGColor? = nil) { h.card(rect, radius, tint) }
        func button(_ rect: CGRect, _ radius: CGFloat = 26, _ tint: CGColor? = nil) { h.button(rect, radius, tint) }
        func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ tint: CGColor? = nil,
                  _ weight: NSFont.Weight = .regular, _ mono: Bool = false, _ maxWidth: CGFloat = 1000) {
            h.text(value, x, y, size, tint, weight, mono, maxWidth)
        }
        func capsule(_ name: String, _ center: CGPoint, _ size: CGFloat, _ tint: CGColor) { h.capsule(name, center, size, tint) }
        func bar(_ fraction: Double, _ rect: CGRect, _ tint: CGColor) { h.bar(fraction, rect, tint) }
        func sparkline(_ values: [Double], _ rect: CGRect, _ tint: CGColor) { h.sparkline(values, rect, tint) }
        let (cpu, gpu, used, capacity, memoryFraction) = values
        self.header("硬件信息", p: p, helpers: helpers, subtitle: "触摸任意区域返回 · 实时读数来自本机用户态采集")

        let columns = [CGRect(x: 22, y: 68, width: 296, height: 258),
                       CGRect(x: 330, y: 68, width: 296, height: 258),
                       CGRect(x: 638, y: 68, width: 300, height: 258)]
        card(columns[0], 24, p.accent)
        card(columns[1], 24, p.purple)
        card(columns[2], 24, p.cyan)
        capsule("cpu", CGPoint(x: 48, y: 94), 16, p.accent)
        text("处理器", 70, 84, 13, p.ink, .semibold)
        capsule("memorychip", CGPoint(x: 356, y: 94), 15, p.purple)
        text("内存", 378, 84, 13, p.ink, .semibold)
        capsule("display", CGPoint(x: 664, y: 94), 15, p.cyan)
        text("图形卡", 686, 84, 13, p.ink, .semibold)

        text(data.cpuModel.isEmpty ? "—" : data.cpuModel, 40, 112, 15, p.ink, .semibold, false, 260)
        text("\(data.physicalCores ?? 0) 核心 · \(data.logicalCores ?? 0) 线程", 40, 136, 11, p.secondary)
        text(data.frequency.map { String(format: "%.2f GHz", $0) } ?? "— GHz", 40, 154, 32, p.accent, .medium, true)
        text("实时频率", 40, 190, 11, p.secondary)
        text("标称 \(String(format: "%.2f", data.nominalGHz ?? 0)) GHz", 170, 190, 11, p.secondary)
        sparkline(self.cpuHistory, CGRect(x: 40, y: 202, width: 258, height: 30), p.accent)
        text("封装温度", 40, 246, 11, p.secondary)
        text(data.temperature.map { String(format: "%.0f °C", $0) } ?? "—", 120, 245, 12, p.ink, .medium, true)
        text("负载 " + cpu, 40, 270, 13, p.ink, .medium)
        bar(data.cpu ?? 0, CGRect(x: 40, y: 300, width: 258, height: 6), p.accent)

        text("\(capacity) GB", 348, 150, 36, p.purple, .light, true)
        text(data.memoryModules + " · " + data.memorySpeed, 348, 190, 12, p.ink, .medium, false, 260)
        sparkline(self.memoryHistory, CGRect(x: 348, y: 202, width: 258, height: 30), p.purple)
        text("已用 \(used) GB", 348, 246, 11, p.secondary)
        text("可用 \(String(format: "%.1f", (data.memoryTotal ?? 0) - (data.memoryUsed ?? 0))) GB", 348, 270, 13, p.ink, .medium)
        bar(memoryFraction, CGRect(x: 348, y: 300, width: 258, height: 6), p.purple)

        text(data.gpuModel.isEmpty ? "—" : data.gpuModel, 656, 112, 15, p.ink, .semibold, false, 264)
        text("\(data.gpuVramTotal.map { String(format: "%.0f", $0) } ?? "16") GB · \(data.gpuMetal.isEmpty ? "Metal 3" : data.gpuMetal) · \(data.gpuDeviceID.isEmpty ? "0x73a2" : data.gpuDeviceID)",
             656, 136, 11, p.secondary, .regular, false, 264)
        text(gpu, 656, 150, 32, p.cyan, .light, true)
        text("利用率", 656, 190, 11, p.secondary)
        sparkline(self.gpuHistory, CGRect(x: 656, y: 202, width: 264, height: 30), p.cyan)
        let gpuDetails = [
            ("核心", data.gpuCoreClock.map { String(format: "%.0f MHz", $0) } ?? "—"),
            ("显存", data.gpuMemoryClock.map { String(format: "%.0f MHz", $0) } ?? "—"),
            ("温度", data.gpuTemperature.map { String(format: "%.0f °C", $0) } ?? "—"),
            ("功耗", data.gpuPower.map { String(format: "%.0f W", $0) } ?? "—"),
        ]
        for (index, item) in gpuDetails.enumerated() {
            let x = 656 + CGFloat(index % 2) * 136, y = 242 + CGFloat(index / 2) * 24
            text(item.0, x, y, 10, p.secondary)
            text(item.1, x + 34, y, 11, p.ink, .medium, true)
        }
        bar(data.gpu ?? 0, CGRect(x: 656, y: 300, width: 264, height: 6), p.cyan)

        let system = [data.osVersion, data.osBuild.isEmpty ? "" : "(" + data.osBuild + ")", data.machineModel, data.bootloader]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        text(system.isEmpty ? "macOS" : system, 22, 338, 11, p.secondary)
    }

    // MARK: - Power page

    private func drawPower(c: CGContext, p: Palette, helpers: PageHelpers) {
        let h = helpers
        func round(_ rect: CGRect, _ radius: CGFloat, _ fill: CGColor) { h.round(rect, radius, fill) }
        func card(_ rect: CGRect, _ radius: CGFloat = 24, _ tint: CGColor? = nil) { h.card(rect, radius, tint) }
        func button(_ rect: CGRect, _ radius: CGFloat = 26, _ tint: CGColor? = nil) { h.button(rect, radius, tint) }
        func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ tint: CGColor? = nil,
                  _ weight: NSFont.Weight = .regular, _ mono: Bool = false, _ maxWidth: CGFloat = 1000) {
            h.text(value, x, y, size, tint, weight, mono, maxWidth)
        }
        func capsule(_ name: String, _ center: CGPoint, _ size: CGFloat, _ tint: CGColor) { h.capsule(name, center, size, tint) }
        func pressed(_ rect: CGRect, _ tint: CGColor) { h.pressed(rect, tint) }
        self.header("电源控制", p: p, helpers: helpers, subtitle: "长按 1.2 秒执行 · 轻触返回主界面")

        let buttons: [(CGRect, String, String, String, CGColor)] = [
            (PanelLayout.sleep, "moon.fill", "睡眠", "SLEEP", p.accent),
            (PanelLayout.restart, "arrow.clockwise", "重启", "RESTART", p.cyan),
            (PanelLayout.shutdown, "power", "关机", "SHUT DOWN", p.orange),
            (PanelLayout.cancel, "xmark", "取消", "CANCEL", p.purple),
        ]
        for (rect, icon, title, subtitle, tint) in buttons {
            button(rect, 26, tint)
            capsule(icon, CGPoint(x: rect.midX, y: rect.minY + 48), 24, tint)
            text(title, rect.midX - 30, rect.minY + 86, 21, p.ink, .semibold)
            text(subtitle, rect.midX - 40, rect.minY + 114, 10, p.secondary, .medium)
            if let hold = self.holdRect, hold == rect {
                let progress = min(1, max(0, self.holdProgress))
                c.saveGState(); c.addPath(CGPath(roundedRect: rect, cornerWidth: 26, cornerHeight: 26, transform: nil)); c.clip()
                var fill = rect; fill.size.width *= CGFloat(progress)
                round(fill, 0, tint.copy(alpha: 0.13)!); c.restoreGState()
                text(String(format: "%.0f%%", progress * 100), rect.midX - 16, rect.maxY - 26, 11, tint, .medium, true)
            }
        }
        if let pressedRect = self.pressedRect, !PanelLayout.back.contains(pressedRect.origin) {
            for (rect, _, _, _, tint) in buttons where rect.contains(pressedRect.origin) { pressed(rect, tint) }
        }
        text("提示：首次执行需要在系统弹窗中允许「自动化」权限；取消不会执行任何操作。", 22, 316, 11, p.secondary)
    }

    static func save(_ image: CGImage, to url: URL) {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil); CGImageDestinationFinalize(destination)
    }
}
