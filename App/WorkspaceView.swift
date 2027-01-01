import SwiftUI

struct Actions: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  let vm: Machine
  var body: some View {
    if vm.running {
      if let tab = store.active, tab.machine == vm.id {
        Button("Clear scrollback", systemImage: "eraser") { tab.clearHistory() }
      }
      Button("New terminal", systemImage: "plus") { store.open(vm.id) }
      Divider()
      ForEach([MachineAction.stop, .restart]) { action in
        Button(
          action == .stop ? l10n.t("stop") : l10n.t("restart"), systemImage: action.icon
        ) {
          store.dialog = Confirmation(action: action, machine: vm)
        }
        .disabled(store.busy != nil || store.refreshing)
      }
    } else {
      Button(l10n.t("start_linux"), systemImage: "play") { store.launch(vm.id) }.disabled(
        store.busy != nil || store.refreshing)
    }
    Button(l10n.t("edit_options"), systemImage: "slider.horizontal.3") {
      store.editing = vm
    }.disabled(store.busy != nil || store.refreshing)
    Button(l10n.t("clone_machine"), systemImage: "doc.on.doc") {
      store.cloning = vm
    }.disabled(store.busy != nil || store.refreshing)
    Button("Set as Default", systemImage: store.defaultMachine == vm.id ? "star.fill" : "star") {
      store.setDefault(vm.id)
    }
    Button("VS Code / SSH Config…", systemImage: "curlybraces") {
      store.sshPreview = vm
    }
    Button("Copy shell command", systemImage: "terminal") {
      let path = Engine.url.path.replacingOccurrences(of: "'", with: "'\\''")
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString("'\(path)' shell \(vm.id)", forType: .string)
      store.notify("Shell command copied")
    }
    Divider()
    Button("Factory reset…", systemImage: "arrow.counterclockwise") {
      store.dialog = Confirmation(action: .reset, machine: vm)
    }.disabled(store.busy != nil || store.refreshing)
    Button(l10n.t("delete_machine"), systemImage: "trash") {
      store.dialog = Confirmation(action: .delete, machine: vm)
    }.disabled(store.busy != nil || store.refreshing)
  }
}
struct SidebarFooterRow: View {
  let title: String
  let icon: String
  let active: Bool
  let disabled: Bool
  let action: () -> Void
  @ViewState private var hover = false
  init(
    _ title: String, icon: String, active: Bool = false, disabled: Bool = false,
    action: @escaping () -> Void
  ) {
    self.title = title
    self.icon = icon
    self.active = active
    self.disabled = disabled
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: icon)
          .font(.system(size: 13.5, weight: .medium))
          .frame(width: 18)
          .foregroundStyle((active || hover) ? Color.neon : .white.opacity(0.72))
        Text(title)
          .font(.system(size: 13, weight: active ? .semibold : .medium))
          .foregroundStyle((active || hover) ? .white : .white.opacity(0.84))
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 10)
      .frame(height: 32)
      .background(
        active
          ? Color.neon.opacity(0.14)
          : (hover ? Color.white.opacity(0.075) : Color.clear),
        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .stroke(active ? Color.neon.opacity(0.45) : .clear, lineWidth: 0.8))
      .contentShape(Rectangle())
    }
    .disabled(disabled)
    .opacity(disabled ? 0.4 : 1)
    .onHover { hover = $0 }
    .animation(.easeOut(duration: 0.14), value: hover)
  }
}

