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
      LinearGradient(
        colors: [Color(hex: 0x0C0F14), Color(hex: 0x07090D), Color(hex: 0x040507)],
        startPoint: .top, endPoint: .bottom)
      if tour {
        RadialGradient(
          colors: [Color(hex: 0x9FB6D4).opacity(0.14), .clear], center: UnitPoint(x: 0.76, y: 0.49),
          startRadius: 0, endRadius: 420)
      } else {
        RadialGradient(
          colors: [Color.neon.opacity(0.11), Color(hex: 0x223044).opacity(0.08), .clear],
          center: .topLeading, startRadius: 0, endRadius: 460)
        RadialGradient(
          colors: [Color.white.opacity(0.035), .clear],
          center: UnitPoint(x: 0.85, y: 0.08), startRadius: 0, endRadius: 380)
      }
    }.ignoresSafeArea()
  }
}
extension View {
  func glass(_ radius: CGFloat = 18, _ alpha: Double = 0.08) -> some View {
    let topAlpha = min(0.95, max(0.28, alpha * 5.2 + 0.24))
    let botAlpha = min(0.92, max(0.22, alpha * 3.6 + 0.16))
    return self.background(
      LinearGradient(
        colors: [
          Color(hex: 0x1D222B).opacity(topAlpha),
          Color(hex: 0x10141B).opacity(botAlpha),
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing),
      in: RoundedRectangle(cornerRadius: radius, style: .continuous)
    )
    .overlay(
      RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(
        LinearGradient(
          colors: [
            Color.white.opacity(0.26),
            Color.white.opacity(0.06),
            Color.white.opacity(0.12),
          ],
          startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.85))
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
        colors: [Color(hex: 0x45BCFF), Color.neon, Color(hex: 0x168CE0)],
        startPoint: .top, endPoint: .bottom),
      in: RoundedRectangle(cornerRadius: 11 * scale, style: .continuous)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 11 * scale, style: .continuous).stroke(
        LinearGradient(
          colors: [Color.white.opacity(0.42), Color.white.opacity(0.08), .clear],
          startPoint: .top, endPoint: .bottom),
        lineWidth: 0.9))
    .shadow(color: Color.neon.opacity(0.26), radius: 12, y: 4)
    .opacity(enabled ? (configuration.isPressed ? 0.82 : 1) : 0.4)
    .scaleEffect(configuration.isPressed ? 0.975 : 1)
    .animation(.smooth(duration: 0.16), value: configuration.isPressed)
  }
}
struct BrandLogo: View {
  var width: CGFloat = 112
  var body: some View {
    let h = width * 0.72
    let topH = h * 0.56
    let midH = h * 0.145
    let botH = h * 0.135
    let gap = h * 0.055
    VStack(spacing: gap) {
      ZStack {
        RoundedRectangle(cornerRadius: topH * 0.24, style: .continuous)
          .fill(
            LinearGradient(
              colors: [Color(hex: 0x0C1522), Color(hex: 0x070D16)],
              startPoint: .topLeading, endPoint: .bottomTrailing))
        RoundedRectangle(cornerRadius: topH * 0.24, style: .continuous)
          .strokeBorder(Color.neon, lineWidth: max(1.4, width * 0.022))
        HStack(spacing: 0) {
          Text("MAC-").foregroundStyle(.white)
          Text("SL").foregroundStyle(Color.neon)
        }
        .font(.system(size: topH * 0.48, weight: .heavy, design: .rounded))
        .tracking(-0.4)
      }
      .frame(width: width, height: topH)
      .shadow(color: Color.neon.opacity(0.24), radius: width * 0.08, y: 2)

      RoundedRectangle(cornerRadius: midH * 0.45, style: .continuous)
        .fill(Color(hex: 0x162436))
        .overlay(
          RoundedRectangle(cornerRadius: midH * 0.45, style: .continuous)
            .strokeBorder(Color.neon.opacity(0.32), lineWidth: max(0.8, width * 0.008)))
        .frame(width: width * 0.84, height: midH)

      RoundedRectangle(cornerRadius: botH * 0.45, style: .continuous)
        .fill(Color(hex: 0x1E3048))
        .overlay(
          RoundedRectangle(cornerRadius: botH * 0.45, style: .continuous)
            .strokeBorder(Color.neon.opacity(0.20), lineWidth: max(0.7, width * 0.007)))
        .frame(width: width * 0.68, height: botH)
    }
    .accessibilityLabel("MAC-SL")
  }
}

