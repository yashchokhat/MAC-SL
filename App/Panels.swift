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
        LoadingSpinner()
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
          } else {
            Text("Step \(job.step + 1) of \(job.stages.count)")
              .font(.system(size: 12, design: .monospaced))
              .foregroundStyle(Color.muted)
          }
        }

        ProgressView(value: job.download?.fraction)
          .progressViewStyle(.linear)
          .tint(Color.neon)
          .animation(reduced ? nil : .smooth(duration: 0.45), value: job.download?.fraction)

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
              LoadingSpinner()
                .scaleEffect(0.68)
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
        Button("Background", action: minimize).buttonStyle(QuietButton())
      }
    }
    .animation(reduced ? nil : .smooth(duration: 0.24), value: expanded)
    .animation(reduced ? nil : .smooth(duration: 0.28), value: job.step)
    .padding(26)
    .frame(width: 520)
    .background(.black, in: RoundedRectangle(cornerRadius: 21))
    .glass(21, 0.048)
    .shadow(color: Color.neon.opacity(0.12), radius: 36)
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
  @ObservedObject private var l10n = L10n.shared
  @AppStorage("terminalFont") private var font = 14
  @AppStorage("defaultProfile") private var preset = Profile.balanced.rawValue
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
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text(l10n.t("settings")).font(.title2.bold())
        Spacer()
        Button(l10n.t("done")) { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.defaultAction)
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
              p == .light ? "profile_light"
                : p == .balanced ? "profile_balanced"
                : p == .development ? "profile_developer" : "profile_pro")
          ).tag(p.rawValue)
        }
      }.pickerStyle(.segmented)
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
      Cap(l10n.t("storage_engine"))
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
          font = 14
          preset = Profile.balanced.rawValue
          status = true
          l10n.language = .en
        }.foregroundStyle(Color.neon)
        Spacer()
        Text(
          "MAC-SL  "
            + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
              ?? "")
        ).foregroundStyle(Color.muted)
      }
    }.frame(width: 460).padding(27).background(.black).preferredColorScheme(.dark).tint(Color.neon)
      .buttonStyle(.plain)
      .task { await loadStorage() }
  }
}

struct SSHConfigPreviewPanel: View {
  @ObservedObject var store: Workspace
  let vm: Machine
  @ViewState private var configText = ""
  @ViewState private var statusText: String?
  @ViewState private var loading = true
  @Environment(\.dismiss) var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Cap("VS Code Remote SSH")
          Text("macsl-\(vm.id)").font(.title2.bold())
        }
        Spacer()
        Button("Close") { dismiss() }
          .buttonStyle(QuietButton())
          .keyboardShortcut(.cancelAction)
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
    .padding(26)
    .frame(width: 560)
    .background(.black)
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

  var icon: String {
    switch id {
    case "docker-dev": "shippingbox.fill"
    case "k3s-dev": "hexagon.fill"
    case "podman-dev": "cube.box.fill"
    case "linux-sysadmin": "terminal.fill"
    case "devops-ci": "arrow.triangle.2.circlepath.circle.fill"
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
      summary: "Docker Engine lab · ports 8080, 3000", vmCount: 1, category: "devops"),
    LabPresetInfo(
      id: "k3s-dev", templates: "k3s", cpus: 2, ram: 4, disk: 32,
      summary: "Lightweight Kubernetes K3s lab", vmCount: 1, category: "devops"),
    LabPresetInfo(
      id: "podman-dev", templates: "podman", cpus: 2, ram: 2, disk: 24,
      summary: "Rootless Podman & OCI container lab", vmCount: 1, category: "devops"),
    LabPresetInfo(
      id: "linux-sysadmin", templates: "ubuntu-24.04", cpus: 2, ram: 2, disk: 24,
      summary: "Ubuntu 24.04 systemd & networking", vmCount: 1, category: "devops"),
    LabPresetInfo(
      id: "devops-ci", templates: "ubuntu-24.04 + docker", cpus: 4, ram: 4, disk: 48,
      summary: "Multi-VM Linux app + Docker runner", vmCount: 2, category: "devops"),
    LabPresetInfo(
      id: "linux-sec", templates: "debian-13", cpus: 2, ram: 2, disk: 24,
      summary: "Debian 13 hardening, AppArmor & firewall", vmCount: 1, category: "cybersec"),
    LabPresetInfo(
      id: "sec-net", templates: "ubuntu-24.04", cpus: 2, ram: 2, disk: 24,
      summary: "Network defense, firewall & packet lab", vmCount: 1, category: "cybersec"),
    LabPresetInfo(
      id: "sec-forensics", templates: "debian-13", cpus: 2, ram: 4, disk: 32,
      summary: "DFIR, log analysis & incident forensics", vmCount: 1, category: "cybersec"),
    LabPresetInfo(
      id: "sec-redblue", templates: "ubuntu-24.04 + alpine-3.25", cpus: 3, ram: 3, disk: 40,
      summary: "Multi-VM sensor + target defensive range", vmCount: 2, category: "cybersec"),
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
  case toolkit = "Toolkit"
  case builder = "Builder"

  func title(for mode: LabMode) -> String {
    switch (self, mode) {
    case (.presets, .devops): "Presets & Import"
    case (.presets, .cybersec): "Security Labs"
    case (.toolkit, .devops): "Linux Toolkit"
    case (.toolkit, .cybersec): "Security Audit Toolkit"
    case (.builder, _): "Export & Builder"
    }
  }
}

