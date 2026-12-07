// Draws the app icon and writes AppIcon.icns. Run: swift scripts/make_icon.swift
import AppKit

func drawIcon(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024

    // Rounded square "screen" with a violet-to-teal wallpaper
    let inset = 100 * s
    let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
    let body = NSBezierPath(roundedRect: rect, xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(colors: [NSColor(red: 0.20, green: 0.75, blue: 0.85, alpha: 1),
                        NSColor(red: 0.42, green: 0.30, blue: 0.95, alpha: 1),
                        NSColor(red: 0.12, green: 0.08, blue: 0.30, alpha: 1)])!
        .draw(in: body, angle: 90)

    // Expanded notch hanging from the top edge
    NSGraphicsContext.current?.saveGraphicsState()
    body.addClip()
    let w = 560 * s, h = 300 * s, r = 90 * s
    let top = rect.maxY
    let x0 = rect.midX - w / 2
    let notch = NSBezierPath()
    notch.move(to: NSPoint(x: x0 - 30 * s, y: top))
    notch.curve(to: NSPoint(x: x0, y: top - 30 * s), controlPoint1: NSPoint(x: x0, y: top), controlPoint2: NSPoint(x: x0, y: top))
    notch.line(to: NSPoint(x: x0, y: top - h + r))
    notch.curve(to: NSPoint(x: x0 + r, y: top - h), controlPoint1: NSPoint(x: x0, y: top - h), controlPoint2: NSPoint(x: x0, y: top - h))
    notch.line(to: NSPoint(x: x0 + w - r, y: top - h))
    notch.curve(to: NSPoint(x: x0 + w, y: top - h + r), controlPoint1: NSPoint(x: x0 + w, y: top - h), controlPoint2: NSPoint(x: x0 + w, y: top - h))
    notch.line(to: NSPoint(x: x0 + w, y: top - 30 * s))
    notch.curve(to: NSPoint(x: x0 + w + 30 * s, y: top), controlPoint1: NSPoint(x: x0 + w, y: top), controlPoint2: NSPoint(x: x0 + w, y: top))
    notch.close()
    NSColor.black.setFill()
    notch.fill()

    // Album art square + eq bars inside the notch
    let art = NSRect(x: x0 + 60 * s, y: top - h + 70 * s, width: 150 * s, height: 150 * s)
    NSGradient(colors: [NSColor(red: 1, green: 0.55, blue: 0.3, alpha: 1), NSColor(red: 0.95, green: 0.25, blue: 0.5, alpha: 1)])!
        .draw(in: NSBezierPath(roundedRect: art, xRadius: 30 * s, yRadius: 30 * s), angle: -45)
    NSColor.white.setFill()
    for (i, bh) in [70.0, 130, 95, 150].enumerated() {
        let bx = x0 + 300 * s + CGFloat(i) * 55 * s
        let b = NSRect(x: bx, y: art.midY - CGFloat(bh) * s / 2, width: 28 * s, height: CGFloat(bh) * s)
        NSBezierPath(roundedRect: b, xRadius: 14 * s, yRadius: 14 * s).fill()
    }
    NSGraphicsContext.current?.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let iconset = "AppIcon.iconset"
try? fm.removeItem(atPath: iconset)
try! fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = CGFloat(base * scale)
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! drawIcon(px).representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: "\(iconset)/\(name)"))
    }
}
