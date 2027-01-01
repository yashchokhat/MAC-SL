import SwiftUI

struct ConfirmPanel: View {
  @ObservedObject var store: Workspace
  let request: Confirmation
  @ViewState private var typed = ""
  var vm: Machine { request.machine }
  var deleting: Bool { request.action == .delete }
  var resetting: Bool { request.action == .reset }
  var body: some View {
    VStack(alignment: .leading, spacing: 19) {
      Image(systemName: request.action.icon).font(.system(size: 23, weight: .medium))
        .foregroundStyle(Color.neon).frame(width: 52, height: 52).glass(14)
      Text(
        deleting
          ? "Delete “\(vm.id)”?"
          : resetting ? "Factory reset “\(vm.id)”?" : "\(request.action.rawValue) “\(vm.id)”?"
      ).font(.title2.bold()).textSelection(.enabled)
      Text(
        deleting
          ? (vm.running ? "Linux will stop and its tabs will close. " : "")
            + "This permanently deletes the machine’s virtual disk, including all files, installed packages and settings. This cannot be undone."
          : resetting
            ? (vm.running ? "Linux will stop and its tabs will close. " : "")
              + "This wipes the virtual disk and reinstalls a fresh Linux image while keeping the machine’s name and resource settings."
            : "All tabs and running processes on this machine will close. Saved files, packages and settings stay on disk."
      )
      .fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.muted).lineSpacing(4)
      if request.requiresName {
        VStack(alignment: .leading, spacing: 10) {
          Text("Type **\(vm.id)** to confirm.").textSelection(.enabled)
          TextField("Machine name", text: $typed).textFieldStyle(.plain).font(
            .system(.body, design: .monospaced)
          ).padding(12).glass(9)
        }
      }
      HStack {
        Spacer()
        Button("Cancel") { store.dialog = nil }.keyboardShortcut(.cancelAction).buttonStyle(
          QuietButton())
        Button {
          store.confirm(request, typed: typed)
        } label: {
          Label(request.action.rawValue, systemImage: request.action.icon)
        }.buttonStyle(MainButton()).disabled(!request.accepts(typed))
      }
    }.padding(28).frame(width: 440).background(.black).preferredColorScheme(.dark).tint(Color.neon)
  }
}

struct EditMachinePanel: View {
  var embedded: Bool = false
  @ObservedObject var store: Workspace
  let vm: Machine
  @ViewState private var cpu: Int
  @ViewState private var ram: Int
  @ViewState private var disk: Int
  @ViewState private var rosetta: Bool
  @ViewState private var nested: Bool
  @ViewState private var selectedProfile: Profile? = nil
  private let maxCPU = Profile.maxVMCPU
  private let maxRAM = Profile.maxVMRAM
  init(embedded: Bool = false, store: Workspace, vm: Machine) {
    self.embedded = embedded
    self.store = store
    self.vm = vm
    _cpu = ViewState(initialValue: vm.cpu)
    _ram = ViewState(initialValue: vm.ram)
    _disk = ViewState(initialValue: vm.disk)
    _rosetta = ViewState(initialValue: vm.rosetta)
    _nested = ViewState(initialValue: vm.nested)
  }
  var changed: Bool {
    cpu != vm.cpu || ram != vm.ram || disk != vm.disk || rosetta != vm.rosetta
      || nested != vm.nested
  }
  private var otherRunning: (ram: Int, cpu: Int) {
    let others = store.machines.filter { $0.running && $0.id != vm.id }
    return (others.reduce(0) { $0 + $1.ram }, others.reduce(0) { $0 + $1.cpu })
  }
  func apply(_ p: Profile) {
    selectedProfile = p
    let other = otherRunning
    let sized = p.resolvedSizes(
      gui: vm.gui, desktop: vm.desktopEnv, distroID: vm.distro.id,
      runningRAMGiB: other.ram, runningCPUs: other.cpu, minDiskFloor: vm.disk)
    cpu = sized.cpu
    ram = sized.ram
    disk = max(vm.disk, sized.disk)
  }
  var body: some View {
    let content = VStack(alignment: .leading, spacing: 18) {
      if embedded {
        Button {
          store.editing = nil
        } label: {
          Label("Back to \(vm.id)", systemImage: "chevron.left")
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Color.muted)
        }
      }
      HStack {
        VStack(alignment: .leading, spacing: 5) {
          Cap("Machine settings")
          Text(vm.id).font(embedded ? .system(size: 28, weight: .bold) : .title2.bold())
        }
        Spacer()
        DistroIcon(d: vm.distro)
      }
      if vm.running {
        Label(
          "Saving changes will stop “\(vm.id)” and close its open shell tabs first.",
          systemImage: "exclamationmark.triangle"
        ).font(.caption).foregroundStyle(Color.neon).padding(11).frame(
          maxWidth: .infinity, alignment: .leading
        ).glass(10, 0.06)
      }
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Cap("Resources")
          Spacer()
          ForEach(Profile.allCases, id: \.rawValue) { p in
            let other = otherRunning
            let sized = p.resolvedSizes(
              gui: vm.gui, desktop: vm.desktopEnv, distroID: vm.distro.id,
              runningRAMGiB: other.ram, runningCPUs: other.cpu, minDiskFloor: vm.disk)
            let active =
              selectedProfile == p
              || (selectedProfile == nil && cpu == sized.cpu && ram == sized.ram
                && disk == max(vm.disk, sized.disk))
            Button {
              apply(p)
            } label: {
              HStack(spacing: 4) {
                if p == .auto {
                  Image(systemName: "wand.and.stars").font(.system(size: 10))
                }
                Text(p.rawValue).font(.system(size: 11, weight: .medium))
              }
              .padding(.horizontal, 9)
              .frame(height: 25).foregroundStyle(active ? Color.neon : Color.muted)
              .background(
                active ? Color.neon.opacity(0.15) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7))
            }
            .help(
              p == .auto
                ? Profile.autoSizes(
                  gui: vm.gui, desktop: vm.desktopEnv, distroID: vm.distro.id,
                  runningRAMGiB: other.ram, runningCPUs: other.cpu
                ).reason
                : "\(sized.cpu) vCPU · \(sized.ram) GiB RAM · \(max(vm.disk, sized.disk)) GiB disk"
            )
          }
        }
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 8) {
            Label("CPU", systemImage: "cpu").font(.caption).foregroundStyle(Color.muted)
            HStack {
              Text("\(cpu) \(cpu == 1 ? "core" : "cores")").font(.subheadline.weight(.semibold))
                .monospacedDigit()
              Spacer(minLength: 2)
              Stepper("CPU", value: $cpu, in: 1...maxCPU, step: 1).labelsHidden()
            }
          }.padding(12).frame(maxWidth: .infinity).glass(12, 0.05)
          VStack(alignment: .leading, spacing: 8) {
            Label("Memory", systemImage: "memorychip").font(.caption).foregroundStyle(Color.muted)
            HStack {
              Text("\(ram) GiB").font(.subheadline.weight(.semibold)).monospacedDigit()
              Spacer(minLength: 2)
              Stepper("Memory", value: $ram, in: 1...maxRAM, step: 1).labelsHidden()
            }
          }.padding(12).frame(maxWidth: .infinity).glass(12, 0.05)
          VStack(alignment: .leading, spacing: 8) {
            Label("Disk limit", systemImage: "internaldrive").font(.caption).foregroundStyle(
              Color.muted)
            HStack {
              Text("\(disk) GiB").font(.subheadline.weight(.semibold)).monospacedDigit()
              Spacer(minLength: 2)
              Stepper("Disk", value: $disk, in: vm.disk...512, step: 8).labelsHidden()
            }
          }.padding(12).frame(maxWidth: .infinity).glass(12, 0.05)
        }
        Text("Virtual disks can grow up to 512 GiB but cannot shrink below \(vm.disk) GiB.")
          .font(.caption).foregroundStyle(Color.muted)
      }
      Divider()
      VStack(alignment: .leading, spacing: 12) {
        Cap("Virtualization")
        Toggle(isOn: $rosetta) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Rosetta x86_64 emulation").fontWeight(.medium)
            Text("Run Intel Linux binaries on Apple Silicon via Apple Rosetta.").font(.caption)
              .foregroundStyle(Color.muted)
          }
        }.toggleStyle(.switch)
        Toggle(isOn: $nested) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Nested virtualization").fontWeight(.medium)
            Text("Enable hardware virtualization inside the guest (requires M3 or newer).").font(
              .caption
            ).foregroundStyle(Color.muted)
          }
        }.toggleStyle(.switch)
      }
      HStack {
        Button("Cancel") { store.editing = nil }.keyboardShortcut(.cancelAction).buttonStyle(
          QuietButton())
        Spacer()
        Button {
          store.update(
            vm, cpu: cpu, ram: ram, disk: disk, rosetta: rosetta, nested: nested, mount: .none)
        } label: {
          Label(vm.running ? "Stop & Save" : "Save changes", systemImage: "checkmark")
        }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(!changed)
      }
    }
    Group {
      if embedded {
        ScrollView {
          content
            .padding(.horizontal, 36)
            .padding(.vertical, 26)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
      } else {
        content
          .padding(26).frame(width: 540).background(.black)
      }
    }
    .preferredColorScheme(.dark).tint(Color.neon).buttonStyle(.plain)
  }
}

