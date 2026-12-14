import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = context
    let cg = context.cgContext

    cg.clear(CGRect(x: 0, y: 0, width: size, height: size))

    // Standard macOS icon canvas margin (~10% padding on 1024px grid)
    let inset = size * 0.09765625
    let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = cardRect.width * 0.2237
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: cornerRadius, yRadius: cornerRadius)

    // Subtle drop shadow
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -size * 0.015),
        blur: size * 0.035,
        color: NSColor.black.withAlphaComponent(0.32).cgColor
    )
    NSColor(calibratedRed: 0.10, green: 0.12, blue: 0.15, alpha: 1.0).setFill()
    cardPath.fill()
    cg.restoreGState()

    // Gradient fill inside squircle
    cg.saveGState()
    cardPath.addClip()
    let bgGradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.16, green: 0.19, blue: 0.23, alpha: 1.0),
        NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.12, alpha: 1.0)
    ])
    bgGradient?.draw(in: cardRect, angle: -90)

    // Subtle top edge highlight
    let borderPath = NSBezierPath(roundedRect: cardRect.insetBy(dx: size * 0.004, dy: size * 0.004), xRadius: cornerRadius, yRadius: cornerRadius)
    borderPath.lineWidth = max(1.0, size * 0.008)
    NSColor.white.withAlphaComponent(0.14).setStroke()
    borderPath.stroke()
    cg.restoreGState()

    // Battery ring around mouse icon
    let center = CGPoint(x: size * 0.5, y: size * 0.5)
    let ringRadius = cardRect.width * 0.305
    let ringWidth = max(2.0, cardRect.width * 0.072)

    let trackRing = NSBezierPath()
    trackRing.appendArc(withCenter: center, radius: ringRadius, startAngle: 0, endAngle: 360)
    trackRing.lineWidth = ringWidth
    NSColor.white.withAlphaComponent(0.12).setStroke()
    trackRing.stroke()

    let chargeRing = NSBezierPath()
    chargeRing.appendArc(withCenter: center, radius: ringRadius, startAngle: 90, endAngle: -195, clockwise: true)
    chargeRing.lineWidth = ringWidth
    chargeRing.lineCapStyle = .round
    NSColor(calibratedRed: 0.20, green: 0.83, blue: 0.40, alpha: 1.0).setStroke()
    chargeRing.stroke()

    // Mouse symbol in center
    let symbolPointSize = cardRect.width * 0.31
    let config = NSImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .semibold)
    if let mouseImage = NSImage(systemSymbolName: "computermouse.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let tinted = NSImage(size: mouseImage.size)
        tinted.lockFocus()
        NSColor.white.set()
        let imgRect = NSRect(origin: .zero, size: mouseImage.size)
        mouseImage.draw(in: imgRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        imgRect.fill(using: .sourceAtop)
        tinted.unlockFocus()

        let drawSize = mouseImage.size
        let drawRect = NSRect(
            x: center.x - drawSize.width / 2,
            y: center.y - drawSize.height / 2,
            width: drawSize.width,
            height: drawSize.height
        )
        tinted.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 0.96)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(tag: String, pixels: Int)] = [
    ("icp4", 16),
    ("ic11", 32),
    ("icp5", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024),
]

var body = Data()
var cachedPNG: [Int: Data] = [:]

for spec in specs {
    let pngData: Data
    if let cached = cachedPNG[spec.pixels] {
        pngData = cached
    } else if let rendered = renderIcon(pixelSize: spec.pixels) {
        cachedPNG[spec.pixels] = rendered
        pngData = rendered
    } else {
        continue
    }
    var chunk = Data(spec.tag.utf8)
    var chunkLen = UInt32(8 + pngData.count).bigEndian
    chunk.append(Data(bytes: &chunkLen, count: 4))
    chunk.append(pngData)
    body.append(chunk)
}

var icns = Data("icns".utf8)
var totalLen = UInt32(8 + body.count).bigEndian
icns.append(Data(bytes: &totalLen, count: 4))
icns.append(body)
try icns.write(to: outputURL, options: .atomic)
