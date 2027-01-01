// Draws the app icon. Run: swift Tools/make_icon.swift <output.png>
import AppKit
let n = 1024
let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.setFillColor(CGColor(srgbRed: 0.03, green: 0.10, blue: 0.08, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: n, height: n))
let c = CGPoint(x: 512, y: 512)
func ring(_ r: CGFloat, _ w: CGFloat, _ to: CGFloat, _ color: CGColor) {
    ctx.setLineCap(.round); ctx.setLineWidth(w)
    ctx.setStrokeColor(color.copy(alpha: 0.18)!)
    ctx.addArc(center: c, radius: r, startAngle: 0, endAngle: .pi * 2, clockwise: false); ctx.strokePath()
    ctx.setStrokeColor(color)
    ctx.addArc(center: c, radius: r, startAngle: .pi / 2, endAngle: .pi / 2 - .pi * 2 * to, clockwise: true); ctx.strokePath()
}
ring(320, 92, 0.78, CGColor(srgbRed: 0.22, green: 0.84, blue: 0.58, alpha: 1))
ring(190, 92, 0.56, CGColor(srgbRed: 1, green: 0.62, blue: 0.25, alpha: 1))
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