struct CloneMachinePanel: View {
  var embedded: Bool = false
  @ObservedObject var store: Workspace
  let vm: Machine
  @ViewState private var name = ""
  @FocusState private var focused: Bool
  var valid: Bool {
    name.range(of: "^[a-z][a-z0-9-]{0,23}$", options: .regularExpression) != nil
      && !store.machines.contains { $0.id == name }
  }
  var body: some View {
    let content = VStack(alignment: .leading, spacing: 18) {
      if embedded {
        Button {
          store.cloning = nil
        } label: {
          Label("Back to \(vm.id)", systemImage: "chevron.left")
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Color.muted)
        }
      }
      HStack {
        VStack(alignment: .leading, spacing: 6) {
          Cap("Clone machine")
          Text("Duplicate “\(vm.id)”").font(
            embedded ? .system(size: 28, weight: .bold) : .title2.bold())
        }
        Spacer()
        Image(systemName: "doc.on.doc").font(.system(size: 24, weight: .medium)).foregroundStyle(
          Color.neon
        ).frame(width: 52, height: 52).glass(14)
      }
      Text(
        (vm.running ? "“\(vm.id)” will stop first. " : "")
          + "Creates an independent copy of the virtual disk, installed packages and settings."
      ).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
      VStack(alignment: .leading, spacing: 8) {
        Text("New machine name").bold()
        TextField("clone-name", text: $name).focused($focused).textFieldStyle(.plain).font(
          .system(.body, design: .monospaced)
        ).padding(12).glass(10)
        if !valid && !name.isEmpty {
          Text(
            store.machines.contains { $0.id == name }
              ? "That name is already in use."
              : "Use 1–24 lowercase letters, digits or hyphens. Start with a letter."
          ).font(.caption).foregroundStyle(Color.neon)
        }
      }
      HStack {
        Button("Cancel") { store.cloning = nil }.keyboardShortcut(.cancelAction).buttonStyle(
          QuietButton())
        Spacer()
        Button {
          store.clone(vm, to: name)
        } label: {
          Label("Clone", systemImage: "doc.on.doc")
        }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(!valid)
      }
    }
    Group {
      if embedded {
        ScrollView {
          content
            .padding(.horizontal, 36)
            .padding(.vertical, 26)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
      } else {
        content
          .padding(26).frame(width: 440).background(.black)
      }
    }
    .preferredColorScheme(.dark).tint(Color.neon)
      .onAppear {
        let base = String(vm.id.prefix(19))
        var candidate = "\(base)-copy"
        var n = 2
        while store.machines.contains(where: { $0.id == candidate }) {
          candidate = "\(String(vm.id.prefix(17)))-\(n)"
          n += 1
        }
        name = candidate
        focused = true
      }
  }
}

struct ActivityPanel: View {
  var embedded: Bool = false
  @Environment(\.accessibilityReduceMotion) var reduced
  let job: Activity
  var minimize: () -> Void
  var onCancel: (() -> Void)? = nil
  @ViewState private var expanded = false
  @ViewState private var copied = false

  private func fmtBytes(_ n: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
  }

  private func etaText(_ sample: Download) -> String? {
    guard let rate = sample.rate, rate.isFinite, rate >= 1,
      let total = sample.total, total > sample.bytes
    else { return nil }
    let secs = Int(min(31_536_000, Double(total - sample.bytes) / rate))
    return secs >= 60 ? "~\(secs/60)m \(secs%60)s" : "~\(max(1, secs))s"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 12) {
        if job.download == nil {
          LoadingSpinner()
        } else {
          Image(systemName: "arrow.down.circle.fill")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(Color.neon)
        }
        VStack(alignment: .leading, spacing: 4) {
          Cap(job.title)
          Text(job.name).font(.system(size: 22, weight: .bold))
        }
        Spacer()
        Label {
          Text(job.began, style: .timer).monospacedDigit().fixedSize()
        } icon: {
          Image(systemName: "clock")
        }
        .font(.system(size: 12, design: .monospaced))
        .foregroundStyle(Color.muted)
        Button(action: minimize) {
          Image(systemName: "arrow.down.right.and.arrow.up.left")
        }
        .buttonStyle(QuietButton())
        .help("Run in background")
        .accessibilityLabel("Minimize progress to sidebar")
      }

      VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .firstTextBaseline) {
          Text(job.label).font(.headline)
          Spacer()
          if let transfer = job.download {
            Text(transfer.indicator)
              .font(.system(size: 28, weight: .bold, design: .rounded))
              .monospacedDigit()
              .contentTransition(.numericText())
              .foregroundStyle(Color.neon)
          } else if let llm = job.llmProgress, let f = llm.fraction {
            Text("\(Int(f * 100))%")
              .font(.system(size: 26, weight: .bold, design: .rounded))
              .monospacedDigit()
              .contentTransition(.numericText())
              .foregroundStyle(Color.neon)
          } else {
            Text("Step \(job.step + 1) of \(job.stages.count)")
              .font(.system(size: 12, design: .monospaced))
              .foregroundStyle(Color.muted)
          }
        }

        if job.download != nil {
          ProgressView(value: job.download?.fraction)
            .progressViewStyle(.linear)
            .tint(Color.neon)
            .animation(reduced ? nil : .smooth(duration: 0.45), value: job.download?.fraction)
        } else if let llm = job.llmProgress {
          VStack(alignment: .leading, spacing: 6) {
            if let frac = llm.fraction {
              ProgressView(value: frac)
                .progressViewStyle(.linear)
                .tint(Color.neon)
                .animation(reduced ? nil : .smooth(duration: 0.35), value: frac)
            } else {
              ProgressView()
                .progressViewStyle(.linear)
                .tint(Color.neon)
            }
            Text(llm.detail)
              .font(.system(size: 11.5, design: .monospaced))
              .foregroundStyle(Color.muted)
          }
        }

        if let sample = job.download {
          HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
              Text("DOWNLOADED").font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.muted)
              Text(
                sample.total.map { "\(fmtBytes(sample.bytes)) / \(fmtBytes($0))" }
                  ?? fmtBytes(sample.bytes)
              )
              .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
              .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .glass(9, 0.045)

            VStack(alignment: .leading, spacing: 2) {
              Text("SPEED").font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.muted)
              Text(sample.speed ?? "Calculating…")
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color.neon)
                .lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .glass(9, 0.045)

            if let eta = etaText(sample) {
              VStack(alignment: .leading, spacing: 2) {
                Text("ETA").font(.system(size: 9, weight: .bold, design: .monospaced))
                  .foregroundStyle(Color.muted)
                Text(eta)
                  .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                  .lineLimit(1)
              }
              .padding(.horizontal, 10).padding(.vertical, 7)
              .glass(9, 0.045)
            }
          }
        }
      }
      .padding(16)
      .glass(14, 0.04)

      VStack(spacing: 11) {
        ForEach(Array(job.stages.enumerated()), id: \.offset) { i, phase in
          HStack(spacing: 12) {
            if i < job.step {
              Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.neon)
                .frame(width: 18)
            } else if i == job.step {
              Circle()
                .fill(Color.neon)
                .frame(width: 8, height: 8)
                .shadow(color: Color.neon.opacity(0.75), radius: 4)
                .frame(width: 18, height: 18)
            } else {
              Image(systemName: "circle")
                .foregroundStyle(.white.opacity(0.28))
                .frame(width: 18)
            }
            Text(i == job.step ? job.label : phase.rawValue)
              .font(.system(size: 13.5, weight: i == job.step ? .semibold : .regular))
              .foregroundStyle(i == job.step ? .white : Color.muted)
            Spacer()
          }
        }
      }
      .padding(16)
      .glass(12, 0.035)

      if expanded {
        ScrollViewReader { proxy in
          ScrollView {
            Text(
              job.lines.isEmpty ? "Waiting for runtime output…" : job.lines.joined(separator: "\n")
            )
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.muted)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(height: 1).id("last")
          }
          .frame(height: 105)
          .onAppear { proxy.scrollTo("last") }
          .onChange(of: job.lines.last) { _, _ in proxy.scrollTo("last") }
        }
        .padding(10)
        .glass(10, 0.03)
      }

      HStack(spacing: 10) {
        Button {
          expanded.toggle()
        } label: {
          Label(
            expanded ? "Hide log" : "Show log", systemImage: "chevron.\(expanded ? "up":"down")")
        }
        .foregroundStyle(Color.neon)
        if expanded {
          Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(job.lines.joined(separator: "\n"), forType: .string)
            copied = true
          } label: {
            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
          }
          .disabled(job.lines.isEmpty)
          .onChange(of: job.lines.last) { _, _ in copied = false }
        }
        Spacer()
        if let onCancel {
          Button(action: onCancel) {
            Label("Stop & Cancel", systemImage: "xmark.circle.fill")
              .foregroundStyle(Color.red)
          }
          .buttonStyle(QuietButton())
          .help("Cancel the active download or setup step immediately")
          .accessibilityLabel("Stop and cancel active task")
        }
      }
    }
    .animation(reduced ? nil : .smooth(duration: 0.24), value: expanded)
    .animation(reduced ? nil : .smooth(duration: 0.28), value: job.step)
    .padding(embedded ? 30 : 26)
    .frame(maxWidth: embedded ? 640 : 520)
    .glass(21, 0.048)
    .shadow(color: Color.neon.opacity(0.10), radius: embedded ? 24 : 36)
    .frame(maxWidth: .infinity, maxHeight: embedded ? .infinity : nil)
    .padding(embedded ? 28 : 0)
  }
}

