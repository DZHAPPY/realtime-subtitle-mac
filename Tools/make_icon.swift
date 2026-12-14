import AppKit

let size = 1024
guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else { fatalError("bitmap") }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let rect = NSRect(x: 0, y: 0, width: size, height: size)

let background = NSBezierPath(roundedRect: rect.insetBy(dx: 28, dy: 28), xRadius: 220, yRadius: 220)
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.98, alpha: 1),
    NSColor(calibratedRed: 0.08, green: 0.72, blue: 0.86, alpha: 1)
])!
gradient.draw(in: background, angle: -42)

let bubbleRect = NSRect(x: 168, y: 320, width: 688, height: 400)
let bubble = NSBezierPath(roundedRect: bubbleRect, xRadius: 92, yRadius: 92)
NSColor.white.setFill()
bubble.fill()

let tail = NSBezierPath()
tail.move(to: NSPoint(x: 360, y: 340))
tail.line(to: NSPoint(x: 310, y: 230))
tail.line(to: NSPoint(x: 500, y: 330))
tail.close()
NSColor.white.setFill()
tail.fill()

let lineColor = NSColor(calibratedRed: 0.12, green: 0.34, blue: 0.78, alpha: 1)
lineColor.setFill()
for (index, width) in [430.0, 520.0, 330.0].enumerated() {
    let y = 600.0 - Double(index) * 92.0
    let line = NSBezierPath(
        roundedRect: NSRect(x: 252, y: y, width: width, height: 40),
        xRadius: 20,
        yRadius: 20
    )
    line.fill()
}

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("png") }
try png.write(to: URL(fileURLWithPath: "Resources/AppIcon-1024.png"))
print("wrote Resources/AppIcon-1024.png")
