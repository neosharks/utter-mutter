import AppKit

// Renders a 1024×1024 app-icon master PNG: a white waveform on a rounded-rect
// indigo→blue gradient. Run via `swift Tools/make_icon.swift` from the repo
// root (make_icon.sh wraps this into an .icns).

let px: CGFloat = 1024
let image = NSImage(size: NSSize(width: px, height: px))
image.lockFocus()

guard let ctx = NSGraphicsContext.current?.cgContext else { exit(1) }
let rect = CGRect(x: 0, y: 0, width: px, height: px)
let radius = px * 0.185   // ≈ macOS rounded-rect icon curvature

ctx.saveGState()
ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
ctx.clip()

let space = CGColorSpaceCreateDeviceRGB()
let colors = [
    NSColor(srgbRed: 0.43, green: 0.37, blue: 0.96, alpha: 1).cgColor,  // indigo
    NSColor(srgbRed: 0.23, green: 0.51, blue: 0.96, alpha: 1).cgColor,  // blue
] as CFArray
if let grad = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: px), end: CGPoint(x: px, y: 0), options: [])
}
ctx.restoreGState()

// White waveform glyph, centered — a symmetric run of rounded bars.
let heights: [CGFloat] = [0.28, 0.52, 0.78, 1.0, 0.78, 0.52, 0.28]
let n = heights.count
let region = px * 0.60
let barW = region / CGFloat(n) * 0.56
let gap = (region - barW * CGFloat(n)) / CGFloat(n - 1)
let maxH = px * 0.46
let leftEdge = (px - region) / 2
NSColor.white.setFill()
for i in 0..<n {
    let h = max(barW, heights[i] * maxH)
    let x = leftEdge + CGFloat(i) * (barW + gap)
    let y = (px - h) / 2
    NSBezierPath(roundedRect: CGRect(x: x, y: y, width: barW, height: h),
                 xRadius: barW / 2, yRadius: barW / 2).fill()
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("failed to encode PNG\n".utf8)); exit(1)
}
let out = URL(fileURLWithPath: "Icon/icon_1024.png")
try? FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
try! png.write(to: out)
print("wrote \(out.path)")
