import Foundation
import Security
import Darwin

enum AgentKey {
  private static var query: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: "com.yashchokhat.macsl.terminal",
     kSecAttrAccount as String: "gemini"]
  }

  static func read() throws -> String {
    var q = query
    q[kSecReturnData as String] = true
    var item: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &item)
    if status == errSecItemNotFound { throw AgentIssue("Save a provider API key in Settings first.") }
    guard status == errSecSuccess, let data = item as? Data, let key = String(data: data, encoding: .utf8)
    else { throw AgentIssue("Unlock your login keychain and allow MAC-SL to read the key.") }
    return key
  }

  static func update(_ value: String?) throws {
    if let value {
      let changes = [kSecValueData as String: Data(value.utf8)]
      var status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
      if status == errSecItemNotFound {
        var item = query
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        status = SecItemAdd(item as CFDictionary, nil)
      }
      guard status == errSecSuccess else { throw AgentIssue("Could not save the key in Keychain.") }
    } else {
      let status = SecItemDelete(query as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else {
        throw AgentIssue("Could not remove the key from Keychain.")
      }
    }
  }
}

struct AgentIssue: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

enum AgentPaths {
  static let home = FileManager.default.homeDirectoryForCurrentUser
  static let root = home.appendingPathComponent(".mac-sl/assistant")
  static let resources = Bundle.main.resourceURL!.appendingPathComponent("Agent")
  static let python = root.appendingPathComponent("runtime/bin/python")
  static let worker = resources.appendingPathComponent("assistant.py")
  static let environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": home.path,
                            "LANG": "en_US.UTF-8"]
  static func prepare(_ directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
    guard try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
      throw AgentIssue("Assistant storage must be a local directory.")
    }
  }
}

@MainActor final class AgentRuntime: ObservableObject {
  static let shared = AgentRuntime()
  @Published var ready = FileManager.default.isExecutableFile(atPath: AgentPaths.python.path)
    && FileManager.default.fileExists(atPath: AgentPaths.root.appendingPathComponent("ready-v1").path)
  @Published var installing = false
  @Published var problem: String?

  func install() {
    guard !installing else { return }
    installing = true
    problem = nil
    Task {
      defer { installing = false }
      do {
        try await Task.detached(priority: .utility) {
          let paths = AgentPaths.self
          try paths.prepare(paths.root)
          let versions = ["3.12", "3.13", "3.14", "3.11"]
          let candidates = versions.flatMap { version in
            ["/opt/homebrew/bin/python" + version,
             "/Library/Frameworks/Python.framework/Versions/\(version)/bin/python\(version)",
             paths.home.path + "/.local/share/uv/python/cpython-\(version)-macos-aarch64-none/bin/python\(version)"]
          }
          guard let python = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
          else { throw AgentIssue("Install Python 3.11–3.14 from python.org or Homebrew, then retry.") }
          func perform(_ exe: String, _ args: [String], _ message: String) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = ["-I", "-B"] + args
            p.environment = paths.environment
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus != 0 { throw AgentIssue(message) }
          }
          let marker = paths.root.appendingPathComponent("ready-v1")
          try? FileManager.default.removeItem(at: marker)
          try perform(python, ["-m", "venv", paths.root.appendingPathComponent("runtime").path],
                      "Could not create the local Python environment. Check Python and free disk space.")
          try perform(paths.python.path, ["-m", "pip", "--isolated", "--disable-pip-version-check",
            "install", "--only-binary=:all:", "--retries", "2", "--timeout", "20", "-r",
            paths.resources.appendingPathComponent("requirements.txt").path],
            "Package installation failed. Check your connection to PyPI and retry.")
          try perform(paths.python.path, [paths.worker.path, "--check"],
                      "The assistant dependencies could not load. Try reinstalling.")
          try Data().write(to: marker, options: .atomic)
        }.value
        ready = true
      } catch {
        ready = false
        problem = error.localizedDescription
      }
    }
  }
}

struct AgentLine: Codable, Identifiable {
  var id = UUID()
  let role: String
  let text: String
}

