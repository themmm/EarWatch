// Draws the EarWatch app icon (stylised ear with a lens ring) into an .iconset folder.
// Usage: swift scripts/make-icon.swift build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset")
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

/// Draws the icon on a 1024-point canvas (y down).
func drawIcon(in context: CGContext) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!

    // Background tile on the macOS icon grid.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0, 0, 0, 0.45))
    context.addPath(tilePath)
    context.setFillColor(color(0.05, 0.06, 0.1))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tilePath)
    context.clip()
    let background = CGGradient(colorsSpace: space, colors: [
        color(0.13, 0.16, 0.27), color(0.03, 0.04, 0.08),
    ] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(background, start: CGPoint(x: 300, y: 100), end: CGPoint(x: 700, y: 924), options: [])
    // Soft glow behind the lens.
    let glow = CGGradient(colorsSpace: space, colors: [
        color(0.25, 0.85, 0.95, 0.35), color(0.25, 0.85, 0.95, 0),
    ] as CFArray, locations: [0, 1])!
    context.drawRadialGradient(glow, startCenter: CGPoint(x: 500, y: 520), startRadius: 0,
                               endCenter: CGPoint(x: 500, y: 520), endRadius: 260, options: [])
    context.restoreGState()

    // Ear: outer helix running into the lobe, and the inner fold.
    let helix = CGMutablePath()
    helix.move(to: CGPoint(x: 370, y: 430))
    helix.addCurve(to: CGPoint(x: 590, y: 245), control1: CGPoint(x: 360, y: 300), control2: CGPoint(x: 470, y: 230))
    helix.addCurve(to: CGPoint(x: 710, y: 470), control1: CGPoint(x: 700, y: 258), control2: CGPoint(x: 750, y: 380))
    helix.addCurve(to: CGPoint(x: 615, y: 640), control1: CGPoint(x: 680, y: 540), control2: CGPoint(x: 625, y: 570))
    helix.addCurve(to: CGPoint(x: 470, y: 790), control1: CGPoint(x: 605, y: 730), control2: CGPoint(x: 545, y: 800))
    let fold = CGMutablePath()
    fold.move(to: CGPoint(x: 445, y: 420))
    fold.addCurve(to: CGPoint(x: 625, y: 400), control1: CGPoint(x: 455, y: 320), control2: CGPoint(x: 590, y: 300))
    fold.addCurve(to: CGPoint(x: 590, y: 520), control1: CGPoint(x: 645, y: 450), control2: CGPoint(x: 620, y: 495))

    context.setLineCap(.round)
    context.setLineJoin(.round)
    for (path, width) in [(helix as CGPath, 58.0), (fold as CGPath, 40.0)] {
        context.addPath(path)
        context.setLineWidth(width)
        context.setStrokeColor(color(0.96, 0.9, 0.86))
        context.strokePath()
    }

    // Lens ring at the ear canal.
    let center = CGPoint(x: 500, y: 520)
    context.setStrokeColor(color(0.3, 0.88, 0.97))
    context.setLineWidth(22)
    context.strokeEllipse(in: CGRect(x: center.x - 72, y: center.y - 72, width: 144, height: 144))
    context.setLineWidth(8)
    context.setStrokeColor(color(0.3, 0.88, 0.97, 0.6))
    context.strokeEllipse(in: CGRect(x: center.x - 38, y: center.y - 38, width: 76, height: 76))
    context.setFillColor(color(0.85, 0.98, 1))
    context.fillEllipse(in: CGRect(x: center.x - 15, y: center.y - 15, width: 30, height: 30))
}

func render(pixels: Int) throws -> CGImage {
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: scale, y: -scale)
    drawIcon(in: context)
    return context.makeImage()!
}

for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = factor == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        let url = outputDirectory.appendingPathComponent(name)
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, try render(pixels: points * factor), nil)
        guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(url.path)") }
    }
}
print("Wrote \(outputDirectory.path)")
