// Renders the DMG window background (640×400 pt, @1x and @2x) with an arrow from the app to Applications.
// Run: swift scripts/dmg/background.swift scripts/dmg && tiffutil -cathidpicheck scripts/dmg/background.png \
//      scripts/dmg/background@2x.png -out scripts/dmg/background.tiff && rm scripts/dmg/background*.png
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let size = NSSize(width: 640, height: 400)

func render(scale: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGradient(starting: NSColor(white: 0.98, alpha: 1), ending: NSColor(white: 0.90, alpha: 1))!
        .draw(in: NSRect(origin: .zero, size: size), angle: -90)

    // Arrow between the icons (Finder icon centers: x 170 and 470, y 190 from the top).
    let y = size.height - 190
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 255, y: y))
    arrow.line(to: NSPoint(x: 375, y: y))
    arrow.lineWidth = 6
    arrow.lineCapStyle = .round
    NSColor(white: 0.55, alpha: 1).setStroke()
    arrow.stroke()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: 390, y: y))
    head.line(to: NSPoint(x: 368, y: y + 16))
    head.line(to: NSPoint(x: 368, y: y - 16))
    head.close()
    NSColor(white: 0.55, alpha: 1).setFill()
    head.fill()

    let text = "Drag Pasternak to Applications" as NSString
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    text.draw(in: NSRect(x: 0, y: 70, width: size.width, height: 30), withAttributes: [
        .font: NSFont.systemFont(ofSize: 17, weight: .medium),
        .foregroundColor: NSColor(white: 0.35, alpha: 1),
        .paragraphStyle: style,
    ])
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try render(scale: 1).write(to: out.appendingPathComponent("background.png"))
try render(scale: 2).write(to: out.appendingPathComponent("background@2x.png"))
