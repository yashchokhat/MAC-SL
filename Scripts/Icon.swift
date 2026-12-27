import AppKit

// Renders the native macOS-style MAC-SL app icon across all 10 standard .iconset sizes
// plus App/Assets/Stack.png so the Dock icon, About screen, and sidebar share one craft.
let path = ".build/AppIcon.iconset"
try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)

func continuousSquircle(rect: CGRect, radius r: CGFloat) -> NSBezierPath {
  // Smooth continuous Apple-style squircle using CGPath rounded rect with continuous corner feel
  return NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)
}

let skyTop = NSColor(srgbRed: 0.420, green: 0.835, blue: 1.0, alpha: 1.0) // #6BD5FF
let neon = NSColor(srgbRed: 0.153, green: 0.663, blue: 1.0, alpha: 1.0) // #27A9FF
let neonDeep = NSColor(srgbRed: 0.043, green: 0.420, blue: 0.855, alpha: 1.0) // #0B6BDA

// Brushed anodized sapphire-titanium chassis colors (like macOS Files / Settings)
let bodyTop = NSColor(srgbRed: 0.196, green: 0.278, blue: 0.388, alpha: 1.0) // #324763
let bodyMid = NSColor(srgbRed: 0.086, green: 0.133, blue: 0.204, alpha: 1.0) // #162234
let bodyBot = NSColor(srgbRed: 0.039, green: 0.063, blue: 0.102, alpha: 1.0) // #0A101A