struct Sidebar: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  @Environment(\.accessibilityReduceMotion) private var reduce
  @ViewState private var query = ""
  @ViewState private var labsExpanded = true
  @ViewState private var devopsExpanded = false
  @ViewState private var cyberExpanded = false

  private static let devopsItems = [
    "docker-dev", "k3s-dev", "podman-dev", "linux-sysadmin", "devops-ci", "web-stack",
  ]
  private static let cyberItems = [
    "linux-sec", "sec-net", "sec-forensics", "sec-redblue",
  ]

  private var isNewMachine: Bool {
    store.selected == nil && store.page == .newMachine
  }
  private var isSSH: Bool {
    store.selected == nil && store.page == .ssh
  }
  private var isDevOps: Bool {
    if store.selected == nil, case .devopsLabs = store.page { return true }
    return false
  }
  private var isCyberSec: Bool {
    if store.selected == nil, case .cyberSecLabs = store.page { return true }
    return false
  }
  private var isAILab: Bool {
    store.selected == nil && store.page == .aiLab
  }
  private var activePreset: String? {
    guard store.selected == nil else { return nil }
    switch store.page {
    case .devopsLabs(let p), .cyberSecLabs(let p): return p
    default: return nil
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Brand(scale: 1.16)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 10)
        .padding(.bottom, 4)

      VStack(spacing: 8) {
        Button {
          store.openPage(.newMachine)
        } label: {
          HStack {
            Image(systemName: "plus")
              .fontWeight(.semibold)
              .foregroundStyle(isNewMachine ? Color.neon : .white)
            Text(l10n.t("new_machine"))
              .fontWeight(.semibold)
              .foregroundStyle(.white)
            Spacer()
            Text("⌘N")
              .font(.system(size: 11, design: .monospaced))
              .foregroundStyle(isNewMachine ? Color.neon.opacity(0.85) : Color.muted)
          }
          .padding(.horizontal, 13)
          .frame(height: 40)
          .background(
            isNewMachine ? Color.neon.opacity(0.14) : Color.white.opacity(0.065),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
          .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(
              isNewMachine ? Color.neon.opacity(0.75) : Color.white.opacity(0.12),
              lineWidth: isNewMachine ? 1.1 : 0.8))
        }
        .keyboardShortcut("n")
        .accessibilityAddTraits(isNewMachine ? .isSelected : [])

        Button {
          store.openPage(.ssh)
        } label: {
          HStack {
            Image(systemName: "server.rack").foregroundStyle(Color.neon)
            Text(l10n.t("connect_ssh")).fontWeight(.medium)
            Spacer()
            Text("⇧⌘S").font(.system(size: 11, design: .monospaced))
              .foregroundStyle(isSSH ? Color.neon.opacity(0.85) : Color.muted)
          }
          .padding(.horizontal, 13)
          .frame(height: 36)
          .background(
            isSSH ? Color.neon.opacity(0.14) : Color.white.opacity(0.04),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
          .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(
              isSSH ? Color.neon.opacity(0.75) : Color.white.opacity(0.10),
              lineWidth: isSSH ? 1.0 : 0.8))
        }
        .keyboardShortcut("s", modifiers: [.command, .shift])
        .accessibilityLabel("Connect to a remote SSH server")
        .accessibilityAddTraits(isSSH ? .isSelected : [])
      }

      // Expandable LABS category (DevOps Labs + CyberSec Lab)
      VStack(alignment: .leading, spacing: 5) {
        Button {
          withAnimation(reduce ? nil : .easeOut(duration: 0.16)) {
            labsExpanded.toggle()
          }
        } label: {
          HStack(spacing: 5) {
            Image(systemName: labsExpanded ? "chevron.down" : "chevron.right")
              .font(.system(size: 8.5, weight: .bold))
              .foregroundStyle(Color.muted)
              .frame(width: 10)
            Cap(l10n.t("labs"))
            Spacer()
          }
          .padding(.horizontal, 7)
          .contentShape(Rectangle())
        }

        if labsExpanded {
          // DevOps Labs group
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
              Button {
                store.openPage(.devopsLabs(nil))
              } label: {
                HStack(spacing: 8) {
                  Image(systemName: "shippingbox.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.neon)
                  Text(l10n.t("devops_labs"))
                    .font(.system(size: 13, weight: isDevOps ? .semibold : .medium))
                    .lineLimit(1)
                  Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
              }
              .keyboardShortcut("l", modifiers: .command)
              Button {
                withAnimation(reduce ? nil : .easeOut(duration: 0.16)) {
                  devopsExpanded.toggle()
                }
              } label: {
                Image(systemName: devopsExpanded ? "chevron.down" : "chevron.right")
                  .font(.system(size: 9.5, weight: .bold))
                  .foregroundStyle(Color.muted)
                  .frame(width: 20, height: 26)
                  .contentShape(Rectangle())
              }
              .help(devopsExpanded ? "Collapse DevOps Labs" : "Expand DevOps Labs")
            }
            .padding(.leading, 11)
            .padding(.trailing, 5)
            .frame(height: 34)
            .background(
              isDevOps ? Color.neon.opacity(0.14) : Color.white.opacity(0.035),
              in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
              RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(
                isDevOps ? Color.neon.opacity(0.75) : Color.white.opacity(0.10),
                lineWidth: isDevOps ? 1.0 : 0.7))

            if devopsExpanded {
              VStack(alignment: .leading, spacing: 2) {
                ForEach(Self.devopsItems, id: \.self) { id in
                  let subActive = isDevOps && activePreset == id
                  Button {
                    store.openPage(.devopsLabs(id))
                  } label: {
                    HStack(spacing: 7) {
                      Circle()
                        .fill(subActive ? Color.neon : Color.white.opacity(0.28))
                        .frame(width: 4.5, height: 4.5)
                      Text(id)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(subActive ? Color.neon : .white.opacity(0.76))
                        .lineLimit(1)
                      Spacer(minLength: 0)
                    }
                    .padding(.leading, 22)
                    .padding(.trailing, 8)
                    .frame(height: 24)
                    .background(
                      subActive ? Color.neon.opacity(0.10) : Color.clear,
                      in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                  }
                }
              }
            }
          }

          // CyberSec Lab group
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
              Button {
                store.openPage(.cyberSecLabs(nil))
              } label: {
                HStack(spacing: 8) {
                  Image(systemName: "lock.shield.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.neon)
                  Text(l10n.t("cybersec_lab"))
                    .font(.system(size: 13, weight: isCyberSec ? .semibold : .medium))
                    .lineLimit(1)
                  Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
              }
              .keyboardShortcut("l", modifiers: [.command, .shift])
              Button {
                withAnimation(reduce ? nil : .easeOut(duration: 0.16)) {
                  cyberExpanded.toggle()
                }
              } label: {
                Image(systemName: cyberExpanded ? "chevron.down" : "chevron.right")
                  .font(.system(size: 9.5, weight: .bold))
                  .foregroundStyle(Color.muted)
                  .frame(width: 20, height: 26)
                  .contentShape(Rectangle())
              }
              .help(cyberExpanded ? "Collapse CyberSec Lab" : "Expand CyberSec Lab")
            }
            .padding(.leading, 11)
            .padding(.trailing, 5)
            .frame(height: 34)
            .background(
              isCyberSec ? Color.neon.opacity(0.14) : Color.white.opacity(0.035),
              in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
              RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(
                isCyberSec ? Color.neon.opacity(0.75) : Color.white.opacity(0.10),
                lineWidth: isCyberSec ? 1.0 : 0.7))

            if cyberExpanded {
              VStack(alignment: .leading, spacing: 2) {
                ForEach(Self.cyberItems, id: \.self) { id in
                  let subActive = isCyberSec && activePreset == id
                  Button {
                    store.openPage(.cyberSecLabs(id))
                  } label: {
                    HStack(spacing: 7) {
                      Circle()
                        .fill(subActive ? Color.neon : Color.white.opacity(0.28))
                        .frame(width: 4.5, height: 4.5)
                      Text(id)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(subActive ? Color.neon : .white.opacity(0.76))
                        .lineLimit(1)
                      Spacer(minLength: 0)
                    }
                    .padding(.leading, 22)
                    .padding(.trailing, 8)
                    .frame(height: 24)
                    .background(
                      subActive ? Color.neon.opacity(0.10) : Color.clear,
                      in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                  }
                }
              }
            }
          }
          // AI / LLM Lab (Ollama & vLLM — dedicated VM or Host Mac Metal, no Tools tab)
          Button {
            store.openPage(.aiLab)
          } label: {
            HStack(spacing: 8) {
              GeminiSparkLogo(size: 14)
              Text(l10n.t("ai_llm_lab"))
                .font(.system(size: 13, weight: isAILab ? .semibold : .medium))
                .lineLimit(1)
              Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .frame(height: 34)
            .background(
              isAILab ? Color.neon.opacity(0.14) : Color.white.opacity(0.035),
              in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
              RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(
                isAILab ? Color.neon.opacity(0.75) : Color.white.opacity(0.10),
                lineWidth: isAILab ? 1.0 : 0.7))
            .contentShape(Rectangle())
          }
          .keyboardShortcut("a", modifiers: [.command, .shift])
        }
      }

      HStack {
        Cap(l10n.t("machines"))
        if !store.machines.isEmpty {
          Text("\(store.machines.count)")
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(Color.neon)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.neon.opacity(0.14), in: Capsule())
        }
        Spacer()
        if store.refreshing {
          ProgressView().controlSize(.small)
        } else {
          Button {
            Task { await store.refresh() }
          } label: {
            Image(systemName: "arrow.clockwise")
          }.disabled(store.busy != nil).help("Refresh machines").keyboardShortcut("r")
          .accessibilityLabel("Refresh machines list")
        }
      }.padding(.horizontal, 7).foregroundStyle(Color.muted)
      if store.machines.count > 4 || !query.isEmpty {
        HStack {
          Image(systemName: "magnifyingglass")
          TextField(l10n.t("find_machine"), text: $query).textFieldStyle(.plain)
          if !query.isEmpty {
            Button {
              query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }
          }
        }.padding(9).glass(9, 0.04)
      }
      ScrollView {
        VStack(spacing: 7) {
          if store.machines.isEmpty && !store.refreshing {
            VStack(spacing: 8) {
              Image(systemName: "terminal")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Color.neon.opacity(0.75))
                .frame(width: 36, height: 36)
                .background(Color.neon.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
              Text(l10n.t("no_machines_yet"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
              Text(l10n.t("no_machines_hint"))
                .font(.caption)
                .foregroundStyle(Color.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
            .padding(.vertical, 16)
            .glass(12, 0.03)
          }
          ForEach(
            store.machines.filter { query.isEmpty || $0.id.localizedCaseInsensitiveContains(query) }
          ) { m in
            Button {
              store.select(m.id)
            } label: {
              HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                  Text(m.id).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                  Text(m.distro.name + " " + m.distro.version).font(.caption).lineLimit(1)
                    .foregroundStyle(Color.muted)
                }
                Spacer(minLength: 2)
                Circle().fill(
                  m.state == .ready
                    ? Color.neon
                    : m.state == .failed
                      ? Color.red
                      : (m.state == .starting || m.state == .stopping)
                        ? Color.orange : .white.opacity(0.32)
                ).frame(width: 7, height: 7)
                .shadow(color: m.running ? Color.neon : .clear, radius: 4).accessibilityLabel(
                  m.status)
              }.padding(.horizontal, 12).padding(.vertical, 10)
                .modifier(Highlight(active: store.selected == m.id))
            }.contextMenu { Actions(store: store, vm: m) }.help("\(m.id) · \(m.status)")
          }
        }.padding(1)
      }.scrollIndicators(.hidden)
      if let job = store.busy, store.minimized {
        Button {
          store.minimized = false
        } label: {
          VStack(alignment: .leading, spacing: 8) {
            HStack {
              Text(job.name).lineLimit(1).bold()
              Spacer()
              Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            Text(job.label).font(.caption).foregroundStyle(Color.muted)
            if let transfer = job.download {
              HStack {
                Text(transfer.indicator).fontWeight(.bold).foregroundStyle(Color.neon)
                Spacer()
                if let speed = transfer.speed { Text(speed).font(.caption) }
              }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            }
            ProgressView(value: job.download?.fraction).progressViewStyle(.linear)
          }.padding(12).modifier(Highlight(active: true))
        }.help("Show progress")
      }
      Divider()
      VStack(alignment: .leading, spacing: 4) {
        SidebarFooterRow(
          l10n.t("benchmark"), icon: "speedometer",
          active: store.selected == nil && store.page == .benchmark,
          disabled: store.busy != nil
        ) {
          store.openPage(.benchmark)
        }
        SidebarFooterRow(
          l10n.t("settings"), icon: "gearshape",
          active: store.selected == nil && store.page == .settings
        ) {
          store.openPage(.settings)
        }
        SidebarFooterRow(l10n.t("about_macsl"), icon: "info.circle", disabled: store.busy != nil) {
          store.showTour = true
        }
      }.padding(.bottom, 2)
    }.padding(14).frame(width: 222).navigationGlass(23).padding(.leading, 12).padding(.vertical, 12)
  }
}
struct Resource: View {
  let name: String, icon: String, unit: String
  @Binding var value: Int
  let maxValue: Int, minValue: Int, step: Int
  private var fraction: Double {
    guard maxValue > minValue else { return 1 }
    return min(1, max(0, Double(value - minValue) / Double(maxValue - minValue)))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label(name, systemImage: icon)
          .foregroundStyle(Color.muted)
          .font(.system(size: 12, weight: .medium))
        Spacer(minLength: 4)
        Text("max \(maxValue)")
          .font(.system(size: 10, design: .monospaced))
          .foregroundStyle(.white.opacity(0.38))
      }
      HStack {
        Text("\(value) \(unit)")
          .monospacedDigit()
          .font(.system(size: 17, weight: .semibold))
        Spacer(minLength: 3)
        Stepper(name, value: $value, in: minValue...maxValue, step: step).labelsHidden()
      }
      GeometryReader { geo in
        ZStack(alignment: .leading) {
          Capsule().fill(Color.white.opacity(0.08))
          Capsule()
            .fill(Color.neon.opacity(0.85))
            .frame(width: max(6, geo.size.width * fraction))
            .animation(.easeOut(duration: 0.18), value: value)
        }
      }
      .frame(height: 3)
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .glass(13, 0.05)
  }
}

private enum DistroCategory: String, CaseIterable {
  case popular = "Popular"
  case distros = "Distros"
  case containers = "Containers & K8s"
  case all = "All"

  private static let popularNames: Set<String> = [
    "Ubuntu", "Debian", "Fedora", "Arch Linux", "Alpine", "Docker",
  ]
  private static let containerNames: Set<String> = [
    "Docker", "K3s", "Podman", "Kubernetes", "BuildKit", "Apptainer", "faasd",
  ]

  func includes(_ d: Distro) -> Bool {
    switch self {
    case .popular: Self.popularNames.contains(d.name)
    case .distros: !Self.containerNames.contains(d.name)
    case .containers: Self.containerNames.contains(d.name)
    case .all: true
    }
  }
}

struct Setup: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  @Environment(\.accessibilityReduceMotion) private var reduce
  @ViewState private var distro = Distro.all[0]
  @ViewState private var step = 0
  @ViewState private var category: DistroCategory = .all
  @ViewState private var search = ""
  @ViewState private var showAdvanced = false
  @ViewState private var name = "ubuntu"
  @ViewState private var cpu = 2
  @ViewState private var ram = 2
  @ViewState private var disk = 24
  @ViewState private var rosetta = false
  @ViewState private var nested = false
  @ViewState private var guiMode = false
  @ViewState private var desktopEnv: DesktopEnvironment = .xfce
  @ViewState private var guiUser = ""
  @ViewState private var guiPass = ""
  @ViewState private var privateNetwork = false
  @ViewState private var mountMode: MountMode = .none
  @ViewState private var mountPath = ""
  @ViewState private var balloonEnabled = true
  @ViewState private var audioEnabled = true
  @ViewState private var displayRes = "1920x1200"
  @ViewState private var guestAgentEnabled = true
  @ViewState private var dnsPreset = "auto"
  @ViewState private var customDNS = ""
  @ViewState private var hostAliasesEnabled = true
  @ViewState private var customMAC = ""
  @ViewState private var initialPorts = ""
  @ViewState private var guestShell: GuestShell = .default
  @ViewState private var extraSSHPubkey = ""
  @ViewState private var selectedPackages: Set<String> = []
  @ViewState private var selectedProfile: Profile = .auto
  @ViewState private var edited = false
  @ViewState private var initialized = false
  @AppStorage("defaultProfile") private var preset = Profile.auto.rawValue
  private let maxCPU = Profile.maxVMCPU
  private let maxRAM = Profile.maxVMRAM
  private static let displayResOptions = [
    "1920x1080", "1920x1200", "2560x1440", "3024x1964", "3840x2160",
  ]
  private static let dnsPresets: [(id: String, label: String)] = [
    ("auto", "Auto"),
    ("1.1.1.1", "Cloudflare"),
    ("9.9.9.9", "Quad9"),
    ("8.8.8.8", "Google"),
    ("custom", "Custom"),
  ]
  private static let quickPackages = [
    "git", "curl", "jq", "htop", "tmux", "vim",
    "build-essential", "python3", "ripgrep", "unzip", "zsh", "tree",
  ]
  private var effectiveDNS: String {
    if dnsPreset == "custom" {
      let trimmed = customDNS.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? "auto" : trimmed
    }
    return dnsPreset
  }
  private var dnsError: String? {
    guard !privateNetwork, dnsPreset == "custom" else { return nil }
    let t = customDNS.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return nil }
    let ipv4 = t.split(separator: ".", omittingEmptySubsequences: false)
    if ipv4.count == 4 && ipv4.allSatisfy({ part in
      guard let n = Int(part), (0...255).contains(n), String(n) == part else { return false }
      return true
    }) {
      return nil
    }
    if t.contains(":") && t.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." }) {
      return nil
    }
    return "Enter a valid IPv4/IPv6 DNS address."
  }
  private var macError: String? {
    let t = customMAC.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !t.isEmpty else { return nil }
    let parts = t.split(separator: ":", omittingEmptySubsequences: false)
    guard parts.count == 6, parts.allSatisfy({ $0.count == 2 }),
      let first = UInt8(parts[0], radix: 16),
      parts.allSatisfy({ UInt8($0, radix: 16) != nil })
    else { return "Use format xx:xx:xx:xx:xx:xx." }
    if t == "00:00:00:00:00:00" || t == "ff:ff:ff:ff:ff:ff" {
      return "MAC cannot be all-zero or broadcast."
    }
    if first & 1 == 1 { return "MAC must be unicast (first byte even)." }
    return nil
  }
  private var portsError: String? {
    let t = initialPorts.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return nil }
    for tok in t.split(separator: ",") {
      let s = tok.trimmingCharacters(in: .whitespaces)
      if s.isEmpty { continue }
      guard let p = Int(s), (1024...65535).contains(p), p != 5901, p != 6080 else {
        return "Use ports 1024–65535 (22, 5901, 6080 reserved)."
      }
    }
    return nil
  }
  private var sshKeyError: String? {
    let t = extraSSHPubkey.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return nil }
    if t.count > 1024 || t.contains("\n") || t.contains("\r") || t.contains("\"") {
      return "Paste a single clean line without quotes."
    }
    let validPrefix =
      t.hasPrefix("ssh-ed25519 ") || t.hasPrefix("ssh-rsa ")
      || t.hasPrefix("ecdsa-sha2-nistp256 ")
    return validPrefix ? nil : "Must start with ssh-ed25519, ssh-rsa, or ecdsa-sha2-nistp256."
  }
  private var customizationValid: Bool {
    dnsError == nil && macError == nil && portsError == nil && sshKeyError == nil
  }
  private var customBadgeCount: Int {
    var n = 0
    if rosetta { n += 1 }
    if nested { n += 1 }
    if mountMode != .none { n += 1 }
    if !balloonEnabled { n += 1 }
    if !guestAgentEnabled { n += 1 }
    if distro.supportsGUI && guiMode && (!audioEnabled || displayRes != "1920x1200") { n += 1 }
    if !privateNetwork && effectiveDNS != "auto" { n += 1 }
    if !privateNetwork && !hostAliasesEnabled { n += 1 }
    if !customMAC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { n += 1 }
    if !initialPorts.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { n += 1 }
    if guestShell != .default { n += 1 }
    if !extraSSHPubkey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { n += 1 }
    if !privateNetwork && !selectedPackages.isEmpty { n += 1 }
    return n
  }
  private var createEnv: [String: String] {
    var env: [String: String] = [
      "MACSL_VZ_BALLOON": balloonEnabled ? "1" : "0",
      "MACSL_VZ_AUDIO": audioEnabled ? "1" : "0",
      "MACSL_VZ_DISPLAY_RES": displayRes,
      "MACSL_VZ_HOST_ALIASES": hostAliasesEnabled ? "1" : "0",
      "MACSL_VZ_GUEST_AGENT": guestAgentEnabled ? "1" : "0",
    ]
    let cleanMount = mountPath.trimmingCharacters(in: .whitespacesAndNewlines)
    if mountMode != .none && !cleanMount.isEmpty {
      env["MACSL_VZ_MOUNT_PATH"] = cleanMount
    }
    let cleanMAC = customMAC.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if !cleanMAC.isEmpty { env["MACSL_VZ_MAC"] = cleanMAC }
    let cleanPorts = initialPorts.trimmingCharacters(in: .whitespacesAndNewlines)
    if !cleanPorts.isEmpty { env["MACSL_VZ_PORTS"] = cleanPorts }
    let cleanKey = extraSSHPubkey.trimmingCharacters(in: .whitespacesAndNewlines)
    if !cleanKey.isEmpty { env["MACSL_VZ_SSH_PUBKEY"] = cleanKey }
    if !privateNetwork && !selectedPackages.isEmpty {
      env["MACSL_VZ_PACKAGES"] = selectedPackages.sorted().joined(separator: ",")
    }
    return env
  }
  private func pickMountFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Select Shared Folder"
    if panel.runModal() == .OK, let url = panel.url {
      mountPath = url.path
      if mountMode == .none { mountMode = .readOnly }
    }
  }
  private func randomizeMAC() {
    let b3 = Int.random(in: 0...255)
    let b4 = Int.random(in: 0...255)
    let b5 = Int.random(in: 0...255)
    customMAC = String(format: "52:54:00:%02x:%02x:%02x", b3, b4, b5)
  }
  private var runningUsage: (ram: Int, cpu: Int) {
    let active = store.machines.filter(\.running)
    return (active.reduce(0) { $0 + $1.ram }, active.reduce(0) { $0 + $1.cpu })
  }
  private var autoSummary: String {
    let usage = runningUsage
    return Profile.autoSizes(
      gui: distro.supportsGUI && guiMode, desktop: desktopEnv, distroID: distro.id,
      runningRAMGiB: usage.ram, runningCPUs: usage.cpu
    ).reason
  }
  var valid: Bool {
    let bytes = Array(name.utf8)
    guard (1...24).contains(bytes.count), (97...122).contains(bytes[0]) else { return false }
    guard bytes.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }) else {
      return false
    }
    return !store.machines.contains { $0.id == name }
  }
  private var filteredFamilies: [Distro] {
    let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty {
      return Distro.families.filter {
        $0.name.localizedCaseInsensitiveContains(trimmed)
          || $0.version.localizedCaseInsensitiveContains(trimmed)
      }
    }
    return Distro.families.filter { category.includes($0) }
  }
  func suggest() {
    guard !edited else { return }
    let base = String(distro.id.split(separator: "/").last!).components(separatedBy: "-")[0]
    var n = 1
    name = base
    while store.machines.contains(where: { $0.id == name }) {
      n += 1
      name = "\(base)-\(n)"
    }
  }
  private func categoryTitle(_ tab: DistroCategory) -> String {
    switch tab {
    case .popular: l10n.t("cat_popular")
    case .distros: l10n.t("cat_distros")
    case .containers: l10n.t("cat_containers")
    case .all: "\(l10n.t("cat_all")) (\(Distro.families.count))"
    }
  }
  private func profileTitle(_ p: Profile) -> String {
    switch p {
    case .auto: l10n.t("profile_auto")
    case .light: l10n.t("profile_light")
    case .balanced: l10n.t("profile_balanced")
    case .development: l10n.t("profile_developer")
    case .pro: l10n.t("profile_pro")
    }
  }
  private func syncGUISupport(for target: Distro) {
    if !target.supportsGUI {
      guiMode = false
    } else if !target.supportedDesktops.contains(desktopEnv) {
      desktopEnv = target.supportedDesktops.first ?? .xfce
    }
    if selectedProfile == .auto {
      apply(.auto)
    }
  }
  func apply(_ p: Profile) {
    selectedProfile = p
    let usage = runningUsage
    let sized = p.resolvedSizes(
      gui: distro.supportsGUI && guiMode, desktop: desktopEnv, distroID: distro.id,
      runningRAMGiB: usage.ram, runningCPUs: usage.cpu)
    cpu = sized.cpu
    ram = sized.ram
    disk = sized.disk
  }
  var choices: some View {
    Group {
      if filteredFamilies.isEmpty {
        HStack(spacing: 10) {
          Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
          Text("No operating systems match \"\(search)\"")
            .font(.system(size: 13)).foregroundStyle(Color.muted)
          Spacer()
          Button(l10n.t("clear")) { search = "" }
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.neon)
        }
        .padding(.horizontal, 14)
        .frame(height: 60)
        .glass(12, 0.03)
      } else {
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10
        ) {
          ForEach(filteredFamilies) { d in
            let isSelected = d.name == distro.name
            Button {
              if distro.name != d.name {
                distro = d
                syncGUISupport(for: d)
              }
              suggest()
            } label: {
              HStack(spacing: 10) {
                DistroIcon(d: d).foregroundStyle(isSelected ? Color.neon : .white)
                VStack(alignment: .leading, spacing: 3) {
                  Text(d.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                  Text(d.versions.count == 1 ? d.version : "\(d.versions.count) versions")
                    .font(.caption)
                    .foregroundStyle(isSelected ? .white.opacity(0.75) : Color.muted)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(isSelected ? Color.neon : .white.opacity(0.2))
              }
              .padding(.horizontal, 11)
              .frame(height: 60)
              .modifier(Highlight(active: isSelected))
            }.accessibilityAddTraits(isSelected ? .isSelected : [])
          }
        }
      }
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          // Header
          HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
              Text(l10n.t("new_machine")).font(.system(size: 28, weight: .bold))
              Text(l10n.t("new_machine_subtitle"))
                .font(.system(size: 13.5))
                .foregroundStyle(Color.muted)
            }
            Spacer()
            HStack(spacing: 6) {
              Image(systemName: "cpu").foregroundStyle(Color.neon)
              Text("Apple Silicon · ARM64")
            }
            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.84))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .glass(999, 0.05)
          }

          // Stepper (shown after leaving first page for a cleaner landing view)
          if step > 0 {
            FlowStepper(
              steps: ["Select OS", "Resources & Config", "Review & Launch"],
              current: $step,
              canAdvance: { s in s == 0 ? valid : true })
          }

          if step == 0 {
          // OS Selector with Category Tabs + Inline Search
          VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
              Cap(l10n.t("operating_system"))
              Spacer(minLength: 8)
              HStack(spacing: 2) {
                ForEach(DistroCategory.allCases, id: \.rawValue) { tab in
                  let active = search.trimmingCharacters(in: .whitespaces).isEmpty && category == tab
                  Button {
                    withAnimation(reduce ? nil : .easeOut(duration: 0.16)) {
                      search = ""
                      category = tab
                    }
                  } label: {
                    Text(categoryTitle(tab))
                      .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                      .foregroundStyle(active ? Color.neon : Color.muted)
                      .padding(.horizontal, 10)
                      .frame(height: 26)
                      .background(
                        active ? Color.neon.opacity(0.15) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                  }
                }
              }
              .padding(3)
              .glass(10, 0.035)
              HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                  .font(.system(size: 11))
                  .foregroundStyle(Color.muted)
                TextField(l10n.t("filter_os"), text: $search)
                  .textFieldStyle(.plain)
                  .font(.system(size: 12))
                if !search.isEmpty {
                  Button {
                    search = ""
                  } label: {
                    Image(systemName: "xmark.circle.fill")
                      .font(.system(size: 11))
                      .foregroundStyle(Color.muted)
                  }
                }
              }
              .padding(.horizontal, 9)
              .frame(width: 136, height: 32)
              .glass(10, 0.04)
            }
            choices
          }

          // Machine Name + Release Version Row
          HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
              Cap(l10n.t("machine_name"))
              HStack(spacing: 8) {
                TextField(
                  "my-linux",
                  text: Binding(
                    get: { name },
                    set: {
                      name = $0
                      edited = true
                    })
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, design: .monospaced))
                Image(
                  systemName: valid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                )
                .font(.system(size: 13))
                .foregroundStyle(valid ? Color.neon : Color.orange)
                .accessibilityLabel(valid ? "Valid machine name" : "Invalid machine name")
              }
              .padding(.horizontal, 13)
              .frame(height: 40)
              .glass(10, 0.055)
              if !valid {
                Text(
                  store.machines.contains { $0.id == name }
                    ? "That name is already in use."
                    : "Use 1–24 lowercase letters, digits or hyphens starting with a letter."
                )
                .font(.caption)
                .foregroundStyle(Color.orange)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 7) {
              Cap(l10n.t("release_version"))
              if distro.versions.count == 1 {
                HStack {
                  Text(distro.version)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                  Spacer()
                  Text("ONLY")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.muted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.07), in: Capsule())
                }
                .padding(.horizontal, 13)
                .frame(width: 240, height: 40)
                .glass(10, 0.04)
              } else {
                Picker("Version", selection: $distro) {
                  ForEach(distro.versions) { release in
                    Text(release.version).tag(release)
                  }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .padding(.horizontal, 6)
                .frame(width: 240, height: 40)
                .glass(10, 0.055)
              }
            }
          }
          }

          if step == 1 {
          // Resources with Segmented Presets
          VStack(spacing: 11) {
            HStack {
              Cap(l10n.t("resources"))
              Spacer()
              HStack(spacing: 2) {
                ForEach(Profile.allCases, id: \.rawValue) { p in
                  let usage = runningUsage
                  let sized = p.resolvedSizes(
                    gui: distro.supportsGUI && guiMode, desktop: desktopEnv, distroID: distro.id,
                    runningRAMGiB: usage.ram, runningCPUs: usage.cpu)
                  let active = selectedProfile == p && (cpu, ram, disk) == (sized.cpu, sized.ram, sized.disk)
                  Button {
                    withAnimation(reduce ? nil : .easeOut(duration: 0.16)) { apply(p) }
                  } label: {
                    HStack(spacing: 4) {
                      if p == .auto {
                        Image(systemName: "wand.and.stars").font(.system(size: 10.5))
                      }
                      Text(profileTitle(p))
                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .foregroundStyle(active ? Color.neon : Color.muted)
                    .background(
                      active ? Color.neon.opacity(0.15) : Color.clear,
                      in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                  }
                  .help(
                    p == .auto
                      ? autoSummary
                      : "\(sized.cpu) vCPU · \(sized.ram) GiB RAM · \(sized.disk) GiB disk"
                  )
                }
              }
              .padding(3)
              .glass(10, 0.04)
            }
            HStack(spacing: 10) {
              Resource(
                name: l10n.t("cpu"), icon: "cpu", unit: cpu == 1 ? "core" : "cores", value: $cpu,
                maxValue: maxCPU, minValue: 1, step: 1)
              Resource(
                name: l10n.t("memory"), icon: "memorychip", unit: "GiB", value: $ram, maxValue: maxRAM,
                minValue: 1, step: 1)
              Resource(
                name: l10n.t("disk_limit"), icon: "internaldrive", unit: "GiB", value: $disk, maxValue: 512,
                minValue: 8, step: 8)
            }
            if selectedProfile == .auto {
              let usage = runningUsage
              let auto = Profile.autoSizes(
                gui: distro.supportsGUI && guiMode, desktop: desktopEnv, distroID: distro.id,
                runningRAMGiB: usage.ram, runningCPUs: usage.cpu)
              if (cpu, ram, disk) == (auto.cpu, auto.ram, auto.disk) {
                HStack(spacing: 6) {
                  Image(systemName: "wand.and.stars")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.neon)
                  Text(auto.reason)
                    .font(.caption)
                    .foregroundStyle(Color.muted)
                  Spacer()
                }
                .padding(.horizontal, 4)
              }
            }
          }

          // Environment Mode (GUI option shown ONLY for GUI-supported OS families)
          VStack(alignment: .leading, spacing: 11) {
            Cap(l10n.t("environment_mode"))
            if distro.supportsGUI {
              HStack(spacing: 12) {
                Button {
                  withAnimation(reduce ? nil : .spring(response: 0.28, dampingFraction: 0.88)) {
                    guiMode = false
                  }
                } label: {
                  HStack(spacing: 12) {
                    Image(systemName: "apple.terminal.fill")
                      .font(.system(size: 20, weight: .semibold))
                      .foregroundStyle(!guiMode ? Color.neon : .white.opacity(0.75))
                      .frame(width: 40, height: 40)
                      .background(
                        (!guiMode ? Color.neon.opacity(0.14) : Color.white.opacity(0.06)),
                        in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                      HStack(spacing: 7) {
                        Text(l10n.t("cli_only")).font(.system(size: 14, weight: .semibold))
                        Text(l10n.t("badge_fastest"))
                          .font(.system(size: 9, weight: .bold, design: .monospaced))
                          .foregroundStyle(!guiMode ? Color.neon : Color.muted)
                          .padding(.horizontal, 6)
                          .padding(.vertical, 2)
                          .background(
                            !guiMode ? Color.neon.opacity(0.15) : Color.white.opacity(0.06),
                            in: Capsule())
                      }
                      Text("Headless ARM64 Linux · lowest RAM & instant shell")
                        .font(.caption).foregroundStyle(Color.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: !guiMode ? "checkmark.circle.fill" : "circle")
                      .foregroundStyle(!guiMode ? Color.neon : .white.opacity(0.22))
                  }
                  .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                  .modifier(Highlight(active: !guiMode))
                }
                .accessibilityAddTraits(!guiMode ? .isSelected : [])

                Button {
                  withAnimation(reduce ? nil : .spring(response: 0.28, dampingFraction: 0.88)) {
                    guiMode = true
                    if !distro.supportedDesktops.contains(desktopEnv) {
                      desktopEnv = distro.supportedDesktops.first ?? .xfce
                    }
                    let rec = desktopEnv.recommended
                    if cpu < min(maxCPU, rec.cpu) { cpu = min(maxCPU, rec.cpu) }
                    if ram < min(maxRAM, rec.ram) { ram = min(maxRAM, rec.ram) }
                    if disk < rec.disk { disk = rec.disk }
                  }
                } label: {
                  HStack(spacing: 12) {
                    Image(systemName: "macwindow")
                      .font(.system(size: 20, weight: .semibold))
                      .foregroundStyle(guiMode ? Color.neon : .white.opacity(0.75))
                      .frame(width: 40, height: 40)
                      .background(
                        (guiMode ? Color.neon.opacity(0.14) : Color.white.opacity(0.06)),
                        in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                      HStack(spacing: 7) {
                        Text(l10n.t("gui_cli")).font(.system(size: 14, weight: .semibold))
                        Text(l10n.t("badge_desktop"))
                          .font(.system(size: 9, weight: .bold, design: .monospaced))
                          .foregroundStyle(guiMode ? Color.neon : Color.muted)
                          .padding(.horizontal, 6)
                          .padding(.vertical, 2)
                          .background(
                            guiMode ? Color.neon.opacity(0.15) : Color.white.opacity(0.06),
                            in: Capsule())
                      }
                      Text("Full desktop display + terminal & detach window")
                        .font(.caption).foregroundStyle(Color.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: guiMode ? "checkmark.circle.fill" : "circle")
                      .foregroundStyle(guiMode ? Color.neon : .white.opacity(0.22))
                  }
                  .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                  .modifier(Highlight(active: guiMode))
                }
                .accessibilityAddTraits(guiMode ? .isSelected : [])
              }
              if guiMode {
                VStack(alignment: .leading, spacing: 10) {
                  Cap(l10n.t("desktop_environment"))
                  HStack(spacing: 10) {
                    ForEach(distro.supportedDesktops) { de in
                      let active = desktopEnv == de
                      Button {
                        desktopEnv = de
                        let rec = de.recommended
                        if cpu < min(maxCPU, rec.cpu) { cpu = min(maxCPU, rec.cpu) }
                        if ram < min(maxRAM, rec.ram) { ram = min(maxRAM, rec.ram) }
                        if disk < rec.disk { disk = rec.disk }
                      } label: {
                        VStack(alignment: .leading, spacing: 3) {
                          HStack {
                            Text(de.label).font(.system(size: 13, weight: .semibold))
                            Spacer(minLength: 4)
                            Image(systemName: active ? "checkmark.circle.fill" : "circle")
                              .font(.system(size: 12))
                              .foregroundStyle(active ? Color.neon : .white.opacity(0.22))
                          }
                          Text(de.subtitle).font(.caption2).foregroundStyle(Color.muted).lineLimit(1)
                        }
                        .padding(11).frame(maxWidth: .infinity, alignment: .leading)
                        .modifier(Highlight(active: active))
                      }
                    }
                  }
                  Cap(l10n.t("linux_account_optional"))
                  HStack(spacing: 10) {
                    TextField("Username (blank = auto-login)", text: $guiUser)
                      .textFieldStyle(.plain)
                      .padding(.horizontal, 12).frame(height: 36).glass(9, 0.05)
                    SecureField("Password (optional)", text: $guiPass)
                      .textFieldStyle(.plain)
                      .padding(.horizontal, 12).frame(height: 36).glass(9, 0.05)
                  }
                  Text(
                    "Leave blank for instant auto-login. If you set a username or password, your desktop screen stays visible while enabling sudo and lock-screen authentication."
                  )
                  .font(.caption)
                  .foregroundStyle(Color.muted)
                }
                .padding(13)
                .glass(12, 0.03)
                .transition(reduce ? .opacity : .opacity.combined(with: .offset(y: -6)))
              }
            } else {
              HStack(spacing: 12) {
                Image(systemName: "apple.terminal.fill")
                  .font(.system(size: 20, weight: .semibold))
                  .foregroundStyle(Color.neon)
                  .frame(width: 40, height: 40)
                  .background(Color.neon.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                  HStack(spacing: 7) {
                    Text(l10n.t("cli_only")).font(.system(size: 14, weight: .semibold))
                    Text(l10n.t("badge_headless"))
                      .font(.system(size: 9, weight: .bold, design: .monospaced))
                      .foregroundStyle(Color.neon)
                      .padding(.horizontal, 6)
                      .padding(.vertical, 2)
                      .background(Color.neon.opacity(0.15), in: Capsule())
                  }
                  Text(l10n.t("headless_only_note"))
                    .font(.caption).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark.circle.fill")
                  .foregroundStyle(Color.neon)
              }
              .padding(13).frame(maxWidth: .infinity, alignment: .leading)
              .modifier(Highlight(active: true))
            }
          }

          // Network Connectivity (Internet NAT vs Private Offline)
          VStack(alignment: .leading, spacing: 10) {
            Cap(l10n.t("network_access"))
            HStack(spacing: 12) {
              Button {
                privateNetwork = false
              } label: {
                HStack(spacing: 12) {
                  Image(systemName: "globe")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(!privateNetwork ? Color.neon : .white.opacity(0.75))
                    .frame(width: 38, height: 38)
                    .background(
                      (!privateNetwork ? Color.neon.opacity(0.14) : Color.white.opacity(0.06)),
                      in: RoundedRectangle(cornerRadius: 10))
                  VStack(alignment: .leading, spacing: 3) {
                    Text(l10n.t("internet_nat")).font(.system(size: 13.5, weight: .semibold))
                    Text(l10n.t("internet_nat_desc"))
                      .font(.caption).foregroundStyle(Color.muted)
                  }
                  Spacer(minLength: 0)
                  Image(systemName: !privateNetwork ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(!privateNetwork ? Color.neon : .white.opacity(0.22))
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .modifier(Highlight(active: !privateNetwork))
              }
              Button {
                privateNetwork = true
              } label: {
                HStack(spacing: 12) {
                  Image(systemName: "lock.shield.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(privateNetwork ? Color.neon : .white.opacity(0.75))
                    .frame(width: 38, height: 38)
                    .background(
                      (privateNetwork ? Color.neon.opacity(0.14) : Color.white.opacity(0.06)),
                      in: RoundedRectangle(cornerRadius: 10))
                  VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                      Text(l10n.t("private_offline")).font(.system(size: 13.5, weight: .semibold))
                      Text(l10n.t("isolated"))
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(privateNetwork ? Color.neon : Color.muted)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(
                          privateNetwork ? Color.neon.opacity(0.15) : Color.white.opacity(0.06),
                          in: Capsule())
                    }
                    Text(l10n.t("private_offline_desc"))
                      .font(.caption).foregroundStyle(Color.muted)
                  }
                  Spacer(minLength: 0)
                  Image(systemName: privateNetwork ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(privateNetwork ? Color.neon : .white.opacity(0.22))
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .modifier(Highlight(active: privateNetwork))
              }
            }
          }

          // Collapsible Native Apple VZ Customization Suite
          VStack(alignment: .leading, spacing: 0) {
            Button {
              withAnimation(reduce ? nil : .easeOut(duration: 0.2)) {
                showAdvanced.toggle()
              }
            } label: {
              HStack(spacing: 10) {
                Image(systemName: showAdvanced ? "chevron.down" : "chevron.right")
                  .font(.system(size: 11, weight: .bold))
                  .foregroundStyle(Color.muted)
                  .frame(width: 14)
                Text("Native Apple VZ Customization")
                  .font(.system(size: 13, weight: .semibold))
                Text("VirtioFS · Hardware · Network & Ports · Cloud-Init")
                  .font(.caption)
                  .foregroundStyle(Color.muted)
                  .lineLimit(1)
                Spacer()
                if rosetta { badgePill("Rosetta") }
                if nested { badgePill("KVM") }
                if mountMode != .none {
                  badgePill(mountMode == .readOnly ? "VirtioFS RO" : "VirtioFS RW")
                }
                if customBadgeCount > 0 {
                  Text("\(customBadgeCount) custom")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.08), in: Capsule())
                }
              }
              .padding(.horizontal, 14)
              .frame(height: 44)
              .contentShape(Rectangle())
            }
            if showAdvanced {
              Divider().opacity(0.5)
              VStack(spacing: 12) {
                // Card 1: VirtioFS Shared Folder
                VStack(alignment: .leading, spacing: 10) {
                  HStack {
                    Cap("VirtioFS Shared Folder")
                    Spacer()
                    Text(mountMode == .none ? "Isolated" : "Guest: \(mountPath.isEmpty ? "Home mirror" : "/mnt/project")")
                      .font(.system(size: 10.5, design: .monospaced))
                      .foregroundStyle(Color.muted)
                  }
                  HStack(spacing: 4) {
                    ForEach(MountMode.allCases, id: \.rawValue) { mode in
                      let active = mountMode == mode
                      Button {
                        mountMode = mode
                      } label: {
                        Text(mode == .none ? "Isolated" : mode.label)
                          .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                          .foregroundStyle(active ? Color.neon : Color.muted)
                          .frame(maxWidth: .infinity)
                          .frame(height: 28)
                          .background(
                            active ? Color.neon.opacity(0.15) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                      }
                    }
                  }
                  .padding(3)
                  .glass(9, 0.04)
                  if mountMode != .none {
                    HStack(spacing: 8) {
                      TextField("Host folder path (blank = Home directory)", text: $mountPath)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 11)
                        .frame(height: 34)
                        .glass(8, 0.05)
                      Button {
                        pickMountFolder()
                      } label: {
                        Label("Choose…", systemImage: "folder")
                          .font(.system(size: 12, weight: .medium))
                      }
                      .buttonStyle(QuietButton())
                      if !mountPath.isEmpty {
                        Button {
                          mountPath = ""
                        } label: {
                          Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.muted)
                        }
                      }
                    }
                  }
                }
                .padding(13)
                .glass(11, 0.035)

                // Card 2: Hardware & Performance
                VStack(alignment: .leading, spacing: 10) {
                  Cap("Hardware & Performance")
                  LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                    spacing: 10
                  ) {
                    vzToggleCard(
                      "Rosetta x86_64", "Run Intel Linux binaries on Apple Silicon",
                      isOn: $rosetta)
                    vzToggleCard(
                      "Nested KVM", "Enable KVM inside Linux (M3 or newer)",
                      isOn: $nested)
                    vzToggleCard(
                      "Memory Ballooning", "Reclaim idle guest RAM dynamically",
                      isOn: $balloonEnabled)
                    vzToggleCard(
                      "Native vsock Agent", "Sub-3 ms shell & metrics (off = SSH only)",
                      isOn: $guestAgentEnabled)
                    if distro.supportsGUI && guiMode {
                      vzToggleCard(
                        "VirtioSound Audio", "Native CoreAudio output for GUI desktops",
                        isOn: $audioEnabled)
                      HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                          Text("VirtioGPU Display").font(.system(size: 12.5, weight: .semibold))
                          Text("Scanout resolution").font(.caption2).foregroundStyle(Color.muted)
                        }
                        Spacer(minLength: 4)
                        Picker("Display Resolution", selection: $displayRes) {
                          ForEach(Self.displayResOptions, id: \.self) { res in
                            Text(res).tag(res)
                          }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 118)
                      }
                      .padding(11)
                      .glass(9, 0.035)
                    }
                  }
                }
                .padding(13)
                .glass(11, 0.035)

                // Card 3: Networking, DNS & Ports
                VStack(alignment: .leading, spacing: 10) {
                  HStack {
                    Cap("Networking, DNS & Ports")
                    Spacer()
                    if privateNetwork {
                      Text("DNS & aliases paused in Private mode")
                        .font(.caption2)
                        .foregroundStyle(Color.orange)
                    }
                  }
                  if !privateNetwork {
                    VStack(alignment: .leading, spacing: 6) {
                      Text("DNS Resolver").font(.caption).foregroundStyle(Color.muted)
                      HStack(spacing: 4) {
                        ForEach(Self.dnsPresets, id: \.id) { presetItem in
                          let active = dnsPreset == presetItem.id
                          Button {
                            dnsPreset = presetItem.id
                          } label: {
                            Text(presetItem.label)
                              .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                              .foregroundStyle(active ? Color.neon : Color.muted)
                              .frame(maxWidth: .infinity)
                              .frame(height: 26)
                              .background(
                                active ? Color.neon.opacity(0.15) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                          }
                        }
                      }
                      .padding(3)
                      .glass(8, 0.04)
                      if dnsPreset == "custom" {
                        TextField("e.g. 1.1.1.1", text: $customDNS)
                          .textFieldStyle(.plain)
                          .font(.system(size: 12, design: .monospaced))
                          .padding(.horizontal, 11)
                          .frame(height: 32)
                          .glass(8, 0.05)
                        if let dnsError {
                          Text(dnsError).font(.caption2).foregroundStyle(Color.orange)
                        }
                      }
                    }
                    vzToggleCard(
                      "host.docker.internal alias", "Inject host aliases into /etc/hosts & DNS proxy",
                      isOn: $hostAliasesEnabled)
                  }
                  HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                      Text("Persistent MAC Address").font(.caption).foregroundStyle(Color.muted)
                      HStack(spacing: 6) {
                        TextField("Auto (52:54:00:…)", text: $customMAC)
                          .textFieldStyle(.plain)
                          .font(.system(size: 12, design: .monospaced))
                          .padding(.horizontal, 11)
                          .frame(height: 32)
                          .glass(8, 0.05)
                        Button {
                          randomizeMAC()
                        } label: {
                          Image(systemName: "die.face.5")
                            .font(.system(size: 13))
                        }
                        .buttonStyle(QuietButton())
                        .help("Generate random unicast MAC")
                      }
                      if let macError {
                        Text(macError).font(.caption2).foregroundStyle(Color.orange)
                      }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 5) {
                      Text("Initial vsock Port Forwards").font(.caption).foregroundStyle(Color.muted)
                      TextField("e.g. 3000, 8080", text: $initialPorts)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .glass(8, 0.05)
                      if let portsError {
                        Text(portsError).font(.caption2).foregroundStyle(Color.orange)
                      }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                  }
                }
                .padding(13)
                .glass(11, 0.035)

                // Card 4: Shell, SSH Key & First-Boot Packages
                VStack(alignment: .leading, spacing: 10) {
                  Cap("Shell, SSH Key & First-Boot Packages")
                  HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                      Text("Default Login Shell").font(.caption).foregroundStyle(Color.muted)
                      HStack(spacing: 4) {
                        ForEach(GuestShell.allCases, id: \.rawValue) { sh in
                          let active = guestShell == sh
                          Button {
                            guestShell = sh
                          } label: {
                            Text(sh.label)
                              .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                              .foregroundStyle(active ? Color.neon : Color.muted)
                              .frame(maxWidth: .infinity)
                              .frame(height: 26)
                              .background(
                                active ? Color.neon.opacity(0.15) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                          }
                        }
                      }
                      .padding(3)
                      .glass(8, 0.04)
                    }
                    .frame(width: 250, alignment: .leading)
                    VStack(alignment: .leading, spacing: 5) {
                      Text("Extra SSH Public Key (optional)").font(.caption).foregroundStyle(Color.muted)
                      TextField("ssh-ed25519 AAAA… user@host", text: $extraSSHPubkey)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, design: .monospaced))
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .glass(8, 0.05)
                      if let sshKeyError {
                        Text(sshKeyError).font(.caption2).foregroundStyle(Color.orange)
                      }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                  }
                  VStack(alignment: .leading, spacing: 6) {
                    HStack {
                      Text("First-Boot Dev Packages (up to 12)")
                        .font(.caption)
                        .foregroundStyle(Color.muted)
                      Spacer()
                      if privateNetwork {
                        Text("Disabled in Private mode")
                          .font(.caption2)
                          .foregroundStyle(Color.orange)
                      } else if !selectedPackages.isEmpty {
                        Button("Clear") { selectedPackages.removeAll() }
                          .font(.caption2)
                          .foregroundStyle(Color.neon)
                      }
                    }
                    LazyVGrid(
                      columns: [GridItem(.adaptive(minimum: 98, maximum: 140), spacing: 6)],
                      spacing: 6
                    ) {
                      ForEach(Self.quickPackages, id: \.self) { pkg in
                        let on = selectedPackages.contains(pkg)
                        Button {
                          guard !privateNetwork else { return }
                          if on {
                            selectedPackages.remove(pkg)
                          } else if selectedPackages.count < 12 {
                            selectedPackages.insert(pkg)
                          }
                        } label: {
                          HStack(spacing: 4) {
                            Image(systemName: on ? "checkmark.circle.fill" : "plus.circle")
                              .font(.system(size: 10))
                            Text(pkg)
                              .font(.system(size: 11, design: .monospaced))
                              .lineLimit(1)
                          }
                          .foregroundStyle(
                            privateNetwork
                              ? Color.muted.opacity(0.45)
                              : (on ? Color.neon : .white.opacity(0.8))
                          )
                          .frame(maxWidth: .infinity)
                          .frame(height: 28)
                          .background(
                            on && !privateNetwork
                              ? Color.neon.opacity(0.14) : Color.white.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                          .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                              .stroke(
                                on && !privateNetwork
                                  ? Color.neon.opacity(0.45) : Color.white.opacity(0.08),
                                lineWidth: 1))
                        }
                        .disabled(privateNetwork)
                      }
                    }
                  }
                }
                .padding(13)
                .glass(11, 0.035)
              }
              .padding(12)
            }
          }
          .glass(12, 0.035)
          }

          if step == 2 {
            let effectiveGUI = distro.supportsGUI && guiMode
            VStack(alignment: .leading, spacing: 14) {
              Cap(l10n.t("ready_to_launch"))
              HStack(spacing: 16) {
                DistroIcon(d: distro)
                  .scaleEffect(1.3)
                  .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 4) {
                  Text(name).font(.system(size: 24, weight: .bold))
                  Text("\(distro.name) \(distro.version) · ARM64")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.muted)
                }
                Spacer()
                Button(l10n.t("change_os")) { step = 0 }.buttonStyle(QuietButton())
                Button(l10n.t("edit_config")) { step = 1 }.buttonStyle(QuietButton())
              }
              .padding(18)
              .glass(14, 0.05)

              LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 220, maximum: 420), spacing: 12)],
                spacing: 12
              ) {
                reviewTile("CPU", "cpu", "\(cpu) vCPU")
                reviewTile("Memory", "memorychip", "\(ram) GiB RAM")
                reviewTile("Disk Limit", "internaldrive", "\(disk) GiB")
                reviewTile(
                  "Mode", effectiveGUI ? "macwindow" : "apple.terminal.fill",
                  effectiveGUI ? "GUI + CLI (\(desktopEnv.label))" : "CLI Only")
                reviewTile(
                  "Network", privateNetwork ? "lock.shield.fill" : "globe",
                  privateNetwork ? "Private (Offline)" : "Internet (NAT)")
                reviewTile(
                  "Virtualization", "square.stack.3d.up",
                  "Rosetta: \(rosetta ? "On" : "Off") · KVM: \(nested ? "On" : "Off") · Balloon: \(balloonEnabled ? "On" : "Off")")
                reviewTile(
                  "Shared Folder", "folder",
                  mountMode == .none
                    ? "Isolated (Off)"
                    : "\(mountMode.label) · \(mountPath.isEmpty ? "Home" : (mountPath as NSString).lastPathComponent)")
                reviewTile(
                  "Agent & Shell", "apple.terminal",
                  "\(guestAgentEnabled ? "vsock" : "SSH only") · \(guestShell.label)")
                if effectiveGUI {
                  reviewTile(
                    "Display & Audio", "display",
                    "\(displayRes) · Audio: \(audioEnabled ? "On" : "Off")")
                }
                if !privateNetwork && (effectiveDNS != "auto" || !hostAliasesEnabled) {
                  reviewTile(
                    "DNS & Aliases", "network",
                    "DNS: \(effectiveDNS) · Aliases: \(hostAliasesEnabled ? "On" : "Off")")
                }
                let cleanPorts = initialPorts.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleanPorts.isEmpty {
                  reviewTile("Port Forwards", "arrow.left.arrow.right", cleanPorts)
                }
                if !privateNetwork && !selectedPackages.isEmpty {
                  reviewTile(
                    "First-Boot Packages", "shippingbox",
                    selectedPackages.sorted().joined(separator: ", "))
                }
              }
            }
          }
        }.padding(.horizontal, 32).padding(.vertical, 22).frame(maxWidth: 980).frame(
          maxWidth: .infinity)
      }
      Divider()
      // Rich Sticky Footer Summary Bar
      HStack(spacing: 12) {
        let effectiveGUI = distro.supportsGUI && guiMode
        if step > 0 {
          Button {
            step -= 1
          } label: {
            Label(l10n.t("back"), systemImage: "chevron.left")
          }
          .buttonStyle(QuietButton())
        }
        DistroIcon(d: distro)
          .scaleEffect(0.76)
          .frame(width: 28, height: 28)
        VStack(alignment: .leading, spacing: 2) {
          Text("\(distro.name) \(distro.version)")
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
          Text(name.isEmpty ? "unnamed" : name)
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Color.muted)
            .lineLimit(1)
        }
        HStack(spacing: 6) {
          Text("\(cpu) vCPU · \(ram) GiB · \(disk) GiB")
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .glass(7, 0.045)
          Text(effectiveGUI ? "GUI · \(desktopEnv.label)" : l10n.t("cli_only"))
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(Color.neon)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.neon.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
          if privateNetwork {
            Label("Private", systemImage: "lock.shield.fill")
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(Color.orange)
              .padding(.horizontal, 9)
              .padding(.vertical, 4)
              .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
          }
        }
        .padding(.leading, 4)
        Spacer()
        if step == 0 {
          Button {
            step = 1
          } label: {
            HStack(spacing: 6) {
              Text(l10n.t("next_resources"))
              Image(systemName: "arrow.right")
            }
          }
          .buttonStyle(MainButton())
          .disabled(!valid)
        } else if step == 1 {
          Button {
            step = 2
          } label: {
            HStack(spacing: 6) {
              Text(l10n.t("next_review"))
              Image(systemName: "arrow.right")
            }
          }
          .buttonStyle(MainButton())
          .disabled(!customizationValid)
        } else {
          Button {
            store.launch(
              name,
              create: [
                distro.id, String(cpu), String(ram), String(disk),
                rosetta ? "1" : "0", nested ? "1" : "0", mountMode.rawValue,
                guestShell.rawValue, "0", privateNetwork ? "auto" : effectiveDNS,
                effectiveGUI ? "1" : "0", desktopEnv.rawValue,
                privateNetwork ? "private" : "internet",
              ],
              createEnv: createEnv,
              desktopEnv: effectiveGUI ? desktopEnv : nil,
              guiUser: effectiveGUI ? guiUser : "",
              guiPass: effectiveGUI ? guiPass : "")
          } label: {
            Label(l10n.t("start_linux"), systemImage: "play.fill")
          }.buttonStyle(MainButton())
            .disabled(!valid || !customizationValid || store.busy != nil || store.refreshing)
            .keyboardShortcut(.defaultAction)
        }
      }
      .padding(.horizontal, 32)
      .padding(.vertical, 14)
      .background(Color.black.opacity(0.45))
    }.onAppear {
      if !initialized {
        apply(Profile(rawValue: preset) ?? .auto)
        initialized = true
      }
      syncGUISupport(for: distro)
      suggest()
    }.onChange(of: distro) { _, value in
      syncGUISupport(for: value)
    }.onChange(of: guiMode) { _, _ in
      if selectedProfile == .auto { apply(.auto) }
    }.onChange(of: desktopEnv) { _, _ in
      if selectedProfile == .auto { apply(.auto) }
    }.onChange(of: store.machines.count) { _, _ in suggest() }.onChange(of: preset) { _, value in
      apply(Profile(rawValue: value) ?? .auto)
    }
  }
  private func badgePill(_ title: String) -> some View {
    Text(title)
      .font(.system(size: 10, weight: .bold, design: .monospaced))
      .foregroundStyle(Color.neon)
      .padding(.horizontal, 7)
      .padding(.vertical, 3)
      .background(Color.neon.opacity(0.14), in: Capsule())
  }
  private func vzToggleCard(_ title: String, _ subtitle: String, isOn: Binding<Bool>) -> some View {
    Toggle(isOn: isOn) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 12.5, weight: .semibold))
        Text(subtitle).font(.caption2).foregroundStyle(Color.muted).lineLimit(1)
      }
    }
    .toggleStyle(.switch)
    .padding(11)
    .frame(maxWidth: .infinity, alignment: .leading)
    .glass(9, 0.035)
  }
  private func reviewTile(_ label: String, _ icon: String, _ value: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(Color.neon)
        .frame(width: 34, height: 34)
        .glass(9, 0.05)
      VStack(alignment: .leading, spacing: 2) {
        Text(label.uppercased())
          .font(.system(size: 9.5, weight: .bold, design: .monospaced))
          .foregroundStyle(Color.muted)
        Text(value)
          .font(.system(size: 13.5, weight: .semibold))
          .lineLimit(1)
      }
      Spacer(minLength: 0)
    }
    .padding(14)
    .glass(12, 0.04)
  }
}
struct Overview: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  let vm: Machine
  @ViewState private var liveStats: (pid: Int, rss: Int64, threads: Int)?
  func metric(_ label: String, _ icon: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Label(label, systemImage: icon).foregroundStyle(Color.muted)
      Text(value).font(.system(size: 20, weight: .semibold)).monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 23) {
        HStack {
          Cap(l10n.t("machine_overview"))
          Spacer()
          Menu {
            Actions(store: store, vm: vm)
          } label: {
            Image(systemName: "ellipsis").frame(width: 34, height: 30).glass(9)
          }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Machine actions")
          .accessibilityLabel("Machine actions")
        }
        HStack(spacing: 0) {
          VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
              Circle().fill(
                vm.state == .ready
                  ? Color.neon
                  : vm.state == .failed
                    ? Color.red
                    : (vm.state == .starting || vm.state == .stopping)
                      ? Color.orange : .white.opacity(0.5)
              ).frame(width: 7, height: 7)
              Text(vm.status).font(.system(size: 12, weight: .medium)).foregroundStyle(
                vm.state == .ready
                  ? Color.neon
                  : vm.state == .failed
                    ? Color.red
                    : (vm.state == .starting || vm.state == .stopping)
                      ? Color.orange : Color.muted)
              if store.defaultMachine == vm.id {
                Label("Default", systemImage: "star.fill")
                  .font(.system(size: 10, weight: .bold))
                  .foregroundStyle(Color.neon)
                  .padding(.horizontal, 7).padding(.vertical, 2)
                  .background(Color.neon.opacity(0.14), in: Capsule())
              }
            }
            Text(vm.id).font(.system(size: 36, weight: .bold)).lineLimit(1).minimumScaleFactor(0.55)
            Text(
              vm.distro.name + " " + vm.distro.version
                + (vm.gui ? "  ·  \(vm.desktopEnv.label)  ·  ARM64" : "  ·  ARM64")
            ).foregroundStyle(Color.muted)
            if vm.state == .failed, let diag = vm.diagnostic, !diag.isEmpty {
              Label(diag, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(Color.red.opacity(0.9))
                .lineLimit(2)
            }
            HStack(spacing: 10) {
              Button {
                if vm.running {
                  if vm.gui { store.viewMode[vm.id] = true }
                  store.open(vm.id)
                } else {
                  store.launch(vm.id)
                }
              } label: {
                Label(
                  vm.running
                    ? (vm.gui ? "Open desktop" : "Open terminal")
                    : (vm.state == .failed ? "Retry start" : "Start Linux"),
                  systemImage: vm.running
                    ? (vm.gui ? "macwindow" : "apple.terminal.fill")
                    : (vm.state == .failed ? "arrow.clockwise" : "play.fill"))
              }.buttonStyle(MainButton()).disabled(
                store.refreshing || store.busy?.name == vm.id
                  || vm.state == .starting || vm.state == .stopping
                  || (!vm.running && store.busy != nil)
              )
              if vm.running && vm.gui {
                Button {
                  store.viewMode[vm.id] = false
                  store.open(vm.id)
                } label: {
                  Label("Terminal", systemImage: "apple.terminal.fill")
                }.buttonStyle(QuietButton())
              }
              Button {
                store.sshPreview = vm
              } label: {
                Label("VS Code SSH", systemImage: "curlybraces")
              }.buttonStyle(QuietButton())
            }.padding(.top, 9)
          }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 26)
          MachineArt(distro: vm.distro, running: vm.running).frame(maxWidth: 410).frame(height: 222)
        }.frame(minHeight: 232).background(
          LinearGradient(
            colors: [Color.white.opacity(0.055), Color.neon.opacity(0.04)], startPoint: .leading,
            endPoint: .trailing), in: RoundedRectangle(cornerRadius: 18)
        ).glass(18, 0.012).clipShape(RoundedRectangle(cornerRadius: 18))
        HStack {
          Cap(l10n.t("allocated_resources"))
          Spacer()
          Button {
            store.editing = vm
          } label: {
            Label(l10n.t("edit_resources"), systemImage: "slider.horizontal.3")
          }.buttonStyle(QuietButton()).disabled(store.busy != nil || store.refreshing)
        }
        HStack(spacing: 0) {
          metric(l10n.t("cpu"), "cpu", "\(vm.cpu) vCPU")
          Divider().frame(height: 40)
          metric(l10n.t("memory"), "memorychip", "\(vm.ram) GiB")
          Divider().frame(height: 40)
          metric(l10n.t("disk_limit"), "internaldrive", "\(vm.disk) GiB")
        }.glass(14, 0.042)
        HStack(spacing: 10) {
          if vm.gui {
            Label("GUI + CLI · \(vm.desktopEnv.label)", systemImage: "macwindow")
              .foregroundStyle(Color.neon)
              .padding(.horizontal, 12).padding(.vertical, 8).glass(10, 0.05)
          }
          if vm.privateNetwork {
            Label("Private · Offline", systemImage: "lock.shield.fill")
              .foregroundStyle(Color.orange)
              .padding(.horizontal, 12).padding(.vertical, 8).glass(10, 0.05)
          }
          Label(
            "Rosetta: \(vm.rosetta ? "On" : "Off")",
            systemImage: "cpu.fill"
          ).foregroundStyle(vm.rosetta ? Color.neon : Color.muted)
            .padding(.horizontal, 12).padding(.vertical, 8).glass(10, 0.035)
          Label(
            "Nested Virt: \(vm.nested ? "On" : "Off")",
            systemImage: "square.stack.3d.up"
          ).foregroundStyle(vm.nested ? Color.neon : Color.muted)
            .padding(.horizontal, 12).padding(.vertical, 8).glass(10, 0.035)
          if let stats = liveStats, vm.running {
            Label(
              "Live RAM: \(ByteCountFormatter.string(fromByteCount: stats.rss, countStyle: .memory))",
              systemImage: "waveform.path.ecg"
            ).foregroundStyle(Color.neon)
              .padding(.horizontal, 12).padding(.vertical, 8).glass(10, 0.035)
            Label(
              "PID \(stats.pid) · \(stats.threads) threads",
              systemImage: "bolt.fill"
            ).foregroundStyle(Color.muted)
              .padding(.horizontal, 12).padding(.vertical, 8).glass(10, 0.035)
          }
          Spacer()
        }.font(.system(size: 12, weight: .medium))
        ProjectServicesCard(store: store, vm: vm)
        CheckpointsCard(store: store, vm: vm)
        HStack {
          if vm.running {
            Button {
              store.dialog = Confirmation(action: .stop, machine: vm)
            } label: {
              Label(l10n.t("save_stop"), systemImage: "stop.fill")
            }
            Button {
              store.dialog = Confirmation(action: .restart, machine: vm)
            } label: {
              Label(l10n.t("restart"), systemImage: "arrow.clockwise")
            }
          } else {
            Button {
              store.cloning = vm
            } label: {
              Label(l10n.t("clone"), systemImage: "doc.on.doc")
            }
          }
          Spacer()
          Button {
            store.dialog = Confirmation(action: .reset, machine: vm)
          } label: {
            Label(l10n.t("reset"), systemImage: "arrow.counterclockwise")
          }
          Button {
            store.dialog = Confirmation(action: .delete, machine: vm)
          } label: {
            Label(l10n.t("delete"), systemImage: "trash")
          }
        }.buttonStyle(QuietButton()).disabled(store.busy != nil || store.refreshing)
      }.padding(32).frame(maxWidth: 1000).frame(maxWidth: .infinity)
    }
    .task(id: "\(vm.id)-\(vm.running)") {
      liveStats = nil
      guard vm.running else { return }
      while !Task.isCancelled {
        if let out = try? await Engine.run(["stats", vm.id]) {
          let parts = out.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\t")
          if parts.count >= 4, let pid = Int(parts[0]), let rss = Int64(parts[1]),
            let threads = Int(parts[3])
          {
            liveStats = (pid, rss, threads)
          } else {
            liveStats = nil
          }
        }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
      }
    }
  }
}

