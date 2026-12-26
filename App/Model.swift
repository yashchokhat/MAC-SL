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

struct Machine: Identifiable {
  let id: String, status: String, distro: Distro, cpu: Int, ram: Int, disk: Int
  let rosetta: Bool, nested: Bool, mount: MountMode
  let shell: GuestShell, sshPort: Int, dns: String
  let gui: Bool, guiPort: Int, desktopEnv: DesktopEnvironment
  var running: Bool { status == "Running" }
  init?(_ row: Substring) {
    let fields = row.split(separator: "\t").map(String.init)
    guard fields.count >= 6, let d = Distro.all.first(where: { $0.id == fields[2] }),
      let c = Int(fields[3]), let r = Int(fields[4]), let s = Int(fields[5])
    else { return nil }
    let ros = fields.count > 6 ? fields[6] == "1" : false
    let nest = fields.count > 7 ? fields[7] == "1" : false
    let mnt = fields.count > 8 ? (MountMode(rawValue: fields[8]) ?? .none) : .none
    let sh = fields.count > 9 ? (GuestShell(rawValue: fields[9]) ?? .default) : .default
    let port = fields.count > 10 ? (Int(fields[10]) ?? 0) : 0
    let dnsVal = fields.count > 11 ? fields[11] : "auto"
    let guiFlag = fields.count > 12 ? fields[12] == "1" : false
    let gPort = fields.count > 13 ? (Int(fields[13]) ?? 0) : 0
    let de = fields.count > 14 ? (DesktopEnvironment(rawValue: fields[14]) ?? .xfce) : .xfce
    (
      id, status, distro, cpu, ram, disk, rosetta, nested, mount, shell, sshPort, dns, gui, guiPort,
      desktopEnv
    ) = (
      fields[0], fields[1], d, c, r, s, ros, nest, mnt, sh, port, dnsVal, guiFlag, gPort, de
    )
  }
}

