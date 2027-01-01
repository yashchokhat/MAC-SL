import Foundation

@main struct Smoke {
  @MainActor static func main() async throws {
    try await AgentSmoke.run()
    precondition(Distro.families.count == 19 && Set(Distro.families.map(\.name)).count == 19)
    precondition(Set(Distro.families.flatMap(\.versions)) == Set(Distro.all))
    let byId = Dictionary(uniqueKeysWithValues: Distro.all.map { ($0.id, $0) })
    precondition(byId["ubuntu-24.04"]?.supportsGUI == true && byId["ubuntu-24.04"]?.supportedDesktops.count == 3)
    precondition(byId["alpine-3.25"]?.supportsGUI == true && byId["alpine-3.25"]?.supportedDesktops == [.xfce])
    precondition(Distro.all.allSatisfy(\.supportsGUI))
    for xfceOnly in ["docker", "k3s", "podman", "k8s", "experimental/gentoo", "buildkit", "apptainer", "faasd", "homebrew-linux"] {
      precondition(byId[xfceOnly]?.supportedDesktops == [.xfce], xfceOnly)
    }
    precondition(AppLanguage.allCases.count == 12)
    precondition(LabTool.cybersec.count >= 168 && LabTool.devops.count >= 80)
    precondition(Set(LabTool.cybersec.map(\.id)).count == LabTool.cybersec.count)
    precondition(Set(LabTool.devops.map(\.id)).count == LabTool.devops.count)
    let origLang = L10n.shared.language
    for lang in AppLanguage.allCases {
      L10n.shared.language = lang
      for key in L10n.coreKeys {
        precondition(!L10n.shared.t(key).isEmpty, "Missing translation \(lang.rawValue).\(key)")
      }
    }
    L10n.shared.language = origLang
    let timing = BenchSample(times: [1, 4, 2, 3])
    precondition(timing.speed == 400 && timing.median == 2.5 && timing.p95 == 4)
    let live = try await BenchSample.collect()
    precondition(live.speed > 0 && live.median > 0 && live.p95 >= live.median)
    print("Local engine benchmark", live.speed, "calls/s", live.median, "ms median")
    precondition(Download.rangeTotal("bytes 0-0/596705280") == 596_705_280)
    precondition(
      Download.rangeTotal("bytes 0-0/*") == nil && Download.rangeTotal("bytes 0-0/0") == nil)
    let layout = TourLayout(CGSize(width: 920, height: 628))
    let large = TourLayout(CGSize(width: 1920, height: 1048))
    precondition(large.art > 800 && large.scale > 1.5 && large.art > layout.art)
    precondition(Tour.pages.count == 6 && EngineWalkthrough.steps.count == 4)
    for id in 1...6 {
      let data = try Data(contentsOf: URL(fileURLWithPath: "App/Assets/Slide\(id).png"))
      precondition(data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]))
    }
    let creatorData = try Data(contentsOf: URL(fileURLWithPath: "App/Assets/Creator.png"))
    precondition(creatorData.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]))
    let options = try await Engine.run(["catalog"]).split(separator: "\n").map(String.init)
    precondition(options == Distro.all.map(\.id) && Set(options).count == 55)
    let limaRow = "demo\tReady\tubuntu-24.04\t2\t2\t24\t0\t0\tnone\tdefault\t0\tauto\t0\t0\txfce\tinternet"
    precondition(Machine(Substring(limaRow))?.backend == .lima)
    precondition(Machine(Substring(limaRow + "\tvz"))?.backend == .vz)
    let remote = SSHDestination("demo@192.0.2.1", port: "2222")!
    precondition(remote.arguments == ["ssh", "192.0.2.1", "demo", "2222"])
    precondition(SSHDestination("server.local", user: "alice")?.label == "alice@server.local")
    precondition(SSHDestination("2001:db8::10")?.host == "2001:db8::10")
    precondition(SSHDestination("dev@[::1]")?.user == "dev")
    precondition(SSHDestination("server", port: "65536") == nil)
    for invalid in [
      "", "-F", "x y", "@server", "a@b@c", "192.0.2.999", "host;echo", "x:123",
      "127.0.0.1\ncommand",
    ] {
      precondition(SSHDestination(invalid) == nil, invalid)
    }
    print("Passed responsive tour, artwork, catalog and SSH address checks")
    var t = Console()
    t.consume(Data("linux\r\n\u{1b}[32mgreen\u{1b}[0m".utf8))
    precondition(t.screen[1][0].fg == 2 && t.screen[1][4].glyph == "n")
    t.consume(Data("\u{1b}[?1049hother\u{1b}[?1049l".utf8))
    precondition(t.screen[0][0].glyph == "l")
    t.resize(35, 7)
    for byte in "hello λ".utf8 { t.consume(Data([byte])) }
    precondition(t.screen[1][11].glyph == "λ")
    for _ in 0..<1400 { t.consume(Data("ab\r\n".utf8)) }
    precondition(t.history.count <= 1200)
    let store = Workspace()
    await store.refresh()
    precondition(store.machines.count == 1)
    let vm = store.machines[0]
    precondition(vm.running && vm.cpu == 2 && vm.id == "demo")
    store.open(vm.id)
    store.open(vm.id)
    precondition(store.tabs.count == 2)
    let a = store.tabs[0]
    let b = store.tabs[1]
    a.send("echo hello1\r")
    b.send("echo hello2\r")
    try await Task.sleep(nanoseconds: 900_000_000)
    func text(_ s: Session) -> String {
      s.console.screen.map { $0.map(\.glyph).joined() }.joined(separator: "\n")
    }

    precondition(text(a).contains("result-hello1") && !text(a).contains("hello2"))
    precondition(text(b).contains("result-hello2") && !text(b).contains("hello1"))
    var observation: Result<String, Error>?
    try b.runApproved(.disk, machine: vm.id) { observation = $0 }
    for _ in 0..<50 where observation == nil { try await Task.sleep(nanoseconds: 40_000_000) }
    let captured = try observation?.get()
    precondition(captured == "result--h /" && text(b).contains("df -h /") && !text(a).contains("df -h /"))
    do {
      try b.runApproved(.disk, machine: "different") { _ in }
      preconditionFailure("Check crossed machines")
    } catch is AgentIssue {}
    try b.runApproved(.disk, machine: vm.id) { observation = $0 }
    b.send("partial")
    guard case .failure = observation else { preconditionFailure("Typing must stop capture") }
    do {
      try b.runApproved(.load, machine: vm.id) { _ in }
      preconditionFailure("Check overwrote user input")
    } catch is AgentIssue {}
    b.send("\r")
    print("Passed active terminal checks, output isolation, typing cancellation and partial input guard")
    store.connect(remote)
    let ssh = store.active!
    precondition(!ssh.acceptsAgent)
    ssh.send("hello\r")
    for _ in 0..<50 where !text(ssh).contains("remote-hello") {
      try await Task.sleep(nanoseconds: 50_000_000)
    }
    precondition(text(ssh).contains("remote-hello"))
    await store.refresh()
    precondition(store.tabs.count == 3 && store.active?.id == ssh.id && store.focused == nil)
    store.close(ssh)
    precondition(store.active?.id == b.id)
    print("Passed remote terminal routing and refresh with SSH fixture")
    store.focus(a)
    precondition(store.active?.id == a.id)
    store.close(a)
    precondition(store.active?.id == b.id)
    store.stop("demo")
    for _ in 0..<100 where store.busy != nil { try await Task.sleep(nanoseconds: 50_000_000) }
    precondition(store.busy == nil && store.error == nil && store.focused?.status == "Stopped")
    precondition(store.tabs.isEmpty)
    let reopened = Workspace()
    await reopened.refresh()
    precondition(reopened.focused?.id == "demo" && reopened.focused?.disk == 32)
    reopened.update(reopened.focused!, cpu: 4, ram: 4, disk: 48, rosetta: true, nested: true, mount: .readOnly)
    for _ in 0..<100 where reopened.busy != nil { try await Task.sleep(nanoseconds: 50_000_000) }
    precondition(
      reopened.error == nil && reopened.focused?.cpu == 4 && reopened.focused?.ram == 4
        && reopened.focused?.disk == 48 && reopened.focused?.rosetta == true
        && reopened.focused?.nested == true && reopened.focused?.mount == .readOnly)
    reopened.launch("demo")
    for _ in 0..<240 where reopened.busy != nil { try await Task.sleep(nanoseconds: 50_000_000) }
    precondition(
      reopened.busy == nil && reopened.error == nil && reopened.focused?.running == true,
      "busy=\(String(describing: reopened.busy)) error=\(String(describing: reopened.error)) status=\(String(describing: reopened.focused?.status))")
    precondition(reopened.active?.machine == "demo")
    let restart = Confirmation(action: .restart, machine: reopened.focused!)
    reopened.dialog = restart
    reopened.confirm(restart, typed: "")
    for _ in 0..<100 where reopened.busy != nil { try await Task.sleep(nanoseconds: 50_000_000) }
    precondition(
      reopened.focused?.running == true && reopened.tabs.count == 1 && reopened.error == nil)
    let request = Confirmation(action: .delete, machine: reopened.focused!)
    reopened.dialog = request
    reopened.confirm(request, typed: "other")
    precondition(reopened.busy == nil && reopened.dialog?.id == request.id)
    reopened.dialog = nil
    reopened.confirm(request, typed: "demo")
    precondition(reopened.busy == nil && reopened.tabs.count == 1)
    reopened.dialog = request
    reopened.confirm(request, typed: "demo")
    for _ in 0..<100 where reopened.busy != nil { try await Task.sleep(nanoseconds: 50_000_000) }
    precondition(
      reopened.machines.isEmpty && reopened.tabs.isEmpty && reopened.selected == nil
        && reopened.error == nil)
    let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HOME"]!)
    let config = root.appendingPathComponent(".mac-sl/vms/check/lima.yaml")
    let cache = root.appendingPathComponent("Library/Caches/lima/download/by-url-sha256/check")
    try FileManager.default.createDirectory(
      at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    let source = "https://example.invalid/ubuntu.img"
    try Data("- location: \(source)".utf8).write(to: config)
    try Data(source.utf8).write(to: cache.appendingPathComponent("url"))
    try Data(repeating: 1, count: 54321).write(to: cache.appendingPathComponent("data.part"))
    let stale = await Download.sample("check", home: root, since: Date().addingTimeInterval(1))
    precondition(stale == nil)
    let sample = await Download.sample("check", home: root)
    precondition(sample?.bytes == 54321 && sample?.source.absoluteString == source)
    try Data("https://example.invalid/unrelated.img".utf8).write(
      to: cache.appendingPathComponent("url"))
    let different = await Download.sample("check", home: root)
    precondition(different == nil)
    var task = Activity(
      name: "demo", title: "Start Linux", stages: [.configure, .image, .boot, .shell, .refresh])
    task.advance(.image)
    task.download = Download(
      source: URL(string: "https://example.org")!, bytes: 400, total: 1000, rate: 100)
    precondition(task.download?.fraction == 0.4 && task.download!.summary.contains("6s left"))
    precondition(task.download?.badge == "40%" && task.download?.speed != nil)
    task.download?.total = nil
    precondition(task.download?.badge == nil && task.download?.indicator.isEmpty == false)
    precondition(task.download?.fraction == nil && task.download!.summary.contains("received"))
    task.received("PROGRESS\t500\t1000\t250\thttps://example.org/ubuntu.img")
    precondition(task.download?.fraction == 0.5 && task.download?.rate == 250)
    task.received("PREFETCH_DONE\thttps://example.org/ubuntu.img\t1000")
    precondition(task.download == nil)
    task.received("Starting VZ")
    precondition(task.phase == .boot && task.download == nil)
    task.received("READY. Run: example")
    task.advance(.image)
    precondition(task.phase == .shell)
    print(
      "Passed restart, cancel, wrong name, confirmed removal, progress events and unknown length")
    print(
      "Passed console, profile listing, two independent PTYs, focus, close, stop, reload and start with test runtime"
    )
  }
}
