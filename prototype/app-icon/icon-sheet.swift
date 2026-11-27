import AppKit
// PROTOTYPE: contact sheet of icon concepts, each large plus at 32 and 16 px, on dark and light.
let args = CommandLine.arguments
let output = URL(fileURLWithPath: args[1])
let files = args.dropFirst(2).map { URL(fileURLWithPath: $0) }
let big: CGFloat = 300, gap: CGFloat = 24, label: CGFloat = 28, small: CGFloat = 64
let cols = min(files.count, 3), rows = (files.count + cols - 1) / cols
let cellW = big + gap, cellH = big + label + small + 3 * 12
let size = NSSize(width: CGFloat(cols) * cellW + gap, height: CGFloat(rows) * cellH + gap)
let sheet = NSImage(size: size)
sheet.lockFocus()
NSColor(white: 0.12, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
for (i, url) in files.enumerated() {
    guard let image = NSImage(contentsOf: url) else { continue }
    let x = gap + CGFloat(i % cols) * cellW
    let top = size.height - gap - CGFloat(i / cols) * cellH
    (url.deletingPathExtension().lastPathComponent as NSString).draw(
        at: NSPoint(x: x, y: top - 18), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 15), .foregroundColor: NSColor.white])
    image.draw(in: NSRect(x: x, y: top - label - big, width: big, height: big))
    // Small sizes: rendered at true pixel size, then shown 2x enlarged (nearest neighbour), on dark and light.
    var sx = x
    for px in [32, 16] {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        let tiny = NSImage(size: NSSize(width: px, height: px)); tiny.addRepresentation(rep)
        for bg in [NSColor(white: 0.12, alpha: 1), NSColor(white: 0.93, alpha: 1)] {
            let box = NSRect(x: sx, y: top - label - big - 12 - small, width: small, height: small)
            bg.setFill(); box.fill()
            NSGraphicsContext.current?.imageInterpolation = .none
            let d = CGFloat(px * 2)
            tiny.draw(in: NSRect(x: box.midX - d / 2, y: box.midY - d / 2, width: d, height: d))
            sx += small + 8
        }
    }
    ("32 px · 16 px (2× enlarged)" as NSString).draw(at: NSPoint(x: sx + 4, y: top - label - big - 12 - small / 2 - 7),
        withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.gray])
}
sheet.unlockFocus()
try! NSBitmapImageRep(data: sheet.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: output)
print("wrote", output.path)
