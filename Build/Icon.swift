// The mark is generated at build time. No external art assets.
import AppKit

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let rgb = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                    space: rgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(colorSpace: rgb, components: [r,g,b,1])!
}
let lime = color(0.79, 1, 0.28)
let fade = CGGradient(colorsSpace: rgb, colors: [color(0.022,0.04,0.06),color(0.065,0.19,0.20)] as CFArray, locations: [0,1])!
ctx.drawLinearGradient(fade, start: .zero, end: CGPoint(x: 1024, y: 1024), options: [])
ctx.translateBy(x: 512, y: 512)
for i in 0..<56 {
    let angle = Double(i) * .pi / 28
    ctx.setStrokeColor(color(0.17,0.32,0.29))
    ctx.setLineWidth(4)
    ctx.move(to: CGPoint(x: 404*cos(angle), y: 404*sin(angle)))
    ctx.addLine(to: CGPoint(x: 428*cos(angle), y: 428*sin(angle)))
    ctx.strokePath()
}
ctx.setStrokeColor(lime)
ctx.setLineWidth(102)
ctx.addArc(center: .zero, radius: 270, startAngle: .pi / 4, endAngle: 7 * .pi / 4, clockwise: false)
ctx.strokePath()
ctx.setFillColor(lime)
for i in 0..<3 {
    let x = CGFloat(i) * 109 - 60
    ctx.addLines(between: [CGPoint(x: x,y: -100), CGPoint(x: x+72,y: -100),
                           CGPoint(x: x+147,y: 100), CGPoint(x: x+75,y: 100)])
    ctx.fillPath()
}
try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
