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

struct SlideArtwork: View {
  private static let cache = NSCache<NSString, NSImage>()
  let name: String
  let size: CGFloat
  let scale: CGFloat
  static func load(_ name: String) -> NSImage? {
    if let cached = cache.object(forKey: name as NSString) { return cached }
    guard let url = Bundle.main.resourceURL?.appendingPathComponent(name + ".png"),
      let image = NSImage(contentsOf: url)
    else { return nil }
    cache.setObject(image, forKey: name as NSString)
    return image
  }
  static func preloadAll() {
    DispatchQueue.global(qos: .userInitiated).async {
      for i in 1...6 { _ = load("Slide\(i)") }
      _ = load("Creator")
    }
  }
  var body: some View {
    ZStack {
      Circle()
        .fill(
          RadialGradient(
            colors: [Color.neon.opacity(0.16), Color.neon.opacity(0.04), .clear],
            center: .center, startRadius: 0, endRadius: size * 0.48))
      if let image = Self.load(name) {
        Image(nsImage: image)
          .renderingMode(.original)
          .resizable()
          .interpolation(.high)
          .scaledToFit()
          .frame(width: size * 0.98, height: size * 0.98)
      }
    }
    .frame(width: size, height: size)
    .shadow(color: Color.neon.opacity(name == "Slide6" ? 0.28 : 0.18), radius: 24 * min(1.3, scale), y: 8)
    .accessibilityHidden(true)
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

struct TourLayout {
  let scale: CGFloat, inset: CGFloat, art: CGFloat, controls: CGFloat
  let contentWidth: CGFloat, contentHeight: CGFloat, gap: CGFloat
  var textScale: CGFloat { min(1.36, max(0.92, scale)) }
  init(_ size: CGSize) {
    let factor = max(0.88, min(size.width / 1050, size.height / 660))
    scale = factor
    controls = min(1.32, max(0.96, factor))
    inset = max(36, min(76, size.width * 0.05))
    let ts = min(1.36, max(0.92, factor))
    gap = 36 * ts
    art = min(size.width * 0.44, size.height - 150 * controls)
    let availableW = max(360, size.width - inset * 2 - art - gap)
    contentWidth = min(540 * ts, availableW)
    contentHeight = min(450 * ts, max(340, size.height - 170 * controls))
  }
}

struct Tour: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  @Environment(\.accessibilityReduceMotion) private var reduce
  @ViewState private var loading = true
  @ViewState private var page = 0
  @ViewState private var showBench = false
  static let pages = [
    (
      "Overview", "Linux on your Mac",
      "Boot native ARM64 Linux in ~3.8s with zero Lima or Homebrew — pure Rust, Apple Virtualization.framework, and vsock."
    ),
    (
      "Comparison", "MAC-SL vs WSL 2",
      "Built for Apple Silicon with per-VM isolation, ~19 MiB hypervisor RSS, editable hardware limits, and native macOS ergonomics."
    ),
    (
      "Under the hood", "100% Native Rust + Apple VZ",
      "Zero-dependency Rust engine (msl), entitled VZ runner (msl-vz), and static 490 KB ARM64 guest agent (msl-guest) over AF_VSOCK."
    ),
    (
      "Workspace", "One tab per task",
      "Control local VMs, instant APFS checkpoints, private desktops, DevOps/CyberSec/AI labs, and remote SSH in one dark workspace."
    ),
    (
      "Coming later", "Agentic AI",
      "Choose between private on-device Local LLMs on Apple Silicon or your own Cloud API Key to explain commands and fix errors."
    ),
    (
      "Developed by", "Yash P. Chokhat",
      "Engineer focused on DevSecOps, cloud-native systems, high-performance Golang & Rust tooling, and practical Agentic AI integrations for modern developer workflows."
    ),
  ]
  var last: Bool { page == Self.pages.count - 1 }
  func go(_ index: Int) {
    guard Self.pages.indices.contains(index), index != page else { return }
    withAnimation(reduce ? nil : .spring(response: 0.42, dampingFraction: 0.88)) {
      page = index
    }
  }

  func stat(_ value: String, _ label: String, _ s: CGFloat) -> some View {
    VStack(alignment: .leading, spacing: 4 * s) {
      Text(value)
        .font(.system(size: 22 * s, weight: .bold, design: .rounded))
        .foregroundStyle(Color.neon)
        .monospacedDigit()
      Text(label)
        .font(.system(size: 12 * s, weight: .medium))
        .foregroundStyle(Color.muted)
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .padding(.horizontal, 15 * s).padding(.vertical, 12 * s)
    .glass(13 * s, 0.05)
  }

  func featureTile(
    _ icon: String, _ title: String, _ detail: String, badge: String? = nil, _ s: CGFloat
  ) -> some View {
    VStack(alignment: .leading, spacing: 8 * s) {
      HStack {
        Image(systemName: icon)
          .font(.system(size: 15.5 * s, weight: .semibold))
          .foregroundStyle(Color.neon)
          .frame(width: 34 * s, height: 34 * s)
          .background(Color.neon.opacity(0.13), in: RoundedRectangle(cornerRadius: 10 * s))
          .overlay(
            RoundedRectangle(cornerRadius: 10 * s).stroke(
              Color.neon.opacity(0.25), lineWidth: 0.8))
        Spacer(minLength: 4)
        if let badge {
          Text(badge)
            .font(.system(size: 10 * s, weight: .bold, design: .monospaced))
            .foregroundStyle(Color.neon)
            .padding(.horizontal, 8 * s).padding(.vertical, 4 * s)
            .background(Color.neon.opacity(0.12), in: RoundedRectangle(cornerRadius: 7 * s))
            .overlay(
              RoundedRectangle(cornerRadius: 7 * s).stroke(
                Color.neon.opacity(0.28), lineWidth: 0.7))
        }
      }
      Text(title).font(.system(size: 15 * s, weight: .semibold))
      Text(detail)
        .font(.system(size: 13 * s))
        .foregroundStyle(Color.muted)
        .lineSpacing(2 * s)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .padding(14 * s)
    .glass(14 * s, 0.045)
  }

  func specRow(
    _ icon: String, _ title: String, _ subtitle: String, _ tag: String, _ s: CGFloat
  ) -> some View {
    HStack(spacing: 14 * s) {
      Image(systemName: icon)
        .font(.system(size: 16 * s, weight: .semibold))
        .foregroundStyle(Color.neon)
        .frame(width: 38 * s, height: 38 * s)
        .background(Color.neon.opacity(0.13), in: RoundedRectangle(cornerRadius: 11 * s))
        .overlay(
          RoundedRectangle(cornerRadius: 11 * s).stroke(Color.neon.opacity(0.25), lineWidth: 0.8))
      VStack(alignment: .leading, spacing: 3 * s) {
        Text(title).font(.system(size: 15 * s, weight: .semibold))
        Text(subtitle)
          .font(.system(size: 13 * s))
          .foregroundStyle(Color.muted)
          .lineSpacing(2 * s)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 10 * s)
      Text(tag)
        .font(.system(size: 10.5 * s, weight: .bold, design: .monospaced))
        .foregroundStyle(Color.neon)
        .padding(.horizontal, 9 * s).padding(.vertical, 5 * s)
        .background(Color.neon.opacity(0.12), in: RoundedRectangle(cornerRadius: 8 * s))
        .overlay(
          RoundedRectangle(cornerRadius: 8 * s).stroke(Color.neon.opacity(0.28), lineWidth: 0.7))
    }
    .frame(maxWidth: .infinity, minHeight: 66 * s, alignment: .leading)
    .padding(.horizontal, 15 * s).padding(.vertical, 11 * s)
    .glass(14 * s, 0.045)
  }

  func compareRow(_ key: String, _ a: String, _ b: String, _ s: CGFloat) -> some View {
    GridRow {
      Text(key)
        .foregroundStyle(Color.muted)
        .font(.system(size: 13.5 * s, weight: .medium))
      HStack(spacing: 6 * s) {
        Image(systemName: "checkmark.circle.fill")
          .font(.system(size: 12.5 * s))
          .foregroundStyle(Color.neon)
        Text(a)
          .foregroundStyle(.white)
          .font(.system(size: 13.5 * s, weight: .semibold))
      }
      Text(b)
        .foregroundStyle(.white.opacity(0.55))
        .font(.system(size: 13.5 * s, weight: .regular))
    }
  }

  @ViewBuilder func details(for index: Int, scale s: CGFloat) -> some View {
    switch index {
    case 0:
      VStack(alignment: .leading, spacing: 11 * s) {
        HStack(spacing: 11 * s) {
          stat("~3.8s", "Cached Boot", s)
          stat("~3 ms", "Warm Exec", s)
          stat("\(Distro.all.count)", "ARM64 Images", s)
        }.fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 11 * s) {
          featureTile(
            "bolt.fill", "Lima-free Native VZ",
            "Boots directly on Apple Virtualization.framework with static msl-guest over AF_VSOCK.", s)
          featureTile(
            "internaldrive", "Instant APFS CoW",
            "Zero-copy clonefile(2) provisioning and ~7 ms checkpoints with editable CPU, RAM & disk.", s)
        }.fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 7 * s) {
          ForEach(["Ubuntu", "Debian", "Fedora", "Arch", "Gentoo", "Podman", "K8s"], id: \.self) {
            name in
            Text(name)
              .font(.system(size: 11 * s, weight: .medium, design: .monospaced))
              .foregroundStyle(.white.opacity(0.8))
              .padding(.horizontal, 8.5 * s).padding(.vertical, 4.5 * s)
              .glass(8 * s, 0.045)
          }
        }
      }

    case 1:
      VStack(alignment: .leading, spacing: 14 * s) {
        Grid(alignment: .leading, horizontalSpacing: 22 * s, verticalSpacing: 12 * s) {
          GridRow {
            Text("FEATURE")
              .font(.system(size: 10.5 * s, weight: .bold, design: .monospaced))
              .tracking(1.3)
              .foregroundStyle(Color.muted)
            Text("MAC-SL")
              .font(.system(size: 11 * s, weight: .bold, design: .monospaced))
              .foregroundStyle(Color.neon)
              .padding(.horizontal, 9 * s).padding(.vertical, 3.5 * s)
              .background(Color.neon.opacity(0.15), in: Capsule())
            Text("WSL 2")
              .font(.system(size: 10.5 * s, weight: .bold, design: .monospaced))
              .tracking(1.1)
              .foregroundStyle(.white.opacity(0.6))
          }
          Divider().gridCellUnsizedAxes(.horizontal)
          compareRow("VM Isolation", "Dedicated VM per OS", "Single shared VM", s)
          compareRow("Hypervisor", "Native Apple VZ (msl-vz)", "Windows Hyper-V", s)
          compareRow("Guest Control", "AF_VSOCK (~3 ms p95)", "Hyper-V / NAT", s)
          compareRow("Resources", "Editable per machine", "Global .wslconfig", s)
          compareRow("Linux Catalog", "\(Distro.all.count) ARM64 + Custom", "Store packages", s)
          compareRow("Desktop GUI", "XFCE4 / GNOME / KDE + Detach", "WSLg", s)
          compareRow("Terminal & SSH", "Built-in tabs + OpenSSH", "External client", s)
        }
        .padding(.horizontal, 18 * s).padding(.vertical, 16 * s)
        .glass(15 * s, 0.048)
        .fixedSize(horizontal: true, vertical: true)
        HStack(spacing: 12 * s) {
          Button {
            showBench = true
          } label: {
            Label("Benchmark this Mac", systemImage: "speedometer")
              .padding(.horizontal, 15 * s).frame(height: 38 * s).glass(11 * s, 0.07)
          }.foregroundStyle(Color.neon).font(.system(size: 13.5 * s, weight: .semibold))
          Text("Times 192 local Rust engine calls — no VM needed.")
            .font(.system(size: 12 * s))
            .foregroundStyle(Color.muted)
        }
      }

    case 2:
      VStack(spacing: 11 * s) {
        specRow(
          "shield.checkered", "Hardware Air-Gap & Private Desktops",
          "Blackholed private networking, loopback-only vsock desktops, APFS CoW checkpoints, and scoped DevOps labs.",
          "ISOLATION", s)
        specRow(
          "gearshape.2", "Zero-Dependency Rust (msl + msl-guest)",
          "Pure std Rust control engine, QCOW2 unpacker, ISO 9660 generator, SHA-256/512 fetcher & 490 KB musl guest agent.",
          "RUST CORE", s)
        specRow(
          "cpu", "Native Apple VZ Runner (msl-vz)",
          "~19 MiB hypervisor RSS, VirtioFS shares, live VPN/DNS proxy, Rosetta x86_64, nested KVM & non-destructive msl migrate.",
          "APPLE VZ", s)
      }

    case 3:
      VStack(spacing: 11 * s) {
        HStack(spacing: 11 * s) {
          featureTile(
            "macwindow.on.rectangle", "GUI + CLI & Detach Mode",
            "Run XFCE4, GNOME, or KDE Plasma inline, full screen, or in a dedicated window with screenshots.",
            badge: "⌃⌘F", s)
          featureTile(
            "server.rack", "Remote SSH tabs",
            "Connect to remote Linux servers via hardened OpenSSH alongside local VMs.",
            badge: "⇧⌘S", s)
        }.fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 11 * s) {
          featureTile(
            "slider.horizontal.3", "Edit VM resources",
            "Adjust CPU cores, RAM, disk size, Rosetta & nested virt anytime from Overview.", s)
          featureTile(
            "doc.on.doc", "Clone & reset",
            "Duplicate VMs for safe experiments or factory-reset disks cleanly in one click.", s)
        }.fixedSize(horizontal: false, vertical: true)
      }

    case 4:
      VStack(alignment: .leading, spacing: 11 * s) {
        HStack(spacing: 11 * s) {
          featureTile(
            "cpu", "Local LLM (On-Device)",
            "Run private, offline LLMs right on Apple Silicon — zero prompts or logs leave your Mac.",
            badge: "LOCAL", s)
          featureTile(
            "key.fill", "Bring Your Own API Key",
            "Connect frontier cloud models with your own API key for deep debugging and workflows.",
            badge: "API KEY", s)
        }.fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 11 * s) {
          featureTile(
            "lightbulb", "Explain commands",
            "Inspect complex shell commands and flags safely before executing them.", s)
          featureTile(
            "wrench.and.screwdriver", "Fix terminal errors",
            "Analyze failing exit codes and logs to get instant, actionable recovery steps.", s)
        }.fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 8 * s) {
          Image(systemName: "sparkles").foregroundStyle(Color.neon)
          Text("Roadmap preview · Local LLM & API key modes are not active in this build.")
        }
        .font(.system(size: 12.5 * s, weight: .medium))
        .foregroundStyle(Color.neon)
        .padding(.horizontal, 13 * s).padding(.vertical, 8 * s)
        .glass(11 * s, 0.05)
      }