struct AgentHistory {
  let file: URL
  init(machine: String, directory: URL = AgentPaths.root.appendingPathComponent("history")) {
    file = directory.appendingPathComponent(machine + ".json")
  }
  // Bind history to this instance so CLI deletion and name reuse cannot mix conversations.
  static func forVM(_ name: String) -> AgentHistory? {
    let directory = AgentPaths.home.appendingPathComponent(".mac-sl/vms").appendingPathComponent(name)
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: directory.path),
          let inode = attrs[.systemFileNumber] as? NSNumber,
          let created = attrs[.creationDate] as? Date else { return nil }
    return AgentHistory(machine: "\(name)-\(inode)-\(created.timeIntervalSince1970.bitPattern)")
  }
  func read() throws -> [AgentLine] {
    guard FileManager.default.fileExists(atPath: file.path) else { return [] }
    guard try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
      throw AgentIssue("Cannot read linked history.")
    }
    return try JSONDecoder().decode([AgentLine].self, from: Data(contentsOf: file))
  }
  func write(_ lines: [AgentLine]) throws {
    try AgentPaths.prepare(file.deletingLastPathComponent())
    try JSONEncoder().encode(lines).write(to: file, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }
  func clear() throws {
    if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
  }
}

// Only fixed argv can reach msl. Provider text is never executable.
enum GuestCheck: String, CaseIterable {
  case release, kernel, disk, memory, load, services, inodes, cpu
  case pressure, boot, swap, pageSize, architecture, systemState, rootType, clock
  case dockerVersion, dockerService, composeVersion, gitVersion, pythonVersion, nodeVersion
  case rustVersion, goVersion, javaVersion, blocks, vmStats, journalSize
  static let automatic: Set<GuestCheck> = [.cpu, .disk, .memory, .pressure, .boot, .inodes, .pageSize]
  var argv: [String] {
    switch self {
    case .release: ["cat", "/etc/os-release"]
    case .kernel: ["uname", "-smr"]
    case .disk: ["df", "-h", "/"]
    case .memory: ["free", "-h"]
    case .load: ["uptime"]
    case .services: ["systemctl", "--failed", "--no-pager", "--no-legend"]
    case .inodes: ["df", "-i", "/"]
    case .cpu: ["nproc"]
    case .pressure: ["cat", "/proc/loadavg"]
    case .boot: ["cat", "/proc/uptime"]
    case .swap: ["swapon", "--show", "--bytes"]
    case .pageSize: ["getconf", "PAGESIZE"]
    case .architecture: ["uname", "-m"]
    case .systemState: ["systemctl", "is-system-running"]
    case .rootType: ["findmnt", "-no", "FSTYPE,OPTIONS", "/"]
    case .clock: ["date", "-u"]
    case .dockerVersion: ["docker", "--version"]
    case .dockerService: ["systemctl", "is-active", "docker"]
    case .composeVersion: ["docker", "compose", "version"]
    case .gitVersion: ["git", "--version"]
    case .pythonVersion: ["python3", "--version"]
    case .nodeVersion: ["node", "--version"]
    case .rustVersion: ["rustc", "--version"]
    case .goVersion: ["go", "version"]
    case .javaVersion: ["java", "-version"]
    case .blocks: ["lsblk", "-o", "NAME,SIZE,TYPE,FSTYPE"]
    case .vmStats: ["vmstat", "1", "2"]
    case .journalSize: ["journalctl", "--disk-usage"]
    }
  }
  // Never automatically forward the terminal buffer, paths, usernames or free-form text.
  func metric(_ text: String) -> String? {
    let rows = text.split(separator: "\n").map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
    guard let row = rows.first else { return nil }
    func numeric(_ token: String) -> Bool {
      token.range(of: #"^[0-9]{1,12}(\.[0-9]{1,4})?$"#, options: .regularExpression) != nil
    }
    switch self {
    case .cpu, .pageSize:
      guard rows.count == 1, row.count == 1, numeric(row[0]) else { return nil }
      return (self == .cpu ? "CPU count " : "Page size in bytes ") + row[0]
    case .boot:
      guard rows.count == 1, row.count == 2, row.allSatisfy(numeric) else { return nil }
      return "Uptime seconds " + row[0]
    case .pressure:
      guard rows.count == 1, row.count == 5, row.prefix(3).allSatisfy(numeric) else { return nil }
      return "Load averages (1, 5, 15 minutes) " + row.prefix(3).joined(separator: " ")
    case .disk, .inodes:
      guard rows.count == 2, row.first == "Filesystem", rows[1].count == 6,
            rows[1].last == "/", rows[1][4].hasSuffix("%"),
            let percent = Int(rows[1][4].dropLast()), (0...100).contains(percent) else { return nil }
      return (self == .disk ? "Root disk" : "Root inodes") + " used \(percent)%"
    case .memory:
      guard rows.count == 3, rows[1].count == 7, rows[1].first == "Mem:", rows[2].first == "Swap:",
            rows[1].dropFirst().allSatisfy({ $0.range(of: #"^[0-9]{1,10}(\.[0-9]+)?[BKMGTPE]?[iB]?$"#,
                                                      options: .regularExpression) != nil }) else { return nil }
      return "RAM total \(rows[1][1]), used \(rows[1][2]), available \(rows[1][6])"
    default: return nil
    }
  }
  var command: String { argv.joined(separator: " ") }
  static var menu: [String: String] {
    Dictionary(uniqueKeysWithValues: allCases.map { ($0.rawValue, $0.command) })
  }
}

struct AgentRequest: Encodable {
  let key, model, guest: String
  let history: [AgentLine]
  let checks: [String: String]
  var recentChecks: [String] = []
}

struct AgentReply: Decodable {
  let text, check, error: String?
  func validated() throws -> (String, GuestCheck?) {
    if let error {
      let issues = ["key": "Gemini rejected the key. Replace it in Settings.",
                    "quota": "Gemini quota reached. Try again later.",
                    "model": "Model unavailable. Choose another Gemini model in Settings.",
                    "format": "Gemini returned an invalid response. Try a more specific question."]
      throw AgentIssue(issues[error] ?? "Could not reach Gemini. Check your connection and API access.")
    }
    guard let text, !text.isEmpty, text.utf8.count <= 48_000, let check,
          check == "none" || GuestCheck(rawValue: check) != nil else {
      throw AgentIssue("Invalid assistant reply. No command was run.")
    }
    return (text, GuestCheck(rawValue: check))
  }
}

// Keep one graph alive across approval pauses. API keys travel only over stdin.
@MainActor final class AgentTurn {
  let process = Process()
  private let input = Pipe()
  private let output = Pipe()
  private var deadline: Task<Void, Never>?
  private var timedOut = false

