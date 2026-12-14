import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-dmg-background.swift <output.png|tiff> [version]\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let appVersion = CommandLine.arguments.count >= 3 ? CommandLine.arguments[2] : ""
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let logicalSize = NSSize(width: 640, height: 400)

func renderBackground(scale: Int) -> NSBitmapImageRep? {
    let pixelWidth = Int(logicalSize.width) * scale
    let pixelHeight = Int(logicalSize.height) * scale

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelWidth,
        pixelsHigh: pixelHeight,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    // Set point size so macOS records 72 DPI for 1x and 144 DPI for 2x
    rep.size = logicalSize

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = context

    let bounds = NSRect(origin: .zero, size: logicalSize)

    // Soft native macOS light canvas gradient
    let bgGradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.968, green: 0.973, blue: 0.982, alpha: 1.0),
        NSColor(calibratedRed: 0.925, green: 0.935, blue: 0.952, alpha: 1.0)
    ])
    bgGradient?.draw(in: bounds, angle: -90)

    // Subtle ambient glow behind the center transfer region
    if let glow = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.75),
        NSColor.white.withAlphaComponent(0.0)
    ]) {
        let glowRect = NSRect(x: 90, y: 70, width: 460, height: 260)
        glow.draw(in: NSBezierPath(ovalIn: glowRect), relativeCenterPosition: .zero)
    }

    // Header title & instruction (Note: AppKit origin is bottom-left)
    let titleStyle = NSMutableParagraphStyle()
    titleStyle.alignment = .center

    let titleText = "MCHOSE Battery"
    let titleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 22, weight: .semibold),
        .foregroundColor: NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.14, alpha: 1.0),
        .paragraphStyle: titleStyle
    ]
    NSAttributedString(string: titleText, attributes: titleAttrs)
        .draw(in: NSRect(x: 40, y: 326, width: 560, height: 32))

    let subtitleText = "将左侧应用拖入右侧「Applications」文件夹即可完成安装"
    let subtitleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13, weight: .regular),
        .foregroundColor: NSColor(calibratedRed: 0.42, green: 0.44, blue: 0.49, alpha: 1.0),
        .paragraphStyle: titleStyle
    ]
    NSAttributedString(string: subtitleText, attributes: subtitleAttrs)
        .draw(in: NSRect(x: 40, y: 300, width: 560, height: 22))

    // Subtle drop-slot cards behind left app and right Applications target
    let leftSlotRect = NSRect(x: 108, y: 112, width: 144, height: 156)
    let leftSlotPath = NSBezierPath(roundedRect: leftSlotRect, xRadius: 24, yRadius: 24)
    NSColor.white.withAlphaComponent(0.50).setFill()
    leftSlotPath.fill()
    leftSlotPath.lineWidth = 1.0
    NSColor.black.withAlphaComponent(0.06).setStroke()
    leftSlotPath.stroke()

    let slotRect = NSRect(x: 388, y: 112, width: 144, height: 156)
    let slotPath = NSBezierPath(roundedRect: slotRect, xRadius: 24, yRadius: 24)
    NSColor.white.withAlphaComponent(0.38).setFill()
    slotPath.fill()
    slotPath.lineWidth = 1.5
    slotPath.setLineDash([5, 5], count: 2, phase: 0)
    NSColor(calibratedRed: 0.20, green: 0.80, blue: 0.42, alpha: 0.40).setStroke()
    slotPath.stroke()

    // Directional arrow between icons (centered vertically around the icon graphic)
    let arrowCenterY: CGFloat = 202
    let arrowStartX: CGFloat = 278
    let arrowEndX: CGFloat = 362

    // Soft circular pill behind arrow
    let pillRect = NSRect(x: 274, y: arrowCenterY - 20, width: 92, height: 40)
    let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 20, yRadius: 20)
    NSColor.white.withAlphaComponent(0.75).setFill()
    pillPath.fill()
    NSColor.black.withAlphaComponent(0.06).setStroke()
    pillPath.lineWidth = 1.0
    pillPath.stroke()

    let arrowPath = NSBezierPath()
    arrowPath.lineCapStyle = .round
    arrowPath.lineJoinStyle = .round
    arrowPath.lineWidth = 3.2

    let shaftStart = NSPoint(x: arrowStartX + 16, y: arrowCenterY)
    let shaftEnd = NSPoint(x: arrowEndX - 16, y: arrowCenterY)
    arrowPath.move(to: shaftStart)
    arrowPath.line(to: shaftEnd)

    let headLength: CGFloat = 10
    arrowPath.move(to: NSPoint(x: shaftEnd.x - headLength, y: arrowCenterY + headLength))
    arrowPath.line(to: shaftEnd)
    arrowPath.line(to: NSPoint(x: shaftEnd.x - headLength, y: arrowCenterY - headLength))

    NSColor(calibratedRed: 0.16, green: 0.72, blue: 0.36, alpha: 0.95).setStroke()
    arrowPath.stroke()

    // Footer metadata
    let footerText = appVersion.isEmpty
        ? "安装后可在系统「菜单栏」中运行，并支持登录时自动打开"
        : "v\(appVersion) · 安装后可在系统「菜单栏」中运行，并支持登录时自动打开"
    let footerAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 11, weight: .regular),
        .foregroundColor: NSColor(calibratedRed: 0.52, green: 0.54, blue: 0.59, alpha: 1.0),
        .paragraphStyle: titleStyle
    ]
    NSAttributedString(string: footerText, attributes: footerAttrs)
        .draw(in: NSRect(x: 40, y: 26, width: 560, height: 18))

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let ext = outputURL.pathExtension.lowercased()
if ext == "tiff" || ext == "tif" {
    guard let rep1x = renderBackground(scale: 1),
          let rep2x = renderBackground(scale: 2),
          let tiffData = NSBitmapImageRep.tiffRepresentationOfImageReps(in: [rep1x, rep2x], using: .lzw, factor: 1.0) else {
        fputs("Error: failed to render multi-resolution TIFF background.\n", stderr)
        exit(1)
    }
    try tiffData.write(to: outputURL, options: .atomic)
} else {
    guard let rep2x = renderBackground(scale: 2),
          let pngData = rep2x.representation(using: .png, properties: [:]) else {
        fputs("Error: failed to render PNG background.\n", stderr)
        exit(1)
    }
    try pngData.write(to: outputURL, options: .atomic)
}
