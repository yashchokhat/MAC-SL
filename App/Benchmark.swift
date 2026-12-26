import SwiftUI

// One identical workload in each Linux guest, independent of host shell startup.
enum ShellBenchmark {
  static let script = """
    import statistics,subprocess,timeit
    def launch(): subprocess.run(["/bin/true"],check=True)
    launch()
    print(round(statistics.median(timeit.repeat(launch,number=50,repeat=5))*1000/50,3))
    """
  static var command: String { "python3 -c '" + script + "'" }
  static func result(_ raw: String) -> Double? {
    guard
      let n = Double(
        raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
      ), n.isFinite, n >= 0.001, n <= 60000
    else { return nil }
    return n
  }
  static func format(_ n: Double) -> String { String(format: "%.3f ms", n) }
}
struct BenchmarkPanel: View {
  @ObservedObject var store: Workspace
  @Environment(\.dismiss) private var dismiss
  @AppStorage("perf.local.ms.1") private var local = 0.0
  @AppStorage("perf.local.name.1") private var source = ""
  @AppStorage("perf.wsl.ms.1") private var remote = 0.0
  @ViewState private var input = ""
  @ViewState private var selection = ""
  @ViewState private var running = false
  @ViewState private var copied = false
  @ViewState private var message = ""
  var machines: [Machine] { store.machines.filter(\.running) }
  func measure() {
    guard !running, let vm = machines.first(where: { $0.id == selection }) else { return }
    running = true
    message = ""
    Task {
      defer { running = false }
      do {
        let log = try await Engine.run([
          "shell", vm.id, "--", "python3", "-c", ShellBenchmark.script,
        ])
        guard let line = log.split(whereSeparator: { $0.isNewline }).last,
          let number = ShellBenchmark.result(String(line))
        else {
          message = "Unexpected result. Check that Python 3 works in the guest."
          return
        }
        source = vm.id + " · " + vm.distro.name + " " + vm.distro.version
        local = number
      } catch { message = "Couldn’t run the test. Check Python 3 and the connection to \(vm.id)." }
    }
  }
  func row(_ name: String, _ value: Double, _ color: Color) -> some View {
    HStack(spacing: 13) {
      Text(name).frame(width: 66, alignment: .leading)
      GeometryReader { geo in
        ZStack(alignment: .leading) {
          Capsule().fill(.white.opacity(0.08))
          Capsule().fill(color).frame(width: geo.size.width * value / max(0.001, local, remote))
        }
      }.frame(height: 7)
      Text(value > 0 ? ShellBenchmark.format(value) : "No result").monospacedDigit().frame(
        width: 102, alignment: .trailing)
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text("Linux process benchmark").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.buttonStyle(QuietButton()).disabled(running).keyboardShortcut(
          .defaultAction)
      }
      Text(
        "Measure the time to launch /bin/true in a running guest. The result is the median of five batches of 50 launches, in milliseconds per process. Lower is faster."
      ).foregroundStyle(Color.muted).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
      VStack(spacing: 17) {
        row("MAC-SL", local, .neon)
        row("WSL 2", remote, .white.opacity(0.8))
      }.padding(18).glass(12, 0.05)
      if local > 0 { Text("Measured on " + source).font(.caption).foregroundStyle(Color.muted) }
      Cap("Run on this Mac")
      if machines.isEmpty {
        Text("Start a machine with Python 3, then open Benchmark from the sidebar.")
          .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
      } else {
        HStack {
          Picker("Machine", selection: $selection) {
            ForEach(machines) { m in Text(m.id).tag(m.id) }
          }.labelsHidden().disabled(running)
          Button {
            measure()
          } label: {
            Label(running ? "Measuring…" : "Run test", systemImage: "speedometer")
          }.buttonStyle(QuietButton()).disabled(running || store.busy != nil)
        }
      }
      if !message.isEmpty { Text(message).foregroundStyle(Color.neon) }
      Divider()
      Cap("Compare with WSL 2")
      Text("Run the same command in a WSL 2 Linux shell with Python 3. Enter the number it prints.")
        .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
      HStack {
        Button {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(ShellBenchmark.command, forType: .string)
          copied = true
        } label: {
          Label(
            copied ? "Copied" : "Copy command", systemImage: copied ? "checkmark" : "doc.on.doc")
        }.buttonStyle(QuietButton())
        TextField("WSL 2 result", text: $input).textFieldStyle(.plain).padding(9).glass(8)
        Text("ms")
        Button("Save") { remote = ShellBenchmark.result(input) ?? 0 }.disabled(
          ShellBenchmark.result(input) == nil
        ).buttonStyle(QuietButton())
      }
      Text(
        "Hardware, load and Python versions affect results. This test measures process launches only."
      ).font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
      HStack {
        Button("Clear results") {
          source = ""
          local = 0
          remote = 0
          input = ""
        }.disabled(running).foregroundStyle(Color.neon)
        Spacer()
        Link(
          "WSL 2 architecture ↗",
          destination: URL(string: "https://learn.microsoft.com/windows/wsl/about")!)
      }
    }.padding(28).frame(width: 535).background(Color.black).preferredColorScheme(.dark).buttonStyle(
      .plain
    ).tint(Color.neon)
      .interactiveDismissDisabled(running)
      .onAppear {
        selection =
          machines.first(where: { $0.id == store.selected })?.id ?? machines.first?.id ?? ""
        if remote > 0 { input = String(remote) }
      }
  }
}
