// FocusBar's icon master (release-packaging AC-12; sad.md §4, "The icon").
//
// One drawing, in Core Graphics only, rendered directly at each of the ten pixel sizes macOS asks
// for (16–512 pt at 1× and 2×). It is not downscaled from one large image, so each size is "a
// rendering of the one master" by construction.
//
//   swift scripts/release/make-app-icon.swift --write App/FocusBar/Assets.xcassets/AppIcon.appiconset
//   swift scripts/release/make-app-icon.swift --check App/FocusBar/Assets.xcassets/AppIcon.appiconset
//
// `--write` replaces the ten PNGs and the set's Contents.json (`make app-icon` runs it). `--check`
// renders every size again in memory and compares it with the committed PNG pixel by pixel; the
// release suite runs it on every gate run. It fails, naming the size, if any channel of any pixel
// differs by more than `maxChannelDelta`, or if more than `maxLooseFraction` of the pixels differ
// by more than `looseChannelDelta`.
//
// Why a tolerance at all: the development Mac and the hosted CI runner run different macOS versions
// (27.3 and 26.7.3 on 2026-12-20), whose anti-aliasing of an edge can differ by a few levels. A
// moved, added, removed or recoloured shape changes a whole region by far more than either bound.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let maxChannelDelta = 48            // of 255: no pixel may be off by more than this, anywhere
let looseChannelDelta = 8           // of 255: a pixel off by more than this counts as "differing"
let maxLooseFraction = 0.01         // at most 1 % of a size's pixels may be "differing"