struct ServicePortItem: Identifiable, Hashable {
  let guestPort: Int
  let hostPort: Int
  var id: Int { guestPort }
}

struct ProjectServicesCard: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  let vm: Machine
  @ViewState private var projectMode = "none"
  @ViewState private var projectPath = ""
  @ViewState private var projectNote: String?
  @ViewState private var ports = [ServicePortItem]()
  @ViewState private var portStatus = [Int: String]()  // "http", "tcp", "down"
  @ViewState private var newGuestPort = "3000"
  @ViewState private var portError: String?
  @ViewState private var savingProject = false

  private static let probeSession: URLSession = {
    let cfg = URLSessionConfiguration.ephemeral
    cfg.timeoutIntervalForRequest = 1.0
    cfg.timeoutIntervalForResource = 1.0
    return URLSession(configuration: cfg)
  }()

  func loadAll() async {
    if let pOut = try? await Engine.run(["project-get", vm.id]) {
      let line = pOut.trimmingCharacters(in: .whitespacesAndNewlines)
      let parts = line.split(separator: "\t", maxSplits: 1)
      projectMode = parts.first.map(String.init) ?? "none"
      projectPath = parts.count > 1 ? String(parts[1]) : ""
    }
    if let listOut = try? await Engine.run(["ports", vm.id]) {
      var items = [ServicePortItem]()
      for line in listOut.split(separator: "\n") {
        let parts = line.split(separator: "\t")
        if parts.count == 2, let g = Int(parts[0]), let h = Int(parts[1]) {
          items.append(ServicePortItem(guestPort: g, hostPort: h))
        }
      }
      ports = items
    }
    await probePorts()
  }

  func probePorts() async {
    guard vm.running else {
      portStatus = [:]
      return
    }
    var updated = [Int: String]()
    for item in ports {
      guard let url = URL(string: "http://127.0.0.1:\(item.hostPort)/") else { continue }
      var req = URLRequest(url: url, timeoutInterval: 1.0)
      req.httpMethod = "HEAD"
      do {
        let (_, resp) = try await Self.probeSession.data(for: req)
        if resp is HTTPURLResponse {
          updated[item.guestPort] = "http"
          continue
        }
      } catch let err as URLError {
        if err.code == .badServerResponse || err.code == .cannotParseResponse {
          updated[item.guestPort] = "tcp"
          continue
        }
      } catch {}
      updated[item.guestPort] = "down"
    }
    portStatus = updated
  }

  func pickFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Select Project Folder"
    if panel.runModal() == .OK, let url = panel.url {
      projectPath = url.path
      if projectMode == "none" { projectMode = "ro" }
    }
  }

  func applyProject() {
    guard !savingProject else { return }
    savingProject = true
    projectNote = nil
    Task {
      defer { savingProject = false }
      do {
        if vm.running {
          _ = try await Engine.run(["stop", vm.id])
        }
        var args = ["project-set", vm.id, projectMode]
        if projectMode != "none" { args.append(projectPath) }
        _ = try await Engine.run(args)
        await store.refresh()
        projectNote = projectMode == "none"
          ? "Project sharing disabled."
          : "Saved! Mounted at \(projectPath) (\(projectMode.uppercased()))."
      } catch {
        projectNote = error.localizedDescription
      }
    }
  }

  func addPort() {
    portError = nil
    guard let guest = Int(newGuestPort.trimmingCharacters(in: .whitespaces)) else {
      portError = "Enter a valid port number (1–65535)."
      return
    }
    Task {
      do {
        let out = try await Engine.run(["port-add", vm.id, String(guest)])
        let parts = out.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\t")
        if parts.count == 3, let g = Int(parts[1]), let h = Int(parts[2]) {
          if g != h {
            portError = "Host port \(g) was busy — mapped to 127.0.0.1:\(h) instead."
          }
          store.notify("Port \(g) → 127.0.0.1:\(h)")
        }
        await loadAll()
      } catch {
        portError = error.localizedDescription
      }
    }
  }

  func removePort(_ guest: Int) {
    Task {
      _ = try? await Engine.run(["port-remove", vm.id, String(guest)])
      await loadAll()
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Cap(l10n.t("project_folder_ports"))
        Spacer()
        if vm.running {
          Button {
            Task { await probePorts() }
          } label: {
            Label(l10n.t("refresh_ports"), systemImage: "arrow.clockwise")
              .font(.system(size: 11.5))
          }
          .buttonStyle(QuietButton())
        }
      }

      // Shared project folder section
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 12) {
          Image(systemName: "folder.fill")
            .foregroundStyle(projectMode == "none" ? Color.muted : Color.neon)
          Text(l10n.t("shared_folder")).font(.system(size: 13, weight: .semibold)).fixedSize()
          Spacer(minLength: 8)
          HStack(spacing: 8) {
            Text(l10n.t("access"))
              .font(.system(size: 11.5, weight: .medium))
              .foregroundStyle(Color.muted)
              .fixedSize()
            HStack(spacing: 3) {
              ForEach(
                [("none", "Off"), ("ro", "Read-only"), ("rw", "Writable")], id: \.0
              ) { val, label in
                let active = projectMode == val
                Button {
                  projectMode = val
                } label: {
                  Text(label)
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? Color.ink : .white.opacity(0.78))
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(
                      active ? Color.neon : Color.clear,
                      in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .fixedSize()
              }
            }
            .padding(3)
            .glass(9, 0.04)
          }
        }
        if projectMode != "none" {
          HStack(spacing: 8) {
            Text(projectPath.isEmpty ? "No folder chosen" : projectPath)
              .font(.system(size: 11.5, design: .monospaced))
              .foregroundStyle(projectPath.isEmpty ? Color.muted : .white)
              .lineLimit(1)
              .truncationMode(.middle)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 10).frame(height: 32).glass(8, 0.04)
            Button(l10n.t("choose")) { pickFolder() }
              .buttonStyle(QuietButton())
          }
          Text("Guest path: \(projectPath.isEmpty ? "—" : projectPath)  ·  Unrelated folders stay private.")
            .font(.caption)
            .foregroundStyle(Color.muted)
        }
        HStack {
          if vm.running {
            Label("Applying folder changes stops the VM safely first.", systemImage: "info.circle")
              .font(.caption)
              .foregroundStyle(Color.orange)
          } else if let projectNote {
            Text(projectNote).font(.caption).foregroundStyle(Color.neon)
          }
          Spacer()
          Button(savingProject ? "Saving…" : (vm.running ? "Stop & Apply" : "Apply Folder")) {
            applyProject()
          }
          .buttonStyle(QuietButton())
          .disabled(savingProject || (projectMode != "none" && projectPath.isEmpty))
        }
      }
      .padding(14)
      .glass(12, 0.035)

      // Service ports section
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 8) {
          Text("Forwarded services").font(.system(size: 13, weight: .semibold))
          Spacer()
          TextField("Port (e.g. 3000)", text: $newGuestPort)
            .textFieldStyle(.plain)
            .font(.system(size: 12, design: .monospaced))
            .padding(.horizontal, 10).frame(width: 110, height: 30).glass(8, 0.05)
          Button {
            addPort()
          } label: {
            Label("Add Port", systemImage: "plus")
          }
          .buttonStyle(QuietButton())
        }
        if let portError {
          Text(portError).font(.caption).foregroundStyle(Color.orange)
        }
        if ports.isEmpty {
          Text("No service ports mapped yet. Add a guest port (e.g. 3000) to expose it on localhost.")
            .font(.caption)
            .foregroundStyle(Color.muted)
        } else {
          VStack(spacing: 7) {
            ForEach(ports) { item in
              let st = portStatus[item.guestPort] ?? "down"
              let urlStr = "http://127.0.0.1:\(item.hostPort)"
              HStack(spacing: 10) {
                Circle()
                  .fill(st == "http" ? Color.neon : (st == "tcp" ? Color.orange : .white.opacity(0.28)))
                  .frame(width: 7, height: 7)
                Text(":\(item.guestPort)")
                  .font(.system(size: 12, weight: .bold, design: .monospaced))
                Image(systemName: "arrow.right")
                  .font(.system(size: 10))
                  .foregroundStyle(Color.muted)
                Text("127.0.0.1:\(item.hostPort)")
                  .font(.system(size: 12, design: .monospaced))
                  .foregroundStyle(st == "down" ? Color.muted : .white)
                Spacer()
                if st == "http" {
                  Button {
                    if let url = URL(string: urlStr) { NSWorkspace.shared.open(url) }
                  } label: {
                    Label("Open in Browser", systemImage: "safari")
                      .font(.system(size: 11.5, weight: .semibold))
                  }
                  .buttonStyle(QuietButton())
                } else {
                  Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("127.0.0.1:\(item.hostPort)", forType: .string)
                    store.notify("Address copied")
                  } label: {
                    Label(st == "tcp" ? "Copy Address" : "Waiting", systemImage: "doc.on.doc")
                      .font(.system(size: 11.5))
                  }
                  .buttonStyle(QuietButton())
                }
                Button {
                  removePort(item.guestPort)
                } label: {
                  Image(systemName: "xmark")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.muted)
                    .frame(width: 24, height: 24)
                }
                .help("Remove port \(item.guestPort)")
              }
              .padding(.horizontal, 12).padding(.vertical, 8)
              .glass(9, 0.04)
            }
          }
        }
      }
      .padding(14)
      .glass(12, 0.035)
    }
    .task(id: "\(vm.id)-\(vm.running)") {
      await loadAll()
    }
  }
}