enum Profile: String, CaseIterable {
  case auto = "Auto"
  case light = "Light"
  case balanced = "Balanced"
  case development = "Developer"
  case pro = "Pro"

  static var hostCores: Int { max(2, ProcessInfo.processInfo.activeProcessorCount) }
  static var hostRAMGiB: Int { max(4, Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824)) }
  static var maxVMCPU: Int { min(32, max(2, hostCores - 1)) }
  static var maxVMRAM: Int { min(64, max(2, hostRAMGiB * 3 / 4)) }
  static var freeDiskGiB: Int {
    guard let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
      let free = attrs[.systemFreeSize] as? Int64
    else { return 64 }
    return max(16, Int(free / 1_073_741_824))
  }

  /// Host-aware automatic sizing that leaves macOS healthy headroom
  /// and adapts to GUI desktops, container/Kubernetes stacks, and active VMs.
  static func autoSizes(
    gui: Bool = false,
    desktop: DesktopEnvironment = .xfce,
    distroID: String = "",
    runningRAMGiB: Int = 0,
    runningCPUs: Int = 0
  ) -> (cpu: Int, ram: Int, disk: Int, reason: String) {
    let cores = hostCores
    let totalRAM = hostRAMGiB
    let freeDisk = freeDiskGiB
    let hostReserveRAM = max(4, Int(Double(totalRAM) * 0.35))
    let availableRAM = max(2, totalRAM - hostReserveRAM - runningRAMGiB)
    let availableCPU = max(1, (cores - 2) - runningCPUs)

    let lowerID = distroID.lowercased()
    let isHeavyStack = ["k3s", "k8s", "kubernetes", "docker", "podman", "minikube", "buildkit", "faasd"]
      .contains { lowerID.contains($0) }

    var targetCPU = isHeavyStack ? min(4, max(2, cores / 3)) : max(2, cores / 4)
    var targetRAM = isHeavyStack ? min(6, max(3, totalRAM / 4)) : min(4, max(2, totalRAM / 6))
    var targetDisk = isHeavyStack ? 40 : 28

    if gui {
      targetCPU = max(targetCPU, desktop.recommended.cpu)
      targetRAM = max(targetRAM, desktop.recommended.ram)
      targetDisk = max(targetDisk, desktop.recommended.disk)
    }

    let cpu = max(1, min(maxVMCPU, min(targetCPU, max(2, availableCPU))))
    let ram = max(1, min(maxVMRAM, min(targetRAM, max(2, availableRAM))))
    let diskCap = max(16, min(128, (freeDisk * 40) / 100))
    let rawDisk = max(gui ? max(24, desktop.recommended.disk) : 16, min(targetDisk, diskCap))
    let disk = max(8, ((rawDisk + 7) / 8) * 8)

    let workload = gui ? "\(desktop.label) GUI" : (isHeavyStack ? "containers/K8s" : "CLI")
    let availNote = runningRAMGiB > 0 ? " · \(runningRAMGiB) GiB in use" : ""
    let reason = "Auto-tuned for \(cores)-core · \(totalRAM) GiB Mac (\(freeDisk) GiB free\(availNote)) · \(workload)"
    return (cpu, ram, disk, reason)
  }

  var sizes: (Int, Int, Int) {
    switch self {
    case .auto:
      let s = Self.autoSizes()
      return (s.cpu, s.ram, s.disk)
    case .light: return (1, 1, 16)
    case .balanced: return (2, 2, 24)
    case .development: return (4, 4, 48)
    case .pro: return (8, 8, 64)
    }
  }

  func resolvedSizes(
    gui: Bool = false,
    desktop: DesktopEnvironment = .xfce,
    distroID: String = "",
    runningRAMGiB: Int = 0,
    runningCPUs: Int = 0,
    minDiskFloor: Int = 8
  ) -> (cpu: Int, ram: Int, disk: Int) {
    let base: (Int, Int, Int)
    if self == .auto {
      let s = Self.autoSizes(
        gui: gui, desktop: desktop, distroID: distroID,
        runningRAMGiB: runningRAMGiB, runningCPUs: runningCPUs)
      base = (s.cpu, s.ram, s.disk)
    } else {
      base = sizes
    }
    let minCPU = gui ? desktop.recommended.cpu : 1
    let minRAM = gui ? desktop.recommended.ram : 1
    let minDisk = max(minDiskFloor, gui ? desktop.recommended.disk : 8)
    let cpu = max(1, min(Self.maxVMCPU, max(minCPU, base.0)))
    let ram = max(1, min(Self.maxVMRAM, max(minRAM, base.1)))
    let disk = max(minDisk, min(512, base.2))
    return (cpu, ram, disk)
  }
}
struct Preferences: View {
  var embedded: Bool = false
  @ObservedObject private var l10n = L10n.shared
  @AppStorage("terminalFont") private var font = 14
  @AppStorage("defaultProfile") private var preset = Profile.auto.rawValue
  @AppStorage("vmEngine") private var vmEngine = "vz"
  @AppStorage("showStatus") private var status = true
  @ViewState private var vmBytes: Int64?
  @ViewState private var cacheBytes: Int64?
  @ViewState private var clearing = false
  @ViewState private var cliInstalled = false
  @ViewState private var cliPath = "~/.local/bin/macsl"
  @ViewState private var cliMessage: String?
  @Environment(\.dismiss) var dismiss
  func loadStorage() async {
    guard let out = try? await Engine.run(["info"]) else { return }
    let parts = out.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\t")
    if parts.count >= 4 {
      vmBytes = Int64(parts[2])
      cacheBytes = Int64(parts[3])
    }
    if let cliOut = try? await Engine.run(["cli-status"]) {
      let c = cliOut.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\t")
      if c.count >= 2 {
        cliInstalled = c[0] == "INSTALLED"
        cliPath = String(c[1])
      }
    }
  }
  func bytesLabel(_ value: Int64?) -> String {
    guard let value else { return "—" }
    return ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
  }
  var body: some View {
    let content = VStack(alignment: .leading, spacing: 18) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          if embedded { Cap("Preferences") }
          Text(l10n.t("settings")).font(embedded ? .system(size: 28, weight: .bold) : .title2.bold())
        }
        Spacer()
        if !embedded {
          Button(l10n.t("done")) { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.defaultAction)
        }
      }
      Cap(l10n.t("language"))
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(l10n.t("app_language")).fontWeight(.medium)
          Text(l10n.t("language_hint")).font(.caption).foregroundStyle(Color.muted)
        }
        Spacer(minLength: 10)
        Picker(l10n.t("app_language"), selection: $l10n.language) {
          ForEach(AppLanguage.allCases) { lang in
            Text(lang.label).tag(lang)
          }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(width: 190)
      }
      .padding(11).glass(10, 0.04)
      Divider()
      Cap(l10n.t("new_machines"))
      Picker(l10n.t("default_resources"), selection: $preset) {
        ForEach(Profile.allCases, id: \.rawValue) { p in
          Text(
            l10n.t(
              p == .auto ? "profile_auto"
                : p == .light ? "profile_light"
                : p == .balanced ? "profile_balanced"
                : p == .development ? "profile_developer" : "profile_pro")
          ).tag(p.rawValue)
        }
      }.pickerStyle(.segmented)
      if preset == Profile.auto.rawValue {
        Label(Profile.autoSizes().reason, systemImage: "wand.and.stars")
          .font(.caption)
          .foregroundStyle(Color.muted)
      }
      Divider()
      Cap(l10n.t("terminal"))
      HStack {
        Text(l10n.t("text_size"))
        Spacer()
        Text("\(font) pt").monospacedDigit()
        Stepper(l10n.t("text_size"), value: $font, in: 11...22).labelsHidden()
      }
      HStack(spacing: 7) {
        Text("$").foregroundStyle(Color.neon)
        Text("uname -sm")
        Spacer()
      }.font(.system(size: CGFloat(font), design: .monospaced)).padding(14).glass(10, 0.05)
      Toggle(l10n.t("show_status_bar"), isOn: $status).toggleStyle(.switch)
      Divider()
      TerminalAgentSettings()
      Divider()
      Cap(l10n.t("storage_engine"))
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text(l10n.t("vm_engine")).fontWeight(.medium)
            Text(l10n.t("vm_engine_hint")).font(.caption).foregroundStyle(Color.muted)
          }
          Spacer(minLength: 10)
          Picker(l10n.t("vm_engine"), selection: $vmEngine) {
            Text(l10n.t("engine_vz_recommended")).tag("vz")
            Text(l10n.t("engine_lima_legacy")).tag("lima")
          }
          .labelsHidden()
          .pickerStyle(.segmented)
          .frame(width: 280)
          .onChange(of: vmEngine) { _, newValue in
            Task { _ = try? await Engine.run(["engine-set", newValue]) }
          }
        }
      }
      .padding(11).glass(10, 0.04)
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          Text(l10n.t("virtual_disks")).font(.caption).foregroundStyle(Color.muted)
          Text(bytesLabel(vmBytes)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(11).glass(10, 0.04)
        VStack(alignment: .leading, spacing: 3) {
          Text(l10n.t("image_cache")).font(.caption).foregroundStyle(Color.muted)
          Text(bytesLabel(cacheBytes)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(11).glass(10, 0.04)
        Button {
          clearing = true
          Task {
            _ = try? await Engine.run(["prune"])
            await loadStorage()
            clearing = false
          }
        } label: {
          Text(clearing ? l10n.t("clearing") : l10n.t("clear_cache"))
        }.buttonStyle(QuietButton()).disabled(clearing || (cacheBytes ?? 0) == 0)
      }
      Divider()
      Cap(l10n.t("cli_tool"))
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 3) {
          Text(cliInstalled ? l10n.t("installed") : l10n.t("not_installed"))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(cliInstalled ? Color.neon : .white)
          Text(cliMessage ?? cliPath)
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Color.muted)
            .lineLimit(1)
            .truncationMode(.middle)
        }
        Spacer()
        Button(cliInstalled ? l10n.t("reinstall") : l10n.t("install_macsl")) {
          Task {
            do {
              let res = try await Engine.run(["install-cli"])
              cliInstalled = res.hasPrefix("INSTALLED")
              cliMessage = "Linked — ensure ~/.local/bin is in PATH"
            } catch {
              cliMessage = error.localizedDescription
            }
          }
        }
        .buttonStyle(QuietButton())
      }
      .padding(11).glass(10, 0.04)
      Divider()
      HStack {
        Button(l10n.t("restore_defaults")) {
          UserDefaults.standard.set(false, forKey: "terminalAI")
          font = 14
          preset = Profile.auto.rawValue
          vmEngine = "vz"
          status = true
          l10n.language = .en
        }.foregroundStyle(Color.neon)
        Spacer()
        Text(
          "MAC-SL  "
            + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
              ?? "") + "  ·  Apache-2.0 OR MIT"
        ).font(.caption).foregroundStyle(Color.muted)
      }
    }
    Group {
      if embedded {
        ScrollView {
          content
            .padding(.horizontal, 36)
            .padding(.vertical, 28)
            .frame(maxWidth: 780)
            .frame(maxWidth: .infinity)
        }
      } else {
        content
          .frame(width: 460)
          .padding(27)
          .background(.black)
      }
    }
    .preferredColorScheme(.dark).tint(Color.neon)
    .buttonStyle(.plain)
    .task { await loadStorage() }
  }
}

