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
  @ObservedObject var store: Workspace
  let vm: Machine
  @ViewState private var cpu: Int
  @ViewState private var ram: Int
  @ViewState private var disk: Int
  @ViewState private var rosetta: Bool
  @ViewState private var nested: Bool
  private let maxCPU = min(32, max(2, ProcessInfo.processInfo.activeProcessorCount - 1))
  private let maxRAM = min(
    64, max(2, Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) * 3 / 4))
  init(store: Workspace, vm: Machine) {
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
  func apply(_ p: Profile) {
    cpu = min(maxCPU, p.sizes.0)
    ram = min(maxRAM, p.sizes.1)
    disk = max(vm.disk, p.sizes.2)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        VStack(alignment: .leading, spacing: 5) {
          Cap("Machine settings")
          Text(vm.id).font(.title2.bold())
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
            let active = cpu == min(maxCPU, p.sizes.0) && ram == min(maxRAM, p.sizes.1)
              && disk == max(vm.disk, p.sizes.2)
            Button {
              apply(p)
            } label: {
              Text(p.rawValue).font(.system(size: 11, weight: .medium)).padding(.horizontal, 9)
                .frame(height: 25).foregroundStyle(active ? Color.neon : Color.muted)
                .background(
                  active ? Color.neon.opacity(0.15) : Color.clear,
                  in: RoundedRectangle(cornerRadius: 7))
            }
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
    }.padding(26).frame(width: 540).background(.black).preferredColorScheme(.dark).tint(Color.neon)
      .buttonStyle(.plain)
  }
}

struct CloneMachinePanel: View {
  @ObservedObject var store: Workspace
  let vm: Machine
  @ViewState private var name = ""
  @FocusState private var focused: Bool
  var valid: Bool {
    name.range(of: "^[a-z][a-z0-9-]{0,23}$", options: .regularExpression) != nil
      && !store.machines.contains { $0.id == name }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        VStack(alignment: .leading, spacing: 6) {
          Cap("Clone machine")
          Text("Duplicate “\(vm.id)”").font(.title2.bold())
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
    }.padding(26).frame(width: 440).background(.black).preferredColorScheme(.dark).tint(Color.neon)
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
  @Environment(\.accessibilityReduceMotion) var reduced
  let job: Activity
  var minimize: () -> Void
  @ViewState private var expanded = false
  @ViewState private var copied = false
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack {
        VStack(alignment: .leading, spacing: 7) {
          Cap(job.title)
          Text(job.name).font(.system(size: 23, weight: .bold))
        }
        Spacer()
        Label {
          Text(job.began, style: .timer).monospacedDigit().fixedSize()
        } icon: {
          Image(systemName: "clock")
        }.foregroundStyle(Color.muted)
        Button(action: minimize) { Image(systemName: "arrow.down.right.and.arrow.up.left") }
          .buttonStyle(QuietButton()).help("Minimize to sidebar")
      }
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text(job.label).font(.headline)
          Spacer()
          if let transfer = job.download {
            Text(transfer.indicator).font(.system(size: 26, weight: .semibold)).monospacedDigit()
              .contentTransition(.numericText())
              .foregroundStyle(Color.neon)
          } else {
            Text("Step \(job.step+1) of \(job.stages.count)").foregroundStyle(Color.muted).font(
              .caption)
          }
        }
        ProgressView(value: job.download?.fraction).progressViewStyle(.linear).tint(Color.neon)
          .animation(reduced ? nil : .smooth(duration: 0.45), value: job.download?.fraction)
        if let sample = job.download {
          Text(sample.summary).font(.system(size: 12, design: .monospaced)).foregroundStyle(
            Color.muted)
        }
      }
      VStack(spacing: 13) {
        ForEach(Array(job.stages.enumerated()), id: \.offset) { i, phase in
          HStack(spacing: 12) {
            Image(
              systemName: i < job.step
                ? "checkmark.circle.fill" : i == job.step ? "circle.inset.filled" : "circle"
            )
            .foregroundStyle(i <= job.step ? Color.neon : .white.opacity(0.32)).frame(width: 17)
            Text(i == job.step ? job.label : phase.rawValue).foregroundStyle(
              i == job.step ? .white : Color.muted)
            Spacer()
          }
        }
      }.padding(17).glass(12, 0.038)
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
          }.frame(height: 105).onAppear { proxy.scrollTo("last") }.onChange(of: job.lines.last) {
            _, _ in proxy.scrollTo("last")
          }
        }
      }
      HStack {
        Button {
          expanded.toggle()
        } label: {
          Label(
            expanded ? "Hide log" : "Show log", systemImage: "chevron.\(expanded ? "up":"down")")
        }.foregroundStyle(Color.neon)
        if expanded {
          Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(job.lines.joined(separator: "\n"), forType: .string)
            copied = true
          } label: {
            Label(copied ? "Copied" : "Copy log", systemImage: copied ? "checkmark" : "doc.on.doc")
          }
          .disabled(job.lines.isEmpty)
          .onChange(of: job.lines.last) { _, _ in copied = false }
        }
        Spacer()
        Button("Run in background", action: minimize).buttonStyle(QuietButton())
      }
    }.animation(reduced ? nil : .smooth(duration: 0.24), value: expanded)
      .animation(reduced ? nil : .smooth(duration: 0.28), value: job.step)
      .padding(26).frame(width: 495).background(.black, in: RoundedRectangle(cornerRadius: 21))
      .glass(21, 0.048)
      .shadow(color: Color.neon.opacity(0.1), radius: 35)
  }
}

