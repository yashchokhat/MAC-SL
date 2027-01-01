import AppKit
import SwiftUI

struct Distro: Identifiable, Hashable {
  static let families: [Distro] = {
    var names = Set<String>()
    return all.filter { names.insert($0.name).inserted }
  }()
  private static let versionsByFamily: [String: [Distro]] = Dictionary(
    grouping: all, by: \.name
  ).mapValues { items in
    items.sorted { $0.version.localizedStandardCompare($1.version) == .orderedDescending }
  }
  var versions: [Distro] { Self.versionsByFamily[name] ?? [self] }
  private static let xfceOnlyFamilies: Set<String> = [
    "Alpine", "Docker", "Podman", "K3s", "Kubernetes", "BuildKit", "Apptainer",
    "faasd", "Linuxbrew", "Gentoo",
  ]
  /// All Linux distributions in MAC-SL expose GUI + CLI support.
  var supportsGUI: Bool { true }
  /// Desktop environments supported by this OS family's package manager.
  var supportedDesktops: [DesktopEnvironment] {
    if Self.xfceOnlyFamilies.contains(name) { return [.xfce] }
    return DesktopEnvironment.allCases
  }
  let id: String, name: String, version: String, mark: String
  init(_ id: String, _ name: String, _ version: String, _ mark: String) {
    self.id = id
    self.name = name
    self.version = version
    self.mark = mark
  }
  static let all = [
    Distro("ubuntu-24.04", "Ubuntu", "24.04 LTS", "ubuntu"),
    Distro("debian-13", "Debian", "13 · Trixie", "debian"),
    Distro("fedora-45", "Fedora", "45 · Cloud", "f"),
    Distro("alpine-3.25", "Alpine", "3.25 · Minimal", "mountain.2.fill"),
    Distro("archlinux", "Arch Linux", "Rolling", "arch"),
    Distro("rocky-9", "Rocky Linux", "9", "rocky"),
    Distro("almalinux-9", "AlmaLinux", "9", "seal.fill"),
    Distro("opensuse-leap-16", "openSUSE", "Leap 16", "lizard.fill"),
    Distro("centos-stream-10", "CentOS", "Stream 10", "squareshape.split.2x2"),
    Distro("oraclelinux-9", "Oracle Linux", "9", "circle.circle"),
    Distro("docker", "Docker", "Rootless Engine", "docker"),
    Distro("k3s", "K3s", "Lightweight K8s", "k3s"),
    Distro("ubuntu-26.04", "Ubuntu", "26.04 LTS", "ubuntu"),
    Distro("ubuntu-26.10", "Ubuntu", "26.10", "ubuntu"),
    Distro("ubuntu-25.10", "Ubuntu", "25.10", "ubuntu"),
    Distro("ubuntu-22.04", "Ubuntu", "22.04 LTS", "ubuntu"),
    Distro("debian-12", "Debian", "12 · Bookworm", "debian"),
    Distro("debian-11", "Debian", "11 · Bullseye", "debian"),
    Distro("experimental/debian-sid", "Debian", "Sid · Unstable", "debian"),
    Distro("fedora-44", "Fedora", "44 · Cloud", "f"),
    Distro("fedora-43", "Fedora", "43 · Cloud", "f"),
    Distro("experimental/fedora-rawhide", "Fedora", "Rawhide · Preview", "f"),
    Distro("alpine-3.24", "Alpine", "3.24 · Minimal", "mountain.2.fill"),
    Distro("rocky-10", "Rocky Linux", "10", "rocky"),
    Distro("rocky-8", "Rocky Linux", "8", "rocky"),
    Distro("almalinux-10", "AlmaLinux", "10", "seal.fill"),
    Distro("almalinux-8", "AlmaLinux", "8", "seal.fill"),
    Distro("oraclelinux-10", "Oracle Linux", "10", "circle.circle"),
    Distro("oraclelinux-8", "Oracle Linux", "8", "circle.circle"),
    Distro("centos-stream-9", "CentOS", "Stream 9", "squareshape.split.2x2"),
    Distro("opensuse-leap-15", "openSUSE", "Leap 15", "lizard.fill"),
    Distro("experimental/opensuse-tumbleweed", "openSUSE", "Tumbleweed · Preview", "lizard.fill"),
    Distro("docker-rootful", "Docker", "Rootful Engine", "docker"),
    Distro("podman", "Podman", "Rootless Engine", "cube.box.fill"),
    Distro("k8s", "Kubernetes", "Full Cluster", "point.3.connected.trianglepath.dotted"),
    Distro("experimental/gentoo", "Gentoo", "Rolling · Source", "g.circle.fill"),
    Distro("podman-rootful", "Podman", "Rootful Engine", "cube.box.fill"),
    Distro("k0s", "Kubernetes", "k0s · Zero-Friction", "point.3.connected.trianglepath.dotted"),
    Distro("experimental/rke2", "Kubernetes", "RKE2 · Preview", "point.3.connected.trianglepath.dotted"),
    Distro("ubuntu-25.04", "Ubuntu", "25.04", "ubuntu"),
    Distro("ubuntu-24.10", "Ubuntu", "24.10", "ubuntu"),
    Distro("ubuntu-20.04", "Ubuntu", "20.04 LTS", "ubuntu"),
    Distro("experimental/ubuntu-27.04", "Ubuntu", "27.04 · Preview", "ubuntu"),
    Distro("fedora-42", "Fedora", "42 · Cloud", "f"),
    Distro("fedora-41", "Fedora", "41 · Cloud", "f"),
    Distro("alpine-3.23", "Alpine", "3.23 · Minimal", "mountain.2.fill"),
    Distro("alpine-3.22", "Alpine", "3.22 · Minimal", "mountain.2.fill"),
    Distro("alpine-3.21", "Alpine", "3.21 · Minimal", "mountain.2.fill"),
    Distro("experimental/almalinux-kitten-10", "AlmaLinux", "Kitten 10 · Preview", "seal.fill"),
    Distro("buildkit", "BuildKit", "Container Builder", "hammer.fill"),
    Distro("apptainer", "Apptainer", "Rootless HPC", "atom"),
    Distro("apptainer-rootful", "Apptainer", "Rootful HPC", "atom"),
    Distro("faasd", "faasd", "Serverless Linux", "bolt.fill"),
    Distro("homebrew-linux", "Linuxbrew", "Homebrew on Linux", "mug.fill"),
    Distro("experimental/u7s", "Kubernetes", "Usernetes · Rootless", "point.3.connected.trianglepath.dotted"),
  ]
}
enum GuestShell: String, CaseIterable, Hashable {
  case `default` = "default"
  case bash = "/bin/bash"
  case zsh = "/bin/zsh"
  case sh = "/bin/sh"
  var label: String {
    switch self {
    case .default: "Default"
    case .bash: "bash"
    case .zsh: "zsh"
    case .sh: "sh"
    }
  }
}
enum MountMode: String, CaseIterable, Hashable {
  case none = "none"
  case readOnly = "ro"
  case readWrite = "rw"
  var label: String {
    switch self {
    case .none: "Off"
    case .readOnly: "Read-only"
    case .readWrite: "Read & Write"
    }
  }
}

