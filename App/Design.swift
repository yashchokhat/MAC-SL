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
        RoundedRectangle(cornerRadius: topH * 0.26, style: .continuous)
          .fill(
            LinearGradient(
              colors: [Color(hex: 0x20314A), Color(hex: 0x0C1522), Color(hex: 0x060B14)],
              startPoint: .top, endPoint: .bottom))
        RoundedRectangle(cornerRadius: topH * 0.26, style: .continuous)
          .fill(
            LinearGradient(
              colors: [Color.white.opacity(0.16), Color.white.opacity(0.02), .clear],
              startPoint: .top, endPoint: .center))
        RoundedRectangle(cornerRadius: topH * 0.26, style: .continuous)
          .strokeBorder(
            LinearGradient(
              colors: [Color(hex: 0x6BD5FF), Color.neon, Color(hex: 0x0B6BDA)],
              startPoint: .top, endPoint: .bottom),
            lineWidth: max(1.5, width * 0.024))
        HStack(spacing: 0) {
          Text("MAC-").foregroundStyle(.white)
          Text("SL").foregroundStyle(
            LinearGradient(
              colors: [Color(hex: 0x7CE0FF), Color.neon],
              startPoint: .top, endPoint: .bottom))
        }
        .font(.system(size: topH * 0.47, weight: .black, design: .rounded))
        .tracking(-0.4)
        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
      }
      .frame(width: width, height: topH)
      .shadow(color: Color.neon.opacity(0.32), radius: width * 0.09, y: 2)

      RoundedRectangle(cornerRadius: midH * 0.48, style: .continuous)
        .fill(
          LinearGradient(
            colors: [Color(hex: 0x3D5B82), Color(hex: 0x1A293F)],
            startPoint: .top, endPoint: .bottom))
        .overlay(
          RoundedRectangle(cornerRadius: midH * 0.48, style: .continuous)
            .strokeBorder(
              LinearGradient(
                colors: [.white.opacity(0.35), Color.neon.opacity(0.45)],
                startPoint: .top, endPoint: .bottom),
              lineWidth: max(0.8, width * 0.0085)))
        .frame(width: width * 0.84, height: midH)

      RoundedRectangle(cornerRadius: botH * 0.48, style: .continuous)
        .fill(
          LinearGradient(
            colors: [Color(hex: 0x2F4666), Color(hex: 0x142032)],
            startPoint: .top, endPoint: .bottom))
        .overlay(
          RoundedRectangle(cornerRadius: botH * 0.48, style: .continuous)
            .strokeBorder(
              LinearGradient(
                colors: [.white.opacity(0.24), Color.neon.opacity(0.30)],
                startPoint: .top, endPoint: .bottom),
              lineWidth: max(0.7, width * 0.0075)))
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
struct GeminiSparkLogo: View {
  var size: CGFloat = 20
  var body: some View {
    // Sleek Gemini-style 4-point concave star spark with cyan → indigo → violet gradient
    Path { p in
      let s = size
      let c = s * 0.5
      let r = s * 0.48
      let k = s * 0.08
      p.move(to: CGPoint(x: c, y: c - r))
      p.addQuadCurve(to: CGPoint(x: c + r, y: c), control: CGPoint(x: c + k, y: c - k))
      p.addQuadCurve(to: CGPoint(x: c, y: c + r), control: CGPoint(x: c + k, y: c + k))
      p.addQuadCurve(to: CGPoint(x: c - r, y: c), control: CGPoint(x: c - k, y: c + k))
      p.addQuadCurve(to: CGPoint(x: c, y: c - r), control: CGPoint(x: c - k, y: c - k))
      p.closeSubpath()
    }
    .fill(
      LinearGradient(
        colors: [Color(hex: 0x4FC3FF), Color(hex: 0x5B8CFF), Color(hex: 0xA855F7)],
        startPoint: .topLeading, endPoint: .bottomTrailing))
    .frame(width: size, height: size)
    .shadow(color: Color(hex: 0x5B8CFF).opacity(0.42), radius: size * 0.25)
  }
}

struct DistroIcon: View {
  let d: Distro

  private var brandColor: Color {
    let id = d.id.lowercased()
    if id.contains("ubuntu") { return Color(hex: 0xE95420) }
    if id.contains("debian") { return Color(hex: 0xD70A53) }
    if id.contains("fedora") { return Color(hex: 0x3C6EB4) }
    if id.contains("arch") { return Color(hex: 0x1793D1) }
    if id.contains("alpine") { return Color(hex: 0x0D597F) }
    if id.contains("rocky") { return Color(hex: 0x10B981) }
    if id.contains("alma") { return Color(hex: 0x00A4EF) }
    if id.contains("opensuse") { return Color(hex: 0x73BA25) }
    if id.contains("centos") { return Color(hex: 0xA14F8C) }
    if id.contains("oracle") { return Color(hex: 0xC74634) }
    if id.contains("docker") || id.contains("buildkit") { return Color(hex: 0x2496ED) }
    if id.contains("podman") { return Color(hex: 0x892CA0) }
    if id.contains("k3s") || id.contains("k8s") { return Color(hex: 0x326CE5) }
    if id.contains("gentoo") { return Color(hex: 0x7A68A6) }
    if id.contains("homebrew") { return Color(hex: 0xFBB040) }
    return Color.neon
  }

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(
          LinearGradient(
            colors: [brandColor.opacity(0.28), brandColor.opacity(0.10)],
            startPoint: .topLeading, endPoint: .bottomTrailing))
        .overlay(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .stroke(brandColor.opacity(0.45), lineWidth: 0.9))