struct CheckpointItem: Identifiable, Hashable {
  let id: String
  let template: String
  let createdAt: Date
  let sizeBytes: Int64
}

struct CheckpointsCard: View {
  @ObservedObject var store: Workspace
  let vm: Machine
  @ViewState private var items = [CheckpointItem]()
  @ViewState private var label = ""
  @ViewState private var restoreTarget = ""
  @ViewState private var busy = false
  @ViewState private var note: String?
  @ViewState private var isError = false

  func loadCheckpoints() async {
    guard let out = try? await Engine.run(["checkpoint", "list", vm.id]) else {
      items = []
      return
    }
    var list = [CheckpointItem]()
    for line in out.split(separator: "\n") {
      let p = line.split(separator: "\t")
      if p.count >= 9, let ts = TimeInterval(p[7]), let sz = Int64(p[8]) {
        list.append(
          CheckpointItem(
            id: String(p[0]), template: String(p[3]),
            createdAt: Date(timeIntervalSince1970: ts), sizeBytes: sz))
      }
    }
    items = list
  }

  func createCP() {
    guard !busy else { return }
    busy = true
    note = nil
    isError = false
    let tag = label.trimmingCharacters(in: .whitespacesAndNewlines)
    Task {
      defer { busy = false }
      do {
        var args = ["checkpoint", "create", vm.id]
        if !tag.isEmpty { args.append(tag) }
        _ = try await Engine.run(args)
        label = ""
        await loadCheckpoints()
        note = "Local checkpoint saved."
      } catch {
        isError = true
        note = error.localizedDescription
      }
    }
  }

