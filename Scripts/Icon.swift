import AppKit

let path = ".build/AppIcon.iconset"
try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for mult in [1, 2] {
    let px = size * mult
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = CGFloat(px) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    func panel(_ rect: CGRect, _ radius: CGFloat, _ colors: [NSColor]) {
      let p = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
      NSGradient(colors: colors)!.draw(in: p, angle: -48)
      NSColor.white.withAlphaComponent(0.32).setStroke()
      p.lineWidth = 7
      p.stroke()
    }
    panel(
      CGRect(x: 76, y: 76, width: 872, height: 872), 200,
      [NSColor(white: 0.14, alpha: 1), .black])
    NSGraphicsContext.current!.imageInterpolation = .high
    NSImage(contentsOfFile: "App/Assets/Stack.png")!.draw(
      in: CGRect(x: 118, y: 118, width: 788, height: 788),
      from: .zero, operation: .sourceOver, fraction: 1)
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