func renderIcon(px: Int, includeShadow: Bool = true) -> NSBitmapImageRep {
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  guard let ctx = NSGraphicsContext(bitmapImageRep: bitmap) else { return bitmap }
  NSGraphicsContext.current = ctx
  let cg = ctx.cgContext
  let scale = CGFloat(px) / 1024.0
  cg.scaleBy(x: scale, y: scale)

  // Standard macOS App Icon grid: 824×824 centered inside 1024×1024 with subtle Dock drop shadow
  let baseRect = CGRect(x: 100, y: 100, width: 824, height: 824)
  let squircle = continuousSquircle(rect: baseRect, radius: 184)

  if includeShadow && px >= 32 {
    cg.saveGState()
    cg.setShadow(
      offset: CGSize(width: 0, height: -18),
      blur: 34,
      color: NSColor.black.withAlphaComponent(0.55).cgColor)
    NSColor.black.setFill()
    squircle.fill()
    cg.restoreGState()
  }

  // Metallic-glass squircle body gradient
  NSGradient(colorsAndLocations: (bodyTop, 0.0), (bodyMid, 0.46), (bodyBot, 1.0))!
    .draw(in: squircle, angle: -90)

  cg.saveGState()
  squircle.addClip()

  // Upper overhead studio softbox sheen (classic macOS tactile dome feel)
  let topSheen = NSGradient(colors: [
    NSColor.white.withAlphaComponent(0.24),
    NSColor.white.withAlphaComponent(0.06),
    NSColor.clear,
  ])!
  topSheen.draw(
    fromCenter: CGPoint(x: 512, y: 940), radius: 0,
    toCenter: CGPoint(x: 512, y: 690), radius: 520,
    options: [.drawsAfterEndingLocation])

  // Subtle cyan atmospheric bounce behind the stacked decks
  let neonGlow = NSGradient(colors: [
    neon.withAlphaComponent(0.30),
    neonDeep.withAlphaComponent(0.10),
    NSColor.clear,
  ])!
  neonGlow.draw(
    fromCenter: CGPoint(x: 512, y: 515), radius: 0,
    toCenter: CGPoint(x: 512, y: 495), radius: 420,
    options: [.drawsAfterEndingLocation])

  // Precision machined lower deck groove texture (subtle horizontal satin sheen)
  let bottomBounce = NSGradient(colors: [
    neon.withAlphaComponent(0.18),
    NSColor.clear,
  ])!
  bottomBounce.draw(
    fromCenter: CGPoint(x: 512, y: 110), radius: 0,
    toCenter: CGPoint(x: 512, y: 240), radius: 340,
    options: [.drawsAfterEndingLocation])

  // Fine subtle recessed surface border
  let subtlePlate = continuousSquircle(rect: baseRect.insetBy(dx: 28, dy: 28), radius: 158)
  NSGradient(colors: [
    NSColor.white.withAlphaComponent(0.05),
    NSColor.black.withAlphaComponent(0.14),
  ])!.draw(in: subtlePlate, angle: -90)
  NSColor.white.withAlphaComponent(0.07).setStroke()
  subtlePlate.lineWidth = 2.5
  subtlePlate.stroke()

  cg.restoreGState()

  // Crisp outer metallic bevel rim (top catches light, bottom bounces cyan)
  cg.saveGState()
  squircle.addClip()
  let rimStroke = continuousSquircle(rect: baseRect.insetBy(dx: 5, dy: 5), radius: 180)
  NSGradient(colorsAndLocations:
    (NSColor.white.withAlphaComponent(0.50), 0.0),
    (NSColor.white.withAlphaComponent(0.16), 0.35),
    (neon.withAlphaComponent(0.30), 0.82),
    (neon.withAlphaComponent(0.48), 1.0)
  )!.draw(in: rimStroke.strokedCopy(lineWidth: 10), angle: -90)
  cg.restoreGState()

  if px >= 32 {
    // ── Bottom titanium virtualization slab ──
    let deck2Rect = CGRect(x: 294, y: 254, width: 436, height: 58)
    let deck2 = NSBezierPath(roundedRect: deck2Rect, xRadius: 29, yRadius: 29)
    cg.saveGState()
    cg.setShadow(
      offset: CGSize(width: 0, height: -12),
      blur: 22,
      color: NSColor.black.withAlphaComponent(0.65).cgColor)
    NSGradient(colors: [
      NSColor(srgbRed: 0.220, green: 0.310, blue: 0.435, alpha: 1.0),
      NSColor(srgbRed: 0.105, green: 0.160, blue: 0.240, alpha: 1.0),
    ])!.draw(in: deck2, angle: -90)
    cg.restoreGState()
    NSGradient(colors: [
      NSColor.white.withAlphaComponent(0.32),
      neon.withAlphaComponent(0.36),
    ])!.draw(in: deck2.strokedCopy(lineWidth: 4.5), angle: -90)

    // Tiny status LED pill on bottom slab edge
    let led2 = NSBezierPath(roundedRect: CGRect(x: 472, y: 277, width: 80, height: 10), xRadius: 5, yRadius: 5)
    neon.withAlphaComponent(0.55).setFill()
    led2.fill()

    // ── Middle anodized steel-blue virtualization slab ──
    let deck1Rect = CGRect(x: 242, y: 332, width: 540, height: 68)
    let deck1 = NSBezierPath(roundedRect: deck1Rect, xRadius: 34, yRadius: 34)
    cg.saveGState()
    cg.setShadow(
      offset: CGSize(width: 0, height: -14),
      blur: 26,
      color: NSColor.black.withAlphaComponent(0.70).cgColor)
    NSGradient(colors: [
      NSColor(srgbRed: 0.270, green: 0.390, blue: 0.545, alpha: 1.0),
      NSColor(srgbRed: 0.118, green: 0.184, blue: 0.282, alpha: 1.0),
    ])!.draw(in: deck1, angle: -90)
    cg.restoreGState()
    NSGradient(colors: [
      NSColor.white.withAlphaComponent(0.42),
      neon.withAlphaComponent(0.58),
    ])!.draw(in: deck1.strokedCopy(lineWidth: 5.5), angle: -90)

    // Soft specular bar on top of middle slab
    let spec1 = NSBezierPath(roundedRect: CGRect(x: 280, y: 382, width: 464, height: 8), xRadius: 4, yRadius: 4)
    NSColor.white.withAlphaComponent(0.18).setFill()
    spec1.fill()

    // ── Hero Top Glass Card (sculpted like Apple Files / Terminal centerpiece) ──
    let badgeRect = CGRect(x: 186, y: 424, width: 652, height: 302)
    let badge = NSBezierPath(roundedRect: badgeRect, xRadius: 68, yRadius: 68)

    // Deep grounded drop shadow + cyan ambient halo
    cg.saveGState()
    cg.setShadow(
      offset: CGSize(width: 0, height: -20),
      blur: 40,
      color: NSColor.black.withAlphaComponent(0.78).cgColor)
    NSColor.black.setFill()
    badge.fill()
    cg.restoreGState()

    cg.saveGState()
    cg.setShadow(
      offset: CGSize(width: 0, height: -4),
      blur: 32,
      color: neon.withAlphaComponent(0.42).cgColor)
    NSGradient(colorsAndLocations:
      (NSColor(srgbRed: 0.130, green: 0.195, blue: 0.295, alpha: 1.0), 0.0),
      (NSColor(srgbRed: 0.055, green: 0.094, blue: 0.155, alpha: 1.0), 0.52),
      (NSColor(srgbRed: 0.024, green: 0.043, blue: 0.078, alpha: 1.0), 1.0)
    )!.draw(in: badge, angle: -90)
    cg.restoreGState()

    // Crisp glass upper reflection inside hero card
    cg.saveGState()
    badge.addClip()
    let glassRect = CGRect(x: badgeRect.minX - 20, y: badgeRect.midY + 8, width: badgeRect.width + 40, height: badgeRect.height * 0.65)
    let glassCurve = NSBezierPath(ovalIn: glassRect)
    NSGradient(colors: [
      NSColor.white.withAlphaComponent(0.18),
      NSColor.white.withAlphaComponent(0.03),
    ])!.draw(in: glassCurve, angle: -90)

    // Subtle terminal prompt dots in upper-left of glass card (minimal native accent)
    for (idx, alpha) in [(0, 0.35), (1, 0.25), (2, 0.18)] {
      let d = NSBezierPath(ovalIn: CGRect(x: badgeRect.minX + 46 + CGFloat(idx * 24), y: badgeRect.maxY - 46, width: 12, height: 12))
      (idx == 0 ? skyTop : NSColor.white).withAlphaComponent(alpha).setFill()
      d.fill()
    }
    cg.restoreGState()

    // Luminous multi-stop cyan & white bevel border on hero card
    let borderOuter = NSBezierPath(roundedRect: badgeRect, xRadius: 68, yRadius: 68)
    borderOuter.append(NSBezierPath(roundedRect: badgeRect.insetBy(dx: 16, dy: 16), xRadius: 52, yRadius: 52))
    borderOuter.windingRule = .evenOdd
    NSGradient(colorsAndLocations:
      (skyTop, 0.0),
      (neon, 0.45),
      (neonDeep, 1.0)
    )!.draw(in: borderOuter, angle: -90)

    // Ultra-crisp razor inner specular rim
    let innerHighlight = NSBezierPath(roundedRect: badgeRect.insetBy(dx: 17, dy: 17), xRadius: 51, yRadius: 51)
    NSColor.white.withAlphaComponent(0.24).setStroke()
    innerHighlight.lineWidth = 2.5
    innerHighlight.stroke()

    // ── Tactile Engraved MAC-SL Typography ──
    let font = NSFont.systemFont(ofSize: 134, weight: .black)
    let macStr = NSAttributedString(
      string: "MAC-",
      attributes: [.font: font, .foregroundColor: NSColor.white, .kern: -2.0])
    let slStr = NSAttributedString(
      string: "SL",
      attributes: [.font: font, .foregroundColor: skyTop, .kern: -2.0])
    let totalW = macStr.size().width + slStr.size().width
    let tx = badgeRect.midX - totalW / 2
    let ty = badgeRect.midY - macStr.size().height / 2 - 5

    cg.saveGState()
    cg.setShadow(
      offset: CGSize(width: 0, height: -5),
      blur: 14,
      color: NSColor.black.withAlphaComponent(0.65).cgColor)
    macStr.draw(at: CGPoint(x: tx, y: ty))
    cg.restoreGState()

    cg.saveGState()
    cg.setShadow(
      offset: CGSize(width: 0, height: 0),
      blur: 22,
      color: neon.withAlphaComponent(0.65).cgColor)
    slStr.draw(at: CGPoint(x: tx + macStr.size().width, y: ty))
    cg.restoreGState()
  } else {
    // Minimal crisp 16×16 menu-bar/list icon: 3 luminous stacked virtualization layers
    let bar1 = NSBezierPath(roundedRect: CGRect(x: 200, y: 560, width: 624, height: 220), xRadius: 68, yRadius: 68)
    skyTop.setFill()
    bar1.fill()
    let bar2 = NSBezierPath(roundedRect: CGRect(x: 270, y: 370, width: 484, height: 118), xRadius: 59, yRadius: 59)
    neon.setFill()
    bar2.fill()
    let bar3 = NSBezierPath(roundedRect: CGRect(x: 348, y: 210, width: 328, height: 96), xRadius: 48, yRadius: 48)
    neonDeep.setFill()
    bar3.fill()
  }

  NSGraphicsContext.current = nil
  return bitmap
}

extension NSBezierPath {
  func strokedCopy(lineWidth: CGFloat) -> NSBezierPath {
    let cgPath = self.cgPath
    let stroked = cgPath.copy(
      strokingWithWidth: lineWidth, lineCap: .round, lineJoin: .round, miterLimit: 2)
    return NSBezierPath(cgPath: stroked)
  }
}

for size in [16, 32, 128, 256, 512] {
  for mult in [1, 2] {
    let px = size * mult
    let bitmap = renderIcon(px: px, includeShadow: true)
    let file = "icon_\(size)x\(size)" + (mult == 2 ? "@2x" : "") + ".png"
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: path + "/" + file))
  }
}

// Keep App/Assets/Stack.png synced as a crisp 1024×1024 transparent-outer native icon
let stackBitmap = renderIcon(px: 1024, includeShadow: false)
try stackBitmap.representation(using: .png, properties: [:])!.write(
  to: URL(fileURLWithPath: "App/Assets/Stack.png"))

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
