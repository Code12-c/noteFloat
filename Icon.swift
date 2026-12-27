import AppKit
import ImageIO
import UniformTypeIdentifiers

// The page outline opens into a checkmark. Keep the silhouette readable at Dock size.
func drawMark(side: Int) {
    let context = NSGraphicsContext.current!.cgContext
    let unit = CGFloat(side) / 1024
    context.scaleBy(x: unit, y: unit)
    let compact = side <= 32

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 188, yRadius: 188)
    NSColor(srgbRed: 0.095, green: 0.095, blue: 0.1, alpha: 1).setFill()
    tile.fill()

    NSColor.white.setStroke()
    func stroke(_ path: NSBezierPath, _ weight: CGFloat) {
        path.lineWidth = weight
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }
    let page = NSBezierPath()
    page.move(to: NSPoint(x: 430, y: 274))
    page.line(to: NSPoint(x: 356, y: 274))
    page.curve(to: NSPoint(x: 272, y: 358),
               controlPoint1: NSPoint(x: 310, y: 274), controlPoint2: NSPoint(x: 272, y: 312))
    page.line(to: NSPoint(x: 272, y: 662))
    page.curve(to: NSPoint(x: 356, y: 746),
               controlPoint1: NSPoint(x: 272, y: 708), controlPoint2: NSPoint(x: 310, y: 746))
    page.line(to: NSPoint(x: 660, y: 746))
    page.curve(to: NSPoint(x: 744, y: 662),
               controlPoint1: NSPoint(x: 706, y: 746), controlPoint2: NSPoint(x: 744, y: 708))
    page.line(to: NSPoint(x: 744, y: 574))
    stroke(page, compact ? 72 : 62)

    let lines = NSBezierPath()
    lines.move(to: NSPoint(x: 403, y: 610))
    lines.line(to: NSPoint(x: 606, y: 610))
    if side > 16 {
        lines.move(to: NSPoint(x: 403, y: 495))
        lines.line(to: NSPoint(x: 502, y: 495))
    }
    stroke(lines, compact ? 56 : 48)

    let check = NSBezierPath()
    check.move(to: NSPoint(x: 511, y: 366))
    check.line(to: NSPoint(x: 601, y: 276))
    check.line(to: NSPoint(x: 789, y: 464))
    stroke(check, compact ? 82 : 72)
}

// ImageIO can package all ten representations without a desktop session.
// Running Icon.swift alone still exports the individual PNGs for inspection.
let sizes = [16,32,128,256,512]
let icon: CGImageDestination?
if let path = CommandLine.arguments.dropFirst().first {
    let url = URL(fileURLWithPath:path)
    icon = CGImageDestinationCreateWithURL(url as CFURL, UTType.icns.identifier as CFString, sizes.count * 2, nil)
    guard icon != nil else { throw CocoaError(.fileWriteUnknown) }
} else {
    icon = nil
    try FileManager.default.createDirectory(atPath:"NoteFloat.iconset",withIntermediateDirectories:true)
}
for n in sizes {
    for scale in [1,2] {
        let side = n * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:side,pixelsHigh:side,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
        drawMark(side:side)
        NSGraphicsContext.current = nil
        if let icon {
            let dpi = [kCGImagePropertyDPIWidth:72 * scale, kCGImagePropertyDPIHeight:72 * scale]
            CGImageDestinationAddImage(icon, bitmap.cgImage!, dpi as CFDictionary)
            continue
        }
        let name = "NoteFloat.iconset/icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:name))
    }
}
if let icon, !CGImageDestinationFinalize(icon) { throw CocoaError(.fileWriteUnknown) }