enum DesktopEnvironment: String, CaseIterable, Identifiable, Hashable {
  case xfce = "xfce"
  case gnome = "gnome"
  case kde = "kde"
  var id: String { rawValue }
  var label: String {
    switch self {
    case .xfce: "XFCE4"
    case .gnome: "Ubuntu / GNOME"
    case .kde: "KDE Plasma"
    }
  }
  var subtitle: String {
    switch self {
    case .xfce: "Fast & lightweight · lowest RAM"
    case .gnome: "Full Ubuntu-style desktop"
    case .kde: "Modern, customizable Plasma"
    }
  }
  var recommended: (cpu: Int, ram: Int, disk: Int) {
    switch self {
    case .xfce: (2, 4, 32)
    case .gnome, .kde: (4, 6, 48)
    }
  }
}

enum MachineState: String {
  case starting = "Starting"
  case ready = "Ready"
  case stopping = "Stopping"
  case stopped = "Stopped"
  case failed = "Failed"

  static func parse(_ raw: String) -> MachineState {
    switch raw {
    case "Ready", "Running": .ready
    case "Starting": .starting
    case "Stopping": .stopping
    case "Failed": .failed
    default: .stopped
    }
  }
}

enum MachineBackend: String {
  case lima
  case vz
}

struct Machine: Identifiable {
  let id: String, status: String, state: MachineState, distro: Distro, cpu: Int, ram: Int, disk: Int
  let rosetta: Bool, nested: Bool, mount: MountMode
  let shell: GuestShell, sshPort: Int, dns: String
  let gui: Bool, guiPort: Int, desktopEnv: DesktopEnvironment
  let privateNetwork: Bool
  let backend: MachineBackend
  var diagnostic: String?
  var running: Bool { state == .ready }
  init?(_ row: Substring) {
    let fields = row.split(separator: "\t").map(String.init)
    guard fields.count >= 6, let d = Distro.all.first(where: { $0.id == fields[2] }),
      let c = Int(fields[3]), let r = Int(fields[4]), let s = Int(fields[5])
    else { return nil }
    let parsedState = MachineState.parse(fields[1])
    let ros = fields.count > 6 ? fields[6] == "1" : false
    let nest = fields.count > 7 ? fields[7] == "1" : false
    let mnt = fields.count > 8 ? (MountMode(rawValue: fields[8]) ?? .none) : .none
    let sh = fields.count > 9 ? (GuestShell(rawValue: fields[9]) ?? .default) : .default
    let port = fields.count > 10 ? (Int(fields[10]) ?? 0) : 0
    let dnsVal = fields.count > 11 ? fields[11] : "auto"
    let guiFlag = fields.count > 12 ? fields[12] == "1" : false
    let gPort = fields.count > 13 ? (Int(fields[13]) ?? 0) : 0
    let de = fields.count > 14 ? (DesktopEnvironment(rawValue: fields[14]) ?? .xfce) : .xfce
    let priv = fields.count > 15 ? fields[15] == "private" : false
    let backendVal = fields.count > 16 ? (MachineBackend(rawValue: fields[16]) ?? .lima) : .lima
    (
      id, status, state, distro, cpu, ram, disk, rosetta, nested, mount, shell, sshPort, dns, gui,
      guiPort, desktopEnv, privateNetwork, backend, diagnostic
    ) = (
      fields[0], parsedState.rawValue, parsedState, d, c, r, s, ros, nest, mnt, sh, port, dnsVal,
      guiFlag, gPort, de, priv, backendVal, nil
    )
  }
}

