// Renders the StorageSurf app icon (a wave over a gradient squircle) to a 1024px PNG.
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let inset: CGFloat = 100
let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let shape = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
NSGraphicsContext.current?.saveGraphicsState()
let shadow = NSShadow(); shadow.shadowBlurRadius = 28; shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.shadowColor = NSColor.black.withAlphaComponent(0.3); shadow.set()
NSGradient(colors: [NSColor(red: 0.10, green: 0.70, blue: 0.78, alpha: 1),
                    NSColor(red: 0.28, green: 0.36, blue: 0.93, alpha: 1)])!.draw(in: shape, angle: -60)
NSGraphicsContext.current?.restoreGraphicsState()
shape.addClip()
// Waves
for (i, alpha) in [(0, 0.22), (1, 0.38), (2, 0.95)] {
    let y = rect.minY + 150 + CGFloat(i) * 70
    let p = NSBezierPath()
    p.move(to: NSPoint(x: rect.minX - 20, y: y))
    var x = rect.minX - 20
    let w: CGFloat = 205
    while x < rect.maxX + 20 {
        p.curve(to: NSPoint(x: x + w, y: y), controlPoint1: NSPoint(x: x + w * 0.35, y: y + 75),
                controlPoint2: NSPoint(x: x + w * 0.65, y: y - 75))
        x += w
    }
    p.line(to: NSPoint(x: rect.maxX + 20, y: rect.minY - 20))
    p.line(to: NSPoint(x: rect.minX - 20, y: rect.minY - 20))
    p.close()
    NSColor.white.withAlphaComponent(alpha).setFill()
    p.fill()
}
// Sparkle
if let sym = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)?
    .withSymbolConfiguration(.init(pointSize: 330, weight: .semibold)) {
    let tinted = NSImage(size: sym.size, flipped: false) { r in
        sym.draw(in: r); NSColor.white.set(); r.fill(using: .sourceAtop); return true
    }
    let s = tinted.size
    tinted.draw(in: NSRect(x: (size - s.width) / 2, y: rect.midY - s.height / 2 + 90, width: s.width, height: s.height))
}
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