struct SSHConfigPreviewPanel: View {
  var embedded: Bool = false
  @ObservedObject var store: Workspace
  let vm: Machine
  @ViewState private var configText = ""
  @ViewState private var statusText: String?
  @ViewState private var loading = true
  @Environment(\.dismiss) var dismiss

  var body: some View {
    let content = VStack(alignment: .leading, spacing: 18) {
      if embedded {
        Button {
          store.sshPreview = nil
        } label: {
          Label("Back to \(vm.id)", systemImage: "chevron.left")
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Color.muted)
        }
      }
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Cap("VS Code Remote SSH")
          Text("macsl-\(vm.id)").font(
            embedded ? .system(size: 28, weight: .bold) : .title2.bold())
        }
        Spacer()
        if !embedded {
          Button("Close") { dismiss() }
            .buttonStyle(QuietButton())
            .keyboardShortcut(.cancelAction)
        }
      }
      Text(
        "Preview the managed Host block below before writing it to ~/.ssh/config. Your existing SSH aliases and private keys stay untouched."
      )
      .font(.system(size: 12.5))
      .foregroundStyle(Color.muted)

      if loading {
        HStack {
          Spacer()
          LoadingSpinner()
          Spacer()
        }
        .frame(height: 150)
      } else {
        ScrollView {
          Text(configText.isEmpty ? (statusText ?? "Unavailable") : configText)
            .font(.system(size: 11.5, design: .monospaced))
            .foregroundStyle(configText.isEmpty ? Color.muted : .white)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
        }
        .frame(height: 168)
        .glass(12, 0.045)
      }

      if let statusText, !configText.isEmpty {
        Label(statusText, systemImage: "checkmark.circle.fill")
          .font(.caption)
          .foregroundStyle(Color.neon)
      }

      HStack(spacing: 10) {
        Button {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(configText, forType: .string)
          statusText = "Copied Host block to clipboard"
        } label: {
          Label("Copy", systemImage: "doc.on.doc")
        }
        .buttonStyle(QuietButton())
        .disabled(configText.isEmpty)

        Button {
          Task {
            do {
              _ = try await Engine.run(["ssh-config", vm.id, "--apply"])
              statusText = "Saved to ~/.ssh/config (Host macsl-\(vm.id))"
            } catch {
              statusText = error.localizedDescription
            }
          }
        } label: {
          Label("Save to ~/.ssh/config", systemImage: "square.and.arrow.down")
        }
        .buttonStyle(MainButton())
        .disabled(configText.isEmpty)

        Spacer()

        Button {
          let uri = URL(string: "vscode://vscode-remote/ssh-remote+macsl-\(vm.id)/home")!
          NSWorkspace.shared.open(uri)
        } label: {
          Label("Open in VS Code", systemImage: "arrow.up.right.square")
        }
        .buttonStyle(QuietButton())
        .disabled(configText.isEmpty)
      }
    }
    Group {
      if embedded {
        ScrollView {
          content
            .padding(.horizontal, 36)
            .padding(.vertical, 26)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
      } else {
        content
          .padding(26)
          .frame(width: 560)
          .background(.black)
      }
    }
    .preferredColorScheme(.dark)
    .tint(Color.neon)
    .buttonStyle(.plain)
    .task {
      loading = true
      do {
        configText = try await Engine.run(["ssh-config", vm.id])
      } catch {
        statusText = error.localizedDescription
      }
      loading = false
    }
  }
}

