import Cocoa

// Generates a crisp 1024x1024 macOS icon PNG for GadgetGroove using CoreGraphics.
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let size = CGSize(width: 1024, height: 1024)

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size.width),
    pixelsHigh: Int(size.height),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

// Rounded-square macOS squircle background
let rect = CGRect(x: 64, y: 64, width: 896, height: 896)
let bgPath = NSBezierPath(roundedRect: rect, xRadius: 200, yRadius: 200)
bgPath.addClip()

let colors = [
    NSColor(calibratedRed: 0.14, green: 0.10, blue: 0.30, alpha: 1.0).cgColor,
    NSColor(calibratedRed: 0.45, green: 0.16, blue: 0.56, alpha: 1.0).cgColor,
    NSColor(calibratedRed: 0.92, green: 0.35, blue: 0.30, alpha: 1.0).cgColor
] as CFArray
let space = CGColorSpaceCreateDeviceRGB()
let grad = CGGradient(colorsSpace: space, colors: colors, locations: [0.0, 0.55, 1.0])!
cg.drawLinearGradient(grad, start: CGPoint(x: 64, y: 960), end: CGPoint(x: 960, y: 64), options: [])

// Subtle soundwave rings
NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
for r in [240.0, 320.0, 400.0] {
    let ring = NSBezierPath(ovalIn: CGRect(x: 512 - r, y: 512 - r, width: r * 2, height: r * 2))
    ring.lineWidth = 10
    ring.stroke()
}

// Bear emoji / stylized music emblem centered
let para = NSMutableParagraphStyle()
para.alignment = .center
let bearAttr: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 470),
    .paragraphStyle: para
]
let bearStr = NSAttributedString(string: "🐻", attributes: bearAttr)
bearStr.draw(in: CGRect(x: 0, y: 210, width: 1024, height: 560))

// Music note badge in bottom-right
let badgeRect = CGRect(x: 650, y: 140, width: 230, height: 230)
NSColor(calibratedRed: 0.10, green: 0.85, blue: 0.55, alpha: 0.95).setFill()
NSBezierPath(ovalIn: badgeRect).fill()
let noteAttr: [NSAttributedString.Key: Any] = [
    .font: NSFont.boldSystemFont(ofSize: 135),
    .foregroundColor: NSColor.white,
    .paragraphStyle: para
]
NSAttributedString(string: "♫", attributes: noteAttr).draw(in: CGRect(x: 650, y: 175, width: 230, height: 170))

NSGraphicsContext.restoreGraphicsState()

if let pngData = rep.representation(using: .png, properties: [:]) {
    try pngData.write(to: URL(fileURLWithPath: outPath))
}
