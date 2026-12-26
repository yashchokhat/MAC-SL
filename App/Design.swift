import AppKit
import SwiftUI

extension Color {
  init(hex: Int) {
    self.init(
      red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
      blue: Double(hex & 255) / 255)
  }
  static let neon = Color(hex: 0x27A9FF)
  static let muted = Color.white.opacity(0.65)
  static let ink = Color.black
}
struct Sky: View {
  var tour: Bool
  var body: some View {
    ZStack {
      Color.black
      if tour {
        RadialGradient(
          colors: [Color.white.opacity(0.13), .clear], center: UnitPoint(x: 0.76, y: 0.49),
          startRadius: 0, endRadius: 390)
      } else {
        RadialGradient(
          colors: [Color.neon.opacity(0.10), .clear], center: .topLeading, startRadius: 0,
          endRadius: 340)
      }
    }.ignoresSafeArea()
  }
}
extension View {
  func glass(_ radius: CGFloat = 18, _ alpha: Double = 0.08) -> some View {
    self.background(
      .white.opacity(alpha), in: RoundedRectangle(cornerRadius: radius, style: .continuous)
    )
    .overlay(
      RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(
        LinearGradient(
          colors: [.white.opacity(0.2), .white.opacity(0.075), .white.opacity(0.115)],
          startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8))
  }
}
struct MainButton: ButtonStyle {
  var scale: CGFloat = 1
  @Environment(\.isEnabled) var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 14 * scale, weight: .semibold)).foregroundStyle(
      Color.ink
    )
    .padding(.horizontal, 22 * scale).frame(height: 43 * scale)
    .background(
      LinearGradient(
        colors: [Color.neon, Color.neon.opacity(0.9)], startPoint: .topLeading,
        endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 11 * scale)
    )
    .shadow(color: Color.neon.opacity(0.21), radius: 12, y: 4)
    .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    .scaleEffect(configuration.isPressed ? 0.97 : 1)
    .animation(.smooth(duration: 0.16), value: configuration.isPressed)
  }
}
struct Brand: View {
  var scale: CGFloat = 1
  var body: some View {
    Asset(name: "Stack", size: 58 * scale)
      .accessibilityLabel("MAC-SL")
  }
}
struct DistroIcon: View {
  let d: Distro
  var body: some View {
    ZStack {
      Circle().fill(Color.white.opacity(0.07))
      switch d.mark {
      case "ubuntu":
        Circle().stroke(.white, lineWidth: 2.6).frame(width: 17, height: 17)
        ForEach(0..<3) { i in
          Circle().fill(.white).frame(width: 5.8, height: 5.8).overlay(
            Circle().stroke(Color.black, lineWidth: 1.6)
          )
          .offset(x: -10.5).rotationEffect(.degrees(Double(i) * 120))
        }
      case "debian":
        Path { p in
          for i in 0...130 {
            let r = Double(i) / 10
            let a = Double(i) / 11.7 - 0.35
            let pt = CGPoint(x: 18 + r * cos(a), y: 17 - r * sin(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
          }
        }.stroke(.white, style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
      case "rocky": Image(systemName: "mountain.2.circle.fill").font(.system(size: 17))
      case "arch": Image(systemName: "triangle.fill").font(.system(size: 15, weight: .bold))
      case "docker": Image(systemName: "shippingbox.fill").font(.system(size: 16, weight: .medium))
      case "k3s": Image(systemName: "hexagon.fill").font(.system(size: 16, weight: .medium))
      case "f": Text("ƒ").font(.system(size: 29, weight: .bold, design: .rounded)).offset(y: -2)
      default: Image(systemName: d.mark).font(.system(size: 17, weight: .medium))
      }
    }.frame(width: 36, height: 36).foregroundStyle(.primary)
  }
}

struct QuietButton: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 13, weight: .medium))
      .padding(.horizontal, 13).frame(height: 36).glass(9, configuration.isPressed ? 0.13 : 0.055)
      .opacity(enabled ? 1 : 0.4)
  }
}
struct Cap: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text.uppercased()).tracking(1.35).font(.system(size: 10, weight: .semibold))
      .foregroundStyle(Color.muted)
  }
}
struct Highlight: ViewModifier {
  let active: Bool
  @ViewState private var hover = false
  func body(content: Content) -> some View {
    content.background(
      active ? Color.neon.opacity(0.12) : Color.white.opacity(hover ? 0.086 : 0.035),
      in: RoundedRectangle(cornerRadius: 12)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12).stroke(
        active ? Color.neon.opacity(0.95) : .white.opacity(hover ? 0.24 : 0.1),
        lineWidth: active ? 1.2 : 0.8)
    )
    .contentShape(Rectangle()).onHover { hover = $0 }.animation(
      .easeOut(duration: 0.16), value: hover
    ).animation(.easeOut(duration: 0.2), value: active)
  }
}

struct MachineArt: View {
  let distro: Distro
  let running: Bool
  var body: some View {
    ZStack {
      Canvas { context, size in
        for y in stride(from: 9.0, to: size.height, by: 15) {
          for x in stride(from: 9.0, to: size.width, by: 15) {
            context.fill(
              Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)),
              with: .color(running ? Color.neon.opacity(0.30) : .white.opacity(0.22)))
          }
        }
      }.mask(
        RadialGradient(
          colors: [Color.white, .clear], center: .center, startRadius: 50, endRadius: 190))
      Circle()
        .stroke(
          (running ? Color.neon : Color.white).opacity(0.20),
          style: StrokeStyle(lineWidth: 1.2, dash: [6, 6])
        )
        .frame(width: 172, height: 172)
      Circle()
        .fill(
          RadialGradient(
            colors: [(running ? Color.neon : Color.white).opacity(0.16), .clear],
            center: .center, startRadius: 10, endRadius: 90)
        )
        .frame(width: 160, height: 160)
      DistroIcon(d: distro)
        .scaleEffect(2.6)
        .foregroundStyle(running ? Color.neon : .white)
        .shadow(color: (running ? Color.neon : .white).opacity(0.32), radius: 16)
    }
    .accessibilityHidden(true)
  }
}