      switch d.mark {
      case "ubuntu":
        // Authentic Ubuntu Circle of Friends
        Circle().fill(Color(hex: 0xE95420)).frame(width: 24, height: 24)
        Circle().stroke(.white, lineWidth: 2.3).frame(width: 13.5, height: 13.5)
        ForEach(0..<3, id: \.self) { i in
          Circle().fill(.white).frame(width: 4.8, height: 4.8)
            .overlay(Circle().stroke(Color(hex: 0xE95420), lineWidth: 1.2))
            .offset(x: -8.2)
            .rotationEffect(.degrees(Double(i) * 120))
        }
      case "debian":
        // Authentic Debian Swirl
        Path { p in
          for i in 0...140 {
            let t = Double(i) / 140.0
            let r = 1.6 + t * 9.0
            let a = t * 4.35 * Double.pi - 0.5
            let pt = CGPoint(x: 18 + r * cos(a), y: 18 - r * sin(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
          }
        }
        .stroke(Color(hex: 0xE11D48), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
      case "f":
        // Authentic Fedora Badge
        Circle().fill(Color(hex: 0x3C6EB4)).frame(width: 23, height: 23)
        Text("f")
          .font(.system(size: 18, weight: .black, design: .rounded))
          .foregroundStyle(.white)
          .offset(x: 0.5, y: 0.5)
      case "arch":
        // Authentic Arch Linux A-Peak
        Path { p in
          p.move(to: CGPoint(x: 18, y: 7))
          p.addLine(to: CGPoint(x: 28, y: 27))
          p.addQuadCurve(to: CGPoint(x: 21.5, y: 24.5), control: CGPoint(x: 24.8, y: 26))
          p.addQuadCurve(to: CGPoint(x: 18, y: 19), control: CGPoint(x: 20.2, y: 19))
          p.addQuadCurve(to: CGPoint(x: 14.5, y: 24.5), control: CGPoint(x: 15.8, y: 19))
          p.addQuadCurve(to: CGPoint(x: 8, y: 27), control: CGPoint(x: 11.2, y: 26))
          p.closeSubpath()
        }
        .fill(Color(hex: 0x1793D1))
      case "rocky":
        // Authentic Rocky Mountain Ring
        ZStack {
          Circle().fill(Color(hex: 0x10B981)).frame(width: 23, height: 23)
          Path { p in
            p.move(to: CGPoint(x: 10, y: 23))
            p.addLine(to: CGPoint(x: 16.5, y: 14.5))
            p.addLine(to: CGPoint(x: 21.5, y: 19.5))
            p.addLine(to: CGPoint(x: 25, y: 15.5))
          }
          .stroke(Color(hex: 0x0A1018), style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
        }
      case "docker":
        // Authentic Docker Container Whale Cubes
        VStack(spacing: 1.5) {
          HStack(spacing: 1.5) {
            RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0x2496ED)).frame(width: 4.5, height: 3.8)
            RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0x2496ED)).frame(width: 4.5, height: 3.8)
          }
          HStack(spacing: 1.5) {
            RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0x2496ED)).frame(width: 4.5, height: 3.8)
            RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0x2496ED)).frame(width: 4.5, height: 3.8)
            RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0x2496ED)).frame(width: 4.5, height: 3.8)
          }
          Capsule().fill(Color(hex: 0x2496ED)).frame(width: 21, height: 5)
        }
      case "k3s":
        // Authentic Kubernetes 7-spoke Wheel
        ZStack {
          Circle().stroke(Color(hex: 0x326CE5), lineWidth: 2.0).frame(width: 15, height: 15)
          ForEach(0..<7, id: \.self) { i in
            Capsule().fill(Color(hex: 0x326CE5)).frame(width: 2.0, height: 21)
              .rotationEffect(.degrees(Double(i) * (360.0 / 7.0)))
          }
          Circle().fill(Color(hex: 0x0D1420)).frame(width: 6, height: 6)
        }
      default:
        let id = d.id.lowercased()
        if id.contains("alpine") {
          Path { p in
            p.move(to: CGPoint(x: 7, y: 24))
            p.addLine(to: CGPoint(x: 15, y: 12))
            p.addLine(to: CGPoint(x: 19, y: 18))
            p.addLine(to: CGPoint(x: 22.5, y: 13.5))
            p.addLine(to: CGPoint(x: 29, y: 24))
          }
          .stroke(Color(hex: 0x38BDF8), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        } else if id.contains("centos") {
          ZStack {
            ForEach(0..<4, id: \.self) { i in
              let colors = [Color(hex: 0x932279), Color(hex: 0x262577), Color(hex: 0x9CCD2A), Color(hex: 0xEFA724)]
              RoundedRectangle(cornerRadius: 1.5).fill(colors[i]).frame(width: 8, height: 8)
                .offset(x: i % 2 == 0 ? -4.5 : 4.5, y: i < 2 ? -4.5 : 4.5)
            }
          }
        } else if id.contains("alma") {
          ZStack {
            ForEach(0..<5, id: \.self) { i in
              let colors = [Color(hex: 0xFF4649), Color(hex: 0xFFCB05), Color(hex: 0x86C240), Color(hex: 0x00A4EF), Color(hex: 0x9353D3)]
              Capsule().fill(colors[i]).frame(width: 5.5, height: 10)
                .offset(y: -5.5)
                .rotationEffect(.degrees(Double(i) * 72))
            }
            Circle().fill(Color(hex: 0x0C1320)).frame(width: 5, height: 5)
          }
        } else {
          Image(systemName: d.mark)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(brandColor)
        }
      }
    }
    .frame(width: 36, height: 36)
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