    default:
      VStack(alignment: .leading, spacing: 11 * s) {
        // Role & expertise pills
        HStack(spacing: 6 * s) {
          ForEach(["Dev&SecOps", "Cloud", "Golang · Rust", "Agentic AI"], id: \.self) { tag in
            Text(tag)
              .font(.system(size: 10.5 * s, weight: .semibold, design: .monospaced))
              .foregroundStyle(Color.neon)
              .padding(.horizontal, 9 * s).padding(.vertical, 4 * s)
              .background(Color.neon.opacity(0.12), in: Capsule())
              .overlay(Capsule().stroke(Color.neon.opacity(0.32), lineWidth: 0.7))
          }
        }

        // Social action buttons
        HStack(spacing: 10 * s) {
          Button {
            if let u = URL(string: "https://github.com/yashchokhat/") { NSWorkspace.shared.open(u) }
          } label: {
            HStack(spacing: 7 * s) {
              Image(systemName: "chevron.left.forwardslash.chevron.right")
              Text("GitHub")
              Image(systemName: "arrow.up.right").font(.system(size: 10 * s, weight: .bold))
            }
            .font(.system(size: 12.5 * s, weight: .semibold))
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 15 * s).frame(height: 35 * s)
            .background(
              LinearGradient(
                colors: [Color(hex: 0x45BCFF), Color.neon, Color(hex: 0x168CE0)],
                startPoint: .top, endPoint: .bottom),
              in: RoundedRectangle(cornerRadius: 10 * s, style: .continuous))
            .shadow(color: Color.neon.opacity(0.28), radius: 10, y: 3)
          }.help("https://github.com/yashchokhat/")

          Button {
            if let u = URL(string: "https://www.linkedin.com/in/y%C4%81sh/") {
              NSWorkspace.shared.open(u)
            }
          } label: {
            HStack(spacing: 7 * s) {
              Image(systemName: "person.badge.shield.checkmark.fill").foregroundStyle(Color.neon)
              Text("LinkedIn").foregroundStyle(.white)
              Image(systemName: "arrow.up.right").font(.system(size: 10 * s, weight: .bold))
                .foregroundStyle(Color.muted)
            }
            .font(.system(size: 12.5 * s, weight: .semibold))
            .padding(.horizontal, 15 * s).frame(height: 35 * s)
            .glass(10 * s, 0.08)
          }.help("https://www.linkedin.com/in/y%C4%81sh/")
        }

