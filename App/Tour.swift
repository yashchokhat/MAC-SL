import SwiftUI

struct Asset: View {
  private static let images = NSCache<NSString, NSImage>()
  let name: String
  private var artwork: NSImage? {
    if let cached = Self.images.object(forKey: name as NSString) { return cached }
    guard let url = Bundle.main.resourceURL?.appendingPathComponent(name + ".png"),
      let image = NSImage(contentsOf: url)
    else { return nil }
    Self.images.setObject(image, forKey: name as NSString)
    return image
  }
  let size: CGFloat
  var body: some View {
    if let artwork {
      Image(nsImage: artwork).renderingMode(.original).resizable().interpolation(.high)
        .scaledToFit().frame(width: size, height: size)
        .accessibilityHidden(true)
    }
  }
}
extension View {
  @ViewBuilder func navigationGlass(_ radius: CGFloat = 24) -> some View {
    if #available(macOS 26, *) {
      self.glassEffect(
        .regular.tint(Color.black.opacity(0.38)),
        in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    } else {
      self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius)).glass(
        radius, 0.018)
    }
  }
}

struct Tour: View {
  @ObservedObject var store: Workspace
  @Environment(\.accessibilityReduceMotion) private var reduce
  @ViewState private var page = 0
  @ViewState private var forward = true
  @AppStorage("perf.local.ms.1") private var local = 0.0
  @AppStorage("perf.wsl.ms.1") private var remote = 0.0
  let chapters = ["Welcome", "Comparison", "Under the hood", "Workspace", "Coming later"]
  let headings = [
    "Linux on your Mac", "MAC-SL vs WSL 2", "What makes it fast?", "A lab of your own",
    "Agentic AI",
  ]
  let descriptions = [
    "Run Linux alongside macOS. Choose a distribution, open a terminal and practice without rebooting your Mac.",
    "Both run a real Linux kernel. The main difference is how they share resources.",
    "Apple silicon runs ARM64 Linux directly on the CPU. Each layer has a different job.",
    "Set up a machine for each project, then move between shells without losing your place.",
    "A future release will let you connect an AI agent through an API to help with Linux tasks.",
  ]
  func go(_ index: Int) {
    guard (0..<5).contains(index), page != index else { return }
    forward = index > page
    withAnimation(reduce ? nil : .smooth(duration: 0.38)) { page = index }
  }
  func bullet(_ symbol: String, _ heading: String, _ desc: String) -> some View {
    HStack(alignment: .top, spacing: 13) {
      Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Color.neon)
        .frame(width: 30, height: 30).background(
          Color.neon.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
      VStack(alignment: .leading, spacing: 4) {
        Text(heading).font(.system(size: 14, weight: .semibold))
        Text(desc).foregroundStyle(Color.muted).lineSpacing(2).fixedSize(
          horizontal: false, vertical: true)
      }
    }
  }
  func comparison(_ metric: String, _ a: String, _ b: String) -> some View {
    GridRow {
      Text(metric).foregroundStyle(Color.muted)
      Text(a).foregroundStyle(Color.neon)
      Text(b)
    }.font(.system(size: 13, weight: .medium))
  }
  @ViewBuilder var detail: some View {
    switch page {
    case 0:
      bullet("square.stack.3d.up", "Nine Linux images", "Choose Ubuntu, Fedora, Debian and more.")
      bullet(
        "internaldrive", "Your files stay local",
        "Save the machine and pick up after the next boot.")
    case 1:
      Grid(alignment: .leading, horizontalSpacing: 19, verticalSpacing: 11) {
        comparison("Platform", "MAC-SL", "WSL 2")
        Divider().gridCellUnsizedAxes(.horizontal)
        comparison("Host", "macOS", "Windows")
        comparison("VM model", "One per machine", "Shared VM")
        comparison(
          "Process test", local > 0 ? ShellBenchmark.format(local) : "Not run",
          remote > 0 ? ShellBenchmark.format(remote) : "Not entered")
      }.frame(maxWidth: .infinity, alignment: .leading).padding(15).glass(14, 0.045)
      if local == 0 {
        Text(
          "Sample MAC-SL run on Fedora 45 · 0.142 ms per process launch with 1 vCPU and 1 GiB RAM."
        ).font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
      }
      Button {
        store.benchmark = true
      } label: {
        Label("Compare benchmarks", systemImage: "speedometer")
      }.foregroundStyle(Color.neon).font(.headline)
    case 2:
      bullet(
        "gearshape.2", "Rust manages machines",
        "Compiled code handles lifecycle commands without a garbage collector.")
      bullet(
        "cpu", "Lima and Apple Virtualization",
        "Lima uses Apple’s framework to boot each VM with hardware acceleration.")
      bullet("terminal", "SwiftUI stays responsive", "Linux commands run in a separate process.")
    case 3:
      bullet(
        "slider.horizontal.3", "Choose your resources",
        "Set CPU, memory and disk limits for each machine.")
      bullet(
        "rectangle.on.rectangle", "Work in parallel",
        "Press ⌘T for another shell. Use ⌘1–9 to switch tabs.")
      bullet(
        "arrow.down.circle", "Track downloads",
        "Follow transfer speed and progress from the sidebar.")
    default:
      bullet("lightbulb", "Understand commands", "Ask what a command does before running it.")
      bullet(
        "wrench.and.screwdriver", "Troubleshoot together",
        "Get suggestions for errors in your shell.")
      Text("Planned feature · No API connection is active.").font(
        .system(size: 12, weight: .medium)
      ).foregroundStyle(Color.neon)
    }
  }
  var transition: AnyTransition {
    if reduce { return .identity }
    return .asymmetric(
      insertion: .opacity.combined(with: .offset(x: forward ? 30 : -30)),
      removal: .opacity.combined(with: .offset(x: forward ? -22 : 22)))
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Brand()
        Spacer()
        Button(page == 4 ? "Finish" : "Skip intro") { store.finishTour() }.padding(.horizontal, 16)
          .frame(height: 34).navigationGlass(18)
      }
      Spacer(minLength: 6)
      HStack(spacing: 16) {
        VStack(alignment: .leading, spacing: 18) {
          Text("0\(page+1)    /    " + chapters[page].uppercased()).tracking(1.6).font(
            .system(size: 11, weight: .bold, design: .monospaced)
          ).foregroundStyle(Color.neon)
          Text(headings[page]).font(.system(size: 40, weight: .bold)).tracking(-1.15).lineLimit(1)
            .minimumScaleFactor(0.8)
          Text(descriptions[page]).font(.system(size: 16)).foregroundStyle(.white.opacity(0.79))
            .lineSpacing(5).fixedSize(horizontal: false, vertical: true)
          VStack(alignment: .leading, spacing: 15) { detail }.padding(.top, 4)
        }.frame(maxWidth: .infinity, alignment: .leading).id(page).transition(transition)
        GeometryReader { geo in
          ZStack {
            ForEach([0.77, 0.98], id: \.self) { scale in
              Circle().stroke(Color.white.opacity(0.12), lineWidth: 0.8).scaleEffect(scale)
            }
            Asset(name: "Slide\(page+1)", size: min(geo.size.width, geo.size.height) * 0.99)
              .shadow(color: Color.white.opacity(0.09), radius: 19, y: 8).id(page).transition(
                transition)
          }.frame(width: geo.size.width, height: geo.size.height)
        }.frame(maxWidth: 470, maxHeight: 470)
      }.frame(maxWidth: 1090, maxHeight: 490)
      Spacer(minLength: 6)
      HStack {
        Button {
          go(page - 1)
        } label: {
          Image(systemName: "arrow.left").frame(width: 39, height: 39).navigationGlass(20)
        }
        .keyboardShortcut(.leftArrow, modifiers: []).disabled(page == 0).opacity(page == 0 ? 0 : 1)
        .help("Previous slide")
        Spacer()
        HStack(spacing: 8) {
          ForEach(0..<5) { i in
            Button {
              go(i)
            } label: {
              Capsule().fill(i == page ? Color.neon : .white.opacity(0.28)).frame(
                width: i == page ? 29 : 7, height: 7
              ).frame(height: 28).contentShape(Rectangle())
            }.accessibilityLabel(chapters[i]).accessibilityAddTraits(page == i ? .isSelected : [])
          }
        }.padding(.horizontal, 16).padding(.vertical, 3).navigationGlass(20)
        Spacer()
        Button {
          if page == 4 { store.finishTour() } else { go(page + 1) }
        } label: {
          HStack(spacing: 12) {
            Text(page == 4 ? "Get started" : "Continue")
            Image(systemName: "arrow.right")
          }
        }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
      }
    }.padding(.horizontal, 44).padding(.top, 22).padding(.bottom, 34)
      .background(
        Button("") { go(page + 1) }.keyboardShortcut(.rightArrow, modifiers: []).opacity(0)
          .accessibilityHidden(true))
  }
}
