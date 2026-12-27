import AppKit
import SwiftUI

enum BenchSuite: String, CaseIterable, Identifiable {
  case catalog = "Catalog"
  case list = "VM List"
  case host = "Telemetry"
  case hypervisor = "Hypervisor"
  var id: String { rawValue }
  var args: [String] {
    switch self {
    case .catalog: ["catalog"]
    case .list: ["list"]
    case .host: ["host-resources"]
    case .hypervisor: ["vz-check"]
    }
  }
  var detail: String {
    switch self {
    case .catalog: "Rust CLI launch & 49-template catalog read"
    case .list: "<1 ms VM state & PID reconciliation"
    case .host: "XNU RAM & APFS free-disk probe"
    case .hypervisor: "Apple Virtualization.framework capability check"
    }
  }
}

struct BenchSample {
  let times: [Double]
  var speed: Double { 1000 * Double(times.count) / times.reduce(0, +) }
  var median: Double {
    let sorted = times.sorted()
    return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
  }
  var p95: Double { times.sorted()[Int(ceil(Double(times.count) * 0.95)) - 1] }
  static func collect(args: [String] = ["catalog"], count: Int = 8) async throws -> BenchSample {
    var latencies = [Double]()
    for _ in 0..<count {
      try Task.checkCancellation()
      let start = DispatchTime.now().uptimeNanoseconds
      let output = try await Engine.run(args)
      let elapsed = DispatchTime.now().uptimeNanoseconds - start
      guard elapsed > 0, (args == ["list"] || !output.isEmpty) else {
        throw CocoaError(.fileReadUnknown)
      }
      latencies.append(Double(elapsed) / 1_000_000)
    }
    return BenchSample(times: latencies)
  }
}

private struct SpeedDial: View {
  let value: Double?, limit: Double
  var fraction: Double { min(1, (value ?? 0) / limit) }
  var body: some View {
    ZStack {
      Circle().trim(from: 0, to: 0.75).stroke(
        .white.opacity(0.09), style: StrokeStyle(lineWidth: 13, lineCap: .round))
      Circle().trim(from: 0, to: 0.75 * fraction).stroke(
        Color.neon, style: StrokeStyle(lineWidth: 13, lineCap: .round)
      )
      .shadow(color: Color.neon.opacity(0.48), radius: 9)
      ForEach(0...40, id: \.self) { i in
        Capsule().fill(.white.opacity(i % 5 == 0 ? 0.68 : 0.21)).frame(
          width: i % 5 == 0 ? 2 : 1, height: i % 5 == 0 ? 12 : 6
        )
        .offset(y: -96).rotationEffect(.degrees(90 + Double(i) * 6.75))
      }
      Circle().fill(Color.white).frame(width: 9, height: 9).offset(x: 120).rotationEffect(
        .degrees(270 * fraction))
    }.frame(width: 240, height: 240).rotationEffect(.degrees(135))
      .overlay {
        VStack(spacing: 5) {
          Text(value.map { String(format: "%.0f", $0) } ?? "—").font(
            .system(size: 48, weight: .semibold, design: .rounded)
          ).monospacedDigit().contentTransition(.numericText())
          Text("calls / second").font(.system(size: 13, weight: .medium)).foregroundStyle(
            Color.muted)
        }
      }
      .overlay(alignment: .bottom) {
        HStack {
          Text("0")
          Spacer()
          Text(String(Int(limit)))
        }.font(.caption.monospacedDigit()).foregroundStyle(Color.muted).frame(width: 190).padding(
          .bottom, 8)
      }.accessibilityElement(children: .combine)
  }
}

struct BenchmarkPanel: View {
  var embedded: Bool = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduce
  @ViewState private var selectedSuite: BenchSuite? = nil  // nil = All suites
  @ViewState private var samples = [BenchSample]()
  @ViewState private var suiteResults = [BenchSuite: BenchSample]()
  @ViewState private var running = false
  @ViewState private var failed = false
  @ViewState private var copied = false