        // Featured ecosystem projects
        Text("FEATURED PROJECTS")
          .font(.system(size: 9.5 * s, weight: .bold, design: .monospaced))
          .tracking(1.4 * s)
          .foregroundStyle(Color.muted)
          .padding(.top, 2 * s)

        VStack(spacing: 8 * s) {
          devProjectRow(
            "Vertex onCloud", "Cloud-native distributed infrastructure & orchestration platform",
            "CLOUD", "cloud.fill", "https://github.com/yashchokhat/Vertex-onCloud", s)
          devProjectRow(
            "Vertex onEdge", "Lightweight edge computing runtime for local & distributed nodes",
            "EDGE", "cpu.fill", "https://github.com/yashchokhat/Vertex-On-Edge", s)
          devProjectRow(
            "Container-ON Agent", "Autonomous container telemetry & Agentic AI operations helper",
            "AI · OPS", "shippingbox.fill", "https://github.com/yashchokhat/ContainerON-Agent", s)
        }
      }
    }
  }

  func devProjectRow(
    _ title: String, _ subtitle: String, _ badge: String, _ icon: String, _ url: String,
    _ s: CGFloat
  ) -> some View {
    Button {
      if let target = URL(string: url) { NSWorkspace.shared.open(target) }
    } label: {
      HStack(spacing: 12 * s) {
        Image(systemName: icon)
          .font(.system(size: 14.5 * s, weight: .semibold))
          .foregroundStyle(Color.neon)
          .frame(width: 34 * s, height: 34 * s)
          .background(Color.neon.opacity(0.14), in: RoundedRectangle(cornerRadius: 9 * s))
          .overlay(
            RoundedRectangle(cornerRadius: 9 * s).stroke(Color.neon.opacity(0.28), lineWidth: 0.7))
        VStack(alignment: .leading, spacing: 2 * s) {
          HStack(spacing: 7 * s) {
            Text(title).font(.system(size: 13.5 * s, weight: .semibold)).foregroundStyle(.white)
            Text(badge)
              .font(.system(size: 8.5 * s, weight: .bold, design: .monospaced))
              .foregroundStyle(Color.neon)
              .padding(.horizontal, 6 * s).padding(.vertical, 2 * s)
              .background(Color.neon.opacity(0.12), in: Capsule())
          }
          Text(subtitle).font(.system(size: 11.5 * s)).foregroundStyle(Color.muted).lineLimit(1)
        }
        Spacer(minLength: 6 * s)
        Image(systemName: "arrow.up.right")
          .font(.system(size: 11.5 * s, weight: .semibold))
          .foregroundStyle(Color.neon)
      }
      .padding(.horizontal, 13 * s).padding(.vertical, 9 * s)
      .frame(maxWidth: .infinity, alignment: .leading)
      .modifier(Highlight(active: false))
    }
    .help("Open \(url)")
  }

  func slideView(index: Int, layout l: TourLayout, width: CGFloat) -> some View {
    let s = l.textScale
    let info = Self.pages[index]
    return HStack(alignment: .center, spacing: l.gap) {
      VStack(alignment: .leading, spacing: 13 * s) {
        HStack(spacing: 9 * s) {
          Capsule().fill(Color.neon).frame(width: 20 * s, height: 3.5 * s)
          Text(info.0.uppercased()).tracking(2.0 * s).foregroundStyle(Color.neon)
        }.font(.system(size: 11.5 * s, weight: .bold, design: .monospaced))
        Text(info.1)
          .font(.system(size: 40 * s, weight: .bold))
          .tracking(-0.9 * s)
          .lineLimit(2)
          .minimumScaleFactor(0.75)
        Text(info.2)
          .font(.system(size: 15.5 * s))
          .foregroundStyle(.white.opacity(0.80))
          .lineSpacing(3.5 * s)
          .fixedSize(horizontal: false, vertical: true)
        details(for: index, scale: s).padding(.top, 6 * s)
        Spacer(minLength: 0)
      }
      .frame(width: l.contentWidth, height: l.contentHeight, alignment: .topLeading)
      Spacer(minLength: 0)
      SlideArtwork(name: "Slide\(index + 1)", size: l.art, scale: s)
    }
    .padding(.horizontal, l.inset)
    .frame(width: width)
    .frame(maxHeight: .infinity, alignment: .center)
    .opacity(index == page ? 1 : 0.25)
    .scaleEffect(index == page || reduce ? 1 : 0.97)
  }

  func footer(_ k: CGFloat) -> some View {
    ZStack {
      HStack(spacing: 5 * k) {
        ForEach(Self.pages.indices, id: \.self) { i in
          Button {
            go(i)
          } label: {
            Capsule().fill(i == page ? Color.neon : .white.opacity(0.32)).frame(
              width: (i == page ? 30 : 8) * k, height: 7.5 * k
            )
            .shadow(color: i == page ? Color.neon.opacity(0.55) : .clear, radius: 6)
            .frame(width: 28 * k, height: 32 * k).contentShape(Rectangle())
          }.accessibilityLabel(Self.pages[i].0).help(Self.pages[i].0).accessibilityAddTraits(
            page == i ? .isSelected : [])
        }
      }.padding(.horizontal, 12 * k).padding(.vertical, 4 * k).navigationGlass(25 * k)
      HStack {
        Button {
          go(page - 1)
        } label: {
          Label(l10n.t("back"), systemImage: "arrow.left").font(.system(size: 14.5 * k, weight: .medium))
            .padding(.horizontal, 18 * k).frame(height: 42 * k).navigationGlass(22 * k)
        }
        .keyboardShortcut(.leftArrow, modifiers: []).disabled(page == 0).opacity(page == 0 ? 0 : 1)
        Spacer()
        Button {
          if last { store.finishTour() } else { go(page + 1) }
        } label: {
          HStack(spacing: 10 * k) {
            Text(last ? l10n.t("get_started") : l10n.t("continue"))
            Image(systemName: "arrow.right")
          }
        }.buttonStyle(MainButton(scale: min(1.15, k))).keyboardShortcut(.defaultAction)
      }
    }
  }

  func loadingStage(_ k: CGFloat) -> some View {
    let s = min(1.2, k)
    return VStack(spacing: 28 * s) {
      BrandLogo(width: 156 * s)
      LoadingSpinner()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.black.ignoresSafeArea())
    .onAppear {
      SlideArtwork.preloadAll()
      Task { @MainActor in
        try? await Task.sleep(nanoseconds: 950_000_000)
        withAnimation(reduce ? nil : .easeInOut(duration: 0.3)) {
          loading = false
        }
      }
    }
  }

  var body: some View {
    GeometryReader { geo in
      let l = TourLayout(geo.size)
      let k = l.controls
      ZStack {
        if loading {
          loadingStage(k)
            .transition(.opacity)
        } else {
          VStack(spacing: 0) {
            HStack {
              Brand(scale: min(1.18, k))
              Spacer()
              if !last {
                Button(l10n.t("skip_intro")) { store.finishTour() }.font(
                  .system(size: 14 * min(1.18, k), weight: .medium)
                )
                .padding(.horizontal, 18 * min(1.18, k)).frame(height: 38 * min(1.18, k))
                .navigationGlass(20 * min(1.18, k))
              }
            }
            .padding(.horizontal, l.inset)
            .padding(.top, 20 * min(1.15, k))

            HStack(spacing: 0) {
              ForEach(Self.pages.indices, id: \.self) { index in
                slideView(index: index, layout: l, width: geo.size.width)
              }
            }
            .frame(width: geo.size.width, alignment: .leading)
            .offset(x: -CGFloat(page) * geo.size.width)
            .frame(maxHeight: .infinity)
            .clipped()

            footer(k)
              .padding(.horizontal, l.inset)
              .padding(.bottom, 28 * min(1.15, k))
          }
          .background(
            Button("") { go(page + 1) }.keyboardShortcut(.rightArrow, modifiers: []).opacity(0)
              .accessibilityHidden(true))
          .onAppear { SlideArtwork.preloadAll() }
          .sheet(isPresented: $showBench) { BenchmarkPanel() }
          .transition(
            reduce ? .opacity : .opacity.combined(with: .offset(y: 16)))
        }
      }
    }
  }
}