enum Engine {
  static let url = Bundle.main.resourceURL!.appendingPathComponent("runtime/bin/msl")
  static func run(
    _ args: [String], env: [String: String] = [:],
    onLine: (@MainActor @Sendable (String) -> Void)? = nil
  ) async throws -> String {
    try await Task.detached(priority: .userInitiated) {
      let task = Process()
      let pipe = Pipe()
      task.executableURL = url
      task.arguments = args
      if !env.isEmpty {
        task.environment = ProcessInfo.processInfo.environment.merging(env) { _, new in new }
      }
      task.standardOutput = pipe
      task.standardError = pipe
      task.standardInput = FileHandle.nullDevice
      try task.run()
      try? pipe.fileHandleForWriting.close()
      var log = ""
      var pending = Data()
      while true {
        let part = pipe.fileHandleForReading.availableData
        if part.isEmpty { break }
        log += String(decoding: part, as: UTF8.self)
        if let onLine {
          pending.append(part)
          while let split = pending.firstIndex(where: { $0 == 10 || $0 == 13 }) {
            let line = String(decoding: pending[..<split], as: UTF8.self)
            pending.removeSubrange(...split)
            if !line.isEmpty { await onLine(line) }
          }
          if log.count > 32000 { log = String(log.suffix(16000)) }
        }
      }
      if let onLine, !pending.isEmpty { await onLine(String(decoding: pending, as: UTF8.self)) }
      task.waitUntilExit()
      guard task.terminationStatus == 0 else {
        let last = log.split(separator: "\n").suffix(4).joined(separator: "\n")
        throw NSError(
          domain: "MAC-SL", code: Int(task.terminationStatus),
          userInfo: [
            NSLocalizedDescriptionKey: last.isEmpty
              ? "The Linux runtime exited unexpectedly." : String(last.suffix(1200))
          ])
      }
      return log
    }.value
  }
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
  @Published var sshSheet = false
  @Published var settings = false
  @Published var benchmark = false
  @Published var notice: String?
  @Published var refreshing = false
  private var noticeTask: Task<Void, Never>?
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
      machines = list.split(separator: "\n").compactMap(Machine.init)
      let live = Set(machines.filter(\.running).map(\.id))
      for tab in tabs.filter({ $0.remote == nil && !live.contains($0.machine) }) { close(tab) }
      if loaded, active?.remote == nil, let selected,
        !machines.contains(where: { $0.id == selected })
      {
        select(machines.first?.id)
      }
      if !loaded {
        loaded = true
        guard active?.remote == nil else { return }
        select(
          UserDefaults.standard.string(forKey: "lastMachine").flatMap { key in
            machines.first { $0.id == key }?.id
          } ?? machines.first?.id)
      }
    } catch { self.error = error.localizedDescription }
  }
  func select(_ name: String?) {
    if selected != name {
      selected = name
      if let name { UserDefaults.standard.set(name, forKey: "lastMachine") }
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
    _ name: String, create: [String]? = nil, desktopEnv: DesktopEnvironment? = nil,
    guiUser: String = "", guiPass: String = ""
  ) {
    perform(name, create: create, desktopEnv: desktopEnv, guiUser: guiUser, guiPass: guiPass)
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
    _ name: String, create: [String]? = nil, action: MachineAction? = nil, typed: String = "",
    desktopEnv: DesktopEnvironment? = nil, guiUser: String = "", guiPass: String = ""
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
      let disk = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        ".mac-sl/vms/\(name)/disk")
      if create != nil || !FileManager.default.fileExists(atPath: disk.path) {
        stages.append(.image)
      }
      stages += [.boot, .shell]
      if isGUI { stages.append(.desktop) }
    }
    stages.append(.refresh)
    let title = action?.rawValue ?? (create == nil ? "Start Linux" : "Set up Linux")
    minimized = false
    notice = nil
    busy = Activity(name: name, title: title, stages: stages)
    Task {
      defer {
        busy = nil
        minimized = false
      }
      let monitor = Task { await observeDownload(name) }
      defer { monitor.cancel() }
      do {
        if let create { try await track(["create", name] + create) }
        if stages.contains(.stop) {
          busy?.advance(.stop)
          try await track(["stop", name])
          for tab in tabs.filter({ $0.machine == name }) { close(tab) }
        }
        if action == .delete {
          busy?.advance(.delete)
          try await track(["delete", name, "--confirm", typed])
          if UserDefaults.standard.string(forKey: "lastMachine") == name {
            UserDefaults.standard.removeObject(forKey: "lastMachine")
          }
        }
        if action == .reset {
          busy?.advance(.reset)
          try await track(["reset", name, "--confirm", typed])
        }
        if stages.contains(.boot) {
          if stages.contains(.image) {
            busy?.advance(.image)
            try? await track(["prefetch", name])
          } else {
            busy?.advance(.boot)
          }
          try await track(["start", name])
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
        }
        busy?.advance(.refresh)
        await refresh()
        if stages.contains(.boot) {
          guard machines.contains(where: { $0.id == name && $0.running }) else {
            error = "Linux did not report a running machine. Refresh its status or retry."
            return
          }
          if !minimized || selected == nil || selected == name {
            if isGUI { viewMode[name] = true }
            open(name)
          }
          notify("\(name) is running")
        } else {
          notify(
            action == .delete
              ? "\(name) deleted"
              : action == .reset ? "\(name) factory reset" : "\(name) saved and stopped")
        }
      } catch {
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
  func connect(_ destination: SSHDestination) {
    counter += 1
    let tab = Session(machine: "ssh:" + destination.label, index: counter, remote: destination)
    tabs.append(tab)
    focus(tab)
    tab.connect()
  }
  func focus(_ tab: Session) {
    if tab.remote != nil { selected = tab.machine } else { select(tab.machine) }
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
        if tab.remote != nil { select(machines.first?.id) }
      }
    }
  }
}
typealias ViewState<T> = SwiftUI.State<T>
