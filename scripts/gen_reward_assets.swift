import AppKit

let fm = FileManager.default

func ensureDir(_ path: String) {
    try? fm.createDirectory(atPath: path, withIntermediateDirectories: true)
}

func savePNG(_ image: NSImage, to path: String) {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        print("Failed to encode PNG: \(path)")
        return
    }
    do {
        try png.write(to: URL(fileURLWithPath: path))
        print("Wrote \(path)")
    } catch {
        print("Write failed \(path): \(error)")
    }
}

func draw(size: CGSize, _ block: (CGContext) -> Void) -> NSImage {
    let image = NSImage(size: size)
    image.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus(); return image
    }
    ctx.clear(CGRect(origin: .zero, size: size))
    block(ctx)
    image.unlockFocus()
    return image
}

func gradient(_ ctx: CGContext, rect: CGRect, colors: [NSColor], start: CGPoint, end: CGPoint) {
    let cg = colors.map { $0.cgColor } as CFArray
    guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cg, locations: nil) else { return }
    ctx.drawLinearGradient(grad, start: start, end: end, options: [])
}

func radial(_ ctx: CGContext, center: CGPoint, radius: CGFloat, colors: [NSColor]) {
    let cg = colors.map { $0.cgColor } as CFArray
    guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cg, locations: [0,1]) else { return }
    ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: .drawsAfterEndLocation)
}

let root = "/Users/crizalis_xd/quiz_3.0_app"
ensureDir("\(root)/assets/fx")
ensureDir("\(root)/assets/ui")

// coin.png 128x128
let coin = draw(size: .init(width: 128, height: 128)) { ctx in
    let rect = CGRect(x: 10, y: 10, width: 108, height: 108)
    ctx.setShadow(offset: .zero, blur: 14, color: NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.2, alpha: 0.45).cgColor)
    ctx.addEllipse(in: rect)
    ctx.clip()
    gradient(ctx, rect: rect,
             colors: [
                NSColor(calibratedRed: 1.0, green: 0.92, blue: 0.45, alpha: 1),
                NSColor(calibratedRed: 0.98, green: 0.75, blue: 0.15, alpha: 1)
             ],
             start: CGPoint(x: rect.minX, y: rect.maxY),
             end: CGPoint(x: rect.maxX, y: rect.minY))
    ctx.resetClip()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.setStrokeColor(NSColor(calibratedRed: 0.82, green: 0.54, blue: 0.10, alpha: 1).cgColor)
    ctx.setLineWidth(6)
    ctx.strokeEllipse(in: rect)

    // inner shine
    radial(ctx, center: CGPoint(x: 58, y: 80), radius: 42,
           colors: [NSColor.white.withAlphaComponent(0.55), NSColor.white.withAlphaComponent(0.0)])

    // coin symbol
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.boldSystemFont(ofSize: 54),
        .foregroundColor: NSColor(calibratedRed: 0.55, green: 0.34, blue: 0.05, alpha: 1)
    ]
    let str = NSAttributedString(string: "$", attributes: attrs)
    str.draw(at: CGPoint(x: 46, y: 33))
}
savePNG(coin, to: "\(root)/assets/fx/coin.png")

// coin_trail.png 128x64
let trail = draw(size: .init(width: 128, height: 64)) { ctx in
    radial(ctx, center: CGPoint(x: 34, y: 32), radius: 34,
           colors: [NSColor(calibratedRed: 1, green: 0.9, blue: 0.45, alpha: 0.85), .clear])
    radial(ctx, center: CGPoint(x: 68, y: 32), radius: 24,
           colors: [NSColor(calibratedRed: 1, green: 0.8, blue: 0.35, alpha: 0.55), .clear])
    radial(ctx, center: CGPoint(x: 96, y: 32), radius: 18,
           colors: [NSColor(calibratedRed: 1, green: 0.72, blue: 0.25, alpha: 0.35), .clear])
}
savePNG(trail, to: "\(root)/assets/fx/coin_trail.png")

// spark.png 64x64
let spark = draw(size: .init(width: 64, height: 64)) { ctx in
    radial(ctx, center: CGPoint(x: 32, y: 32), radius: 28,
           colors: [NSColor(calibratedRed: 0.85, green: 0.95, blue: 1, alpha: 0.95), .clear])
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
    ctx.setLineWidth(3)
    ctx.move(to: CGPoint(x: 32, y: 8)); ctx.addLine(to: CGPoint(x: 32, y: 56)); ctx.strokePath()
    ctx.move(to: CGPoint(x: 8, y: 32)); ctx.addLine(to: CGPoint(x: 56, y: 32)); ctx.strokePath()
    ctx.setLineWidth(2)
    ctx.move(to: CGPoint(x: 16, y: 16)); ctx.addLine(to: CGPoint(x: 48, y: 48)); ctx.strokePath()
    ctx.move(to: CGPoint(x: 48, y: 16)); ctx.addLine(to: CGPoint(x: 16, y: 48)); ctx.strokePath()
}
savePNG(spark, to: "\(root)/assets/fx/spark.png")

