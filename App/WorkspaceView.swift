import SwiftUI

struct Actions: View {
  @ObservedObject var store: Workspace
  let vm: Machine
  var body: some View {
    if vm.running {
      if let tab = store.active, tab.machine == vm.id {
        Button("Clear scrollback", systemImage: "eraser") { tab.clearHistory() }
      }
      Button("New terminal", systemImage: "plus") { store.open(vm.id) }
      Divider()
      ForEach([MachineAction.stop, .restart]) { action in
        Button(action.rawValue, systemImage: action.icon) {
          store.dialog = Confirmation(action: action, machine: vm)
        }
        .disabled(store.busy != nil || store.refreshing)
      }
    } else {
      Button("Start Linux", systemImage: "play") { store.launch(vm.id) }.disabled(
        store.busy != nil || store.refreshing)
    }
    Button("Edit resources & options…", systemImage: "slider.horizontal.3") {
      store.editing = vm
    }.disabled(store.busy != nil || store.refreshing)
    Button("Clone machine…", systemImage: "doc.on.doc") {
      store.cloning = vm
    }.disabled(store.busy != nil || store.refreshing)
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
    Button("Delete machine…", systemImage: "trash") {
      store.dialog = Confirmation(action: .delete, machine: vm)
    }.disabled(store.busy != nil || store.refreshing)
  }
}
struct Sidebar: View {
  @ObservedObject var store: Workspace
  @ViewState private var query = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      Brand(scale: 1.16)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 10)
        .padding(.bottom, 4)
      Button {
        store.select(nil)
      } label: {
        HStack {
          Image(systemName: "plus").fontWeight(.semibold)
          Text("New machine").fontWeight(.semibold)
          Spacer()
          Text("⌘N").font(.caption).foregroundStyle(Color.muted)
        }.padding(.horizontal, 13).frame(height: 40).glass(10, 0.075)
      }.keyboardShortcut("n")
      Button {
        store.sshSheet = true
      } label: {
        HStack {
          Image(systemName: "server.rack").foregroundStyle(Color.neon)
          Text("Connect SSH").fontWeight(.medium)
          Spacer()
          Text("⇧⌘S").font(.caption).foregroundStyle(Color.muted)
        }.padding(.horizontal, 13).frame(height: 38).glass(10, 0.04)
      }.keyboardShortcut("s", modifiers: [.command, .shift]).padding(.top, -12)
      HStack {
        Cap("Machines")
        Spacer()
        if store.refreshing {
          ProgressView().controlSize(.small)
        } else {
          Button {
            Task { await store.refresh() }
          } label: {
            Image(systemName: "arrow.clockwise")
          }.disabled(store.busy != nil).help("Refresh machines").keyboardShortcut("r")
        }
      }.padding(.horizontal, 7).foregroundStyle(Color.muted)
      if store.machines.count > 4 || !query.isEmpty {
        HStack {
          Image(systemName: "magnifyingglass")
          TextField("Find machine", text: $query).textFieldStyle(.plain)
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
            Text("No machines yet").foregroundStyle(Color.muted).frame(
              maxWidth: .infinity, alignment: .leading
            ).padding(8)
          }
          ForEach(
            store.machines.filter { query.isEmpty || $0.id.localizedCaseInsensitiveContains(query) }
          ) { m in
            Button {
              store.select(m.id)
            } label: {
              HStack(spacing: 10) {
                DistroIcon(d: m.distro).scaleEffect(0.9)
                VStack(alignment: .leading, spacing: 5) {
                  Text(m.id).fontWeight(.semibold).lineLimit(1)
                  Text(m.distro.name + " " + m.distro.version).font(.caption).lineLimit(1)
                    .foregroundStyle(Color.muted)
                }
                Spacer(minLength: 2)
                Circle().fill(m.running ? Color.neon : .white.opacity(0.32)).frame(
                  width: 7, height: 7
                )
                .shadow(color: m.running ? Color.neon : .clear, radius: 4).accessibilityLabel(
                  m.status)
              }.padding(10).modifier(Highlight(active: store.selected == m.id))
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
      VStack(alignment: .leading, spacing: 16) {
        Button {
          store.benchmark = true
        } label: {
          Label("Benchmark", systemImage: "speedometer")
        }.disabled(store.busy != nil)
        Button {
          store.settings = true
        } label: {
          Label("Settings", systemImage: "gearshape")
        }
        Button {
          store.showTour = true
        } label: {
          Label("About MAC-SL", systemImage: "info.circle")
        }.disabled(store.busy != nil)
      }.padding(.horizontal, 8).padding(.bottom, 6).foregroundStyle(.white.opacity(0.8))
    }.padding(14).frame(width: 216).navigationGlass(23).padding(.leading, 12).padding(.vertical, 12)
  }
}
struct Resource: View {
  let name: String, icon: String, unit: String
  @Binding var value: Int
  let maxValue: Int, minValue: Int, step: Int
  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      Label(name, systemImage: icon).foregroundStyle(Color.muted).font(
        .system(size: 12, weight: .medium))
      HStack {
        Text("\(value) \(unit)").monospacedDigit().font(.system(size: 16, weight: .semibold))
        Spacer(minLength: 3)
        Stepper(name, value: $value, in: minValue...maxValue, step: step).labelsHidden()
      }
    }.padding(15).frame(maxWidth: .infinity, alignment: .leading).glass(14, 0.055)
  }
}
struct Setup: View {
  @ObservedObject var store: Workspace
  @ViewState private var distro = Distro.all[0]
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
  @ViewState private var edited = false
  @ViewState private var initialized = false
  @AppStorage("defaultProfile") private var preset = Profile.balanced.rawValue
  private let maxCPU = min(32, max(2, ProcessInfo.processInfo.activeProcessorCount - 1))
  private let maxRAM = min(
    64, max(2, Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) * 3 / 4))
  var valid: Bool {
    let bytes = Array(name.utf8)
    guard (1...24).contains(bytes.count), (97...122).contains(bytes[0]) else { return false }
    guard bytes.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }) else {
      return false
    }
    return !store.machines.contains { $0.id == name }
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
  func apply(_ p: Profile) {
    let minCPU = guiMode ? desktopEnv.recommended.cpu : 1
    let minRAM = guiMode ? desktopEnv.recommended.ram : 1
    let minDisk = guiMode ? desktopEnv.recommended.disk : 8
    cpu = min(maxCPU, max(minCPU, p.sizes.0))
    ram = min(maxRAM, max(minRAM, p.sizes.1))
    disk = max(minDisk, p.sizes.2)
  }
  var choices: some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10)
    {
      ForEach(Distro.families) { d in
        Button {
          if distro.name != d.name { distro = d }
          suggest()
        } label: {
          HStack(spacing: 10) {
            DistroIcon(d: d).foregroundStyle(d.name == distro.name ? Color.neon : .white)
            VStack(alignment: .leading, spacing: 4) {
              Text(d.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
              Text(d.versions.count == 1 ? d.version : "\(d.versions.count) versions").font(
                .caption
              ).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: d.name == distro.name ? "checkmark.circle.fill" : "circle")
              .foregroundStyle(
                d.name == distro.name ? Color.neon : .white.opacity(0.2))
          }.padding(.horizontal, 10).frame(height: 64).modifier(
            Highlight(active: d.name == distro.name))
        }.accessibilityAddTraits(d.name == distro.name ? .isSelected : [])
      }
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          HStack {
            Text("New machine").font(.system(size: 28, weight: .bold))
            Spacer()
            Label("ARM64", systemImage: "cpu").font(.system(size: 12, design: .monospaced))
              .foregroundStyle(Color.muted)
          }
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              Cap("Operating system")
              Spacer()
              Picker("Version", selection: $distro) {
                ForEach(distro.versions) { release in Text(release.version).tag(release) }
              }.fixedSize().disabled(distro.versions.count == 1)
            }
            choices
          }
          VStack(alignment: .leading, spacing: 10) {
            Cap("Machine name")
            TextField(
              "my-linux",
              text: Binding(
                get: { name },
                set: {
                  name = $0
                  edited = true
                })
            ).textFieldStyle(.plain).padding(.horizontal, 14).frame(height: 40).glass(10, 0.055)
            if !valid {
              Label(
                store.machines.contains { $0.id == name }
                  ? "That name is already in use."
                  : "Use 1–24 lowercase letters, digits or hyphens. Start with a letter.",
                systemImage: "exclamationmark.circle"
              ).foregroundStyle(Color.neon)
            }
          }
          VStack(spacing: 12) {
            HStack {
              Cap("Resources")
              Spacer()
              ForEach(Profile.allCases, id: \.rawValue) { p in
                let active = (cpu, ram, disk) == p.sizes
                Button {
                  apply(p)
                } label: {
                  Text(p.rawValue).font(.system(size: 12, weight: .medium)).padding(.horizontal, 10)
                    .frame(height: 28).foregroundStyle(active ? Color.neon : Color.muted)
                    .background(
                      active ? Color.neon.opacity(0.15) : Color.clear,
                      in: RoundedRectangle(cornerRadius: 8))
                }.help("\(p.sizes.0) vCPU · \(p.sizes.1) GiB RAM · \(p.sizes.2) GiB disk")
              }
            }
            HStack(spacing: 10) {
              Resource(
                name: "CPU", icon: "cpu", unit: cpu == 1 ? "core" : "cores", value: $cpu,
                maxValue: maxCPU, minValue: 1, step: 1)
              Resource(
                name: "Memory", icon: "memorychip", unit: "GiB", value: $ram, maxValue: maxRAM,
                minValue: 1, step: 1)
              Resource(
                name: "Disk limit", icon: "internaldrive", unit: "GiB", value: $disk, maxValue: 512,
                minValue: 8, step: 8)
            }
          }
          VStack(alignment: .leading, spacing: 12) {
            Cap("Environment mode")
            HStack(spacing: 12) {
              Button {
                guiMode = false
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
                    Text("CLI Only").font(.system(size: 14, weight: .semibold))
                    Text("Headless ARM64 Linux · fastest boot & lowest RAM")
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
                guiMode = true
                let rec = desktopEnv.recommended
                if cpu < min(maxCPU, rec.cpu) { cpu = min(maxCPU, rec.cpu) }
                if ram < min(maxRAM, rec.ram) { ram = min(maxRAM, rec.ram) }
                if disk < rec.disk { disk = rec.disk }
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
                    Text("GUI + CLI").font(.system(size: 14, weight: .semibold))
                    Text("Full desktop display + terminal & full-screen mode")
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
                Cap("Desktop environment")
                HStack(spacing: 10) {
                  ForEach(DesktopEnvironment.allCases) { de in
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
                Cap("Linux account (optional)")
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
            }
          }
          VStack(alignment: .leading, spacing: 12) {
            Cap("Virtualization")
            HStack(spacing: 12) {
              Toggle(isOn: $rosetta) {
                VStack(alignment: .leading, spacing: 2) {
                  Text("Rosetta x86_64").font(.system(size: 13.5, weight: .semibold))
                  Text("Run Intel Linux binaries on Apple Silicon").font(.caption)
                    .foregroundStyle(Color.muted)
                }
              }.toggleStyle(.switch).padding(13).frame(maxWidth: .infinity, alignment: .leading)
                .glass(12, 0.045)
              Toggle(isOn: $nested) {
                VStack(alignment: .leading, spacing: 2) {
                  Text("Nested virtualization").font(.system(size: 13.5, weight: .semibold))
                  Text("Enable KVM inside Linux (M3 or newer)").font(.caption)
                    .foregroundStyle(Color.muted)
                }
              }.toggleStyle(.switch).padding(13).frame(maxWidth: .infinity, alignment: .leading)
                .glass(12, 0.045)
            }
          }
        }.padding(.horizontal, 32).padding(.vertical, 24).frame(maxWidth: 1000).frame(
          maxWidth: .infinity)
      }
      Divider()
      HStack {
        Label("\(distro.name) \(distro.version)  ·  \(name)", systemImage: "arrow.down.circle")
          .lineLimit(1).truncationMode(.middle).font(
            .system(size: 12)
          ).foregroundStyle(Color.muted)
        Spacer()
        Button {
          store.launch(
            name,
            create: [
              distro.id, String(cpu), String(ram), String(disk),
              rosetta ? "1" : "0", nested ? "1" : "0", "none",
              "default", "0", "auto", guiMode ? "1" : "0", desktopEnv.rawValue,
            ],
            desktopEnv: guiMode ? desktopEnv : nil,
            guiUser: guiMode ? guiUser : "",
            guiPass: guiMode ? guiPass : "")
        } label: {
          Label("Start Linux", systemImage: "play.fill")
        }.buttonStyle(MainButton()).disabled(!valid || store.busy != nil || store.refreshing)
          .keyboardShortcut(.defaultAction)
      }.padding(.horizontal, 32).padding(.vertical, 17)
    }.onAppear {
      if !initialized {
        apply(Profile(rawValue: preset) ?? .balanced)
        initialized = true
      }
      suggest()
    }.onChange(of: store.machines.count) { _, _ in suggest() }.onChange(of: preset) { _, value in
      apply(Profile(rawValue: value) ?? .balanced)
    }
  }
}
struct Overview: View {
  @ObservedObject var store: Workspace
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
          Cap("Machine overview")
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
              Circle().fill(vm.running ? Color.neon : .white.opacity(0.5)).frame(
                width: 7, height: 7)
              Text(vm.status).font(.system(size: 12, weight: .medium)).foregroundStyle(
                vm.running ? Color.neon : Color.muted)
            }
            Text(vm.id).font(.system(size: 36, weight: .bold)).lineLimit(1).minimumScaleFactor(0.55)
            Text(
              vm.distro.name + " " + vm.distro.version
                + (vm.gui ? "  ·  \(vm.desktopEnv.label)  ·  ARM64" : "  ·  ARM64")
            ).foregroundStyle(Color.muted)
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
                  vm.running ? (vm.gui ? "Open desktop" : "Open terminal") : "Start Linux",
                  systemImage: vm.running
                    ? (vm.gui ? "macwindow" : "apple.terminal.fill") : "play.fill")
              }.buttonStyle(MainButton()).disabled(
                store.refreshing || store.busy?.name == vm.id || (!vm.running && store.busy != nil)
              )
              if vm.running && vm.gui {
                Button {
                  store.viewMode[vm.id] = false
                  store.open(vm.id)
                } label: {
                  Label("Terminal", systemImage: "apple.terminal.fill")
                }.buttonStyle(QuietButton())
              }
            }.padding(.top, 9)
          }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 26)
          MachineArt(distro: vm.distro, running: vm.running).frame(maxWidth: 410).frame(height: 222)
        }.frame(minHeight: 232).background(
          LinearGradient(
            colors: [Color.white.opacity(0.055), Color.neon.opacity(0.04)], startPoint: .leading,
            endPoint: .trailing), in: RoundedRectangle(cornerRadius: 18)
        ).glass(18, 0.012).clipShape(RoundedRectangle(cornerRadius: 18))
        HStack {
          Cap("Allocated resources & options")
          Spacer()
          Button {
            store.editing = vm
          } label: {
            Label("Edit resources", systemImage: "slider.horizontal.3")
          }.buttonStyle(QuietButton()).disabled(store.busy != nil || store.refreshing)
        }
        HStack(spacing: 0) {
          metric("CPU", "cpu", "\(vm.cpu) vCPU")
          Divider().frame(height: 40)
          metric("Memory", "memorychip", "\(vm.ram) GiB")
          Divider().frame(height: 40)
          metric("Disk limit", "internaldrive", "\(vm.disk) GiB")
        }.glass(14, 0.042)
        HStack(spacing: 10) {
          if vm.gui {
            Label("GUI + CLI · \(vm.desktopEnv.label)", systemImage: "macwindow")
              .foregroundStyle(Color.neon)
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
        HStack {
          if vm.running {
            Button {
              store.dialog = Confirmation(action: .stop, machine: vm)
            } label: {
              Label("Save & Stop", systemImage: "stop.fill")
            }
            Button {
              store.dialog = Confirmation(action: .restart, machine: vm)
            } label: {
              Label("Restart", systemImage: "arrow.clockwise")
            }
          } else {
            Button {
              store.cloning = vm
            } label: {
              Label("Clone", systemImage: "doc.on.doc")
            }
          }
          Spacer()
          Button {
            store.dialog = Confirmation(action: .reset, machine: vm)
          } label: {
            Label("Reset…", systemImage: "arrow.counterclockwise")
          }
          Button {
            store.dialog = Confirmation(action: .delete, machine: vm)
          } label: {
            Label("Delete…", systemImage: "trash")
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
struct MachineView: View {
  @ObservedObject var store: Workspace
  @Environment(\.openWindow) private var openWindow
  let vm: Machine
  @AppStorage("showStatus") private var status = true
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
      if store.desktopFullScreen && showingDesktop {
        LinuxDisplayPane(vm: vm, store: store)
          .ignoresSafeArea()
      } else {
        VStack(spacing: 14) {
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
          if showingDesktop {
            LinuxDisplayPane(vm: vm, store: store).id("gui-\(vm.id)")
          } else {
            TerminalPane(session: tab).id(tab.id)
          }
          if status {
            HStack {
              Label(
                showingDesktop ? "\(vm.desktopEnv.label) · GUI + CLI · ARM64" : "ARM64",
                systemImage: "cpu"
              )
                .foregroundStyle(Color.neon)
              Spacer()
              Text("\(vm.cpu) vCPU   /   \(vm.ram) GiB RAM   /   \(vm.disk) GiB disk")
            }.font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.muted)
          }
        }.padding(.horizontal, 20).padding(.bottom, 17).padding(.top, 8)
      }
    } else {
      Overview(store: store, vm: vm)
    }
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
                    "\(tab.remote?.label ?? tab.machine) · \(tab.index)",
                    systemImage: tab.remote == nil ? "apple.terminal.fill" : "server.rack"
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
        Button("Connect SSH…") { store.sshSheet = true }
        Button("New environment") { store.select(nil) }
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
            if let tab = store.active, let destination = tab.remote {
              RemoteShell(destination: destination, tab: tab, store: store).id(tab.id)
            } else if let vm = store.focused {
              MachineView(store: store, vm: vm).id(vm.id).transition(change)
            } else {
              Setup(store: store).transition(change)
            }
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.disabled(store.busy != nil && !store.minimized)
          .animation(motion, value: store.selected)
          .animation(motion, value: store.tabs.count)
      }
      if let job = store.busy, !store.minimized {
        Color.black.opacity(0.76).ignoresSafeArea()
        ActivityPanel(job: job) { store.minimized = true }.id(job.id).transition(change)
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
    .sheet(item: $store.editing) { vm in EditMachinePanel(store: store, vm: vm) }
    .sheet(item: $store.cloning) { vm in CloneMachinePanel(store: store, vm: vm) }
    .sheet(isPresented: $store.benchmark) { BenchmarkPanel() }
    .sheet(isPresented: $store.sshSheet) { SSHSheet(store: store) }
    .sheet(isPresented: $store.settings) { Preferences() }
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
        if store.busy == nil && !store.refreshing {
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
          Button("Settings…") { store.settings = true }.keyboardShortcut(",").disabled(
            store.dialog != nil || store.busy != nil || store.sshSheet || store.benchmark)
        }
        CommandMenu("Tabs") {
          ForEach(1...9, id: \.self) { n in
            Button("Select tab \(n)") {
              if store.tabs.count >= n { store.focus(store.tabs[n - 1]) }
            }.keyboardShortcut(KeyEquivalent(Character(String(n))), modifiers: .command)
              .disabled(
                store.tabs.count < n || store.showTour || store.dialog != nil || store.benchmark
                  || store.settings || store.sshSheet || (store.busy != nil && !store.minimized))
          }
        }
        CommandGroup(after: .newItem) {
          Button("New terminal tab") {
            if let dest = store.active?.remote {
              store.connect(dest)
            } else if let vm = store.focused {
              store.open(vm.id)
            }
          }
          .keyboardShortcut("t").disabled(
            (store.active?.remote == nil && store.focused?.running != true)
              || store.busy?.name == store.selected || store.showTour || store.sshSheet
              || store.benchmark || store.settings
              || store.dialog != nil)
          Button("Close shell") { if let t = store.active { store.close(t) } }.keyboardShortcut(
            "w", modifiers: [.command, .shift]
          ).disabled(
            store.active == nil || store.dialog != nil || store.sshSheet || store.showTour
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