/// The ten images of a macOS app icon set: point size, scale, file name.
let sizes: [(points: Int, scale: Int)] = [16, 32, 128, 256, 512].flatMap { [($0, 1), ($0, 2)] }
func fileName(points: Int, scale: Int) -> String {
    "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

/// The master drawing, in a 1024 × 1024 design space scaled to `pixels`.
///
/// A rounded plate on the macOS icon grid (824 of 1024, corner radius 185) with an indigo-to-teal
/// gradient; a translucent strip across its top with three dots, one lit amber — FocusBar's place
/// in the menu bar; a timer ring three quarters elapsed in amber to orange, on a faint full track;
/// a white focus dot at the centre.
func render(pixels: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)
    ctx.interpolationQuality = .high

    let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    let platePath = CGPath(roundedRect: plate, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // A soft shadow under the plate. Its offset and blur are in device pixels, so scale them.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 28 * scale, color: color(0, 0, 0, 0.35))
    ctx.addPath(platePath)
    ctx.setFillColor(color(0.10, 0.12, 0.25))
    ctx.fillPath()
    ctx.restoreGState()

    // The plate: indigo at the top to teal at the bottom.
    ctx.saveGState()
    ctx.addPath(platePath)
    ctx.clip()
    let plateGradient = CGGradient(colorsSpace: space, colors: [
        color(0.20, 0.22, 0.52), color(0.09, 0.42, 0.55),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(plateGradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // The menu bar, and FocusBar's lit item in it.
    ctx.setFillColor(color(1, 1, 1, 0.14))
    ctx.fill(CGRect(x: 100, y: 924 - 118, width: 824, height: 118))
    for (index, x) in [700.0, 772.0, 844.0].enumerated() {
        ctx.setFillColor(index == 0 ? color(1.0, 0.72, 0.30) : color(1, 1, 1, 0.55))
        ctx.fillEllipse(in: CGRect(x: x - 16, y: 924 - 59 - 16, width: 32, height: 32))
    }
    ctx.restoreGState()

    // The timer: a faint full track, then the elapsed three quarters with rounded ends.
    let center = CGPoint(x: 512, y: 440)
    let radius: CGFloat = 250
    ctx.setLineCap(.round)
    ctx.setLineWidth(64)
    ctx.setStrokeColor(color(1, 1, 1, 0.18))
    ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()

    let twelveOClock = CGFloat.pi / 2
    ctx.saveGState()
    ctx.addArc(center: center, radius: radius, startAngle: twelveOClock,
               endAngle: twelveOClock - .pi * 2 * 0.75, clockwise: true)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let arcGradient = CGGradient(colorsSpace: space, colors: [
        color(1.0, 0.80, 0.40), color(1.0, 0.55, 0.25),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(arcGradient, start: CGPoint(x: 512, y: 700), end: CGPoint(x: 512, y: 180), options: [])
    ctx.restoreGState()

    // The focus dot.
    ctx.setFillColor(color(1, 1, 1, 0.92))
    ctx.fillEllipse(in: CGRect(x: center.x - 58, y: center.y - 58, width: 116, height: 116))

    return ctx.makeImage()!
}

/// An image's pixels as straight RGBA bytes in sRGB, so a committed PNG and a fresh rendering are
/// compared in the same form whatever the file stored.
func rgba(_ image: CGImage) -> [UInt8] {
    let width = image.width, height = image.height
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    bytes.withUnsafeMutableBytes { buffer in
        let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    return bytes
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "make-app-icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "cannot write \(url.path)"])
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(domain: "make-app-icon", code: 2, userInfo: [NSLocalizedDescriptionKey: "cannot finish \(url.path)"])
    }
}

func readPNG(at url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

/// The icon set's Contents.json: the ten images, in the order Xcode writes them.
func contentsJSON() -> Data {
    let images = sizes.map { size -> [String: String] in
        ["filename": fileName(points: size.points, scale: size.scale), "idiom": "mac",
         "scale": "\(size.scale)x", "size": "\(size.points)x\(size.points)"]
    }
    let object: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
    return try! JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
}

/// Compares one committed image with a fresh rendering. Returns a reason, or nil when it matches.
func mismatch(committed: CGImage, expectedPixels: Int) -> String? {
    guard committed.width == expectedPixels, committed.height == expectedPixels else {
        return "is \(committed.width)×\(committed.height) px, expected \(expectedPixels)×\(expectedPixels)"
    }
    let fresh = rgba(render(pixels: expectedPixels))
    let stored = rgba(committed)
    var worst = 0
    var loose = 0
    for pixel in 0..<(expectedPixels * expectedPixels) {
        var pixelWorst = 0
        for channel in 0..<4 {
            let delta = abs(Int(fresh[pixel * 4 + channel]) - Int(stored[pixel * 4 + channel]))
            pixelWorst = max(pixelWorst, delta)
        }
        worst = max(worst, pixelWorst)
        if pixelWorst > looseChannelDelta { loose += 1 }
    }
    let fraction = Double(loose) / Double(expectedPixels * expectedPixels)
    if worst > maxChannelDelta {
        return "differs from the master by \(worst)/255 on some pixel (limit \(maxChannelDelta))"
    }
    if fraction > maxLooseFraction {
        return String(format: "differs from the master on %.2f%% of its pixels (limit %.0f%%)",
                      fraction * 100, maxLooseFraction * 100)
    }
    return nil
}

let arguments = CommandLine.arguments
guard arguments.count == 3, ["--write", "--check"].contains(arguments[1]) else {
    FileHandle.standardError.write("usage: make-app-icon.swift --write|--check <AppIcon.appiconset>\n".data(using: .utf8)!)
    exit(2)
}
let folder = URL(fileURLWithPath: arguments[2], isDirectory: true)

if arguments[1] == "--write" {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for size in sizes {
        let name = fileName(points: size.points, scale: size.scale)
        try writePNG(render(pixels: size.points * size.scale), to: folder.appendingPathComponent(name))
        print("wrote \(name)")
    }
    try contentsJSON().write(to: folder.appendingPathComponent("Contents.json"))
    print("wrote Contents.json")
    exit(0)
}

var failures: [String] = []
for size in sizes {
    let name = fileName(points: size.points, scale: size.scale)
    guard let image = readPNG(at: folder.appendingPathComponent(name)) else {
        failures.append("\(name): missing or unreadable")
        continue
    }
    if let reason = mismatch(committed: image, expectedPixels: size.points * size.scale) {
        failures.append("\(name): \(reason)")
    } else {
        print("✓ \(name) matches the master")
    }
}
if let listed = try? Data(contentsOf: folder.appendingPathComponent("Contents.json")),
   let object = try? JSONSerialization.jsonObject(with: listed) as? [String: Any],
   let images = object["images"] as? [[String: Any]] {
    let names = Set(images.compactMap { $0["filename"] as? String })
    let expected = Set(sizes.map { fileName(points: $0.points, scale: $0.scale) })
    if names != expected {
        failures.append("Contents.json lists \(names.sorted()), expected the ten sizes \(expected.sorted())")
    }
} else {
    failures.append("Contents.json: missing or unreadable")
}
if failures.isEmpty {
    print("icon: all ten sizes match the master")
    exit(0)
}
for failure in failures {
    FileHandle.standardError.write("✗ icon \(failure)\n".data(using: .utf8)!)
}
exit(1)