enum Engine {
  static let url = Bundle.main.resourceURL!.appendingPathComponent("runtime/bin/msl")
  static func run(
    _ args: [String], env: [String: String] = [:],
    onLine: (@MainActor @Sendable (String) -> Void)? = nil
  ) async throws -> String {
    let task = Process()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
          do {
            let pipe = Pipe()
            task.executableURL = url
            task.arguments = args
            var mergedEnv = ProcessInfo.processInfo.environment
            if mergedEnv["MACSL_BACKEND"] == nil && env["MACSL_BACKEND"] == nil {
              mergedEnv["MACSL_BACKEND"] = UserDefaults.standard.string(forKey: "vmEngine") ?? "vz"
            }
            if !env.isEmpty {
              mergedEnv = mergedEnv.merging(env) { _, new in new }
            }
            task.environment = mergedEnv
            task.standardOutput = pipe
            task.standardError = pipe
            task.standardInput = FileHandle.nullDevice
            try task.run()
            try? pipe.fileHandleForWriting.close()
            var log = ""
            var pending = Data()
            while true {
              if Task.isCancelled {
                if task.isRunning { task.terminate() }
                continuation.resume(throwing: CancellationError())
                return
              }
              let part = pipe.fileHandleForReading.availableData
              if part.isEmpty { break }
              log += String(decoding: part, as: UTF8.self)
              if let onLine {
                pending.append(part)
                while let split = pending.firstIndex(where: { $0 == 10 || $0 == 13 }) {
                  let line = String(decoding: pending[..<split], as: UTF8.self)
                  pending.removeSubrange(...split)
                  if !line.isEmpty {
                    let captured = line
                    Task { @MainActor in onLine(captured) }
                  }
                }
                if log.count > 32000 { log = String(log.suffix(16000)) }
              }
            }
            if let onLine, !pending.isEmpty {
              let captured = String(decoding: pending, as: UTF8.self)
              Task { @MainActor in onLine(captured) }
            }
            task.waitUntilExit()
            guard task.terminationStatus == 0 else {
              let last = log.split(separator: "\n").suffix(4).joined(separator: "\n")
              continuation.resume(
                throwing: NSError(
                  domain: "MAC-SL", code: Int(task.terminationStatus),
                  userInfo: [
                    NSLocalizedDescriptionKey: last.isEmpty
                      ? "The Linux runtime exited unexpectedly." : String(last.suffix(1200))
                  ]))
              return
            }
            continuation.resume(returning: log)
          } catch {
            continuation.resume(throwing: error)
          }
        }
      }
    } onCancel: {
      if task.isRunning {
        task.terminate()
      }
    }
  }
}

