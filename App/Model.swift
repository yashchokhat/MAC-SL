import AppKit
import SwiftUI

struct Distro: Identifiable, Equatable {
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
    Distro("rocky-9", "Rocky Linux", "9", "rocky"),
    Distro("almalinux-9", "AlmaLinux", "9", "seal.fill"),
    Distro("opensuse-leap-16", "openSUSE", "Leap 16", "lizard.fill"),
    Distro(
      "centos-stream-10", "CentOS", "Stream 10", "squareshape.split.2x2"),
    Distro("ubuntu-26.04", "Ubuntu", "26.04 LTS", "ubuntu"),
  ]
}
struct Machine: Identifiable {
  let id: String, status: String, distro: Distro, cpu: Int, ram: Int, disk: Int
  var running: Bool { status == "Running" }
  init?(_ row: Substring) {
    let fields = row.split(separator: "\t").map(String.init)
    guard fields.count == 6, let d = Distro.all.first(where: { $0.id == fields[2] }),
      let c = Int(fields[3]), let r = Int(fields[4]), let s = Int(fields[5])
    else { return nil }
    (id, status, distro, cpu, ram, disk) = (fields[0], fields[1], d, c, r, s)
  }
}

enum Engine {
  static let url = Bundle.main.resourceURL!.appendingPathComponent("runtime/bin/msl")
  static func run(_ args: [String], onLine: (@MainActor @Sendable (String) -> Void)? = nil)
    async throws -> String
  {
    try await Task.detached(priority: .userInitiated) {
      let task = Process()
      let pipe = Pipe()
      task.executableURL = url
      task.arguments = args
      task.standardOutput = pipe
      task.standardError = pipe
      task.standardInput = FileHandle.nullDevice
      try task.run()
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
  @Published var dialog: Confirmation?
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
  @Published var showTour = !UserDefaults.standard.bool(forKey: "tour3Finished")
  var focused: Machine? { machines.first { $0.id == selected } }
  var active: Session? { tabs.first { $0.id == current && $0.machine == selected } }
  private var loaded = false
  private var counter = 0
  func finishTour() {
    UserDefaults.standard.set(true, forKey: "tour3Finished")
    showTour = false
  }
  func refresh() async {
    refreshing = true
    defer { refreshing = false }
    do {
      let list = try await Engine.run(["list"])
      machines = list.split(separator: "\n").compactMap(Machine.init)
      let live = Set(machines.filter(\.running).map(\.id))
      for tab in tabs.filter({ !live.contains($0.machine) }) { close(tab) }
      if loaded, let selected, !machines.contains(where: { $0.id == selected }) {
        select(machines.first?.id)
      }
      if !loaded {
        loaded = true
        select(
          UserDefaults.standard.string(forKey: "lastMachine").flatMap { key in
            machines.first { $0.id == key }?.id
          } ?? machines.first?.id)
      }
    } catch { self.error = error.localizedDescription }
  }
  func select(_ name: String?) {
    selected = name
    if let name { UserDefaults.standard.set(name, forKey: "lastMachine") }
    current = tabs.first { $0.machine == name }?.id
  }
  private func track(_ args: [String]) async throws {
    let id = busy?.id
    _ = try await Engine.run(args) { [weak self] line in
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
  func launch(_ name: String, create: [String]? = nil) {
    perform(name, create: create)
  }
  func stop(_ name: String) { perform(name, action: .stop) }
  func confirm(_ request: Confirmation, typed: String) {
    guard dialog?.id == request.id, request.accepts(typed), busy == nil else { return }
    dialog = nil
    perform(request.machine.id, action: request.action, typed: typed)
  }
  private func perform(
    _ name: String, create: [String]? = nil, action: MachineAction? = nil, typed: String = ""
  ) {
    guard busy == nil, !refreshing else { return }
    let machine = machines.first { $0.id == name }
    if action != nil && machine == nil { return }
    var stages = [Activity.Phase]()
    if create != nil { stages.append(.configure) }
    if action != nil && machine?.running == true { stages.append(.stop) }
    if action == .delete { stages.append(.delete) }
    if action == nil || action == .restart {
      let disk = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        ".mac-sl/vms/\(name)/disk")
      if create != nil || !FileManager.default.fileExists(atPath: disk.path) {
        stages.append(.image)
      }
      stages += [.boot, .shell]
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
        if stages.contains(.boot) {
          busy?.advance(stages.contains(.image) ? .image : .boot)
          try await track(["start", name])
          busy?.advance(.shell)
        }
        busy?.advance(.refresh)
        await refresh()
        if stages.contains(.boot) {
          guard machines.contains(where: { $0.id == name && $0.running }) else {
            error = "Linux did not report a running machine. Refresh its status or retry."
            return
          }
          if !minimized || selected == nil || selected == name { open(name) }
          notify("\(name) is running")
        } else {
          notify(action == .delete ? "\(name) deleted" : "\(name) saved and stopped")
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
    guard machines.contains(where: { $0.id == name && $0.running }) else { return }
    counter += 1
    let tab = Session(machine: name, index: counter)
    tabs.append(tab)
    focus(tab)
    tab.connect()
  }
  func focus(_ tab: Session) {
    select(tab.machine)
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
      }
    }
  }
}
typealias ViewState<T> = SwiftUI.State<T>