// xp_orb.png 128x128
let xpOrb = draw(size: .init(width: 128, height: 128)) { ctx in
    let rect = CGRect(x: 12, y: 12, width: 104, height: 104)
    ctx.setShadow(offset: .zero, blur: 16, color: NSColor(calibratedRed: 0.35, green: 0.80, blue: 1.0, alpha: 0.55).cgColor)
    ctx.addEllipse(in: rect)
    ctx.clip()
    gradient(ctx, rect: rect,
             colors: [
                NSColor(calibratedRed: 0.70, green: 0.95, blue: 1.0, alpha: 1),
                NSColor(calibratedRed: 0.20, green: 0.55, blue: 0.98, alpha: 1)
             ],
             start: CGPoint(x: rect.minX, y: rect.maxY),
             end: CGPoint(x: rect.maxX, y: rect.minY))
    ctx.resetClip()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.setStrokeColor(NSColor(calibratedRed: 0.15, green: 0.45, blue: 0.9, alpha: 1).cgColor)
    ctx.setLineWidth(5)
    ctx.strokeEllipse(in: rect)
    radial(ctx, center: CGPoint(x: 52, y: 82), radius: 36,
           colors: [NSColor.white.withAlphaComponent(0.65), .clear])

    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.boldSystemFont(ofSize: 44),
        .foregroundColor: NSColor.white.withAlphaComponent(0.95)
    ]
    NSAttributedString(string: "XP", attributes: attrs).draw(at: CGPoint(x: 36, y: 40))
}
savePNG(xpOrb, to: "\(root)/assets/fx/xp_orb.png")

// xp_glow.png 160x48
let xpGlow = draw(size: .init(width: 160, height: 48)) { ctx in
    let r = CGRect(x: 4, y: 10, width: 152, height: 28)
    let path = NSBezierPath(roundedRect: r, xRadius: 14, yRadius: 14)
    ctx.addPath(path.cgPath)
    ctx.clip()
    gradient(ctx, rect: r,
             colors: [
                NSColor(calibratedRed: 0.5, green: 0.88, blue: 1.0, alpha: 0.95),
                NSColor(calibratedRed: 0.2, green: 0.6, blue: 1.0, alpha: 0.95)
             ],
             start: CGPoint(x: r.minX, y: r.midY),
             end: CGPoint(x: r.maxX, y: r.midY))
    ctx.resetClip()
    ctx.setShadow(offset: .zero, blur: 12, color: NSColor(calibratedRed: 0.4, green: 0.85, blue: 1, alpha: 0.65).cgColor)
    ctx.addPath(path.cgPath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.45).cgColor)
    ctx.setLineWidth(2)
    ctx.strokePath()
}
savePNG(xpGlow, to: "\(root)/assets/fx/xp_glow.png")

// ui icons
let goldIcon = draw(size: .init(width: 72, height: 72)) { ctx in
    let rect = CGRect(x: 8, y: 8, width: 56, height: 56)
    ctx.addEllipse(in: rect)
    ctx.clip()
    gradient(ctx, rect: rect,
             colors: [NSColor(calibratedRed: 1.0, green: 0.92, blue: 0.45, alpha: 1), NSColor(calibratedRed: 0.98, green: 0.75, blue: 0.15, alpha: 1)],
             start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY))
    ctx.resetClip()
    ctx.setStrokeColor(NSColor(calibratedRed: 0.82, green: 0.54, blue: 0.10, alpha: 1).cgColor)
    ctx.setLineWidth(4)
    ctx.strokeEllipse(in: rect)
}
savePNG(goldIcon, to: "\(root)/assets/ui/gold_icon.png")

let xpFill = draw(size: .init(width: 300, height: 24)) { ctx in
    let r = CGRect(x: 2, y: 4, width: 296, height: 16)
    let path = NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8)
    ctx.addPath(path.cgPath)
    ctx.clip()
    gradient(ctx, rect: r,
             colors: [NSColor(calibratedRed: 0.65, green: 0.92, blue: 1.0, alpha: 1), NSColor(calibratedRed: 0.32, green: 0.72, blue: 1.0, alpha: 1)],
             start: CGPoint(x: r.minX, y: r.midY), end: CGPoint(x: r.maxX, y: r.midY))
    ctx.resetClip()
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
    ctx.setLineWidth(2)
    ctx.addPath(path.cgPath)
    ctx.strokePath()
}
savePNG(xpFill, to: "\(root)/assets/ui/xp_bar_fill.png")

print("Done")
