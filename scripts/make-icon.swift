// Builds Tlumach/Resources/Assets.xcassets/AppIcon.appiconset from
// design/icon-source.png: crops the artwork inside its rounded square,
// re-masks it with transparent corners and lays it out on Apple's macOS
// icon grid (an 824 pt shape with a soft shadow in a 1024 pt canvas).
//
//   swift scripts/make-icon.swift
import AppKit

let source = URL(fileURLWithPath: "design/icon-source.png")
let output = URL(fileURLWithPath: "Tlumach/Resources/Assets.xcassets/AppIcon.appiconset")

/// The artwork inside the generated rounded square, in source pixels
/// (top-left origin), inset past its rim and shadow.
let artwork = CGRect(x: 86, y: 92, width: 1080, height: 1046)

guard let image = NSImage(contentsOf: source),
      let cgSource = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let cropped = cgSource.cropping(to: artwork)
else { fatalError("can't read \(source.path)") }

func render(size: Int) -> Data {
    let scale = CGFloat(size) / 1024
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    context.interpolationQuality = .high

    let shape = CGRect(x: 100, y: 100, width: 824, height: 824)
        .applying(CGAffineTransform(scaleX: scale, y: scale))
    let path = CGPath(roundedRect: shape, cornerWidth: 185.4 * scale, cornerHeight: 185.4 * scale, transform: nil)

    // Drop shadow under the shape, as in Apple's template.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 20 * scale,
                      color: NSColor.black.withAlphaComponent(0.3).cgColor)
    context.addPath(path)
    context.setFillColor(NSColor.white.cgColor)
    context.fillPath()
    context.restoreGState()

    // The artwork, clipped to the rounded square.
    context.saveGState()
    context.addPath(path)
    context.clip()
    context.draw(cropped, in: shape)
    context.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try? FileManager.default.removeItem(at: output)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = "icon_\(points)x\(points)\(factor == 2 ? "@2x" : "").png"
        try render(size: points * factor).write(to: output.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(factor)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: output.appendingPathComponent("Contents.json"))

let catalog = output.deletingLastPathComponent().appendingPathComponent("Contents.json")
try #"{ "info" : { "author" : "xcode", "version" : 1 } }"#.write(to: catalog, atomically: true, encoding: .utf8)
print("wrote \(images.count) icons to \(output.path)")