enum Profile: String, CaseIterable {
  case light = "Light"
  case balanced = "Balanced"
  case development = "Developer"
  case pro = "Pro"
  var sizes: (Int, Int, Int) {
    switch self {
    case .light: (1, 1, 16)
    case .balanced: (2, 2, 24)
    case .development: (4, 4, 48)
    case .pro: (8, 8, 64)
    }
  }
}
struct Preferences: View {
  @AppStorage("terminalFont") private var font = 14
  @AppStorage("defaultProfile") private var preset = Profile.balanced.rawValue
  @AppStorage("showStatus") private var status = true
  @ViewState private var vmBytes: Int64?
  @ViewState private var cacheBytes: Int64?
  @ViewState private var clearing = false
  @Environment(\.dismiss) var dismiss
  func loadStorage() async {
    guard let out = try? await Engine.run(["info"]) else { return }
    let parts = out.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\t")
    if parts.count >= 4 {
      vmBytes = Int64(parts[2])
      cacheBytes = Int64(parts[3])
    }
  }
  func bytesLabel(_ value: Int64?) -> String {
    guard let value else { return "—" }
    return ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack {
        Text("Settings").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.defaultAction)
      }
      Cap("New machines")
      Picker("Default resources", selection: $preset) {
        ForEach(Profile.allCases, id: \.rawValue) { p in Text(p.rawValue).tag(p.rawValue) }
      }.pickerStyle(.segmented)
      Divider()
      Cap("Terminal")
      HStack {
        Text("Text size")
        Spacer()
        Text("\(font) pt").monospacedDigit()
        Stepper("Text size", value: $font, in: 11...22).labelsHidden()
      }
      HStack(spacing: 7) {
        Text("$").foregroundStyle(Color.neon)
        Text("uname -sm")
        Spacer()
      }.font(.system(size: CGFloat(font), design: .monospaced)).padding(14).glass(10, 0.05)
      Toggle("Show terminal status bar", isOn: $status).toggleStyle(.switch)
      Divider()
      Cap("Storage (Rust Engine)")
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          Text("Virtual disks").font(.caption).foregroundStyle(Color.muted)
          Text(bytesLabel(vmBytes)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(11).glass(10, 0.04)
        VStack(alignment: .leading, spacing: 3) {
          Text("Image cache").font(.caption).foregroundStyle(Color.muted)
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
          Text(clearing ? "Clearing…" : "Clear cache")
        }.buttonStyle(QuietButton()).disabled(clearing || (cacheBytes ?? 0) == 0)
      }
      Divider()
      HStack {
        Button("Restore defaults") {
          font = 14
          preset = Profile.balanced.rawValue
          status = true
        }.foregroundStyle(Color.neon)
        Spacer()
        Text(
          "MAC-SL  "
            + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
              ?? "")
        ).foregroundStyle(Color.muted)
      }
    }.frame(width: 440).padding(27).background(.black).preferredColorScheme(.dark).tint(Color.neon)
      .buttonStyle(.plain)
      .task { await loadStorage() }
  }
}
