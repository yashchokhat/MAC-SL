import Foundation

struct Download {
  let source: URL
  var bytes: Int64
  var total: Int64?
  var rate: Double?
  var fraction: Double? {
    guard let total, total >= bytes, total > 0 else { return nil }
    return Double(bytes) / Double(total)
  }
  var badge: String? {
    fraction.map { "\(Int(($0*100).rounded(.down)))%" }
  }
  var indicator: String {
    badge ?? ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
  }
  var speed: String? {
    guard let rate, rate.isFinite, rate >= 1, rate < Double(Int64.max) else { return nil }
    return ByteCountFormatter.string(fromByteCount: Int64(rate), countStyle: .file) + "/s"
  }
  var summary: String {
    func amount(_ value: Int64) -> String {
      ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
    var parts = [amount(bytes) + (fraction != nil ? " of " + amount(total!) : " received")]
    if let rate, let speed {
      parts.append(speed)
      if let total, total > bytes {
        let secs = Int(min(31_536_000, Double(total - bytes) / rate))
        parts.append(secs >= 60 ? "~\(secs/60)m \(secs%60)s left" : "~\(max(1,secs))s left")
      }
    }
    return parts.joined(separator: "   ·   ")
  }
  static func sample(_ name: String, home: URL? = nil, since: Date? = nil) async -> Download? {
    await Task.detached(priority: .utility) {
      let fm = FileManager.default
      let baseHome = home ?? fm.homeDirectoryForCurrentUser
      // Check Native VZ image cache first (`~/.mac-sl/cache/images/*/image.part`)
      let vzCache = baseHome.appendingPathComponent(".mac-sl/cache/images")
      if let vzItems = try? fm.contentsOfDirectory(at: vzCache, includingPropertiesForKeys: nil) {
        var latestVZ: (Date, Download)?
        for folder in vzItems {
          let part = folder.appendingPathComponent("image.part")
          guard
            let info = try? part.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
            let bytes = info.fileSize, let date = info.contentModificationDate,
            since == nil || date >= since!,
            let link = try? String(contentsOf: folder.appendingPathComponent("url.txt"), encoding: .utf8)
              .trimmingCharacters(in: .whitespacesAndNewlines),
            let url = URL(string: link), url.scheme == "https",
            latestVZ == nil || date > latestVZ!.0
          else { continue }
          latestVZ = (date, Download(source: url, bytes: Int64(bytes)))
        }
        if let found = latestVZ?.1 { return found }
      }
      // Legacy Lima cache fallback
      let config = baseHome.appendingPathComponent(".mac-sl/vms/\(name)/lima.yaml")
      guard let yaml = try? String(contentsOf: config, encoding: .utf8),
        let cache =
          (home?.appendingPathComponent("Library/Caches")
          ?? fm.urls(for: .cachesDirectory, in: .userDomainMask).first)?
          .appendingPathComponent("lima/download/by-url-sha256"),
        let items = try? fm.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)
      else { return nil }
      var latest: (Date, Download)?
      for folder in items {
        let part = folder.appendingPathComponent("data.part")
        guard
          let info = try? part.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
          let bytes = info.fileSize, let date = info.contentModificationDate,
          since == nil || date >= since!,
          let link = try? String(contentsOf: folder.appendingPathComponent("url"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
          let url = URL(string: link), url.scheme == "https", yaml.contains(link),
          latest == nil || date > latest!.0
        else { continue }
        latest = (date, Download(source: url, bytes: Int64(bytes)))
      }
      return latest?.1
    }.value
  }
  static func contentLength(_ url: URL) async -> Int64? {
    var req = URLRequest(url: url, timeoutInterval: 8)
    req.httpMethod = "HEAD"
    req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    if let (_, response) = try? await URLSession.shared.data(for: req),
      let http = response as? HTTPURLResponse, http.statusCode == 200,
      http.expectedContentLength > 0
    {
      return http.expectedContentLength
    }
    guard !Task.isCancelled else { return nil }
    // Some image mirrors only publish the size on a range response.
    req.httpMethod = "GET"
    req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
    guard let (stream, response) = try? await URLSession.shared.bytes(for: req) else { return nil }
    defer { stream.task.cancel() }
    guard let http = response as? HTTPURLResponse else { return nil }
    if http.statusCode == 200, http.expectedContentLength > 0 { return http.expectedContentLength }
    guard http.statusCode == 206, let range = http.value(forHTTPHeaderField: "Content-Range") else {
      return nil
    }
    return rangeTotal(range)
  }
  static func rangeTotal(_ range: String) -> Int64? {
    guard range.lowercased().hasPrefix("bytes 0-0/"),
      let n = Int64(range.dropFirst("bytes 0-0/".count)), n > 0
    else { return nil }
    return n
  }
}

enum MachineAction: String, Identifiable {
  case stop = "Save & Stop"
  case restart = "Restart"
  case reset = "Factory reset"
  case delete = "Delete machine"
  var id: String { rawValue }
  var icon: String {
    switch self {
    case .stop: "stop.fill"
    case .restart: "arrow.clockwise"
    case .reset: "arrow.counterclockwise"
    case .delete: "trash"
    }
  }
}
struct Confirmation: Identifiable {
  let id = UUID()
  let action: MachineAction, machine: Machine
  var requiresName: Bool { action == .delete || action == .reset }
  func accepts(_ typed: String) -> Bool { !requiresName || typed == machine.id }
}

struct Activity: Identifiable {
  enum Phase: String {
    case configure = "Create machine"
    case image = "Prepare Linux image"
    case boot = "Boot Linux"
    case shell = "Prepare shell"
    case desktop = "Set up Linux desktop"
    case llm = "Set up LLM provider"
    case stop = "Shut down Linux"
    case edit = "Update machine"
    case clone = "Clone machine"
    case reset = "Factory reset"
    case delete = "Delete machine"
    case refresh = "Refresh machines"
  }
  let id = UUID(), began = Date()
  let name: String, title: String, stages: [Phase]
  var step = 0, lines = [String]()
  var download: Download?
  var llmProgress: (fraction: Double?, label: String, detail: String)?
  var phase: Phase { stages[step] }
  var label: String {
    if let llm = llmProgress { return llm.label }
    return download != nil ? "Download Linux image" : phase.rawValue
  }
  mutating func advance(_ stage: Phase) {
    guard let i = stages.firstIndex(of: stage), i > step else { return }
    step = i
    download = nil
    if stage != .llm { llmProgress = nil }
  }
  mutating func received(_ text: String) {
    let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !message.isEmpty else { return }
    if message.hasPrefix("PROGRESS:") {
      let parts = message.split(separator: ":", maxSplits: 2)
      if parts.count == 3, let pct = Int(parts[1]) {
        let frac: Double? = pct >= 0 ? min(1.0, max(0.0, Double(pct) / 100.0)) : nil
        let detail = String(parts[2])
        llmProgress = (
          fraction: frac,
          label: pct >= 0 ? "Downloading Ollama · \(pct)%" : "Downloading Ollama…",
          detail: detail
        )
        return
      }
    }
    if message.hasPrefix("PROGRESS\t") {
      let parts = message.split(separator: "\t")
      if parts.count >= 5,
        let bytes = Int64(parts[1]),
        let total = Int64(parts[2]),
        let rate = Double(parts[3]),
        let url = URL(string: String(parts[4]))
      {
        advance(.image)
        download = Download(
          source: url, bytes: bytes, total: total > 0 ? total : nil, rate: rate > 0 ? rate : nil)
      }
      return
    }
    if message.hasPrefix("CACHE_HIT\t") || message.hasPrefix("PREFETCH_DONE\t") {
      download = nil
      return
    }
    if message == "PREFETCH_SKIP" { return }
    lines.append(String(message.suffix(480)))
    if lines.count > 60 { lines.removeFirst() }
    guard phase == .image || phase == .boot else { return }
    let value = message.lowercased()
    if value.contains("starting vz") || value.contains("starting host agent")
      || value.contains("waiting for the requirement") || value.contains("ssh local port")
    {
      advance(.boot)
    }
    if value.contains("ssh is ready") || value.contains("the final requirement")
      || value.contains("ready. run")
    {
      advance(.shell)
    }
  }
}
