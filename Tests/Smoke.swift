import Foundation

@main struct Smoke {
  @MainActor static func main() async throws {
    precondition(ShellBenchmark.result("0.307\n") == 0.307)
    precondition(ShellBenchmark.result("NaN") == nil && ShellBenchmark.result("0") == nil)
    precondition(Download.rangeTotal("bytes 0-0/596705280") == 596_705_280)
    precondition(
      Download.rangeTotal("bytes 0-0/*") == nil && Download.rangeTotal("bytes 0-0/0") == nil)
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
    precondition(reopened.focused?.id == "demo" && reopened.focused?.disk == 24)
    reopened.launch("demo")
    for _ in 0..<100 where reopened.busy != nil { try await Task.sleep(nanoseconds: 50_000_000) }
    precondition(reopened.busy == nil && reopened.error == nil && reopened.focused?.running == true)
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