  func stop() {
    deadline?.cancel()
    try? input.fileHandleForWriting.close()
    if process.isRunning { process.terminate() }
  }

  func send<T: Encodable>(_ value: T) async throws {
    let data = try JSONEncoder().encode(value) + Data([10])
    let handle = input.fileHandleForWriting
    deadline?.cancel()
    deadline = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(100)) } catch { return }
      self?.timedOut = true
      self?.stop()
    }
    try await Task.detached {
      try handle.write(contentsOf: data)
    }.value
  }

  func start(_ request: AgentRequest, python: URL = AgentPaths.python, worker: URL = AgentPaths.worker,
             receive: (String, GuestCheck?) throws -> Void) async throws {
    process.executableURL = python
    process.arguments = ["-I", "-B", "-u", worker.path]
    process.environment = AgentPaths.environment
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    try Task.checkCancellation()
    try process.run()
    defer { stop() }
    try await send(request)
    var used = Set<GuestCheck>()
    for try await line in output.fileHandleForReading.bytes.lines {
      try Task.checkCancellation()
      deadline?.cancel()
      let reply = try JSONDecoder().decode(AgentReply.self, from: Data(line.utf8))
      let (text, check) = try reply.validated()
      if let check {
        guard request.checks[check.rawValue] != nil, used.count < 6, used.insert(check).inserted else {
          throw AgentIssue("Diagnostic limit reached.")
        }
      }
      try receive(text, check)
      if check == nil { return }
    }
    throw AgentIssue(timedOut ? "Gemini timed out. Try again." : "Assistant stopped. Check setup in Settings.")
  }
}

@MainActor final class AgentChat: ObservableObject {
  @Published var agentEnabled = true
  @Published var steps = 0
  private var tabID: UUID?
  @Published var lines = [AgentLine]()
  @Published var draft = ""
  @Published var issue: String?
  @Published var activity: String?
  @Published var pending: GuestCheck?
  @Published var preview: String?
  @Published var storageIssue = false
  private var turn: AgentTurn?
  private var task: Task<Void, Never>?
  private var diagnostic: Task<Void, Never>?
  private weak var checking: Session?
  private var history: AgentHistory?
  private var name = ""
  private var guest = ""