enum LabMode: String, Hashable {
  case devops
  case cybersec
}

struct LabPresetInfo: Identifiable {
  let id: String
  let templates: String
  let cpus: Int
  let ram: Int
  let disk: Int
  let summary: String
  let vmCount: Int
  let category: String

  var title: String {
    switch id {
    case "docker-dev": "Docker Engine"
    case "k3s-dev": "Kubernetes K3s"
    case "podman-dev": "Rootless Podman"
    case "linux-sysadmin": "Linux Sysadmin"
    case "devops-ci": "CI/CD Cluster"
    case "web-stack": "Web & DB Stack"
    case "linux-sec": "Hardening Sandbox"
    case "sec-net": "Network Defense"
    case "sec-forensics": "DFIR Forensics"
    case "sec-redblue": "Red/Blue Range"
    default: id
    }
  }

  var icon: String {
    switch id {
    case "docker-dev": "shippingbox.fill"
    case "k3s-dev": "hexagon.fill"
    case "podman-dev": "cube.box.fill"
    case "linux-sysadmin": "terminal.fill"
    case "devops-ci": "arrow.triangle.2.circlepath.circle.fill"
    case "web-stack": "square.stack.3d.up.fill"
    case "linux-sec": "lock.shield.fill"
    case "sec-net": "network.badge.shield.half.filled"
    case "sec-forensics": "magnifyingglass.circle.fill"
    case "sec-redblue": "shield.lefthalf.filled.badge.checkmark"
    default: "server.rack"
    }
  }

  static let fallback: [LabPresetInfo] = [
    LabPresetInfo(
      id: "docker-dev", templates: "docker", cpus: 2, ram: 2, disk: 24,
      summary: "Docker Engine · ports 8080, 3000", vmCount: 1, category: "devops"),
    LabPresetInfo(
      id: "k3s-dev", templates: "k3s", cpus: 2, ram: 4, disk: 32,
      summary: "Kubernetes K3s · ports 8080, 6443", vmCount: 1, category: "devops"),
    LabPresetInfo(
      id: "podman-dev", templates: "podman", cpus: 2, ram: 2, disk: 24,
      summary: "Rootless Podman & OCI · port 8080", vmCount: 1, category: "devops"),
    LabPresetInfo(
      id: "linux-sysadmin", templates: "debian-13", cpus: 2, ram: 2, disk: 24,
      summary: "Systemd, networking & monitoring", vmCount: 1, category: "devops"),
    LabPresetInfo(
      id: "devops-ci", templates: "debian-13 + docker", cpus: 4, ram: 4, disk: 48,
      summary: "CI/CD app + Docker runner VMs", vmCount: 2, category: "devops"),
    LabPresetInfo(
      id: "web-stack", templates: "debian-13", cpus: 2, ram: 2, disk: 24,
      summary: "Web, API & PostgreSQL Linux stack", vmCount: 1, category: "devops"),
    LabPresetInfo(
      id: "linux-sec", templates: "debian-13", cpus: 2, ram: 2, disk: 24,
      summary: "Hardening, AppArmor & firewall", vmCount: 1, category: "cybersec"),
    LabPresetInfo(
      id: "sec-net", templates: "debian-13", cpus: 2, ram: 2, disk: 24,
      summary: "Network defense & packet analysis", vmCount: 1, category: "cybersec"),
    LabPresetInfo(
      id: "sec-forensics", templates: "debian-13", cpus: 2, ram: 4, disk: 32,
      summary: "DFIR, logs & incident forensics", vmCount: 1, category: "cybersec"),
    LabPresetInfo(
      id: "sec-redblue", templates: "debian-13", cpus: 3, ram: 3, disk: 40,
      summary: "Sensor + target defensive range", vmCount: 2, category: "cybersec"),
  ]
}

struct LabPreviewRow: Identifiable {
  let action: String
  let name: String
  let template: String
  let cpus: Int
  let ram: Int
  let disk: Int
  let note: String
  var id: String { name }
}

private enum LabTab: String, CaseIterable {
  case presets = "Presets"
  case tools = "Tools"

  func title(for mode: LabMode) -> String {
    switch (self, mode) {
    case (.presets, .devops): "DevOps Labs"
    case (.presets, .cybersec): "Security Labs"
    case (.tools, .devops): "Tools (\(LabTool.devops.count))"
    case (.tools, .cybersec): "Tools (\(LabTool.cybersec.count))"
    }
  }
}