private struct LinuxDiagAction: Identifiable {
  let id: String
  let label: String
  let icon: String
  let cmd: String

  static let devops: [LinuxDiagAction] = [
    LinuxDiagAction(
      id: "sys", label: "System & CPU", icon: "cpu",
      cmd: "uname -a && echo '---' && (lscpu | head -n 12 2>/dev/null || true) && echo '---' && free -h"),
    LinuxDiagAction(
      id: "disk", label: "Disk & Mounts", icon: "internaldrive",
      cmd: "df -h && echo '---' && (lsblk 2>/dev/null || mount | head -n 20)"),
    LinuxDiagAction(
      id: "ports", label: "Open Ports", icon: "network",
      cmd: "ss -tulpn 2>/dev/null || netstat -tulpn 2>/dev/null || echo 'ss/netstat unavailable'"),
    LinuxDiagAction(
      id: "systemd", label: "Systemd Services", icon: "gearshape.2",
      cmd: "systemctl list-units --type=service --state=running --no-pager 2>/dev/null | head -n 25 || rc-status 2>/dev/null || echo 'systemd unavailable'"),
    LinuxDiagAction(
      id: "ps", label: "Top Processes", icon: "list.bullet.rectangle",
      cmd: "ps aux --sort=-%mem 2>/dev/null | head -n 15 || ps aux | head -n 15"),
    LinuxDiagAction(
      id: "containers", label: "Containers & K8s", icon: "shippingbox",
      cmd: "(docker ps 2>/dev/null || podman ps 2>/dev/null || kubectl get nodes 2>/dev/null || echo 'No container runtime running')"),
    LinuxDiagAction(
      id: "logs", label: "Kernel & Journal", icon: "doc.text.magnifyingglass",
      cmd: "journalctl -p err -n 20 --no-pager 2>/dev/null || dmesg | tail -n 20"),
    LinuxDiagAction(
      id: "net", label: "Network & DNS", icon: "globe",
      cmd: "ip -brief addr 2>/dev/null || ifconfig; echo '---'; cat /etc/resolv.conf"),
  ]

