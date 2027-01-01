import Foundation

enum AgentSmoke {
  @MainActor static func run() async throws {
    let topics = ChatMention.choices("ubuntu")
    precondition(MentionQuery(in: "dev@example.com") == nil)
    precondition(ChatMention.matches(MentionQuery(in: "Review @me")!, in: topics).map(\.name) == ["Memory"])
    precondition(ChatMention.matches(MentionQuery(in: "@ub")!, in: topics).first?.name == "ubuntu")
    let message = "🔎 @CPU and @Memory, dev@example.com"
    precondition(ChatMention.ranges(in: message, choices: topics).map { (message as NSString).substring(with: $0) } == ["@CPU", "@Memory"])
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let history = AgentHistory(machine: "demo", directory: directory)
    let other = AgentHistory(machine: "other", directory: directory)
    let line = AgentLine(role: "user", text: "How full?")
    try history.write([line])
    let mode = try FileManager.default.attributesOfItem(atPath: history.file.path)[.posixPermissions] as? NSNumber
    precondition(mode?.intValue == 0o600)
    let saved = try history.read()
    let empty = try other.read()
    precondition(saved.first?.text == line.text && empty.isEmpty)
    try history.clear()
    precondition(!FileManager.default.fileExists(atPath: history.file.path))

    for invalid in ["", "disk; echo unexpected", "shell", "sudo", "disk\n"] {
      let reply = AgentReply(text: "test", check: invalid, error: nil)
      precondition((try? reply.validated()) == nil)
    }
    precondition(GuestCheck.menu.count == 28)
    precondition(AgentChat.recentChecks([line, AgentLine(role: "result", text: "$ free -h\nprivate"),
      AgentLine(role: "user", text: "$ uptime"), AgentLine(role: "result", text: "$ unknown")]) == ["memory"])
    precondition(Set(GuestCheck.menu.values).count == GuestCheck.allCases.count)
    for check in GuestCheck.allCases {
      precondition(check.command.range(of: #"^[A-Za-z0-9/,. -]+$"#, options: .regularExpression) != nil)
    }
    precondition(GuestCheck.dockerService.command == "systemctl is-active docker")
    let repeated = Array(repeating: AgentLine(role: "result", text: "$ free -h\nprivate"), count: 6)
    precondition(AgentChat.recentChecks([AgentLine(role: "result", text: "$ uptime\nprivate")] + repeated) == ["memory", "load"])
    let context = AgentChat.context([line, AgentLine(role: "result", text: "private output")])
    precondition(context.count == 1 && context[0].text == line.text)
    precondition(GuestCheck.disk.metric("Filesystem Size Used Avail Use% Mounted on\n/dev/secret 15G 2G 13G 12% /") == "Root disk used 12%")
    precondition(GuestCheck.memory.metric("total used free shared buff/cache available\nMem: 2Gi 1Gi 900Mi 10Mi 90Mi 950Mi\nSwap: 0B 0B 0B") == "RAM total 2Gi, used 1Gi, available 950Mi")
    precondition(GuestCheck.services.metric("anything") == nil)
    precondition(GuestCheck.cpu.metric("4\nsecret") == nil)
    precondition(GuestCheck.pressure.metric("0.02 0.12 0.31 1/4 123") == "Load averages (1, 5, 15 minutes) 0.02 0.12 0.31")
    var capture = TerminalObservation(prompt: "ubuntu:~$", columns: 80)
    for chunk in ["df -h /\r", "\n\u{1b}[?2004l\rFilesystem   22%\r\n", "\u{1b}[?2004hubuntu:"] {
      let result = try capture.consume(Data(chunk.utf8))
      precondition(result == nil)
    }
    let result = try capture.consume(Data("~$ ".utf8))
    precondition(result == "Filesystem   22%")
    let request = AgentRequest(key: "fixture-key", model: "fixture", guest: "demo",
                               history: [line], checks: GuestCheck.menu)
    let turn = AgentTurn()
    var replies = [String]()
    try await turn.start(request, python: URL(fileURLWithPath: "/usr/bin/python3"),
                         worker: URL(fileURLWithPath: "Tests/agent_fixture.py")) { text, check in
      replies.append(text)
      if let check {
        precondition(check == .disk && check.argv == ["df", "-h", "/"])
        Task {
          do { try await turn.send(["result": "22%"]) }
          catch { preconditionFailure("Could not send approved observation") }
        }
      }
    }
    precondition(replies == ["Check free space", "78% free"])
    print("Passed terminal agent history, diagnostic validation and approval transport")
  }
}