  func restoreCP(_ cp: CheckpointItem) {
    let target = restoreTarget.trimmingCharacters(in: .whitespacesAndNewlines)
    let fallback = String("\(vm.id)-restored".prefix(24))
    let chosen = target.isEmpty ? fallback : target
    guard !busy else { return }
    busy = true
    note = nil
    isError = false
    Task {
      defer { busy = false }
      do {
        _ = try await Engine.run(["checkpoint", "restore", vm.id, cp.id, chosen])
        await store.refresh()
        restoreTarget = ""
        store.notify("Restored to \(chosen) (original intact)")
        store.select(chosen)
      } catch {
        isError = true
        note = error.localizedDescription
      }
    }
  }

  func deleteCP(_ cp: CheckpointItem) {
    Task {
      _ = try? await Engine.run(["checkpoint", "delete", vm.id, cp.id])
      await loadCheckpoints()
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Cap("Local checkpoints & recovery")
        Spacer()
        if busy { LoadingSpinner().scaleEffect(0.75) }
      }
      VStack(alignment: .leading, spacing: 10) {
        Text(
          "Local checkpoints clone a stopped VM so you can restore into a separate machine with remapped ports. Shared Mac folders and disk failure are outside their protection."
        )
        .font(.caption)
        .foregroundStyle(Color.muted)

        HStack(spacing: 8) {
          TextField("Optional label (e.g. before-upgrade)", text: $label)
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .padding(.horizontal, 10).frame(height: 32).glass(8, 0.05)
          Button {
            createCP()
          } label: {
            Label("Create Checkpoint", systemImage: "clock.arrow.circlepath")
          }
          .buttonStyle(QuietButton())
          .disabled(busy || vm.running)
          .help(vm.running ? "Stop the machine before creating a checkpoint" : "Save local checkpoint")
        }

        if let note {
          Text(note).font(.caption).foregroundStyle(isError ? Color.red : Color.neon)
        }

        if items.isEmpty {
          Text("No checkpoints saved for \(vm.id) yet.")
            .font(.caption).foregroundStyle(Color.muted)
        } else {
          HStack(spacing: 8) {
            TextField("Restore as (blank = \(String("\(vm.id)-restored".prefix(24))))", text: $restoreTarget)
              .textFieldStyle(.plain)
              .font(.system(size: 11.5, design: .monospaced))
              .padding(.horizontal, 10).frame(height: 30).glass(8, 0.04)
          }
          VStack(spacing: 7) {
            ForEach(items) { cp in
              HStack(spacing: 10) {
                Image(systemName: "externaldrive.badge.timemachine")
                  .foregroundStyle(Color.neon)
                VStack(alignment: .leading, spacing: 2) {
                  Text(cp.id).font(.system(size: 12, weight: .semibold, design: .monospaced))
                  Text(
                    "\(ByteCountFormatter.string(fromByteCount: cp.sizeBytes, countStyle: .file))  ·  \(cp.createdAt.formatted(date: .abbreviated, time: .shortened))"
                  )
                  .font(.caption2).foregroundStyle(Color.muted)
                }
                Spacer()
                Button("Restore") { restoreCP(cp) }
                  .buttonStyle(QuietButton())
                  .disabled(busy)
                  .accessibilityLabel("Restore checkpoint \(cp.id) to a new VM")
                Button {
                  deleteCP(cp)
                } label: {
                  Image(systemName: "trash").font(.system(size: 11)).foregroundStyle(Color.muted)
                    .frame(width: 24, height: 24)
                }
                .accessibilityLabel("Delete checkpoint \(cp.id)")
              }
              .padding(.horizontal, 12).padding(.vertical, 8)
              .glass(9, 0.04)
            }
          }
        }
      }
      .padding(14)
      .glass(12, 0.035)
    }
    .task(id: "\(vm.id)-\(vm.running)") {
      await loadCheckpoints()
    }
  }
}
struct MachineView: View {
  @ObservedObject var store: Workspace
  @Environment(\.openWindow) private var openWindow
  let vm: Machine
  @AppStorage("showStatus") private var status = true
  @AppStorage("terminalAI") private var agentEnabled = false
  @ViewState private var agentOpen = false
  private var agentAvailable: Bool { agentEnabled && !showingDesktop && store.active?.acceptsAgent == true }
  var showingDesktop: Bool {
    vm.gui && (store.viewMode[vm.id] ?? true)
  }
  func enterFullScreen() {
    store.desktopFullScreen = true
    if let win = NSApp.windows.first(where: {
      $0.isVisible && $0.canBecomeMain && !$0.title.contains("Desktop")
    }),
      !win.styleMask.contains(.fullScreen)
    {
      win.toggleFullScreen(nil)
    }
  }
  func detachDesktop() {
    store.detachedVMs.insert(vm.id)
    openWindow(id: "desktop-window", value: vm.id)
    NSApp.activate(ignoringOtherApps: true)
  }
  var body: some View {
    if let tab = store.active {
      let fullDesktop = store.desktopFullScreen && showingDesktop
      VStack(spacing: fullDesktop ? 0 : 14) {
        if !fullDesktop {
          HStack(spacing: 12) {
            DistroIcon(d: vm.distro)
            VStack(alignment: .leading, spacing: 4) {
              Text(vm.id).font(.headline)
              Text(vm.distro.name + " " + vm.distro.version).font(.caption).foregroundStyle(
                Color.muted)
            }
            Spacer()
            if vm.gui {
              HStack(spacing: 4) {
                Button {
                  store.viewMode[vm.id] = true
                } label: {
                  Label("Desktop", systemImage: "macwindow")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(showingDesktop ? Color.ink : Color.muted)
                    .padding(.horizontal, 11).frame(height: 28)
                    .background(
                      showingDesktop ? Color.neon : Color.clear,
                      in: RoundedRectangle(cornerRadius: 7))
                }
                Button {
                  store.viewMode[vm.id] = false
                } label: {
                  Label("Terminal", systemImage: "apple.terminal.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(!showingDesktop ? Color.ink : Color.muted)
                    .padding(.horizontal, 11).frame(height: 28)
                    .background(
                      !showingDesktop ? Color.neon : Color.clear,
                      in: RoundedRectangle(cornerRadius: 7))
                }
              }
              .padding(3)
              .glass(10, 0.055)
              if showingDesktop {
                Button {
                  detachDesktop()
                } label: {
                  Label("Detach", systemImage: "macwindow.on.rectangle")
                }
                .buttonStyle(QuietButton())
                .help("Open Linux desktop in a dedicated full-resolution window")
                Button {
                  enterFullScreen()
                } label: {
                  Label("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(QuietButton())
                .help("Expand Linux desktop to full screen")
              }
            }
            Button {
              store.current = nil
            } label: {
              Label("Overview", systemImage: "square.grid.2x2")
            }.buttonStyle(QuietButton())
            Button {
              store.dialog = Confirmation(action: .stop, machine: vm)
            } label: {
              Label("Save & Stop", systemImage: "stop.fill")
            }.buttonStyle(QuietButton()).disabled(store.busy != nil || store.refreshing)
            Menu {
              Actions(store: store, vm: vm)
            } label: {
              Image(systemName: "ellipsis").frame(width: 35, height: 34).glass(9)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(
              "Machine actions")
          }
        }
        if showingDesktop {
          LinuxDisplayPane(vm: vm, store: store).id("gui-\(vm.id)")
        } else {
          MachineTerminal(vm: vm, tab: tab, enabled: agentAvailable && tab.acceptsAgent,
            canRun: vm.running && store.busy == nil, open: $agentOpen,
            settings: { store.openPage(.settings) })
        }
        if status && !fullDesktop {
          HStack {
            Label(
              showingDesktop ? "\(vm.desktopEnv.label) · GUI + CLI · ARM64" : "ARM64",
              systemImage: "cpu"
            )
            .foregroundStyle(Color.neon)
            if vm.privateNetwork {
              Label("Private · Offline", systemImage: "lock.shield.fill")
                .foregroundStyle(Color.orange)
                .padding(.leading, 8)
            }
            Spacer()
            Text("\(vm.cpu) vCPU   /   \(vm.ram) GiB RAM   /   \(vm.disk) GiB disk")
          }.font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.muted)
        }
      }
      .padding(.horizontal, fullDesktop ? 0 : 20)
      .padding(.bottom, fullDesktop ? 0 : 17)
      .padding(.top, fullDesktop ? 0 : 8)
      .ignoresSafeArea(edges: fullDesktop ? .all : [])
    } else {
      Overview(store: store, vm: vm)
    }
  }
}
struct ToolShell: View {
  let tool: LabTool
  @ObservedObject var tab: Session
  @ObservedObject var store: Workspace
  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 10) {
        ToolLogo(tool: tool, size: 32)
        VStack(alignment: .leading, spacing: 2) {
          Text(tool.name).font(.headline).lineLimit(1)
          Text(tool.category).font(.caption).foregroundStyle(Color.muted)
        }
        if let msg = tab.loadingMessage {
          HStack(spacing: 6) {
            LoadingSpinner().scaleEffect(0.72).frame(width: 16, height: 16)
            Text(msg)
              .font(.system(size: 11.5, weight: .medium))
              .foregroundStyle(Color.neon)
              .lineLimit(1)
          }
          .padding(.horizontal, 10)
          .padding(.vertical, 5)
          .background(Color.neon.opacity(0.12), in: Capsule())
        } else if tab.ended {
          Text("Ended")
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(Color.muted)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.06), in: Capsule())
        } else {
          HStack(spacing: 5) {
            Circle().fill(Color.green).frame(width: 7, height: 7)
            Text("Ready")
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(Color.green)
          }
          .padding(.horizontal, 9)
          .padding(.vertical, 4)
          .background(Color.green.opacity(0.12), in: Capsule())
        }
        Spacer()
        Button {
          tab.clearScreen()
        } label: {
          Label("Clear", systemImage: "trash")
        }.buttonStyle(QuietButton())
        Button {
          tab.connect()
        } label: {
          Label("Restart", systemImage: "arrow.clockwise")
        }.buttonStyle(QuietButton())
        Button("New tab") { store.launchTool(tool) }.buttonStyle(QuietButton())
        Button(tab.ended ? "Close" : "Stop & Close") { store.close(tab) }.buttonStyle(QuietButton())
      }
      TerminalPane(session: tab).id(tab.id)
    }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 17)
  }
}