  static let cybersec: [LinuxDiagAction] = [
    LinuxDiagAction(
      id: "sockets", label: "Listening Sockets", icon: "dot.radiowaves.left.and.right",
      cmd: "ss -tulpn 2>/dev/null || netstat -tulpn 2>/dev/null || echo 'ss/netstat unavailable'"),
    LinuxDiagAction(
      id: "fw", label: "Firewall Rules", icon: "flame.fill",
      cmd: "(sudo -n ufw status verbose 2>/dev/null || sudo -n nft list ruleset 2>/dev/null | head -n 30 || sudo -n iptables -L -n 2>/dev/null | head -n 30 || echo 'No active firewall rule output')"),
    LinuxDiagAction(
      id: "sshd", label: "SSH Hardening", icon: "key.fill",
      cmd: "grep -E '^(PermitRootLogin|PasswordAuthentication|PubkeyAuthentication|Port|AllowUsers|X11Forwarding)' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null || echo 'Default sshd_config'"),
    LinuxDiagAction(
      id: "suid", label: "SUID / SGID", icon: "exclamationmark.shield.fill",
      cmd: "find /usr/bin /usr/sbin /bin -perm /6000 -type f 2>/dev/null | sort | head -n 30"),
    LinuxDiagAction(
      id: "users", label: "Users & Sudoers", icon: "person.badge.shield.checkmark.fill",
      cmd: "awk -F: '$3==0 || $3>=1000 {print $1\":\"$3\":\"$7}' /etc/passwd; echo '---'; getent group sudo wheel 2>/dev/null || true"),
    LinuxDiagAction(
      id: "auth", label: "Auth Logs", icon: "list.clipboard.fill",
      cmd: "(journalctl -u ssh -u sshd -n 20 --no-pager 2>/dev/null || tail -n 20 /var/log/auth.log 2>/dev/null || echo 'No auth log accessible')"),
    LinuxDiagAction(
      id: "mac", label: "AppArmor / MAC", icon: "lock.shield.fill",
      cmd: "(sudo -n aa-status 2>/dev/null | head -n 20 || getenforce 2>/dev/null || echo 'No MAC module active')"),
    LinuxDiagAction(
      id: "sysctl", label: "Sysctl Hardening", icon: "slider.horizontal.3",
      cmd: "sysctl net.ipv4.ip_forward net.ipv4.tcp_syncookies net.ipv4.conf.all.rp_filter kernel.randomize_va_space kernel.kptr_restrict 2>/dev/null || true"),
  ]
}

