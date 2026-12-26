import AppKit

// Renders the crisp vector MAC-SL macOS app icon across all 10 standard .iconset sizes.
let path = ".build/AppIcon.iconset"
try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)

let neon = NSColor(srgbRed: 0.153, green: 0.663, blue: 1.0, alpha: 1.0) // #27A9FF
let bgTop = NSColor(srgbRed: 0.055, green: 0.090, blue: 0.149, alpha: 1.0) // #0E1726
let bgBottom = NSColor(srgbRed: 0.012, green: 0.024, blue: 0.043, alpha: 1.0) // #03060B
let cardFill = NSColor(srgbRed: 0.047, green: 0.082, blue: 0.133, alpha: 1.0) // #0C1522
let deck1Fill = NSColor(srgbRed: 0.086, green: 0.141, blue: 0.212, alpha: 1.0) // #162436
let deck2Fill = NSColor(srgbRed: 0.118, green: 0.188, blue: 0.282, alpha: 1.0) // #1E3048

for size in [16, 32, 128, 256, 512] {
  for mult in [1, 2] {
    let px = size * mult
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    guard let ctx = NSGraphicsContext(bitmapImageRep: bitmap) else { continue }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    let scale = CGFloat(px) / 1024.0
    cg.scaleBy(x: scale, y: scale)

    // macOS squircle base
    let baseRect = CGRect(x: 76, y: 76, width: 872, height: 872)
    let squircle = NSBezierPath(roundedRect: baseRect, xRadius: 204, yRadius: 204)
    NSGradient(colors: [bgTop, bgBottom])!.draw(in: squircle, angle: -90)

    // Subtle neon cyan ambient glow clipped to squircle
    cg.saveGState()
    squircle.addClip()
    let glow = NSGradient(colors: [neon.withAlphaComponent(0.24), neon.withAlphaComponent(0.0)])!
    glow.draw(
      fromCenter: CGPoint(x: 512, y: 690), radius: 10,
      toCenter: CGPoint(x: 512, y: 540), radius: 460,
      options: [.drawsAfterEndingLocation])
    cg.restoreGState()

    // Crisp rim highlight
    NSColor.white.withAlphaComponent(0.20).setStroke()
    squircle.lineWidth = 8
    squircle.stroke()
    neon.withAlphaComponent(0.18).setStroke()
    let innerRim = NSBezierPath(
      roundedRect: baseRect.insetBy(dx: 8, dy: 8), xRadius: 196, yRadius: 196)
    innerRim.lineWidth = 3
    innerRim.stroke()

    // Stacked virtualization deck bars (matches BrandLogo in App/Design.swift)
    let deck2 = NSBezierPath(
      roundedRect: CGRect(x: 274, y: 248, width: 476, height: 54), xRadius: 27, yRadius: 27)
    deck2Fill.setFill()
    deck2.fill()
    neon.withAlphaComponent(0.28).setStroke()
    deck2.lineWidth = 5
    deck2.stroke()

    let deck1 = NSBezierPath(
      roundedRect: CGRect(x: 222, y: 318, width: 580, height: 60), xRadius: 30, yRadius: 30)
    deck1Fill.setFill()
    deck1.fill()
    neon.withAlphaComponent(0.45).setStroke()
    deck1.lineWidth = 6
    deck1.stroke()

    // Primary badge container
    let badgeRect = CGRect(x: 168, y: 404, width: 688, height: 292)
    let badge = NSBezierPath(roundedRect: badgeRect, xRadius: 64, yRadius: 64)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 32, color: neon.withAlphaComponent(0.32).cgColor)
    cardFill.setFill()
    badge.fill()
    cg.restoreGState()
    neon.setStroke()
    badge.lineWidth = 18
    badge.stroke()

    // Crisp MAC-SL typography (omit tiny unreadable sub-text at 16px)
    if px >= 32 {
      let font = NSFont.systemFont(ofSize: 152, weight: .black)
      let attr = NSMutableAttributedString(
        string: "MAC-",
        attributes: [
          .font: font,
          .foregroundColor: NSColor.white,
          .kern: -2.0,
        ])
      attr.append(
        NSAttributedString(
          string: "SL",
          attributes: [
            .font: font,
            .foregroundColor: neon,
            .kern: -2.0,
          ]))
      let textSize = attr.size()
      let tx = badgeRect.midX - textSize.width / 2
      let ty = badgeRect.midY - textSize.height / 2 + 4
      attr.draw(at: CGPoint(x: tx, y: ty))
    } else {
      // High-contrast minimal terminal glyph at 16x16
      let dot = NSBezierPath(ovalIn: CGRect(x: 422, y: 460, width: 180, height: 180))
      neon.setFill()
      dot.fill()
    }

    NSGraphicsContext.current = nil
    let file = "icon_\(size)x\(size)" + (mult == 2 ? "@2x" : "") + ".png"
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: path + "/" + file))
  }
}

func chunk(_ type: String, _ bytes: Data) -> Data {
  var length = UInt32(bytes.count + 8).bigEndian
  return Data(type.utf8) + withUnsafeBytes(of: &length) { Data($0) } + bytes
}

var contents = Data()
for (key, name) in [
  ("icp4", "16x16"), ("ic11", "16x16@2x"), ("icp5", "32x32"), ("ic12", "32x32@2x"),
  ("ic07", "128x128"), ("ic13", "128x128@2x"), ("ic08", "256x256"), ("ic14", "256x256@2x"),
  ("ic09", "512x512"), ("ic10", "512x512@2x"),
] {
  contents += chunk(
    key, try Data(contentsOf: URL(fileURLWithPath: path + "/icon_" + name + ".png")))
}
try chunk("icns", contents).write(to: URL(fileURLWithPath: ".build/AppIcon.icns"))
