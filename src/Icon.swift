import AppKit
import ImageIO

// 1.3.0 icon: a dark glass tile with a luminous instrument screen and telemetry traces.
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a).cgColor
}

for size in [16, 32, 64, 128, 256, 512, 1024] {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(size) / 512, y: CGFloat(size) / 512)

    let tile = CGPath(roundedRect: CGRect(x: 24, y: 24, width: 464, height: 464),
                      cornerWidth: 105, cornerHeight: 105, transform: nil)
    c.saveGState(); c.addPath(tile); c.clip()

    let base = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [rgba(0.10, 0.17, 0.30), rgba(0.035, 0.060, 0.115), rgba(0.015, 0.025, 0.055)] as CFArray,
        locations: [0, 0.55, 1])!
    c.drawLinearGradient(base, start: CGPoint(x: 60, y: 480), end: CGPoint(x: 460, y: 30), options: [])
    for (center, tint) in [(CGPoint(x: 400, y: 430), rgba(0.24, 0.88, 0.83, 0.35)),
                           (CGPoint(x: 110, y: 80), rgba(0.35, 0.72, 1.0, 0.30))] {
        let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [tint, tint.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
        c.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: 300, options: [])
    }

    // Screen bezel
    let screen = CGPath(roundedRect: CGRect(x: 96, y: 132, width: 320, height: 248),
                        cornerWidth: 34, cornerHeight: 34, transform: nil)
    c.setFillColor(rgba(0.02, 0.04, 0.09, 0.55)); c.addPath(screen); c.fillPath()
    c.setStrokeColor(rgba(0.85, 0.94, 1.0, 0.92)); c.setLineWidth(13); c.addPath(screen); c.strokePath()
    c.setStrokeColor(rgba(0.30, 0.72, 1.0, 0.35)); c.setLineWidth(4); c.addPath(screen); c.strokePath()

    // Telemetry traces
    c.saveGState(); c.addPath(screen); c.clip()
    let traces: [([CGPoint], CGColor)] = [
        ([CGPoint(x: 120, y: 210), CGPoint(x: 168, y: 256), CGPoint(x: 214, y: 224),
          CGPoint(x: 262, y: 300), CGPoint(x: 312, y: 268), CGPoint(x: 392, y: 322)], rgba(0.35, 0.72, 1.0)),
        ([CGPoint(x: 120, y: 170), CGPoint(x: 176, y: 186), CGPoint(x: 226, y: 166),
          CGPoint(x: 280, y: 208), CGPoint(x: 336, y: 196), CGPoint(x: 392, y: 232)], rgba(0.24, 0.88, 0.83)),
        ([CGPoint(x: 120, y: 148), CGPoint(x: 190, y: 152), CGPoint(x: 250, y: 140),
          CGPoint(x: 312, y: 158), CGPoint(x: 392, y: 150)], rgba(0.73, 0.60, 1.0)),
    ]
    for (points, tint) in traces {
        let path = CGMutablePath(); path.addLines(between: points)
        c.setStrokeColor(tint); c.setLineWidth(11); c.setLineJoin(.round); c.setLineCap(.round)
        c.addPath(path); c.strokePath()
    }
    c.restoreGState()

    // Status dot and bottom indicator
    c.setFillColor(rgba(0.24, 0.88, 0.83)); c.fillEllipse(in: CGRect(x: 128, y: 412, width: 18, height: 18))
    c.setFillColor(rgba(1, 1, 1, 0.65))
    c.fill(CGRect(x: 160, y: 418, width: 150, height: 7).integral)
    c.setFillColor(rgba(0.35, 0.72, 1.0, 0.75))
    c.fill(CGRect(x: 120, y: 96, width: 96, height: 8).integral)
    c.setFillColor(rgba(1, 1, 1, 0.28))
    c.fill(CGRect(x: 228, y: 96, width: 164, height: 8).integral)
    c.restoreGState()

    // Fine rim highlight
    c.setStrokeColor(rgba(1, 1, 1, 0.16)); c.setLineWidth(3); c.addPath(tile); c.strokePath()

    let image = c.makeImage()!
    let files: [String]
    switch size {
    case 16: files = ["icon_16x16.png"]
    case 32: files = ["icon_16x16@2x.png", "icon_32x32.png"]
    case 64: files = ["icon_32x32@2x.png"]
    case 128: files = ["icon_128x128.png"]
    case 256: files = ["icon_128x128@2x.png", "icon_256x256.png"]
    case 512: files = ["icon_256x256@2x.png", "icon_512x512.png"]
    default: files = ["icon_512x512@2x.png"]
    }
    for name in files {
        let dest = CGImageDestinationCreateWithURL(folder.appendingPathComponent(name) as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil); CGImageDestinationFinalize(dest)
    }
}