struct LabWorkspacePage: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  let mode: LabMode
  let initialPreset: String?

  @ViewState private var activeTab: LabTab = .presets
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

  // Export & Builder state
  @ViewState private var exportVM = ""
  @ViewState private var exportMsg: String?
  @ViewState private var builderName = "my-linux-lab"
  @ViewState private var builderTemplate = "ubuntu-24.04"
  @ViewState private var builderCPU = 2
  @ViewState private var builderRAM = 2
  @ViewState private var builderDisk = 24
  @ViewState private var builderPorts = "3000, 8080"
  @ViewState private var builderMsg: String?
  @ViewState private var builderErr = false

  // Toolkit state
  @ViewState private var toolkitVM = ""
  @ViewState private var toolkitCmd = ""
  @ViewState private var toolkitOutput = ""
  @ViewState private var toolkitLabel = ""
  @ViewState private var toolkitRunning = false
  @ViewState private var toolkitFailed = false

  private static let builderTemplates: [(id: String, label: String)] = [
    ("ubuntu-24.04", "Ubuntu 24.04 LTS"),
    ("debian-13", "Debian 13"),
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
  private var diagActions: [LinuxDiagAction] {
    mode == .cybersec ? LinuxDiagAction.cybersec : LinuxDiagAction.devops
  }
  private var defaultPresetID: String {
    if let initialPreset, !initialPreset.isEmpty { return initialPreset }
    return mode == .cybersec ? "linux-sec" : "docker-dev"
  }
  private var runningMachines: [Machine] { store.machines.filter(\.running) }
  private var needsReplace: Bool { rows.contains { $0.action == "UPDATE" } }
  private var tightMemory: Bool {
    guard hostRAM > 0 else { return false }
    let projected =
      (allocRAMGiB + rows.filter { $0.action == "CREATE" }.reduce(0) { $0 + Int64($1.ram) })
      * 1_073_741_824
    return Double(projected) / Double(hostRAM) > 0.72
  }
  private var builderNameValid: Bool {
    builderName.range(of: "^[a-z][a-z0-9-]{0,23}$", options: .regularExpression) != nil
  }
  private var parsedBuilderPorts: [Int] {
    builderPorts.split(separator: ",")
      .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
      .filter { (1...65535).contains($0) }
  }
  private var builderJSON: String {
    let portsText = parsedBuilderPorts.map(String.init).joined(separator: ", ")
    return """
      {
        "schemaVersion": 1,
        "name": "\(builderName)",
        "description": "Custom MAC-SL \(mode == .cybersec ? "CyberSec" : "Linux") lab",
        "machines": [
          {
            "name": "\(builderName)",
            "template": "\(builderTemplate)",
            "cpus": \(builderCPU),
            "ram": \(builderRAM),
            "disk": \(builderDisk),
            "ports": [\(portsText)]
          }
        ]
      }
      """
  }
  private var labShortName: String {
    if presets.contains(where: { $0.id == selectedSource }) { return selectedSource }
    return URL(fileURLWithPath: selectedSource).deletingPathExtension().lastPathComponent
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

  func exportSelected(saveToFile: Bool) {
    guard !exportVM.isEmpty else { return }
    exportMsg = nil
    Task {
      do {
        let json = try await Engine.run(["lab", "export", exportVM])
        if saveToFile {
          let panel = NSSavePanel()
          panel.nameFieldStringValue = "\(exportVM).macsl.json"
          if panel.runModal() == .OK, let url = panel.url {
            try json.write(to: url, atomically: true, encoding: .utf8)
            exportMsg = "Saved to \(url.lastPathComponent)"
          }
        } else {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(json, forType: .string)
          exportMsg = "Copied \(exportVM) lab JSON to clipboard"
        }
      } catch {
        exportMsg = error.localizedDescription
      }
    }
  }

  func saveAndPreviewBuilder() {
    guard builderNameValid else { return }
    builderMsg = nil
    builderErr = false
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".mac-sl/labs")
    let file = dir.appendingPathComponent("\(builderName).json")
    do {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try builderJSON.write(to: file, atomically: true, encoding: .utf8)
      activeTab = .presets
      Task { await loadPreview(file.path) }
    } catch {
      builderErr = true
      builderMsg = error.localizedDescription
    }
  }

  func runDiagnostic(label: String, command: String) {
    guard !toolkitVM.isEmpty, !toolkitRunning else { return }
    toolkitRunning = true
    toolkitFailed = false
    toolkitLabel = label
    toolkitOutput = ""
    Task {
      defer { toolkitRunning = false }
      do {
        let out = try await Engine.run(["run", toolkitVM, "--", "sh", "-c", command])
        toolkitOutput = out.trimmingCharacters(in: .newlines)
        if toolkitOutput.isEmpty { toolkitOutput = "(No output)" }
      } catch {
        toolkitFailed = true
        toolkitOutput = error.localizedDescription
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
              Text(mode == .cybersec ? l10n.t("cybersec_lab") : l10n.t("devops_labs"))
                .font(.system(size: 28, weight: .bold))
              Text(
                mode == .cybersec
                  ? "Isolated local Linux security, forensics, firewall & defensive lab sandboxes."
                  : "Reusable container, Kubernetes, CI/CD & Linux sysadmin labs backed by macsl.json."
              )
              .font(.system(size: 13.5))
              .foregroundStyle(Color.muted)
            }
            Spacer()
            HStack(spacing: 6) {
              Image(
                systemName: mode == .cybersec ? "lock.shield.fill" : "shippingbox.fill"
              ).foregroundStyle(Color.neon)
              Text(mode == .cybersec ? "Isolated · Local Sandbox" : "Reusable · macsl.json")
            }
            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.84))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .glass(999, 0.05)
          }

          // Host headroom telemetry
          HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
              Text("HOST RAM").font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.muted)
              Text(fmtBytes(hostRAM)).font(.subheadline.weight(.semibold)).monospacedDigit()
            }.frame(maxWidth: .infinity, alignment: .leading).padding(12).glass(11, 0.04)
            VStack(alignment: .leading, spacing: 3) {
              Text("ALLOCATED").font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.muted)
              Text("\(allocRAMGiB) GiB").font(.subheadline.weight(.semibold)).monospacedDigit()
            }.frame(maxWidth: .infinity, alignment: .leading).padding(12).glass(11, 0.04)
            VStack(alignment: .leading, spacing: 3) {
              Text("LIVE USE").font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.muted)
              Text(liveRSS > 0 ? fmtBytes(liveRSS) : "0 MB").font(.subheadline.weight(.semibold))
                .foregroundStyle(liveRSS > 0 ? Color.neon : .white).monospacedDigit()
            }.frame(maxWidth: .infinity, alignment: .leading).padding(12).glass(11, 0.04)
            VStack(alignment: .leading, spacing: 3) {
              Text("FREE DISK").font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.muted)
              Text(ByteCountFormatter.string(fromByteCount: freeDisk, countStyle: .file))
                .font(.subheadline.weight(.semibold)).monospacedDigit()
            }.frame(maxWidth: .infinity, alignment: .leading).padding(12).glass(11, 0.04)
          }

          // 3-tab switcher
          HStack(spacing: 4) {
            ForEach(LabTab.allCases, id: \.rawValue) { tab in
              let active = activeTab == tab
              Button {
                activeTab = tab
              } label: {
                Text(tab.title(for: mode))
                  .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                  .foregroundStyle(active ? Color.neon : Color.muted)
                  .frame(maxWidth: .infinity)
                  .frame(height: 32)
                  .background(
                    active ? Color.neon.opacity(0.15) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
              }
            }
          }
          .padding(4)
          .glass(11, 0.035)

          switch activeTab {
          case .presets:
            presetsTab
          case .toolkit:
            toolkitTab
          case .builder:
            builderTab
          }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 22)
        .frame(maxWidth: 980)
        .frame(maxWidth: .infinity)
      }

      Divider()

      // Sticky Footer Bar
      HStack(spacing: 12) {
        Button {
          let cmd = "source ~/.mac-sl/labs/\(labShortName)/env.sh"
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(cmd, forType: .string)
          store.notify("Copied lab env.sh command")
        } label: {
          Label("Copy env.sh", systemImage: "terminal")
        }
        .buttonStyle(QuietButton())

        Text(
          mode == .cybersec
            ? "Authorized local sandbox only · ~/.mac-sl/labs/\(labShortName)/"
            : "Selected: \(labShortName) · host Docker & Kube configs stay untouched"
        )
        .font(.system(size: 11.5, design: .monospaced))
        .foregroundStyle(Color.muted)
        .lineLimit(1)
        .truncationMode(.middle)

        Spacer()

        Button {
          applyLab()
        } label: {
          if applying {
            LoadingSpinner()
          } else {
            Label("Apply Lab", systemImage: "play.fill")
          }
        }
        .buttonStyle(MainButton())
        .disabled(applying || rows.isEmpty || (needsReplace && !allowReplace))
      }
      .padding(.horizontal, 32)
      .padding(.vertical, 14)
      .background(Color.black.opacity(0.45))
    }
    .task(id: mode.rawValue) {
      activeTab = .presets
      if exportVM.isEmpty { exportVM = store.machines.first?.id ?? "" }
      if toolkitVM.isEmpty { toolkitVM = runningMachines.first?.id ?? "" }
      builderName = mode == .cybersec ? "my-sec-lab" : "my-linux-lab"
      builderTemplate = mode == .cybersec ? "debian-13" : "ubuntu-24.04"
      toolkitLabel = ""
      toolkitOutput = ""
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
    VStack(alignment: .leading, spacing: 16) {
      if tightMemory {
        Label(
          "Memory is getting tight — consider running one lab at a time. Running VMs are never stopped automatically.",
          systemImage: "exclamationmark.triangle.fill"
        )
        .font(.caption)
        .foregroundStyle(Color.orange)
      }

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
        columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: mode == .cybersec ? 2 : 3),
        spacing: 10
      ) {
        ForEach(visiblePresets) { preset in
          let active = selectedSource == preset.id
          Button {
            Task { await loadPreview(preset.id) }
          } label: {
            VStack(alignment: .leading, spacing: 6) {
              HStack {
                Image(systemName: preset.icon)
                  .font(.system(size: 14, weight: .semibold))
                  .foregroundStyle(active ? Color.neon : .white.opacity(0.8))
                Spacer()
                Text(preset.vmCount > 1 ? "\(preset.vmCount) VMs" : "1 VM")
                  .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                  .foregroundStyle(active ? Color.neon : Color.muted)
                  .padding(.horizontal, 6).padding(.vertical, 2)
                  .background(
                    (active ? Color.neon : Color.white).opacity(0.12), in: Capsule())
              }
              Text(preset.id).font(.system(size: 14, weight: .semibold)).lineLimit(1)
              Text(preset.summary)
                .font(.caption)
                .foregroundStyle(Color.muted)
                .lineLimit(2)
              Text("\(preset.cpus) vCPU · \(preset.ram) GiB · \(preset.disk) GiB")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(active ? Color.neon.opacity(0.9) : .white.opacity(0.55))
                .lineLimit(1)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(Highlight(active: active))
          }
        }
      }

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
  }

  private var builderTab: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 8) {
        Cap("Export existing machine")
        if store.machines.isEmpty {
          Text("No machines created yet — use the builder below to create a shareable profile.")
            .font(.caption).foregroundStyle(Color.muted)
        } else {
          HStack(spacing: 10) {
            Picker("Machine", selection: $exportVM) {
              ForEach(store.machines) { m in Text("\(m.id) (\(m.distro.id))").tag(m.id) }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)
            Button("Copy JSON") { exportSelected(saveToFile: false) }
              .buttonStyle(QuietButton())
            Button("Save macsl.json…") { exportSelected(saveToFile: true) }
              .buttonStyle(QuietButton())
          }
          if let exportMsg {
            Text(exportMsg).font(.caption).foregroundStyle(Color.neon)
          }
        }
      }
      .padding(15).glass(12, 0.035)

      VStack(alignment: .leading, spacing: 10) {
        Cap("Quick custom lab builder")
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Lab / VM Name").font(.caption2).foregroundStyle(Color.muted)
            TextField("my-linux-lab", text: $builderName)
              .textFieldStyle(.plain)
              .font(.system(size: 12.5, design: .monospaced))
              .padding(.horizontal, 10).frame(height: 36).glass(9, 0.05)
          }
          VStack(alignment: .leading, spacing: 4) {
            Text("Template").font(.caption2).foregroundStyle(Color.muted)
            Picker("Template", selection: $builderTemplate) {
              ForEach(Self.builderTemplates, id: \.id) { t in
                Text(t.label).tag(t.id)
              }
            }
            .labelsHidden()
            .frame(width: 210, height: 36)
            .glass(9, 0.05)
          }
        }
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 4) {
            Text("CPU: \(builderCPU)").font(.caption2).foregroundStyle(Color.muted)
            Stepper("CPU", value: $builderCPU, in: 1...16).labelsHidden()
          }.padding(10).frame(maxWidth: .infinity, alignment: .leading).glass(9, 0.04)
          VStack(alignment: .leading, spacing: 4) {
            Text("RAM: \(builderRAM) GiB").font(.caption2).foregroundStyle(Color.muted)
            Stepper("RAM", value: $builderRAM, in: 1...32).labelsHidden()
          }.padding(10).frame(maxWidth: .infinity, alignment: .leading).glass(9, 0.04)
          VStack(alignment: .leading, spacing: 4) {
            Text("Disk: \(builderDisk) GiB").font(.caption2).foregroundStyle(Color.muted)
            Stepper("Disk", value: $builderDisk, in: 16...256, step: 8).labelsHidden()
          }.padding(10).frame(maxWidth: .infinity, alignment: .leading).glass(9, 0.04)
          VStack(alignment: .leading, spacing: 4) {
            Text("Ports").font(.caption2).foregroundStyle(Color.muted)
            TextField("3000, 8080", text: $builderPorts)
              .textFieldStyle(.plain)
              .font(.system(size: 12, design: .monospaced))
              .padding(.horizontal, 9).frame(height: 30).glass(8, 0.05)
          }.frame(width: 170)
        }
        ScrollView {
          Text(builderJSON)
            .font(.system(size: 11.5, design: .monospaced))
            .foregroundStyle(.white.opacity(0.86))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
        .frame(height: 150)
        .glass(10, 0.045)

        if let builderMsg {
          Text(builderMsg).font(.caption).foregroundStyle(builderErr ? Color.red : Color.neon)
        }
        HStack {
          if !builderNameValid {
            Text("Use lowercase letters, digits or hyphens (start with a letter).")
              .font(.caption).foregroundStyle(Color.orange)
          }
          Spacer()
          Button {
            saveAndPreviewBuilder()
          } label: {
            Label("Save & Preview Lab", systemImage: "checkmark.circle.fill")
          }
          .buttonStyle(QuietButton())
          .disabled(!builderNameValid)
        }
      }
      .padding(15).glass(12, 0.035)
    }
  }

  private var toolkitTab: some View {
    VStack(alignment: .leading, spacing: 14) {
      if runningMachines.isEmpty {
        VStack(spacing: 10) {
          Image(systemName: mode == .cybersec ? "lock.shield.fill" : "terminal.fill")
            .font(.system(size: 24)).foregroundStyle(Color.neon)
          Text("No running Linux VMs")
            .font(.headline)
          Text(
            mode == .cybersec
              ? "Start a Linux sandbox VM first to inspect listening sockets, firewall rules, SSH config, SUID binaries, and auth logs."
              : "Start a Linux machine first to inspect processes, ports, systemd services, logs, and containers."
          )
          .font(.caption).foregroundStyle(Color.muted).multilineTextAlignment(.center)
          if let first = store.machines.first {
            Button("Start \(first.id)") {
              store.launch(first.id)
            }
            .buttonStyle(MainButton())
          }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .glass(12, 0.035)
      } else {
        HStack {
          Cap("Target VM")
          Picker("Target VM", selection: $toolkitVM) {
            ForEach(runningMachines) { m in Text("\(m.id) · \(m.distro.name)").tag(m.id) }
          }
          .labelsHidden()
          .frame(width: 240)
          Spacer()
          if !toolkitLabel.isEmpty {
            Text(toolkitFailed ? "ERROR" : "OK")
              .font(.system(size: 9.5, weight: .bold, design: .monospaced))
              .foregroundStyle(toolkitFailed ? Color.red : Color.neon)
              .padding(.horizontal, 7).padding(.vertical, 3)
              .background((toolkitFailed ? Color.red : Color.neon).opacity(0.14), in: Capsule())
          }
        }

        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 4), spacing: 9
        ) {
          ForEach(diagActions) { item in
            Button {
              runDiagnostic(label: item.label, command: item.cmd)
            } label: {
              HStack(spacing: 7) {
                Image(systemName: item.icon).font(.system(size: 12.5)).foregroundStyle(Color.neon)
                Text(item.label).font(.system(size: 12, weight: .medium)).lineLimit(1)
              }
              .padding(.horizontal, 10)
              .frame(maxWidth: .infinity, alignment: .leading)
              .frame(height: 38)
              .glass(10, toolkitLabel == item.label ? 0.11 : 0.04)
            }
            .disabled(toolkitRunning)
          }
        }

        HStack(spacing: 8) {
          TextField("Run Linux command on \(toolkitVM)…", text: $toolkitCmd)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, design: .monospaced))
            .padding(.horizontal, 12).frame(height: 38).glass(10, 0.05)
            .onSubmit {
              let c = toolkitCmd.trimmingCharacters(in: .whitespacesAndNewlines)
              if !c.isEmpty { runDiagnostic(label: "Custom", command: c) }
            }
          Button("Run") {
            let c = toolkitCmd.trimmingCharacters(in: .whitespacesAndNewlines)
            if !c.isEmpty { runDiagnostic(label: "Custom", command: c) }
          }
          .buttonStyle(QuietButton())
          .disabled(
            toolkitRunning || toolkitCmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }

        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text(toolkitLabel.isEmpty ? "Output" : toolkitLabel)
              .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
              .foregroundStyle(Color.muted)
            Spacer()
            if toolkitRunning {
              ProgressView().controlSize(.small)
            } else if !toolkitOutput.isEmpty {
              Button("Copy Output") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(toolkitOutput, forType: .string)
              }
              .font(.caption.weight(.medium))
              .foregroundStyle(Color.neon)
            }
          }
          ScrollView {
            Text(
              toolkitOutput.isEmpty
                ? "Select any tool above or enter a command to inspect \(toolkitVM)."
                : toolkitOutput
            )
            .font(.system(size: 11.5, design: .monospaced))
            .foregroundStyle(toolkitFailed ? Color.red : .white.opacity(0.9))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          .frame(height: 230)
        }
        .padding(14)
        .glass(12, 0.045)
      }
    }
  }
}
