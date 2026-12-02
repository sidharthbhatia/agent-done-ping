// Draws the app icon. Run: swift make-icon.swift            -> AppIcon.icns (option A)
//                        swift make-icon.swift B            -> AppIcon.icns with another option
//                        swift make-icon.swift preview      -> icon-options.png (all options side by side)
import Cocoa

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func bell(centerX: CGFloat = 512, top: CGFloat = 770, width: CGFloat = 400, fill: NSColor) {
    fill.setFill()
    let w = width, h = width * 0.95
    let body = NSBezierPath()
    let left = centerX - w / 2, right = centerX + w / 2, bottom = top - h
    body.move(to: NSPoint(x: left, y: bottom + 40))
    body.curve(to: NSPoint(x: centerX, y: top), controlPoint1: NSPoint(x: left + 20, y: bottom + h * 0.55), controlPoint2: NSPoint(x: centerX - w * 0.35, y: top))
    body.curve(to: NSPoint(x: right, y: bottom + 40), controlPoint1: NSPoint(x: centerX + w * 0.35, y: top), controlPoint2: NSPoint(x: right - 20, y: bottom + h * 0.55))
    body.line(to: NSPoint(x: right + 50, y: bottom))
    body.line(to: NSPoint(x: left - 50, y: bottom))
    body.close()
    body.fill()
    NSBezierPath(ovalIn: NSRect(x: centerX - 55, y: bottom - 75, width: 110, height: 110)).fill()
    NSBezierPath(ovalIn: NSRect(x: centerX - 25, y: top - 10, width: 50, height: 50)).fill()
}

func draw(_ option: String) {
    switch option {
    case "B":   // deep blue tile, terminal prompt and a bell
        color(0x1F3A93).setFill()
        NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185).fill()
        let p = NSBezierPath(); p.lineWidth = 64; p.lineCapStyle = .round; p.lineJoinStyle = .round
        p.move(to: NSPoint(x: 270, y: 640)); p.line(to: NSPoint(x: 420, y: 520)); p.line(to: NSPoint(x: 270, y: 400))
        color(0xFFFFFF).setStroke(); p.stroke()
        bell(centerX: 650, top: 690, width: 290, fill: color(0x3DDC97))
    case "C":   // orange tile, bell with ring waves
        color(0xE8590C).setFill()
        NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185).fill()
        bell(centerX: 512, top: 730, width: 340, fill: color(0xFFFFFF))
        color(0xFFFFFF).setStroke()
        for (r, a) in [(300.0, 30.0), (370.0, 24.0)] as [(CGFloat, CGFloat)] {
            for side in [-1.0, 1.0] as [CGFloat] {
                let w = NSBezierPath(); w.lineWidth = 34; w.lineCapStyle = .round
                let base: CGFloat = side < 0 ? 180 : 0
                w.appendArc(withCenter: NSPoint(x: 512, y: 560), radius: r, startAngle: base - side * a, endAngle: base + side * a, clockwise: side > 0)
                w.stroke()
            }
        }
    default:    // A: charcoal tile, white bell, green "done" dot
        color(0x1E2328).setFill()
        NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185).fill()
        bell(fill: color(0xFFFFFF))
        color(0x2BB673).setFill()
        NSBezierPath(ovalIn: NSRect(x: 600, y: 590, width: 210, height: 210)).fill()
        color(0x1E2328).setStroke()
        let c = NSBezierPath(); c.lineWidth = 34; c.lineCapStyle = .round; c.lineJoinStyle = .round
        c.move(to: NSPoint(x: 650, y: 690)); c.line(to: NSPoint(x: 693, y: 645)); c.line(to: NSPoint(x: 765, y: 740))
        c.stroke()
    }
}

func png(_ pixels: Int, _ option: String) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = NSAffineTransform(); scale.scale(by: CGFloat(pixels) / 1024); scale.concat()
    draw(option)
    NSGraphicsContext.current?.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

let arg = CommandLine.arguments.dropFirst().first ?? "A"
if arg == "preview" {
    for o in ["A", "B"] { try png(512, o).write(to: URL(fileURLWithPath: "icon-option-\(o).png")) }
    exit(0)
}
let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(size, arg).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(size * 2, arg).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", "AppIcon.icns"]
try tool.run(); tool.waitUntilExit(); exit(tool.terminationStatus)
