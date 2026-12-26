import SwiftUI

struct BenchSample {
  let times: [Double]
  var speed: Double { 1000 * Double(times.count) / times.reduce(0, +) }
  var median: Double {
    let sorted = times.sorted()
    return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
  }
  var p95: Double { times.sorted()[Int(ceil(Double(times.count) * 0.95)) - 1] }
  static func collect() async throws -> BenchSample {
    var latencies = [Double]()
    for _ in 0..<8 {
      try Task.checkCancellation()
      let start = DispatchTime.now().uptimeNanoseconds
      let output = try await Engine.run(["catalog"])
      let elapsed = DispatchTime.now().uptimeNanoseconds - start
      guard !output.isEmpty, elapsed > 0 else { throw CocoaError(.fileReadUnknown) }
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
        .offset(y: -103).rotationEffect(.degrees(90 + Double(i) * 6.75))
      }
      Circle().fill(Color.white).frame(width: 9, height: 9).offset(x: 128).rotationEffect(
        .degrees(270 * fraction))
    }.frame(width: 256, height: 256).rotationEffect(.degrees(135))
      .overlay {
        VStack(spacing: 6) {
          Text(value.map { String(format: "%.0f", $0) } ?? "—").font(
            .system(size: 51, weight: .semibold, design: .rounded)
          ).monospacedDigit().contentTransition(.numericText())
          Text("calls / second").font(.system(size: 14, weight: .medium)).foregroundStyle(
            Color.muted)
        }
      }
      .overlay(alignment: .bottom) {
        HStack {
          Text("0")
          Spacer()
          Text(String(Int(limit)))
        }.font(.caption.monospacedDigit()).foregroundStyle(Color.muted).frame(width: 200).padding(
          .bottom, 9)
      }.accessibilityElement(children: .combine)
  }
}

struct BenchmarkPanel: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduce
  @ViewState private var samples = [BenchSample]()
  @ViewState private var running = false
  @ViewState private var failed = false
  private let batches = 24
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
        : samples.count == batches ? "Complete" : samples.isEmpty ? "Ready" : "Stopped"
  }
  func measure() async {
    guard running else { return }
    do {
      for i in 0..<batches {
        let next = try await BenchSample.collect()
        try Task.checkCancellation()
        withAnimation(motion) { samples.append(next) }
        if i < batches - 1 { try await Task.sleep(for: .milliseconds(340)) }
      }
    } catch {
      if Task.isCancelled { return }
      failed = true
    }
    running = false
  }
  func metric(_ name: String, _ value: Double?, _ unit: String, _ icon: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon).foregroundStyle(Color.neon).frame(width: 34, height: 34).glass(
        10, 0.05)
      VStack(alignment: .leading, spacing: 4) {
        Text(name).foregroundStyle(Color.muted)
        HStack(alignment: .firstTextBaseline, spacing: 5) {
          Text(value.map { String(format: unit == "ms" ? "%.2f" : "%.0f", $0) } ?? "—").font(
            .system(size: 24, weight: .semibold, design: .rounded)
          ).monospacedDigit().contentTransition(.numericText())
          Text(unit).foregroundStyle(Color.muted).font(.caption)
        }
      }
      Spacer()
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      HStack {
        VStack(alignment: .leading, spacing: 6) {
          Cap("This Mac")
          Text("Engine performance").font(.system(size: 24, weight: .bold))
        }
        Spacer()
        HStack(spacing: 7) {
          Circle().fill(running ? Color.neon : Color.muted).frame(width: 7, height: 7)
          Text(status)
        }.padding(.horizontal, 13).frame(height: 31).glass(16, 0.055)
        Button {
          dismiss()
        } label: {
          Image(systemName: "xmark").frame(width: 30, height: 30).glass(15)
        }.keyboardShortcut(.cancelAction).accessibilityLabel("Close")
      }
      HStack(spacing: 32) {
        SpeedDial(value: running ? samples.last?.speed : aggregate?.speed, limit: limit)
        VStack(spacing: 16) {
          metric("Median latency", aggregate?.median, "ms", "timer")
          Divider()
          metric("95th percentile", aggregate?.p95, "ms", "waveform.path.ecg")
          Divider()
          metric("Peak speed", samples.isEmpty ? nil : peak, "calls/s", "bolt.fill")
        }.padding(18).frame(width: 224).glass(18, 0.045)
      }.frame(maxWidth: .infinity).padding(.top, 4)
      VStack(spacing: 9) {
        HStack {
          Text("Speed history").fontWeight(.medium)
          Spacer()
          Text("\(samples.count * 8) / \(batches * 8) calls").monospacedDigit().foregroundStyle(
            Color.muted)
        }
        HStack(alignment: .bottom, spacing: 5) {
          ForEach(0..<batches, id: \.self) { i in
            Capsule().fill(i < samples.count ? Color.neon.opacity(0.84) : Color.white.opacity(0.14))
              .frame(height: i < samples.count ? max(4, 40 * samples[i].speed / limit) : 4)
          }
        }.frame(height: 40, alignment: .bottom)
      }.padding(15).glass(14, 0.035)
      HStack(spacing: 18) {
        Text(
          failed
            ? "The local engine couldn’t load the catalog. Check the app installation and retry."
            : "Times each Rust engine launch and catalog read on macOS. Lower latency is better. No VM or network needed."
        )
        .font(.system(size: 13)).foregroundStyle(Color.muted).lineSpacing(2).fixedSize(
          horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Button {
          if !running {
            samples = []
            failed = false
          }
          running.toggle()
        } label: {
          Label(
            running ? "Stop test" : samples.isEmpty ? "Run test" : "Run again",
            systemImage: running ? "stop.fill" : "play.fill")
        }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
      }
    }.padding(26).frame(width: 616).background(Color.black).preferredColorScheme(.dark).buttonStyle(
      .plain
    ).tint(Color.neon)
      .task(id: running) { await measure() }
  }
}
