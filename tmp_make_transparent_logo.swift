import AppKit

let size = NSSize(width: 128, height: 128)
let outPath = "/Users/crizalis_xd/quiz_3.0_app/assets/ui/icons/settings.png"

guard let base = NSImage(systemSymbolName: "gearshape.fill", accessibilityDescription: nil) else {
  fputs("Failed to load SF Symbol gearshape.fill\n", stderr)
  exit(1)
}

let conf = NSImage.SymbolConfiguration(pointSize: 88, weight: .regular)
let symbol = base.withSymbolConfiguration(conf) ?? base

let image = NSImage(size: size)
image.lockFocus()
NSColor.clear.setFill()
NSRect(origin: .zero, size: size).fill()

let tint = NSColor(calibratedRed: 0.96, green: 0.98, blue: 1.0, alpha: 0.96)
let shadow = NSShadow()
shadow.shadowColor = NSColor(calibratedWhite: 0.0, alpha: 0.35)
shadow.shadowBlurRadius = 3
shadow.shadowOffset = NSSize(width: 0, height: -1)
shadow.set()

let target = NSRect(x: 20, y: 20, width: 88, height: 88)
if let tinted = symbol.copy() as? NSImage {
  tinted.lockFocus()
  tint.set()
  NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
  tinted.unlockFocus()
  tinted.draw(in: target)
} else {
  symbol.draw(in: target)
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
  fputs("Failed to encode PNG\n", stderr)
  exit(1)
}

try png.write(to: URL(fileURLWithPath: outPath))
print("Wrote \(outPath)")