struct Brand: View {
  var scale: CGFloat = 1
  var body: some View {
    BrandLogo(width: 96 * scale)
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
      .padding(.horizontal, 13).frame(height: 36)
      .background(
        LinearGradient(
          colors: [
            Color(hex: configuration.isPressed ? 0x2A3240 : 0x222833).opacity(0.75),
            Color(hex: 0x13171F).opacity(0.75),
          ],
          startPoint: .top, endPoint: .bottom),
        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(
          LinearGradient(
            colors: [.white.opacity(0.24), .white.opacity(0.06), .white.opacity(0.11)],
            startPoint: .topLeading, endPoint: .bottomTrailing),
          lineWidth: 0.8))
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
      LinearGradient(
        colors: active
          ? [Color.neon.opacity(0.18), Color(hex: 0x122638).opacity(0.65)]
          : [
            Color(hex: hover ? 0x262D38 : 0x1A1F28).opacity(hover ? 0.72 : 0.56),
            Color(hex: hover ? 0x171C24 : 0x10141A).opacity(hover ? 0.68 : 0.52),
          ],
        startPoint: .topLeading, endPoint: .bottomTrailing),
      in: RoundedRectangle(cornerRadius: 12, style: .continuous)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(
        LinearGradient(
          colors: active
            ? [Color.neon.opacity(0.95), Color.neon.opacity(0.45), Color.neon.opacity(0.75)]
            : [
              .white.opacity(hover ? 0.30 : 0.16),
              .white.opacity(hover ? 0.08 : 0.045),
              .white.opacity(hover ? 0.16 : 0.09),
            ],
          startPoint: .topLeading, endPoint: .bottomTrailing),
        lineWidth: active ? 1.15 : 0.8)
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

struct LoadingSpinner: View {
  var body: some View {
    ProgressView()
      .progressViewStyle(.circular)
      .controlSize(.regular)
  }
}

struct FlowStepper: View {
  let steps: [String]
  @Binding var current: Int
  var canAdvance: (Int) -> Bool = { _ in true }

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(steps.enumerated()), id: \.offset) { idx, title in
        let done = idx < current
        let active = idx == current
        let allowed = idx <= current || (idx == current + 1 && canAdvance(current))
        Button {
          if allowed { current = idx }
        } label: {
          HStack(spacing: 8) {
            ZStack {
              Circle()
                .fill(
                  done
                    ? Color.neon.opacity(0.22)
                    : active ? Color.neon : Color.white.opacity(0.08))
              Circle()
                .stroke(
                  (done || active) ? Color.neon : Color.white.opacity(0.18), lineWidth: 1)
              if done {
                Image(systemName: "checkmark")
                  .font(.system(size: 10, weight: .heavy))
                  .foregroundStyle(Color.neon)
              } else {
                Text("\(idx + 1)")
                  .font(.system(size: 11, weight: .bold, design: .monospaced))
                  .foregroundStyle(active ? Color.ink : Color.muted)
              }
            }
            .frame(width: 24, height: 24)
            Text(title)
              .font(.system(size: 12.5, weight: active ? .semibold : .medium))
              .foregroundStyle(active ? .white : (done ? Color.neon : Color.muted))
              .lineLimit(1)
              .fixedSize()
          }
          .padding(.horizontal, 10)
          .padding(.vertical, 6)
          .background(
            active ? Color.neon.opacity(0.12) : Color.clear,
            in: Capsule())
          .contentShape(Capsule())
        }
        .disabled(!allowed)
        if idx < steps.count - 1 {
          Rectangle()
            .fill(done ? Color.neon.opacity(0.55) : Color.white.opacity(0.12))
            .frame(height: 1.5)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
        }
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 8)
    .glass(14, 0.04)
  }
}