struct LabWorkspacePage: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  let mode: LabMode
  let initialPreset: String?

  @Namespace private var labTabNS
  @Environment(\.accessibilityReduceMotion) private var reduce
  @ViewState private var activeTab: LabTab = .presets
  @ViewState private var labStep = 0
  @ViewState private var presets = LabPresetInfo.fallback
  @ViewState private var selectedSource = "docker-dev"
  @ViewState private var rows = [LabPreviewRow]()
  @ViewState private var hostRAM: Int64 = 0
  @ViewState private var freeDisk: Int64 = 0
  @ViewState private var allocRAMGiB: Int64 = 0
  @ViewState private var liveRSS: Int64 = 0
  @ViewState private var allowReplace = false
  @ViewState private var applying = false
  @ViewState private var message: String?
  @ViewState private var isError = false

  // Per-lab Auto vs Custom OS / Resources / Network setup
  @ViewState private var customMode = false
  @ViewState private var customLabName = ""
  @ViewState private var customTemplate = "debian-13"
  @ViewState private var customCPU = 2
  @ViewState private var customRAM = 2
  @ViewState private var customDisk = 24
  @ViewState private var customPrivateNet = false
  @ViewState private var toolsCategory = "All"
  @ViewState private var highlightedToolID: String? = nil

  private var effectiveCustomName: String {
    let trimmed = customLabName.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? labShortName : trimmed
  }
  private var customNameValid: Bool {
    effectiveCustomName.range(of: "^[a-z][a-z0-9-]{0,23}$", options: .regularExpression) != nil
  }

  private static let osTemplates: [(id: String, label: String)] = [
    ("debian-13", "Debian 13 (Recommended · 324 MB Shared Lab OS)"),
    ("ubuntu-24.04", "Ubuntu 24.04 LTS (577 MB)"),
    ("fedora-45", "Fedora 45"),
    ("archlinux", "Arch Linux"),
    ("alpine-3.25", "Alpine 3.25"),
    ("docker", "Docker (Rootless)"),
    ("podman", "Podman (Rootless)"),
    ("k3s", "K3s (Kubernetes)"),
  ]

  private var visiblePresets: [LabPresetInfo] {
    presets.filter { $0.category == mode.rawValue }
  }
  private var defaultPresetID: String {
    if let initialPreset, !initialPreset.isEmpty { return initialPreset }
    return mode == .cybersec ? "linux-sec" : "docker-dev"
  }
  private var needsReplace: Bool { !customMode && rows.contains { $0.action == "UPDATE" } }
  private var tightMemory: Bool {
    guard hostRAM > 0 else { return false }
    let projected =
      (allocRAMGiB + rows.filter { $0.action == "CREATE" }.reduce(0) { $0 + Int64($1.ram) })
      * 1_073_741_824
    return Double(projected) / Double(hostRAM) > 0.72
  }
  private var labShortName: String {
    if presets.contains(where: { $0.id == selectedSource }) { return selectedSource }
    return URL(fileURLWithPath: selectedSource).deletingPathExtension().lastPathComponent
  }
  private var matchingToolCategories: [String] {
    switch labShortName {
    case "sec-net": ["Network & Recon"]
    case "linux-sec": ["Host Hardening & EDR"]
    case "sec-forensics": ["Forensics, RE & Malware"]
    case "sec-redblue": ["Exploitation & Red Team", "Web & API Security"]
    case "docker-dev", "podman-dev": ["Containers & Registries"]
    case "k3s-dev": ["Kubernetes & GitOps"]
    case "devops-ci": ["CI/CD, Linting & Data"]
    case "linux-sysadmin", "web-stack": ["Proxies, Mesh & Edge", "Observability & Load"]
    default: mode == .cybersec ? ["Network & Recon"] : ["Containers & Registries"]
    }
  }
  private var matchingTools: [LabTool] {
    let cats = Set(matchingToolCategories)
    return LabTool.catalog(for: mode).filter { cats.contains($0.category) }
  }

  func fmtBytes(_ b: Int64) -> String {
    guard b > 0 else { return "—" }
    return ByteCountFormatter.string(fromByteCount: b, countStyle: .memory)
  }

  func loadHost() async {
    guard let out = try? await Engine.run(["host-resources"]) else { return }
    let p = out.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\t")
    if p.count >= 4 {
      hostRAM = Int64(p[0]) ?? 0
      freeDisk = Int64(p[1]) ?? 0
      allocRAMGiB = Int64(p[2]) ?? 0
      liveRSS = Int64(p[3]) ?? 0
    }
  }

  func loadPresets() async {
    guard let out = try? await Engine.run(["lab", "presets"]) else { return }
    var parsed = [LabPresetInfo]()
    for line in out.split(separator: "\n") {
      let p = line.split(separator: "\t", maxSplits: 7)
      if p.count >= 6, let c = Int(p[2]), let r = Int(p[3]), let d = Int(p[4]) {
        let count = p.count >= 7 ? (Int(p[6]) ?? 1) : 1
        let cat = p.count >= 8 ? String(p[7]) : "devops"
        parsed.append(
          LabPresetInfo(
            id: String(p[0]), templates: String(p[1]), cpus: c, ram: r, disk: d,
            summary: String(p[5]), vmCount: count, category: cat))
      }
    }
    if !parsed.isEmpty { presets = parsed }
  }

  func loadPreview(_ source: String) async {
    selectedSource = source
    message = nil
    isError = false
    allowReplace = false
    if let p = presets.first(where: { $0.id == source }) {
      let firstTemplate = p.templates.components(separatedBy: " + ").first ?? p.templates
      customLabName = p.id
      customTemplate = firstTemplate.trimmingCharacters(in: .whitespaces)
      customCPU = p.cpus
      customRAM = p.ram
      customDisk = p.disk
    } else {
      customLabName = URL(fileURLWithPath: source).deletingPathExtension().lastPathComponent
    }
    do {
      let out = try await Engine.run(["lab", "preview", source])
      var parsed = [LabPreviewRow]()
      for line in out.split(separator: "\n") {
        let p = line.split(separator: "\t", maxSplits: 6)
        if p.count >= 7, let c = Int(p[3]), let r = Int(p[4]), let d = Int(p[5]) {
          parsed.append(
            LabPreviewRow(
              action: String(p[0]), name: String(p[1]), template: String(p[2]),
              cpus: c, ram: r, disk: d, note: String(p[6])))
        }
      }
      rows = parsed
    } catch {
      rows = []
      isError = true
      message = error.localizedDescription
    }
  }

  func importJSON() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Preview Profile"
    if panel.runModal() == .OK, let url = panel.url {
      Task { await loadPreview(url.path) }
    }
  }

  func applyLab(only: String? = nil) {
    guard !applying else { return }
    if customMode || customPrivateNet {
      guard customNameValid else {
        isError = true
        message = "Use 1–24 lowercase letters, digits or hyphens starting with a letter."
        return
      }
      let vmName = effectiveCustomName
      if store.machines.contains(where: { $0.id == vmName }) {
        store.select(vmName)
        if store.focused?.running == true {
          store.open(vmName)
        } else {
          store.launch(vmName)
        }
        return
      }
      store.launch(
        vmName,
        create: [
          customTemplate, "\(customCPU)", "\(customRAM)", "\(customDisk)",
          "0", "0", "none", "default", "0", "auto", "0", "xfce",
          customPrivateNet ? "private" : "internet",
        ])
      return
    }
    applying = true
    message = nil
    isError = false
    Task {
      defer { applying = false }
      do {
        var args = ["lab", "apply", selectedSource]
        if allowReplace { args.append("--replace") }
        if let only { args += ["--only", only] }
        let out = try await Engine.run(args)
        await store.refresh()
        await loadHost()
        await loadPreview(selectedSource)
        isError = false
        message = out.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
          of: "\t", with: ": ")
      } catch {
        isError = true
        message = error.localizedDescription
      }
    }
  }

  private var labHeaderAndTabs: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 5) {
          Text(mode == .cybersec ? l10n.t("cybersec_lab") : l10n.t("devops_labs"))
            .font(.system(size: 28, weight: .bold))
          Text(
            mode == .cybersec
              ? "Isolated Linux security sandboxes and \(LabTool.cybersec.count) security tools."
              : "Reusable container, Kubernetes & Linux labs backed by macsl.json."
          )
          .font(.system(size: 13.5))
          .foregroundStyle(Color.muted)
        }
        Spacer()
        HStack(spacing: 6) {
          Image(
            systemName: mode == .cybersec ? "lock.shield.fill" : "shippingbox.fill"
          ).foregroundStyle(Color.neon)
          Text(mode == .cybersec ? "Isolated · Sandbox" : "Reusable · macsl.json")
        }
        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
        .foregroundStyle(.white.opacity(0.84))
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .glass(999, 0.05)
      }

      HStack(spacing: 4) {
        ForEach(LabTab.allCases, id: \.rawValue) { tab in
          let active = activeTab == tab
          Button {
            withAnimation(reduce ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
              activeTab = tab
            }
          } label: {
            Text(tab.title(for: mode))
              .font(.system(size: 12.5, weight: active ? .semibold : .medium))
              .foregroundStyle(active ? Color.neon : Color.muted)
              .frame(maxWidth: .infinity)
              .frame(height: 32)
              .background {
                if active {
                  RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.neon.opacity(0.16))
                    .overlay(
                      RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.neon.opacity(0.32), lineWidth: 0.8))
                    .matchedGeometryEffect(id: "labTabPill", in: labTabNS)
                }
              }
              .contentShape(Rectangle())
          }
        }
      }
      .padding(4)
      .glass(11, 0.035)
    }
  }

  var body: some View {
    let contentMaxWidth: CGFloat = 1120
    let isLockedPresets = !store.labToolsReady && activeTab == .presets && !store.labToolsInstalled
    VStack(spacing: 0) {
      // Single persistent header & tab bar so width NEVER jumps when switching Labs ↔ Tools
      labHeaderAndTabs
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .frame(maxWidth: contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity)

      // Smoothly animated tab body sharing the exact same maxWidth
      ZStack(alignment: .top) {
        if isLockedPresets {
          ScrollView {
            VStack(spacing: 16) {
              ZStack {
                Circle()
                  .fill(Color.neon.opacity(0.12))
                  .frame(width: 72, height: 72)
                if store.labToolsSettingUp {
                  LoadingSpinner()
                } else {
                  Image(systemName: "lock.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Color.neon)
                }
              }
              VStack(spacing: 6) {
                Text(
                  store.labToolsSettingUp
                    ? (store.labToolsStatus ?? l10n.t("sandbox_preparing"))
                    : l10n.t("labs_disabled_title")
                )
                .font(.system(size: 20, weight: .bold))
                Text(l10n.t("labs_disabled_desc"))
                  .font(.system(size: 13))
                  .foregroundStyle(Color.muted)
                  .multilineTextAlignment(.center)
                  .frame(maxWidth: 500)
                if let err = store.labToolsError {
                  Text(err).font(.caption).foregroundStyle(Color.red)
                }
              }
              if let job = store.busy, job.name == "macsl-tools" || job.name == store.toolEnvMachine?.id {
                VStack(spacing: 12) {
                  Text(job.label)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.neon)
                  if let dl = job.download {
                    ProgressView(value: dl.fraction)
                      .progressViewStyle(.linear)
                      .tint(Color.neon)
                      .frame(maxWidth: 380)
                    Text(dl.summary)
                      .font(.system(size: 11.5, design: .monospaced))
                      .foregroundStyle(Color.muted)
                  }
                  HStack(spacing: 10) {
                    Button { store.minimized = false } label: {
                      Label("Show Full Progress", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(MainButton())
                    Button { store.cancelActivity() } label: {
                      Label("Cancel", systemImage: "xmark")
                    }
                    .buttonStyle(QuietButton())
                  }
                }
              } else {
                HStack(spacing: 10) {
                  Button {
                    store.enableLabTools()
                  } label: {
                    Label(l10n.t("sandbox_download_btn"), systemImage: "arrow.down.circle.fill")
                  }
                  .buttonStyle(MainButton())
                  Button {
                    withAnimation(reduce ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                      activeTab = .tools
                    }
                  } label: {
                    Label("Browse \(LabTool.catalog(for: mode).count) Tools", systemImage: "square.grid.2x2")
                  }
                  .buttonStyle(QuietButton())
                }
              }
            }
            .padding(38)
            .frame(maxWidth: .infinity)
            .glass(16, 0.045)
            .padding(.horizontal, 28)
            .padding(.vertical, 6)
            .frame(maxWidth: contentMaxWidth)
            .frame(maxWidth: .infinity)
          }
          .transition(reduce ? .opacity : .opacity.combined(with: .offset(y: 8)))
        } else if activeTab == .tools {
          LabToolsView(
            store: store, mode: mode, category: $toolsCategory,
            highlightedToolID: $highlightedToolID
          )
          .padding(.horizontal, 28)
          .padding(.bottom, 12)
          .frame(maxWidth: contentMaxWidth, maxHeight: .infinity, alignment: .top)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .transition(reduce ? .opacity : .opacity.combined(with: .offset(y: 8)))
        } else {
          ScrollView {
            presetsTab
              .padding(.horizontal, 28)
              .padding(.bottom, 22)
              .frame(maxWidth: contentMaxWidth)
              .frame(maxWidth: .infinity)
          }
          .transition(reduce ? .opacity : .opacity.combined(with: .offset(y: 8)))
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .animation(reduce ? nil : .easeInOut(duration: 0.22), value: activeTab)
      .animation(reduce ? nil : .easeInOut(duration: 0.22), value: isLockedPresets)

      if activeTab == .presets && !isLockedPresets {
        Divider()

        // Sticky Footer Bar
        let hasExistingVM = rows.contains { r in store.machines.contains { $0.id == r.name } }
        let selectedPreset = presets.first { $0.id == selectedSource }
        HStack(spacing: 12) {
          if labStep > 0 {
            Button {
              labStep -= 1
            } label: {
              Label("Back", systemImage: "chevron.left")
            }
            .buttonStyle(QuietButton())
          } else if hasExistingVM {
            Button {
              let cmd = "source ~/.mac-sl/labs/\(labShortName)/env.sh"
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(cmd, forType: .string)
              store.notify("Copied lab env.sh command")
            } label: {
              Label("Copy env.sh", systemImage: "terminal")
            }
            .buttonStyle(QuietButton())
          }
          if customMode || customPrivateNet {
            Text(
              "\(effectiveCustomName)  ·  \(customTemplate)  ·  \(customCPU) vCPU  ·  \(customRAM) GiB  ·  \(customPrivateNet ? "Private" : "Internet")"
            )
            .font(.system(size: 11.5, design: .monospaced))
            .foregroundStyle(Color.muted)
            .lineLimit(1)
          } else if let selectedPreset {
            Text(
              "\(selectedPreset.id)  ·  \(selectedPreset.cpus) vCPU  ·  \(selectedPreset.ram) GiB  ·  \(selectedPreset.disk) GiB"
            )
            .font(.system(size: 11.5, design: .monospaced))
            .foregroundStyle(Color.muted)
            .lineLimit(1)
          } else {
            Text(labShortName)
              .font(.system(size: 11.5, design: .monospaced))
              .foregroundStyle(Color.muted)
              .lineLimit(1)
          }

          Spacer()

          if labStep == 0 {
            Button {
              labStep = 1
            } label: {
              HStack(spacing: 6) {
                Text("Next: Configure")
                Image(systemName: "arrow.right")
              }
            }
            .buttonStyle(MainButton())
          } else if labStep == 1 {
            Button {
              labStep = 2
            } label: {
              HStack(spacing: 6) {
                Text("Next: Review & Launch")
                Image(systemName: "arrow.right")
              }
            }
            .buttonStyle(MainButton())
            .disabled((customMode || customPrivateNet) && !customNameValid)
          } else {
            Button {
              applyLab()
            } label: {
              if applying {
                LoadingSpinner()
              } else {
                Label("Launch Lab", systemImage: "play.fill")
              }
            }
            .buttonStyle(MainButton())
            .disabled(
              applying || (!customMode && !customPrivateNet && rows.isEmpty)
                || ((customMode || customPrivateNet) && !customNameValid)
                || (needsReplace && !allowReplace))
          }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 14)
        .background(Color.black.opacity(0.45))
      }
    }
    .task(id: mode.rawValue) {
      activeTab = .presets
      labStep = 0
      toolsCategory = "All"
      highlightedToolID = nil
      customMode = false
      customPrivateNet = false
      await loadHost()
      await loadPresets()
      await loadPreview(defaultPresetID)
    }
    .onChange(of: initialPreset) { _, next in
      if let next, !next.isEmpty {
        activeTab = .presets
        Task { await loadPreview(next) }
      }
    }
  }

  private var presetsTab: some View {
    VStack(alignment: .leading, spacing: 20) {
      if labStep > 0 {
        FlowStepper(
          steps: ["Select Lab", "Configure", "Review & Launch"],
          current: $labStep,
          canAdvance: { s in
            s == 0 || !((customMode || customPrivateNet) && !customNameValid)
          })
      }

      if tightMemory {
        Label(
          "Memory is getting tight — consider running one lab at a time. Running VMs are never stopped automatically.",
          systemImage: "exclamationmark.triangle.fill"
        )
        .font(.caption)
        .foregroundStyle(Color.orange)
      }

      if labStep == 0 {
        HStack {
          Cap(mode == .cybersec ? "CyberSec lab templates" : "Built-in Linux & DevOps presets")
          Spacer()
          Button {
            importJSON()
          } label: {
            Label("Import macsl.json…", systemImage: "square.and.arrow.down")
          }
          .buttonStyle(QuietButton())
        }

        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 260, maximum: 520), spacing: 12)],
          spacing: 12
        ) {
          ForEach(visiblePresets) { preset in
            let active = selectedSource == preset.id
            Button {
              Task { await loadPreview(preset.id) }
            } label: {
              VStack(alignment: .leading, spacing: 7) {
                HStack {
                  Image(systemName: preset.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(active ? Color.neon : .white.opacity(0.8))
                  Spacer()
                  Text(preset.vmCount > 1 ? "\(preset.vmCount) VMs" : "1 VM")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(active ? Color.neon : Color.muted)
                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                    .background(
                      (active ? Color.neon : Color.white).opacity(0.12), in: Capsule())
                }
                Text(preset.title).font(.system(size: 14.5, weight: .semibold)).lineLimit(1)
                Text(preset.summary)
                  .font(.caption)
                  .foregroundStyle(Color.muted)
                  .lineLimit(1)
                HStack {
                  Text(preset.id)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                  Spacer()
                  Text("\(preset.cpus)c · \(preset.ram)G · \(preset.disk)G")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(active ? Color.neon.opacity(0.95) : .white.opacity(0.6))
                }
              }
              .padding(16)
              .frame(maxWidth: .infinity, alignment: .leading)
              .modifier(Highlight(active: active))
            }
          }
        }
      } else if labStep == 2 {
        VStack(alignment: .leading, spacing: 8) {
          Cap("Deployment preview")
          if rows.isEmpty {
            Text("Select a preset or import a macsl.json profile to preview changes.")
              .font(.caption).foregroundStyle(Color.muted).padding(12)
          } else {
            ForEach(rows) { row in
              let existing = store.machines.first { $0.id == row.name }
              HStack(spacing: 10) {
                Text(row.action)
                  .font(.system(size: 10, weight: .bold, design: .monospaced))
                  .foregroundStyle(
                    row.action == "REUSE"
                      ? Color.neon : (row.action == "UPDATE" ? Color.orange : .white)
                  )
                  .padding(.horizontal, 8).padding(.vertical, 4)
                  .background(
                    (row.action == "REUSE"
                      ? Color.neon : (row.action == "UPDATE" ? Color.orange : Color.white))
                      .opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                  HStack(spacing: 6) {
                    Text("\(row.name) · \(row.template)")
                      .font(.system(size: 13, weight: .semibold))
                    Text("\(row.cpus)c / \(row.ram)G / \(row.disk)G")
                      .font(.system(size: 10.5, design: .monospaced))
                      .foregroundStyle(Color.muted)
                    if let existing {
                      Text(existing.running ? "Running" : "Stopped")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(existing.running ? Color.neon : Color.muted)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.white.opacity(0.07), in: Capsule())
                    }
                  }
                  Text(row.note).font(.caption).foregroundStyle(Color.muted)
                }
                Spacer()
                if let existing {
                  if existing.running {
                    Button("Open Shell") {
                      store.select(existing.id)
                      store.open(existing.id)
                    }
                    .buttonStyle(QuietButton())
                  } else {
                    Button("Start") {
                      store.launch(existing.id)
                    }
                    .buttonStyle(QuietButton())
                  }
                } else if isError {
                  Button("Retry") { applyLab(only: row.name) }
                    .buttonStyle(QuietButton())
                }
              }
              .padding(12).glass(11, 0.04)
            }
          }
        }

        if needsReplace {
          Toggle("Confirm replacing existing differing machine(s)", isOn: $allowReplace)
            .toggleStyle(.checkbox)
            .font(.caption)
            .foregroundStyle(Color.orange)
        }

        if let message {
          Text(message)
            .font(.caption)
            .foregroundStyle(isError ? Color.red : Color.neon)
        }
      }

      if labStep == 1 {

      // Lab Setup: Auto (Recommended) vs Custom OS / Resources / Network
      let deployedVM = store.machines.first { $0.id == effectiveCustomName }
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 10) {
          Cap("Lab Setup & Network")
          if let deployedVM {
            HStack(spacing: 5) {
              Circle()
                .fill(deployedVM.running ? Color.green : Color.muted)
                .frame(width: 6, height: 6)
              Text(deployedVM.running ? "Running" : "Stopped")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(deployedVM.running ? Color.green : Color.muted)
            }
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(
              (deployedVM.running ? Color.green : Color.white).opacity(0.1), in: Capsule())
            Button(deployedVM.running ? "Open Shell" : "Start") {
              if deployedVM.running {
                store.select(deployedVM.id)
                store.open(deployedVM.id)
              } else {
                store.launch(deployedVM.id)
              }
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.neon)
          }
          Spacer()
          HStack(spacing: 3) {
            Button {
              customMode = false
            } label: {
              Text("Auto (Recommended)")
                .font(.system(size: 11.5, weight: !customMode ? .semibold : .medium))
                .foregroundStyle(!customMode ? Color.neon : Color.muted)
                .padding(.horizontal, 11).frame(height: 26)
                .background(
                  !customMode ? Color.neon.opacity(0.15) : Color.clear,
                  in: RoundedRectangle(cornerRadius: 7))
            }
            Button {
              customMode = true
            } label: {
              Text("Custom (OS & Resources)")
                .font(.system(size: 11.5, weight: customMode ? .semibold : .medium))
                .foregroundStyle(customMode ? Color.neon : Color.muted)
                .padding(.horizontal, 11).frame(height: 26)
                .background(
                  customMode ? Color.neon.opacity(0.15) : Color.clear,
                  in: RoundedRectangle(cornerRadius: 7))
            }
          }
          .padding(3)
          .glass(9, 0.04)
        }

        if let p = presets.first(where: { $0.id == selectedSource }) {
          HStack(spacing: 8) {
            Text("ARM64")
            Text("·")
            Text("\(p.cpus) vCPU / \(p.ram) GiB / \(p.disk) GiB")
            Text("·")
            Text(p.templates)
            Text("·")
            Text(customPrivateNet ? "Offline Sandbox" : "NAT Internet")
              .foregroundStyle(customPrivateNet ? Color.orange : Color.neon)
          }
          .font(.system(size: 11, design: .monospaced))
          .foregroundStyle(Color.muted)
          .lineLimit(1)
        }

        if customMode {
          VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
              VStack(alignment: .leading, spacing: 4) {
                Text("Lab VM Name").font(.caption2).foregroundStyle(Color.muted)
                TextField(labShortName, text: $customLabName)
                  .textFieldStyle(.plain)
                  .font(.system(size: 12.5, design: .monospaced))
                  .padding(.horizontal, 10).frame(height: 36).glass(9, 0.05)
              }
              .frame(width: 210)
              VStack(alignment: .leading, spacing: 4) {
                Text("Operating System").font(.caption2).foregroundStyle(Color.muted)
                Picker("OS", selection: $customTemplate) {
                  ForEach(Self.osTemplates, id: \.id) { t in Text(t.label).tag(t.id) }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, minHeight: 36)
                .glass(9, 0.05)
              }
            }
            if !customNameValid {
              Text("Use 1–24 lowercase letters, digits or hyphens starting with a letter.")
                .font(.caption)
                .foregroundStyle(Color.orange)
            }
            HStack(spacing: 10) {
              VStack(alignment: .leading, spacing: 4) {
                Text("CPU: \(customCPU) vCPU").font(.caption2).foregroundStyle(Color.muted)
                Stepper("CPU", value: $customCPU, in: 1...16).labelsHidden()
              }.padding(9).frame(maxWidth: .infinity, alignment: .leading).glass(9, 0.04)
              VStack(alignment: .leading, spacing: 4) {
                Text("RAM: \(customRAM) GiB").font(.caption2).foregroundStyle(Color.muted)
                Stepper("RAM", value: $customRAM, in: 1...32).labelsHidden()
              }.padding(9).frame(maxWidth: .infinity, alignment: .leading).glass(9, 0.04)
              VStack(alignment: .leading, spacing: 4) {
                Text("Disk: \(customDisk) GiB").font(.caption2).foregroundStyle(Color.muted)
                Stepper("Disk", value: $customDisk, in: 16...256, step: 8).labelsHidden()
              }.padding(9).frame(maxWidth: .infinity, alignment: .leading).glass(9, 0.04)
            }
          }
        }

        HStack(spacing: 10) {
          Button {
            customPrivateNet = false
          } label: {
            HStack(spacing: 9) {
              Image(systemName: "globe")
                .foregroundStyle(!customPrivateNet ? Color.neon : Color.muted)
              VStack(alignment: .leading, spacing: 2) {
                Text(l10n.t("internet_nat")).font(.system(size: 12.5, weight: .semibold))
                Text(l10n.t("internet_nat_desc")).font(.caption2)
                  .foregroundStyle(Color.muted)
              }
              Spacer()
              Image(systemName: !customPrivateNet ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(!customPrivateNet ? Color.neon : .white.opacity(0.22))
            }
            .padding(11).frame(maxWidth: .infinity, alignment: .leading)
            .modifier(Highlight(active: !customPrivateNet))
          }
          Button {
            customPrivateNet = true
          } label: {
            HStack(spacing: 9) {
              Image(systemName: "lock.shield.fill")
                .foregroundStyle(customPrivateNet ? Color.neon : Color.muted)
              VStack(alignment: .leading, spacing: 2) {
                Text(l10n.t("private_offline")).font(.system(size: 12.5, weight: .semibold))
                Text(l10n.t("private_offline_desc")).font(.caption2)
                  .foregroundStyle(Color.muted)
              }
              Spacer()
              Image(systemName: customPrivateNet ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(customPrivateNet ? Color.neon : .white.opacity(0.22))
            }
            .padding(11).frame(maxWidth: .infinity, alignment: .leading)
            .modifier(Highlight(active: customPrivateNet))
          }
        }
      }
      .padding(14).glass(12, 0.035)

      // Matching Tools for the Selected Lab (e.g. all 26 Network & Recon tools for sec-net)
      if !matchingTools.isEmpty {
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Cap("Tools for \(labShortName) (\(matchingTools.count))")
            Text(matchingToolCategories.joined(separator: " · "))
              .font(.caption2)
              .foregroundStyle(Color.muted)
            Spacer()
            Button {
              toolsCategory = matchingToolCategories.first ?? "All"
              highlightedToolID = nil
              activeTab = .tools
            } label: {
              HStack(spacing: 4) {
                Text("Browse all tools")
                Image(systemName: "arrow.right")
              }
              .font(.system(size: 12, weight: .semibold))
              .foregroundStyle(Color.neon)
            }
          }
          LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 250, maximum: 480), spacing: 10)],
            spacing: 10
          ) {
            ForEach(matchingTools) { tool in
              Button {
                toolsCategory = tool.category
                highlightedToolID = tool.id
                activeTab = .tools
              } label: {
                HStack(spacing: 11) {
                  ToolLogo(tool: tool, size: 32)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(tool.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Text(tool.summary).font(.system(size: 11)).foregroundStyle(Color.muted)
                      .lineLimit(1)
                  }
                  Spacer(minLength: 4)
                  Image(systemName: "arrow.up.right").font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.muted)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(Highlight(active: false))
              }
              .help("View \(tool.name) in Tools")
            }
          }
        }
      }
      }
    }
  }
}