  private var activeSuites: [BenchSuite] {
    selectedSuite.map { [$0] } ?? BenchSuite.allCases
  }
  private var totalBatches: Int {
    activeSuites.count * (selectedSuite == nil ? 4 : 16)
  }
  var peak: Double { samples.map(\.speed).max() ?? 0 }
  var limit: Double { max(50, ceil(peak / 50) * 50) }
  var aggregate: BenchSample? {
    samples.isEmpty ? nil : BenchSample(times: samples.flatMap(\.times))
  }
  var motion: Animation? { reduce ? nil : .smooth(duration: 0.29) }
  var status: String {
    running
      ? "Live"
      : failed
        ? "Interrupted"
        : samples.count == totalBatches && totalBatches > 0
          ? "Complete" : samples.isEmpty ? "Ready" : "Stopped"
  }

  func measure() async {
    guard running else { return }
    let suites = activeSuites
    let perSuite = selectedSuite == nil ? 4 : 16
    do {
      for suite in suites {
        var suiteTimes = [Double]()
        for b in 0..<perSuite {
          let next = try await BenchSample.collect(args: suite.args, count: 6)
          try Task.checkCancellation()
          suiteTimes.append(contentsOf: next.times)
          withAnimation(motion) {
            samples.append(next)
            suiteResults[suite] = BenchSample(times: suiteTimes)
          }
          if b < perSuite - 1 { try await Task.sleep(for: .milliseconds(160)) }
        }
      }
    } catch {
      if Task.isCancelled { return }
      failed = true
    }
    running = false
  }

  func copyReport() {
    var lines = ["MAC-SL Benchmark Report"]
    if let agg = aggregate {
      lines.append(
        String(
          format: "Overall: %.0f calls/s | median %.2f ms | p95 %.2f ms",
          agg.speed, agg.median, agg.p95))
    }
    for suite in BenchSuite.allCases {
      if let res = suiteResults[suite] {
        lines.append(
          String(
            format: "- %@: %.0f calls/s | median %.2f ms | p95 %.2f ms",
            suite.rawValue, res.speed, res.median, res.p95))
      }
    }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    copied = true
  }

