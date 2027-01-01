import SwiftUI

struct EngineWalkthrough: View {
  let size: CGFloat
  let paused: Bool
  @Binding var stage: Int
  @Environment(\.accessibilityReduceMotion) private var reduce
  static let steps = [
    ("slider.horizontal.3", "SwiftUI Desktop", "Choose a Linux distro, CPU, RAM and disk limit."),
    ("gearshape.2", "Rust Engine (msl)", "Validate every argument and manage APFS CoW disks."),
    ("cpu", "Native Apple VZ (msl-vz)", "Boot ARM64 Linux directly via Apple Virtualization.framework."),
    ("terminal", "Native Guest Agent (vsock)", "Attach low-latency PTY shells & port forwarding over AF_VSOCK."),
  ]
  var body: some View {
    let u = size / 512
    ZStack {
      RoundedRectangle(cornerRadius: 24 * u, style: .continuous)
        .fill(
          RadialGradient(
            colors: [Color.neon.opacity(0.11), Color(hex: 0x05090E), Color.black],
            center: .center, startRadius: 15, endRadius: size * 0.65))
        .overlay(
          RoundedRectangle(cornerRadius: 24 * u, style: .continuous)
            .strokeBorder(
              LinearGradient(
                colors: [Color.neon.opacity(0.32), Color.white.opacity(0.1), Color.neon.opacity(0.1)],
                startPoint: .topLeading, endPoint: .bottomTrailing),
              lineWidth: 1.1))
      VStack(spacing: 0) {
        ForEach(Self.steps.indices, id: \.self) { i in
          let item = Self.steps[i]
          let current = i == stage
          let done = i < stage
          Button {
            stage = i
          } label: {
            HStack(spacing: 14 * u) {
              Image(systemName: item.0)
                .font(.system(size: 21 * u, weight: .semibold))
                .foregroundStyle(current || done ? Color.neon : .white.opacity(0.65))
                .frame(width: 46 * u, height: 46 * u)
                .background(
                  (current ? Color.neon.opacity(0.18) : Color.white.opacity(0.05)),
                  in: RoundedRectangle(cornerRadius: 12 * u))
                .overlay(
                  RoundedRectangle(cornerRadius: 12 * u)
                    .stroke(current ? Color.neon.opacity(0.5) : Color.white.opacity(0.08), lineWidth: 1))
              VStack(alignment: .leading, spacing: 4 * u) {
                Text(item.1)
                  .font(.system(size: 16 * u, weight: .semibold))
                  .foregroundStyle(current ? .white : .white.opacity(0.85))
                Text(item.2)
                  .font(.system(size: 13 * u))
                  .foregroundStyle(.white.opacity(current ? 0.8 : 0.58))
                  .fixedSize(horizontal: false, vertical: true)
              }
              Spacer(minLength: 0)
              Image(
                systemName: done
                  ? "checkmark.circle.fill" : current ? "circle.inset.filled" : "circle"
              )
              .font(.system(size: 17 * u))
              .foregroundStyle(current || done ? Color.neon : .white.opacity(0.28))
            }
            .padding(.horizontal, 15 * u)
            .frame(width: 442 * u, height: 86 * u)
            .background(
              current ? Color.neon.opacity(0.10) : Color.white.opacity(0.03),
              in: RoundedRectangle(cornerRadius: 16 * u, style: .continuous))
            .overlay(
              RoundedRectangle(cornerRadius: 16 * u, style: .continuous)
                .stroke(
                  current ? Color.neon.opacity(0.85) : Color.white.opacity(0.1),
                  lineWidth: current ? 1.4 * u : 0.8 * u))
            .shadow(color: current ? Color.neon.opacity(0.22) : .clear, radius: 14 * u)
          }.buttonStyle(.plain).accessibilityAddTraits(current ? .isSelected : [])
          if i < 3 {
            ZStack(alignment: .top) {
              Rectangle().fill(.white.opacity(0.14)).frame(width: 2 * u, height: 26 * u)
              Capsule().fill(Color.neon).frame(width: 2 * u, height: stage > i ? 26 * u : 0)
                .shadow(color: Color.neon.opacity(0.6), radius: 4 * u)
            }
          }
        }
      }.padding(24 * u)
    }
    .frame(width: size, height: size)
    .shadow(color: Color.neon.opacity(0.14), radius: 26 * u, y: 8)
    .animation(reduce ? nil : .easeInOut(duration: 0.45), value: stage)
    .task(id: paused || reduce) {
      guard !paused && !reduce else { return }
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(2.2)) } catch { return }
        stage = (stage + 1) % Self.steps.count
      }
    }
  }
}
