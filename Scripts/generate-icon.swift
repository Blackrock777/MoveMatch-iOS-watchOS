import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let canvas = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
)!

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

let background = CGGradient(
    colorsSpace: space,
    colors: [color(0.10, 0.26, 0.32), color(0.033, 0.087, 0.15), color(0.018, 0.05, 0.095)] as CFArray,
    locations: [0, 0.58, 1]
)!
canvas.drawLinearGradient(background, start: CGPoint(x: 130, y: 950), end: CGPoint(x: 900, y: 50),
                          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

// An open progress ring frames an original M-shaped movement trace.
canvas.setLineCap(.round)
canvas.setLineJoin(.round)
canvas.setStrokeColor(color(0.33, 0.86, 0.94, 0.24))
canvas.setLineWidth(21)
canvas.addArc(center: CGPoint(x: 512, y: 512), radius: 329, startAngle: .pi * 0.27, endAngle: .pi * 2.03, clockwise: false)
canvas.strokePath()
canvas.setStrokeColor(color(0.24, 0.85, 0.95))
canvas.setLineWidth(30)
canvas.addArc(center: CGPoint(x: 512, y: 512), radius: 329, startAngle: .pi * 1.65, endAngle: .pi * 2.03, clockwise: false)
canvas.strokePath()

canvas.setLineWidth(55)
canvas.setStrokeColor(color(0.63, 0.96, 0.99))
canvas.move(to: CGPoint(x: 330, y: 395))
canvas.addLine(to: CGPoint(x: 394, y: 622))
canvas.addLine(to: CGPoint(x: 512, y: 483))
canvas.addLine(to: CGPoint(x: 628, y: 622))
canvas.addLine(to: CGPoint(x: 694, y: 395))
canvas.strokePath()
canvas.setFillColor(color(0.26, 0.87, 0.97))
for x in [330, 694] {
    canvas.fillEllipse(in: CGRect(x: x - 24, y: 371, width: 48, height: 48))
}

for platform in ["iOS", "Watch"] {
    let path = "Apps/\(platform)/Assets.xcassets/AppIcon.appiconset/Icon.png"
    let output = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(output, canvas.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(output))
}
