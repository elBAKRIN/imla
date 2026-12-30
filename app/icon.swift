// يرسم أيقونة البرنامج: ميكروفون وثلاثة أسطر على أزرق. swift app/icon.swift <مجلد.iconset>
import AppKit
let dir = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    let box = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(red: 0.20, green: 0.68, blue: 0.93, alpha: 1), ending: NSColor(red: 0.07, green: 0.42, blue: 0.75, alpha: 1))!.draw(in: box, angle: -90)
    NSColor.white.setFill(); NSColor.white.setStroke()
    NSBezierPath(roundedRect: NSRect(x: 590, y: 452, width: 150, height: 290), xRadius: 75, yRadius: 75).fill()
    let arc = NSBezierPath(); arc.lineWidth = 38; arc.lineCapStyle = .round
    arc.move(to: NSPoint(x: 540, y: 520))
    arc.appendArc(withCenter: NSPoint(x: 665, y: 505), radius: 125, startAngle: 180, endAngle: 360)
    arc.line(to: NSPoint(x: 790, y: 520))
    arc.move(to: NSPoint(x: 665, y: 380)); arc.line(to: NSPoint(x: 665, y: 292)); arc.stroke()
    for (y, w) in [(650, 250), (510, 200), (370, 270)] as [(CGFloat, CGFloat)] {
        NSBezierPath(roundedRect: NSRect(x: 490 - w, y: y - 24, width: w, height: 48), xRadius: 24, yRadius: 24).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] {
    try! draw(s).write(to: URL(fileURLWithPath: "\(dir)/icon_\(s)x\(s).png"))
    try! draw(s * 2).write(to: URL(fileURLWithPath: "\(dir)/icon_\(s)x\(s)@2x.png"))
}
