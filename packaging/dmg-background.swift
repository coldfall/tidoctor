import AppKit

let output = CommandLine.arguments[1]
let width = 640
let height = 400
let scale = 1
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * scale,
    pixelsHigh: height * scale, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
bitmap.size = NSSize(width: width, height: height)
let context = NSGraphicsContext(bitmapImageRep: bitmap)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
let cg = context.cgContext
cg.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
    NSColor(calibratedRed: r, green: g, blue: b, alpha: 1)
}
func label(_ text: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color
    ]
    let string = NSAttributedString(string: text, attributes: attrs)
    let size = string.size()
    string.draw(at: NSPoint(x: (CGFloat(width) - size.width) / 2, y: y))
}
let ink = color(0.10, 0.25, 0.24)
let muted = color(0.32, 0.46, 0.44)
color(0.93, 0.97, 0.96).setFill()
NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
label("安装钛医院", y: 344, size: 25, weight: .semibold, color: ink)
label("将钛医院拖到右侧的应用程序文件夹", y: 315, size: 14, weight: .regular, color: muted)
let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 295, y: 204))
arrow.line(to: NSPoint(x: 343, y: 204))
arrow.move(to: NSPoint(x: 333, y: 214))
arrow.line(to: NSPoint(x: 343, y: 204))
arrow.line(to: NSPoint(x: 333, y: 194))
arrow.lineWidth = 3
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
color(0, 0.48, 0.42).setStroke()
arrow.stroke()
label("安装完成后，从「应用程序」打开钛医院", y: 38, size: 13, weight: .regular, color: muted)
NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