struct TabStrip: View {
  @ObservedObject var store: Workspace
  var body: some View {
    HStack {
      ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 6) {
            ForEach(store.tabs) { tab in
              HStack(spacing: 12) {
                Button {
                  store.focus(tab)
                } label: {
                  Label(
                    "\(tab.localTitle ?? tab.tool?.name ?? tab.remote?.label ?? tab.machine) · \(tab.index)",
                    systemImage: tab.localTitle != nil ? "brain.head.profile" : (tab.remote == nil ? "apple.terminal.fill" : "server.rack")
                  ).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220)
                }
                Button {
                  store.close(tab)
                } label: {
                  Image(systemName: "xmark").font(.caption)
                }.help("Close shell")
              }.padding(.horizontal, 12).frame(height: 32)
                .foregroundStyle(store.current == tab.id ? Color.neon : Color.muted)
                .modifier(Highlight(active: store.current == tab.id)).id(tab.id)
            }
          }.padding(1)
        }.onChange(of: store.current) { _, id in if let id { proxy.scrollTo(id) } }
      }
      Menu {
        ForEach(store.machines.filter(\.running)) { vm in
          Button("New shell in \(vm.id)") { store.open(vm.id) }
        }
        Divider()
        Button("Connect SSH…") { store.openPage(.ssh) }
        Button("New environment") { store.openPage(.newMachine) }
      } label: {
        Image(systemName: "plus")
      }.menuStyle(.borderlessButton).fixedSize().help("Open another shell")
    }.padding(.horizontal, 12).padding(.vertical, 7).navigationGlass(18).padding(.horizontal, 18)
      .padding(.vertical, 10)
  }
}
struct Root: View {
  @Environment(\.accessibilityReduceMotion) var reduced
  var motion: Animation? { reduced ? nil : .smooth(duration: 0.26) }
  var change: AnyTransition { reduced ? .identity : .opacity.combined(with: .offset(y: 7)) }
  @ObservedObject var store: Workspace
  @ViewState private var transitionBlur: CGFloat = 0
  @ViewState private var transitionOpacity: Double = 1
  @ViewState private var transitionOffset: CGFloat = 0
  private var pageKey: String {
    "\(store.selected ?? "page-\(String(describing: store.page))")|\(store.current?.uuidString ?? "overview")|\(store.viewMode[store.selected ?? ""] ?? true)|\(store.editing?.id ?? "")|\(store.cloning?.id ?? "")|\(store.sshPreview?.id ?? "")|\(store.busy != nil && !store.minimized)"
  }
  var body: some View {
    ZStack {
      Sky(tour: store.showTour)
      if store.showTour {
        Tour(store: store)
      } else {
        let hideChrome =
          store.desktopFullScreen && store.active != nil && (store.focused?.gui == true)
          && (store.viewMode[store.focused?.id ?? ""] ?? true)
        HStack(spacing: 0) {
          if !hideChrome {
            Sidebar(store: store)
          }
          VStack(spacing: 0) {
            if !store.tabs.isEmpty && !hideChrome {
              TabStrip(store: store).transition(change)
            }
            ZStack {
              Group {
                if let job = store.busy, !store.minimized {
                  ActivityPanel(
                    embedded: true, job: job, minimize: { store.minimized = true },
                    onCancel: { store.cancelActivity() }
                  )
                  .id(job.id)
                } else if let vm = store.editing {
                  EditMachinePanel(embedded: true, store: store, vm: vm).id("edit-\(vm.id)")
                } else if let vm = store.cloning {
                  CloneMachinePanel(embedded: true, store: store, vm: vm).id("clone-\(vm.id)")
                } else if let vm = store.sshPreview {
                  SSHConfigPreviewPanel(embedded: true, store: store, vm: vm).id("ssh-\(vm.id)")
                } else if let tab = store.active, let localTitle = tab.localTitle {
                  LocalLLMShell(title: localTitle, tab: tab, store: store).id(tab.id)
                } else if let tab = store.active, let tool = tab.tool {
                  ToolShell(tool: tool, tab: tab, store: store).id(tab.id)
                } else if let tab = store.active, let destination = tab.remote {
                  RemoteShell(destination: destination, tab: tab, store: store).id(tab.id)
                } else if let vm = store.focused {
                  MachineView(store: store, vm: vm).id(vm.id).transition(change)
                } else {
                  switch store.page {
                  case .newMachine:
                    Setup(store: store).transition(change)
                  case .ssh:
                    SSHPage(store: store).transition(change)
                  case .devopsLabs(let preset):
                    LabWorkspacePage(store: store, mode: .devops, initialPreset: preset)
                      .transition(change)
                  case .cyberSecLabs(let preset):
                    LabWorkspacePage(store: store, mode: .cybersec, initialPreset: preset)
                      .transition(change)
                  case .aiLab:
                    AILabView(store: store)
                      .transition(change)
                  case .settings:
                    Preferences(embedded: true).transition(change)
                  case .benchmark:
                    BenchmarkPanel(embedded: true).transition(change)
                  }
                }
              }
              .blur(radius: transitionBlur)
              .opacity(transitionOpacity)
              .offset(y: transitionOffset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
          .animation(motion, value: store.selected)
          .animation(motion, value: store.tabs.count)
          .onChange(of: pageKey) { _, _ in
            guard !reduced, !store.showTour, store.busy == nil else { return }
            transitionBlur = 5.5
            transitionOpacity = 0.84
            transitionOffset = 4
            withAnimation(.easeOut(duration: 0.22)) {
              transitionBlur = 0
              transitionOpacity = 1
              transitionOffset = 0
            }
          }
      }
    }.frame(minWidth: 920, minHeight: 660).preferredColorScheme(.dark).tint(Color.neon).buttonStyle(
      .plain
    )
    .animation(motion, value: store.minimized)
    .animation(motion, value: store.busy?.id)
    .animation(motion, value: store.showTour)
    .onChange(of: store.busy?.download?.badge) { _, value in NSApp.dockTile.badgeLabel = value }
    .overlay(alignment: .bottom) {
      if let message = store.notice {
        Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(Color.neon).padding(13)
          .background(.black, in: Capsule()).glass(22).padding(.bottom, 20).allowsHitTesting(false)
      }
    }
    .sheet(item: $store.dialog) { request in ConfirmPanel(store: store, request: request) }
    .alert(
      "MAC-SL",
      isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })
    ) {
      Button("OK") { store.error = nil }
    } message: {
      Text(store.error ?? "")
    }
    .task {
      await store.refresh()
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 5_000_000_000)
        // Pause background polling when no VM is active to minimize idle CPU wakeups.
        let hasActiveVM = store.machines.contains {
          $0.running || $0.state == .starting || $0.state == .stopping
        }
        if hasActiveVM && store.busy == nil && !store.refreshing {
          await store.refresh()
        }
      }
    }
  }
}
@main struct MacSLApp: App {
  @StateObject var store = Workspace()
  var body: some Scene {
    Window("MAC-SL", id: "workspace") { Root(store: store) }
      .windowStyle(.hiddenTitleBar).defaultSize(width: 1060, height: 746)
      .commands {
        CommandGroup(replacing: .appSettings) {
          Button("Settings…") { store.openPage(.settings) }.keyboardShortcut(",").disabled(
            store.dialog != nil || store.busy != nil)
        }
        CommandMenu("Tabs") {
          ForEach(1...9, id: \.self) { n in
            Button("Select tab \(n)") {
              if store.tabs.count >= n { store.focus(store.tabs[n - 1]) }
            }.keyboardShortcut(KeyEquivalent(Character(String(n))), modifiers: .command)
              .disabled(
                store.tabs.count < n || store.showTour || store.dialog != nil || store.benchmark
                  || store.settings || (store.busy != nil && !store.minimized))
          }
        }
        CommandGroup(after: .newItem) {
          Button("New terminal tab") {
            if let tool = store.active?.tool {
              store.launchTool(tool)
            } else if let dest = store.active?.remote {
              store.connect(dest)
            } else if let vm = store.focused {
              store.open(vm.id)
            }
          }
          .keyboardShortcut("t").disabled(
            (store.active?.tool == nil && store.active?.remote == nil
              && store.focused?.running != true)
              || store.busy?.name == store.selected || store.showTour
              || store.benchmark || store.settings
              || store.dialog != nil)
          Button("Close shell") { if let t = store.active { store.close(t) } }.keyboardShortcut(
            "w", modifiers: [.command, .shift]
          ).disabled(
            store.active == nil || store.dialog != nil || store.showTour
              || store.settings || store.benchmark)
        }
      }
    WindowGroup("Linux Desktop", id: "desktop-window", for: String.self) { $vmID in
      if let vmID {
        DetachedDesktopView(vmID: vmID, store: store)
      }
    }
    .defaultSize(width: 1440, height: 900)
    MenuBarExtra {
      MenuBarPanel(store: store)
    } label: {
      let live = store.machines.filter(\.running).count
      HStack(spacing: 4) {
        Image(systemName: live > 0 ? "apple.terminal.fill" : "apple.terminal")
          .symbolRenderingMode(.hierarchical)
        if live > 0 {
          Text("\(live)").monospacedDigit()
        }
      }
    }
    .menuBarExtraStyle(.window)
  }
}