  func load(_ vm: Machine) {
    guard history == nil else { return }
    name = vm.id
    guest = "\(vm.distro.name) \(vm.distro.version), ARM64, \(vm.cpu) CPUs, \(vm.ram) GiB RAM, \(vm.disk) GiB disk, \(vm.privateNetwork ? "private" : "NAT")"
    history = AgentHistory.forVM(name)
    if history == nil { storageIssue = true }
    do { lines = try history?.read() ?? [] }
    catch { storageIssue = true }
  }

  private func append(_ role: String, _ text: String) {
    lines.append(AgentLine(role: role, text: text))
    if !storageIssue {
      do { try history?.write(lines) } catch { storageIssue = true }
    }
  }

  func clear() {
    stop()
    do {
      try history?.clear()
      lines = []
      issue = nil
      storageIssue = false
    } catch { issue = "Could not delete the saved chat." }
  }

  func stop() {
    task?.cancel()
    diagnostic?.cancel()
    turn?.stop()
    turn = nil
    checking?.cancelObservation()
    checking = nil
    pending = nil
    preview = nil
    activity = nil
  }

  func ask(model: String, tab: Session) {
    let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !prompt.isEmpty, prompt.count <= 4000, turn == nil, !name.isEmpty else { return }
    tabID = tab.id
    steps = 0
    let current = AgentTurn()
    turn = current
    issue = nil
    activity = "Thinking…"
    task = Task {
      do {
        let key = try await Task.detached { try AgentKey.read() }.value
        guard turn === current else { return }
        guard !prompt.contains(key) else { throw AgentIssue("Remove the API key from your message.") }
        draft = ""
        append("user", prompt)
        let request = AgentRequest(key: key, model: model, guest: guest,
          history: Self.context(lines), checks: agentEnabled ? GuestCheck.menu : [:], recentChecks: Self.recentChecks(lines))
        try await current.start(request) { text, check in
          guard turn === current, pending == nil else { throw CancellationError() }
          append("assistant", text)
          activity = nil
          if check != nil { steps += 1 }
          pending = check
        }
      } catch {
        if turn === current { issue = error.localizedDescription }
      }
      if turn === current { stop() }
    }
  }

  static func recentChecks(_ lines: [AgentLine]) -> [String] {
    var seen = Set<String>()
    return lines.suffix(32).reversed().compactMap { line -> String? in
      guard line.role == "result", let header = line.text.split(separator: "\n").first else { return nil }
      return GuestCheck.allCases.first { "$ " + $0.command == header }?.rawValue
    }.filter { seen.insert($0).inserted }.prefix(6).map { $0 }
  }

  // Saved outputs stay visible locally but are not sent again on later questions.
  static func context(_ lines: [AgentLine]) -> [AgentLine] {
    Array(lines.filter { $0.role != "result" }.suffix(16))
  }

  // Permission belongs to this callback alone. No permission is retained on the chat.
  func runCheck(in session: Session, shareReading: Bool) {
    guard tabID == session.id else { stop(); return }
    guard let check = pending, let current = turn, activity == nil, preview == nil else { return }
    issue = nil
    do {
      try session.runApproved(check, machine: name) { [weak self] result in
        guard let self, self.turn === current else { return }
        self.checking = nil
        self.activity = nil
        switch result {
        case .success(let text):
          if shareReading, let metric = check.metric(text) {
            self.preview = metric
            self.share()
          } else {
            self.preview = text
          }
        case .failure(let error):
          self.issue = error.localizedDescription
          self.stop()
        }
      }
      checking = session
      activity = "Running in \(name)"
    } catch { issue = error.localizedDescription }
  }

  func share() {
    guard let current = turn, let preview, let check = pending, activity == nil else { return }
    let result = "$ " + check.command + "\n" + preview
    append("result", result)
    self.preview = nil
    pending = nil
    activity = "Analyzing…"
    diagnostic = Task {
      do { try await current.send(["result": result]) }
      catch {
        guard turn === current else { return }
        issue = "Could not resume this request."
        stop()
      }
    }
  }
}