  func metric(_ name: String, _ value: Double?, _ unit: String, _ icon: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon).foregroundStyle(Color.neon).frame(width: 34, height: 34).glass(
        10, 0.05)
      VStack(alignment: .leading, spacing: 3) {
        Text(name).font(.caption).foregroundStyle(Color.muted)
        HStack(alignment: .firstTextBaseline, spacing: 5) {
          Text(value.map { String(format: unit == "ms" ? "%.2f" : "%.0f", $0) } ?? "—").font(
            .system(size: 22, weight: .semibold, design: .rounded)
          ).monospacedDigit().contentTransition(.numericText())
          Text(unit).foregroundStyle(Color.muted).font(.caption)
        }
      }
      Spacer()
    }
  }

  var body: some View {
    let content = VStack(alignment: .leading, spacing: 16) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Cap("Apple Silicon Benchmarks")
          Text("Engine & Virtualization").font(.system(size: embedded ? 28 : 24, weight: .bold))
        }
        Spacer()
        HStack(spacing: 7) {
          Circle().fill(running ? Color.neon : Color.muted).frame(width: 7, height: 7)
          Text(status).font(.system(size: 12, weight: .medium))
        }.padding(.horizontal, 13).frame(height: 30).glass(15, 0.055)
        Button {
          dismiss()
        } label: {
          Image(systemName: "xmark").frame(width: 30, height: 30).glass(15)
        }.keyboardShortcut(.cancelAction).accessibilityLabel("Close benchmark")
      }

      // Suite selector
      HStack(spacing: 6) {
        Button("All Suites") {
          selectedSuite = nil
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(selectedSuite == nil ? Color.ink : Color.muted)
        .padding(.horizontal, 11).frame(height: 28)
        .background(selectedSuite == nil ? Color.neon : Color.clear, in: RoundedRectangle(cornerRadius: 7))
        ForEach(BenchSuite.allCases) { suite in
          let active = selectedSuite == suite
          Button(suite.rawValue) {
            selectedSuite = suite
          }
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(active ? Color.ink : Color.muted)
          .padding(.horizontal, 11).frame(height: 28)
          .background(active ? Color.neon : Color.clear, in: RoundedRectangle(cornerRadius: 7))
        }
      }
      .padding(3)
      .glass(10, 0.05)
      .disabled(running)

      HStack(spacing: 26) {
        SpeedDial(value: running ? samples.last?.speed : aggregate?.speed, limit: limit)
        VStack(spacing: 14) {
          metric("Median latency", aggregate?.median, "ms", "timer")
          Divider()
          metric("95th percentile", aggregate?.p95, "ms", "waveform.path.ecg")
          Divider()
          metric("Peak speed", samples.isEmpty ? nil : peak, "calls/s", "bolt.fill")
        }.padding(16).frame(width: 224).glass(16, 0.045)
      }.frame(maxWidth: .infinity)

      // Per-suite breakdown table
      VStack(spacing: 7) {
        ForEach(activeSuites) { suite in
          let res = suiteResults[suite]
          HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
              Text(suite.rawValue).font(.system(size: 12.5, weight: .semibold))
              Text(suite.detail).font(.caption2).foregroundStyle(Color.muted)
            }
            Spacer()
            if let res {
              Text(String(format: "%.0f/s", res.speed))
                .foregroundStyle(Color.neon)
              Text(String(format: "med %.2f ms", res.median))
                .foregroundStyle(.white)
              Text(String(format: "p95 %.2f ms", res.p95))
                .foregroundStyle(Color.muted)
            } else {
              Text("—").foregroundStyle(Color.muted)
            }
          }
          .font(.system(size: 11.5, design: .monospaced))
          .padding(.horizontal, 12).padding(.vertical, 8)
          .glass(9, 0.038)
        }
      }

      VStack(spacing: 8) {
        HStack {
          Text("Speed history").font(.system(size: 12, weight: .medium))
          Spacer()
          Text("\(samples.count * 6) / \(totalBatches * 6) calls").font(.caption).monospacedDigit()
            .foregroundStyle(Color.muted)
        }
        HStack(alignment: .bottom, spacing: 4) {
          ForEach(0..<totalBatches, id: \.self) { i in
            Capsule().fill(i < samples.count ? Color.neon.opacity(0.84) : Color.white.opacity(0.14))
              .frame(height: i < samples.count ? max(4, 34 * samples[i].speed / limit) : 4)
          }
        }.frame(height: 34, alignment: .bottom)
      }.padding(13).glass(12, 0.035)

      HStack(spacing: 12) {
        if !suiteResults.isEmpty {
          Button {
            copyReport()
          } label: {
            Label(copied ? "Copied" : "Copy Report", systemImage: copied ? "checkmark" : "doc.on.doc")
          }
          .buttonStyle(QuietButton())
        }
        if failed {
          Text("A benchmark suite failed. Verify app bundle & retry.")
            .font(.caption).foregroundStyle(Color.red)
        }
        Spacer()
        Button {
          if !running {
            samples = []
            suiteResults = [:]
            failed = false
            copied = false
          }
          running.toggle()
        } label: {
          Label(
            running ? "Stop test" : samples.isEmpty ? "Run benchmark" : "Run again",
            systemImage: running ? "stop.fill" : "play.fill")
        }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
      }
    }
    Group {
      if embedded {
        ScrollView {
          content
            .padding(.horizontal, 36)
            .padding(.vertical, 26)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
      } else {
        content
          .padding(26)
          .frame(width: 640)
          .background(Color.black)
      }
    }
    .preferredColorScheme(.dark)
    .buttonStyle(.plain)
    .tint(Color.neon)
    .task(id: running) { await measure() }
  }
}