enum WorkspacePage: Hashable {
  case newMachine
  case ssh
  case devopsLabs(String?)
  case cyberSecLabs(String?)
  case aiLab
  case settings
  case benchmark
}

@MainActor final class Workspace: ObservableObject {
  @Published var machines = [Machine]()
  @Published var selected: String?
  @Published var tabs = [Session]()
  @Published var current: UUID?
  @Published var busy: Activity?
  @Published var minimized = false
  @Published var desktopFullScreen = false
  @Published var detachedVMs = Set<String>()
  @Published var viewMode = [String: Bool]()
  @Published var dialog: Confirmation?
  @Published var editing: Machine?
  @Published var cloning: Machine?
  @Published var sshPreview: Machine?
  @Published var defaultMachine: String?
  @Published var page: WorkspacePage = .newMachine
  @Published var settings = false
  @Published var benchmark = false
  @Published var notice: String?
  @Published var refreshing = false
  @Published var labToolsSettingUp = false
  @Published var labToolsStatus: String?
  @Published var labToolsError: String?
  @Published var labToolsStartedAt: Date?
  @Published var labToolsProgress: Double = 0
  @Published var labToolsStep: Int = 0
  @Published var labToolsETA: String?
  @Published var labToolsLogs = [String]()
  private var labToolsTask: Task<Void, Never>?
  private var desktopTunnels = [String: DesktopTunnel]()
  func desktopTunnel(for vmID: String) -> DesktopTunnel {
    if let existing = desktopTunnels[vmID] { return existing }
    let created = DesktopTunnel()
    desktopTunnels[vmID] = created
    return created
  }
  private var noticeTask: Task<Void, Never>?
  private var activeJobTask: Task<Void, Never>?
  func cancelActivity() {
    guard let job = busy else { return }
    activeJobTask?.cancel()
    activeJobTask = nil
    let name = job.name
    busy = nil
    minimized = false
    Task {
      await refresh()
      notify("Cancelled \(name)")
    }
  }
  func notify(_ message: String) {
    noticeTask?.cancel()
    notice = message
    noticeTask = Task {
      try? await Task.sleep(nanoseconds: 3_000_000_000)
      if !Task.isCancelled { notice = nil }
    }
  }
  @Published var error: String?
  @Published var showTour = !UserDefaults.standard.bool(forKey: "tour4Finished")
  var focused: Machine? { machines.first { $0.id == selected } }
  var active: Session? { tabs.first { $0.id == current && $0.machine == selected } }
  private var loaded = false
  private var counter = 0
  func finishTour() {
    UserDefaults.standard.set(true, forKey: "tour4Finished")
    showTour = false
  }
  func refresh() async {
    refreshing = true
    defer { refreshing = false }
    do {
      let list = try await Engine.run(["list"])
      var parsed = list.split(separator: "\n").compactMap(Machine.init)
      for i in parsed.indices where parsed[i].state == .failed {
        if let stOut = try? await Engine.run(["status", parsed[i].id]) {
          let parts = stOut.trimmingCharacters(in: .whitespacesAndNewlines).split(
            separator: "\t", maxSplits: 1)
          if parts.count == 2 {
            parsed[i].diagnostic = String(parts[1])
          }
        }
      }
      machines = parsed
      if let def = try? await Engine.run(["default"]) {
        let trimmed = def.trimmingCharacters(in: .whitespacesAndNewlines)
        defaultMachine = trimmed.isEmpty ? nil : trimmed
      } else {
        defaultMachine = nil
      }
      let live = Set(machines.filter(\.running).map(\.id))
      for tab in tabs.filter({
        $0.remote == nil && $0.tool == nil && $0.localTitle == nil && !live.contains($0.machine)
      }) {
        close(tab)
      }
      if loaded, active?.remote == nil, active?.tool == nil, active?.localTitle == nil,
        let selected, !machines.contains(where: { $0.id == selected })
      {
        select(machines.first?.id)
      }
      if !loaded {
        loaded = true
        guard active?.remote == nil, active?.tool == nil, active?.localTitle == nil else { return }
        select(
          UserDefaults.standard.string(forKey: "lastMachine").flatMap { key in
            machines.first { $0.id == key }?.id
          } ?? machines.first?.id)
      }
    } catch { self.error = error.localizedDescription }
  }
  func setDefault(_ name: String) {
    Task {
      do {
        _ = try await Engine.run(["default", name])
        defaultMachine = name
        notify("\(name) set as default VM")
      } catch {
        self.error = error.localizedDescription
      }
    }
  }
  var toolEnvMachine: Machine? {
    machines.first { $0.running && $0.id == "macsl-tools" }
      ?? machines.first { $0.running && $0.distro.id.hasPrefix("docker") }
      ?? machines.first { $0.id == "macsl-tools" }
  }
  var labToolsReady: Bool { toolEnvMachine?.running == true }
  var labToolsInstalled: Bool {
    if toolEnvMachine != nil { return true }
    let home = FileManager.default.homeDirectoryForCurrentUser
    let limaYaml = home.appendingPathComponent(".mac-sl/vms/macsl-tools/lima.yaml").path
    let vzCfg = home.appendingPathComponent(".mac-sl/vz/macsl-tools/config.json").path
    return FileManager.default.fileExists(atPath: limaYaml)
      || FileManager.default.fileExists(atPath: vzCfg)
  }
  func cancelLabTools() {
    if busy?.name == "macsl-tools" || busy?.name == toolEnvMachine?.id {
      cancelActivity()
    }
    labToolsTask?.cancel()
    labToolsTask = nil
    labToolsSettingUp = false
    labToolsStatus = nil
    labToolsStartedAt = nil
    labToolsProgress = 0
    labToolsStep = 0
    labToolsETA = nil
  }
  func enableLabTools() {
    guard busy == nil, !refreshing else { return }
    labToolsError = nil
    let target = toolEnvMachine?.id ?? "macsl-tools"
    if labToolsReady {
      notify("Lab tools environment is ready")
      return
    }
    if !labToolsInstalled && target == "macsl-tools" {
      perform(
        "macsl-tools",
        create: ["docker", "2", "2", "24"],
        stayOnPage: true)
    } else {
      perform(target, stayOnPage: true)
    }
  }
  func launchTool(_ tool: LabTool) {
    counter += 1
    let key = "tool:\(tool.id)"
    let targetVM = toolEnvMachine?.id ?? "macsl-tools"
    let tab = Session(
      machine: key,
      index: counter,
      tool: tool,
      customCommand: tool.interactiveScript(mslPath: Engine.url.path, vmName: targetVM))
    tabs.append(tab)
    selected = key
    current = tab.id
    tab.connect()
    Task {
      try? await Task.sleep(nanoseconds: 4_000_000_000)
      await refresh()
    }
  }
  func runInTerminal(_ vmID: String, command: String) {
    viewMode[vmID] = false
    open(vmID)
    Task { @MainActor in
      try? await Task.sleep(nanoseconds: 450_000_000)
      if let tab = tabs.first(where: { $0.id == current && $0.machine == vmID }) {
        tab.send(command + "\n")
      }
    }
  }
  func openPage(_ target: WorkspacePage) {
    if busy != nil && !minimized { minimized = true }
    selected = nil
    current = nil
    editing = nil
    cloning = nil
    sshPreview = nil
    page = target
  }
  func select(_ name: String?) {
    if busy != nil && !minimized { minimized = true }
    editing = nil
    cloning = nil
    sshPreview = nil
    if selected != name {
      selected = name
      if let name {
        UserDefaults.standard.set(name, forKey: "lastMachine")
      } else {
        page = .newMachine
      }
    } else if name == nil {
      page = .newMachine
    }
    current = tabs.first { $0.machine == name }?.id
  }
  private func track(_ args: [String], env: [String: String] = [:]) async throws {
    let id = busy?.id
    _ = try await Engine.run(args, env: env) { [weak self] line in
      if self?.busy?.id == id { self?.busy?.received(line) }
    }
  }
  private func observeDownload(_ name: String) async {
    guard let job = busy, job.stages.contains(.image) else { return }
    func watching() -> Bool {
      guard let busy, busy.id == job.id else { return false }
      return [.configure, .image, .boot].contains(busy.phase)
    }
    var prior: (Download, Date)?
    var probe: Task<Void, Never>?
    defer { probe?.cancel() }
    while !Task.isCancelled, watching() {
      let sample = await Download.sample(name, since: job.began)
      guard !Task.isCancelled, watching() else { return }
      if var sample {
        busy?.advance(.image)
        let now = Date()
        if let (old, date) = prior, old.source == sample.source, now > date,
          sample.bytes >= old.bytes
        {
          let rate = Double(max(0, sample.bytes - old.bytes)) / now.timeIntervalSince(date)
          sample.rate = rate == 0 ? nil : 0.35 * rate + 0.65 * (old.rate ?? rate)
          sample.total = busy?.download?.total
        } else {
          probe?.cancel()
          let source = sample.source
          probe = Task {
            let total = await Download.contentLength(source)
            guard !Task.isCancelled, busy?.download?.source == source else { return }
            busy?.download?.total = total
          }
        }
        prior = (sample, now)
        busy?.download = sample
      } else {
        busy?.download = nil
        prior = nil
      }
      try? await Task.sleep(nanoseconds: 750_000_000)
    }
  }
  func launch(
    _ name: String, create: [String]? = nil, createEnv: [String: String] = [:],
    desktopEnv: DesktopEnvironment? = nil,
    guiUser: String = "", guiPass: String = "",
    llmProvider: String? = nil, llmModel: String = ""
  ) {
    perform(
      name, create: create, createEnv: createEnv, desktopEnv: desktopEnv, guiUser: guiUser,
      guiPass: guiPass, llmProvider: llmProvider, llmModel: llmModel)
  }
  func stop(_ name: String) { perform(name, action: .stop) }
  func confirm(_ request: Confirmation, typed: String) {
    guard dialog?.id == request.id, request.accepts(typed), busy == nil else { return }
    dialog = nil
    perform(request.machine.id, action: request.action, typed: typed)
  }
  func update(
    _ machine: Machine, cpu: Int, ram: Int, disk: Int, rosetta: Bool, nested: Bool,
    mount: MountMode, shell: GuestShell = .default, sshPort: Int = 0, dns: String = "auto"
  ) {
    guard busy == nil, !refreshing else { return }
    editing = nil
    var stages = [Activity.Phase]()
    if machine.running { stages.append(.stop) }
    stages += [.edit, .refresh]
    minimized = false
    notice = nil
    busy = Activity(name: machine.id, title: "Update machine", stages: stages)
    Task {
      defer {
        busy = nil
        minimized = false
      }
      do {
        if stages.contains(.stop) {
          busy?.advance(.stop)
          try await track(["stop", machine.id])
          for tab in tabs.filter({ $0.machine == machine.id }) { close(tab) }
        }
        busy?.advance(.edit)
        let cleanDNS = dns.trimmingCharacters(in: .whitespacesAndNewlines)
        try await track([
          "edit", machine.id, String(cpu), String(ram), String(disk),
          rosetta ? "1" : "0", nested ? "1" : "0", mount.rawValue,
          shell.rawValue, String(sshPort), cleanDNS.isEmpty ? "auto" : cleanDNS,
          machine.gui ? "1" : "0", machine.desktopEnv.rawValue,
        ])
        busy?.advance(.refresh)
        await refresh()
        notify("\(machine.id) settings updated")
      } catch {
        let message = error.localizedDescription
        await refresh()
        self.error = message
      }
    }
  }
  func clone(_ machine: Machine, to newName: String) {
    guard busy == nil, !refreshing else { return }
    cloning = nil
    var stages = [Activity.Phase]()
    if machine.running { stages.append(.stop) }
    stages += [.clone, .refresh]
    minimized = false
    notice = nil
    busy = Activity(name: newName, title: "Clone machine", stages: stages)
    Task {
      defer {
        busy = nil
        minimized = false
      }
      do {
        if stages.contains(.stop) {
          busy?.advance(.stop)
          try await track(["stop", machine.id])
          for tab in tabs.filter({ $0.machine == machine.id }) { close(tab) }
        }
        busy?.advance(.clone)
        try await track(["clone", machine.id, newName])
        busy?.advance(.refresh)
        await refresh()
        if machines.contains(where: { $0.id == newName }) { select(newName) }
        notify("\(newName) cloned from \(machine.id)")
      } catch {
        let message = error.localizedDescription
        await refresh()
        self.error = message
      }
    }
  }
  private func perform(
    _ name: String, create: [String]? = nil, createEnv: [String: String] = [:],
    action: MachineAction? = nil, typed: String = "",
    desktopEnv: DesktopEnvironment? = nil, guiUser: String = "", guiPass: String = "",
    llmProvider: String? = nil, llmModel: String = "",
    stayOnPage: Bool = false
  ) {
    guard busy == nil, !refreshing else { return }
    let machine = machines.first { $0.id == name }
    if action != nil && machine == nil { return }
    var stages = [Activity.Phase]()
    if create != nil { stages.append(.configure) }
    if action != nil && machine?.running == true { stages.append(.stop) }
    if action == .delete { stages.append(.delete) }
    if action == .reset { stages.append(.reset) }
    let isGUI =
      (create.flatMap { $0.count > 10 ? $0[10] == "1" : nil } ?? false) || (machine?.gui == true)
    let chosenDE = desktopEnv ?? machine?.desktopEnv ?? .xfce
    if action == nil || action == .restart {
      let home = FileManager.default.homeDirectoryForCurrentUser
      let limaDisk = home.appendingPathComponent(".mac-sl/vms/\(name)/disk").path
      let vzDisk = home.appendingPathComponent(".mac-sl/vz/\(name)/disk.raw").path
      if create != nil
        || (!FileManager.default.fileExists(atPath: limaDisk)
          && !FileManager.default.fileExists(atPath: vzDisk))
      {
        stages.append(.image)
      }
      stages += [.boot, .shell]
      if isGUI { stages.append(.desktop) }
      if llmProvider != nil { stages.append(.llm) }
    }
    stages.append(.refresh)
    let title =
      action?.rawValue
      ?? (llmProvider.map { "Set up \($0 == "vllm" ? "vLLM" : "Ollama") VM" }
        ?? (create == nil ? "Start Linux" : "Set up Linux"))
    minimized = false
    notice = nil
    busy = Activity(name: name, title: title, stages: stages)
    activeJobTask = Task {
      defer {
        busy = nil
        minimized = false
        activeJobTask = nil
      }
      let monitor = Task { await observeDownload(name) }
      defer { monitor.cancel() }
      do {
        if let create { try await track(["create", name] + create, env: createEnv) }
        try Task.checkCancellation()
        if stages.contains(.stop) {
          busy?.advance(.stop)
          try await track(["stop", name])
          for tab in tabs.filter({ $0.machine == name }) { close(tab) }
        }
        if action == .delete {
          busy?.advance(.delete)
          let history = AgentHistory.forVM(name)
          try await track(["delete", name, "--confirm", typed])
          try? history?.clear()
          if UserDefaults.standard.string(forKey: "lastMachine") == name {
            UserDefaults.standard.removeObject(forKey: "lastMachine")
          }
        }
        if action == .reset {
          busy?.advance(.reset)
          let history = AgentHistory.forVM(name)
          try await track(["reset", name, "--confirm", typed])
          try? history?.clear()
        }
        if stages.contains(.boot) {
          if stages.contains(.image) {
            busy?.advance(.image)
            try await track(["prefetch", name])
            busy?.advance(.boot)
          } else {
            busy?.advance(.boot)
          }
          try Task.checkCancellation()
          try await track(["start", name])
          try Task.checkCancellation()
          busy?.advance(.shell)
          if stages.contains(.desktop) {
            busy?.advance(.desktop)
            var setupArgs = ["desktop-setup", name, chosenDE.rawValue]
            let cleanUser = guiUser.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanUser.isEmpty { setupArgs.append(cleanUser) }
            let setupEnv = guiPass.isEmpty ? [:] : ["MACSL_GUI_PASS": guiPass]
            try await track(setupArgs, env: setupEnv)
            viewMode[name] = true
          }
          if let prov = llmProvider, stages.contains(.llm) {
            busy?.advance(.llm)
            var llmArgs = ["llm-setup", name, prov]
            let cleanModel = llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
            let isPrivate = create.flatMap { $0.count > 12 ? $0[12] == "private" : nil } ?? false
            if !cleanModel.isEmpty && !isPrivate {
              llmArgs.append(cleanModel)
            }
            try await track(llmArgs)
            viewMode[name] = false
          }
        }
        try Task.checkCancellation()
        busy?.advance(.refresh)
        await refresh()
        if stages.contains(.boot) {
          guard machines.contains(where: { $0.id == name && $0.running }) else {
            error = "Linux did not report a running machine. Refresh its status or retry."
            return
          }
          if !stayOnPage && (!minimized || selected == nil || selected == name) {
            if let prov = llmProvider {
              let cleanModel = llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
              if !cleanModel.isEmpty && prov == "ollama" {
                let mslEsc = Engine.url.path.replacingOccurrences(of: "'", with: "'\\''")
                let cmd =
                  "'\(mslEsc)' shell '\(name)' sh -lc \"ollama run '\(cleanModel)'; exec \\${SHELL:-/bin/bash} -l\""
                openTerminalOnly(name, startupCommand: cmd)
              } else {
                openTerminalOnly(name)
              }
            } else {
              if isGUI { viewMode[name] = true }
              open(name)
            }
          }
          notify(stayOnPage ? "Lab tools sandbox is ready" : "\(name) is running")
        } else {
          notify(
            action == .delete
              ? "\(name) deleted"
              : action == .reset ? "\(name) factory reset" : "\(name) saved and stopped")
        }
      } catch is CancellationError {
        await refresh()
      } catch {
        if Task.isCancelled {
          await refresh()
          return
        }
        let message = error.localizedDescription
        await refresh()
        if !minimized && machines.contains(where: { $0.id == name }) { select(name) }
        self.error = message
      }
    }
  }
  func open(_ name: String) {
    guard let vm = machines.first(where: { $0.id == name && $0.running }) else { return }
    if vm.gui && viewMode[name] == nil {
      viewMode[name] = true
    }
    counter += 1
    let tab = Session(machine: name, index: counter)
    tabs.append(tab)
    focus(tab)
    tab.connect()
  }
  func openTerminalOnly(_ name: String, startupCommand: String? = nil) {
    guard machines.contains(where: { $0.id == name && $0.running }) else { return }
    viewMode[name] = false
    if startupCommand == nil,
      let existing = tabs.first(where: {
        $0.machine == name && $0.remote == nil && $0.tool == nil && $0.localTitle == nil
      })
    {
      focus(existing)
      return
    }
    counter += 1
    let tab = Session(
      machine: name, index: counter,
      customCommand: startupCommand)
    tabs.append(tab)
    focus(tab)
    tab.connect()
  }
  func openHostLLMTerminal(title: String, command: String) {
    counter += 1
    let tab = Session(
      machine: "llm:" + title, index: counter, localTitle: title, customCommand: command)
    tabs.append(tab)
    focus(tab)
    tab.connect()
  }
  func connect(_ destination: SSHDestination) {
    counter += 1
    let tab = Session(machine: "ssh:" + destination.label, index: counter, remote: destination)
    tabs.append(tab)
    focus(tab)
    tab.connect()
  }
  func focus(_ tab: Session) {
    if tab.remote != nil || tab.localTitle != nil {
      selected = tab.machine
    } else {
      select(tab.machine)
    }
    current = tab.id
  }
  func close(_ tab: Session) {
    tab.disconnect()
    tabs.removeAll { $0.id == tab.id }
    if current == tab.id {
      if let next = tabs.last(where: { $0.machine == selected }) ?? tabs.last {
        focus(next)
      } else {
        current = nil
        if tab.remote != nil || tab.localTitle != nil { select(machines.first?.id) }
      }
    }
  }
}
typealias ViewState<T> = SwiftUI.State<T>
