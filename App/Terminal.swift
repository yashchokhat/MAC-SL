import AppKit
import Darwin
import SwiftUI

// A small VT100 screen. Retain parser state across read boundaries and avoid
// publishing individual characters to SwiftUI during large command outputs.
struct Console {
  struct Cell {
    var glyph = " "
    var fg = 7, bg = -1
    var bold = false
  }
  var columns = 80, rows = 24
  var line: [Cell] { Array(repeating: Cell(), count: columns) }
  var screen = [[Cell]](), history = [[Cell]]()
  var savedScreen: [[Cell]]?
  var x = 0, y = 0, savedX = 0, savedY = 0
  var style = Cell()
  var state = 0, seq = "", osc = ""
  var onOSC: ((String) -> Void)?
  var bytes = [UInt8]()
  var visible = true
  var promptLine: String {
    String(screen[y].prefix(x).map(\.glyph).joined().trimmingCharacters(in: .whitespaces))
  }
  init() { screen = Array(repeating: line, count: rows) }
  mutating func resize(_ w: Int, _ h: Int) {
    guard columns != w || rows != h else { return }
    columns = w
    rows = h
    if savedScreen == nil && y >= rows {
      let count = y - rows + 1
      history.append(contentsOf: screen.prefix(count))
      screen.removeFirst(count)
      y -= count
    }
    screen = fit(screen)
    if let old = savedScreen { savedScreen = fit(old) }
    clamp()
  }
  func fit(_ lines: [[Cell]]) -> [[Cell]] {
    var result = lines.prefix(rows).map {
      Array($0.prefix(columns)) + Array(repeating: Cell(), count: max(0, columns - $0.count))
    }
    while result.count < rows { result.append(line) }
    return result
  }
  mutating func clamp() {
    x = min(max(0, x), columns - 1)
    y = min(max(0, y), rows - 1)
  }
  mutating func newline() {
    if y + 1 < rows {
      y += 1
      return
    }
    let first = screen.removeFirst()
    if savedScreen == nil {
      history.append(first)
      if history.count > 1200 { history.removeFirst(200) }
    }
    screen.append(line)
  }
  mutating func consume(_ data: Data) {
    bytes.append(contentsOf: data)
    var end = bytes.count
    if let i = bytes.lastIndex(where: { $0 & 0xc0 != 0x80 }) {
      let b = bytes[i]
      let need = b < 0xc0 ? 1 : b < 0xe0 ? 2 : b < 0xf0 ? 3 : 4
      if end - i < need { end = i }
    }
    let text = String(decoding: bytes[..<end], as: UTF8.self)
    bytes = Array(bytes[end...])
    for s in text.unicodeScalars {
      let n = s.value
      if state == 3 {
        if n == 7 {
          let payload = osc
          osc = ""
          state = 0
          onOSC?(payload)
        } else if n == 27 {
          osc = ""
          state = 4
        } else if osc.count < 512 {
          osc.unicodeScalars.append(s)
        }
        continue
      }
      if state == 4 {
        state = 0
        continue
      }
      if n == 27 {
        state = 1
        continue
      }
      if state == 1 {
        state = 0
        switch s {
        case "[":
          state = 2
          seq = ""
        case "]", "P":
          state = 3
          osc = ""
        case "(", ")": state = 4
        case "7":
          savedX = x
          savedY = y
        case "8":
          x = savedX
          y = savedY
          clamp()
        case "D": newline()
        case "M":
          if y > 0 {
            y -= 1
          } else {
            screen.insert(line, at: 0)
            screen.removeLast()
          }
        default: break
        }
        continue
      }
      if state == 2 {
        if (64...126).contains(n) {
          state = 0
          control(s)
        } else if seq.count < 100 {
          seq.unicodeScalars.append(s)
        } else {
          state = 0
        }
        continue
      }
      switch n {
      case 8: x = max(0, x - 1)
      case 9: x = min(columns - 1, (x / 8 + 1) * 8)
      case 10...12: newline()
      case 13: x = 0
      case 0...31, 127: break
      default:
        if x >= columns {
          x = 0
          newline()
        }
        style.glyph = String(s)
        screen[y][x] = style
        x += 1
      }
    }
  }
  mutating func control(_ c: UnicodeScalar) {
    let values = seq.trimmingCharacters(in: CharacterSet(charactersIn: "?>")).components(
      separatedBy: ";"
    ).map { Int($0) ?? 0 }
    let a = values[0]
    let k = max(1, min(a, 9999))
    clamp()
    switch c {
    case "A": y -= k
    case "B": y += k
    case "C": x += k
    case "D": x -= k
    case "G": x = k - 1
    case "d": y = k - 1
    case "H", "f":
      y = k - 1
      x = values.count > 1 ? max(1, values[1]) - 1 : 0
    case "J":
      if a == 2 || a == 3 {
        screen = Array(repeating: line, count: rows)
        if a == 3 { history = [] }
      } else if a == 0 {
        for j in y..<rows { for i in (j == y ? x : 0)..<columns { screen[j][i] = Cell() } }
      } else if a == 1 {
        for j in 0...y { for i in 0...(j == y ? x : columns - 1) { screen[j][i] = Cell() } }
      }
    case "K":
      for i in (a == 0 ? x : 0)..<(a == 1 ? x + 1 : columns) { screen[y][i] = Cell() }
    case "P":
      for _ in 0..<min(k, columns - x) {
        screen[y].remove(at: x)
        screen[y].append(Cell())
      }
    case "@":
      for _ in 0..<min(k, columns - x) {
        screen[y].insert(Cell(), at: x)
        screen[y].removeLast()
      }
    case "X": for i in x..<min(columns, x + k) { screen[y][i] = Cell() }
    case "L":
      for _ in 0..<min(k, rows - y) {
        screen.insert(line, at: y)
        screen.removeLast()
      }
    case "M":
      for _ in 0..<min(k, rows - y) {
        screen.remove(at: y)
        screen.append(line)
      }
    case "s":
      savedX = x
      savedY = y
    case "u":
      x = savedX
      y = savedY
    case "h", "l":
      if a == 25 { visible = c == "h" }
      if [47, 1047, 1049].contains(a) {
        if c == "h" && savedScreen == nil {
          savedScreen = screen
          savedX = x
          savedY = y
          x = 0
          y = 0
          screen = Array(repeating: line, count: rows)
        } else if c == "l", let old = savedScreen {
          screen = old
          savedScreen = nil
          x = savedX
          y = savedY
        }
      }
    case "m":
      var i = 0
      while i < values.count {
        let v = values[i]
        switch v {
        case 0: style = Cell()
        case 1: style.bold = true
        case 22: style.bold = false
        case 30...37: style.fg = v - 30
        case 90...97: style.fg = v - 90
        case 40...47: style.bg = v - 40
        case 100...107: style.bg = v - 100
        case 39: style.fg = 7
        case 49: style.bg = -1
        case 38, 48:
          if i + 2 < values.count, values[i + 1] == 5 {
            if v == 38 {
              style.fg = abs(values[i + 2] % 8)
            } else {
              style.bg = abs(values[i + 2] % 8)
            }
            i += 2
          } else if i + 4 < values.count, values[i + 1] == 2 {
            i += 4
          }
        default: break
        }
        i += 1
      }
    default: break
    }
    clamp()
  }
}

// A check owns only the bytes between its echoed line and the next shell prompt.
// Never use the user's existing screen, scrollback or subsequent input as a result.
struct TerminalObservation {
  let prompt: String
  private var output = Console()
  private var echoed = false
  private var count = 0

  init(prompt: String, columns: Int) {
    self.prompt = prompt
    output.resize(max(160, columns), 24)
  }

  mutating func consume(_ data: Data) throws -> String? {
    count += data.count
    guard count <= 32_768 else { throw AgentIssue("Output too large. Review it in the terminal.") }
    if !echoed {
      guard let newline = data.firstIndex(of: 10) else { return nil }
      echoed = true
      output.consume(data.dropFirst(data.distance(from: data.startIndex, to: newline) + 1))
    } else {
      output.consume(data)
    }
    guard output.savedScreen == nil else { throw AgentIssue("Interactive program opened. Check stopped.") }
    guard output.promptLine == prompt else { return nil }
    let lines = output.history + output.screen.prefix(output.y)
    let result = lines.map { $0.map(\.glyph).joined().replacingOccurrences(
      of: " +$", with: "", options: .regularExpression) }.joined(separator: "\n")
    let text = String(result.unicodeScalars.filter {
      $0 == "\n" || (!CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format)
    }).trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? "(No output)" : String(text.prefix(4000)) + (text.count > 4000 ? "\n[truncated]" : "")
  }
}

@MainActor final class Session: ObservableObject, Identifiable {
  let id = UUID(), machine: String, index: Int
  let remote: SSHDestination?
  let tool: LabTool?
  let localTitle: String?
  let customCommand: String?
  var console = Console()
  private var master: FileHandle?, process: Process?
  private var dirty = false
  private var editingLine = false
  private var awaitingEcho = false
  private var observation: TerminalObservation?
  private var completion: ((Result<String, Error>) -> Void)?
  private var checkTimeout: Task<Void, Never>?
  weak var keyboard: KeyboardView?

  var acceptsAgent: Bool {
    remote == nil && tool == nil && localTitle == nil && customCommand == nil
  }

  func runApproved(_ check: GuestCheck, machine expected: String,
                   completion: @escaping (Result<String, Error>) -> Void) throws {
    guard acceptsAgent, machine == expected, !ended, master != nil, process?.isRunning == true,
          observation == nil, console.savedScreen == nil, console.visible, !editingLine,
          !awaitingEcho, console.x < console.columns,
          console.screen[console.y].dropFirst(console.x).allSatisfy({ $0.glyph == " " }),
          let last = console.promptLine.last, "$#%❯➜".contains(last)
    else { throw AgentIssue("Return to an empty Linux shell prompt in this tab, then try again.") }
    observation = TerminalObservation(prompt: console.promptLine, columns: console.columns)
    self.completion = completion
    checkTimeout = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(20)) } catch { return }
      self?.cancelObservation("No matching prompt returned. Check the terminal.")
    }
    if let keyboard { keyboard.window?.makeFirstResponder(keyboard) }
    write(check.command + "\r")
  }

  private func finishObservation(_ result: Result<String, Error>) {
    let handler = completion
    completion = nil
    observation = nil
    checkTimeout?.cancel()
    checkTimeout = nil
    handler?(result)
  }

  func cancelObservation(_ reason: String = "Terminal input changed. Output was not shared.") {
    if observation != nil { finishObservation(.failure(AgentIssue(reason))) }
  }
  @Published var revision = 0
  @Published var ended = false
  @Published var loadingMessage: String?
  init(
    machine: String, index: Int, remote: SSHDestination? = nil, tool: LabTool? = nil,
    localTitle: String? = nil, customCommand: String? = nil
  ) {
    self.remote = remote
    self.tool = tool
    self.localTitle = localTitle
    self.customCommand = customCommand
    self.machine = machine
    self.index = index
  }
  func connect() {
    disconnect()
    ended = false
    loadingMessage = tool.map { "Preparing \($0.name)…" }
    console = Console()
    console.onOSC = { [weak self] payload in
      guard let self else { return }
      if payload.hasPrefix("999;LOAD:") {
        self.loadingMessage = String(payload.dropFirst("999;LOAD:".count))
      } else if payload == "999;READY" {
        self.loadingMessage = nil
      }
    }
    revision += 1
    var m: Int32 = 0
    var s: Int32 = 0
    var size = winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
    guard openpty(&m, &s, nil, nil, &size) == 0 else {
      ended = true
      return
    }
    let output = FileHandle(fileDescriptor: m, closeOnDealloc: true)
    let slave = FileHandle(fileDescriptor: s, closeOnDealloc: true)
    let task = Process()
    var env = ProcessInfo.processInfo.environment
    if let customCommand {
      task.executableURL = URL(fileURLWithPath: "/bin/sh")
      task.arguments = ["-c", customCommand]
      env["TERM"] = "xterm-256color"
      env["PATH"] =
        "/opt/homebrew/bin:/usr/local/bin:/Applications/Docker.app/Contents/Resources/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    } else {
      task.executableURL = Engine.url
      task.arguments = remote?.arguments ?? ["tty", machine]
      env["TERM"] = "xterm"
    }
    task.environment = env
    task.standardInput = slave
    task.standardOutput = slave
    task.standardError = slave
    master = output
    process = task
    task.terminationHandler = { [weak self] p in
      DispatchQueue.main.async {
        guard let self, self.process === p else { return }
        self.loadingMessage = nil
        self.ended = true
        self.cancelObservation("Terminal disconnected.")
      }
    }
    do {
      try task.run()
      try? slave.close()
      output.readabilityHandler = { [weak self] f in
        let data = f.availableData
        if data.isEmpty {
          f.readabilityHandler = nil
          return
        }
        DispatchQueue.main.async {
          guard let self, self.master === f else { return }
          self.console.consume(data)
          if self.awaitingEcho && data.contains(10) { self.awaitingEcho = false }
          if self.observation != nil {
            do {
              if let text = try self.observation?.consume(data) { self.finishObservation(.success(text)) }
            } catch { self.finishObservation(.failure(error)) }
          }
          if !self.dirty {
            self.dirty = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) {
              self.revision += 1
              self.dirty = false
            }
          }
        }
      }
    } catch {
      console.consume(Data(error.localizedDescription.utf8))
      loadingMessage = nil
      ended = true
    }
  }
  func clearHistory() {
    console.history.removeAll()
    revision += 1
  }
  func clearScreen() {
    console.screen = Array(repeating: console.line, count: console.rows)
    console.x = 0
    console.y = 0
    console.history.removeAll()
    revision += 1
    if !ended { send("\u{0c}") }
  }
  func disconnect() {
    cancelObservation("Terminal disconnected.")
    editingLine = false
    awaitingEcho = false
    master?.readabilityHandler = nil
    master = nil
    if process?.isRunning == true { process?.terminate() }
    process = nil
  }
  private let writes = DispatchQueue(label: "macsl.pty.write")
  func send(_ text: String) {
    cancelObservation()
    if !text.isEmpty {
      awaitingEcho = text.hasSuffix("\r") || text.hasSuffix("\n") || text.hasSuffix("\u{03}")
      editingLine = !awaitingEcho && !text.hasSuffix("\u{15}") && text != "\u{0c}"
    }
    write(text)
  }
  private func write(_ text: String) {
    guard let h = master, !ended else { return }
    writes.async { try? h.write(contentsOf: Data(text.utf8)) }
  }
  func resize(_ width: CGFloat, _ height: CGFloat, cellWidth: CGFloat, cellHeight: CGFloat) {
    let cols = min(500, max(20, Int((width - 6) / cellWidth)))
    let rows = min(180, max(4, Int(height / cellHeight)))
    guard cols != console.columns || rows != console.rows else { return }
    console.resize(cols, rows)
    var size = winsize(ws_row: UInt16(rows), ws_col: UInt16(cols), ws_xpixel: 0, ws_ypixel: 0)
    if let h = master { _ = ioctl(h.fileDescriptor, TIOCSWINSZ, &size) }
  }
}

final class KeyboardView: NSTextView {
  weak var session: Session?
  override func paste(_ sender: Any?) {
    if let text = NSPasteboard.general.string(forType: .string) { session?.send(text) }
  }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "v" {
      paste(nil)
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
  override func keyDown(with event: NSEvent) {
    if event.modifierFlags.contains(.command) {
      super.keyDown(with: event)
      return
    }
    let keys: [UInt16: String] = [
      123: "\u{1b}[D", 124: "\u{1b}[C", 125: "\u{1b}[B", 126: "\u{1b}[A", 51: "\u{7f}",
      117: "\u{1b}[3~", 115: "\u{1b}[H", 119: "\u{1b}[F", 116: "\u{1b}[5~", 121: "\u{1b}[6~",
      36: "\r", 76: "\r", 53: "\u{1b}", 48: "\t",
    ]
    if let key = keys[event.keyCode] {
      session?.send(key)
    } else if let text = event.characters {
      session?.send(text)
    }
  }
}
struct ConsoleView: NSViewRepresentable {
  @ObservedObject var session: Session
  let size: CGSize
  @AppStorage("terminalFont") private var fontSize = 14
  static let colors: [NSColor] = [
    .darkGray, .white, NSColor(Color.neon), .lightGray, NSColor(Color.neon), .white,
    NSColor(Color.neon), .white,
  ]
  final class Coordinator {
    var cachedSize = 0
    var regularFont = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
    var boldFont = NSFont.monospacedSystemFont(ofSize: 14, weight: .bold)
    var cellWidth: CGFloat = 8
    var cellHeight: CGFloat = 17
    var lastRevision = -1
    var lastBounds = CGSize.zero
    var attrCache = [Int: [NSAttributedString.Key: Any]]()
    func syncFont(_ size: Int) {
      guard cachedSize != size else { return }
      cachedSize = size
      regularFont = NSFont.monospacedSystemFont(ofSize: CGFloat(size), weight: .regular)
      boldFont = NSFont.monospacedSystemFont(ofSize: CGFloat(size), weight: .bold)
      cellWidth = ("M" as NSString).size(withAttributes: [.font: regularFont]).width
      cellHeight = ceil(NSLayoutManager().defaultLineHeight(for: regularFont))
      attrCache.removeAll(keepingCapacity: true)
    }
    func attributes(for key: Int) -> [NSAttributedString.Key: Any] {
      if let cached = attrCache[key] { return cached }
      var attrs: [NSAttributedString.Key: Any] = [
        .font: key >= 128 ? boldFont : regularFont,
        .foregroundColor: ConsoleView.colors[key % 8],
      ]
      let bg = (key % 128) / 8 - 1
      if bg >= 0 { attrs[.backgroundColor] = ConsoleView.colors[bg] }
      if key >= 256 {
        attrs[.backgroundColor] = NSColor(Color.neon)
        attrs[.foregroundColor] = NSColor.black
      }
      attrCache[key] = attrs
      return attrs
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSScrollView()
    let view = KeyboardView()
    view.session = session
    session.keyboard = view
    view.drawsBackground = false
    view.isEditable = false
    view.isSelectable = true
    view.isVerticallyResizable = true
    view.autoresizingMask = [.width]
    view.textContainer?.lineFragmentPadding = 0
    view.textContainer?.widthTracksTextView = true
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .overlay
    scroll.documentView = view
    DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
    return scroll
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let view = scroll.documentView as? KeyboardView else { return }
    let coord = context.coordinator
    let fontChanged = coord.cachedSize != fontSize
    coord.syncFont(fontSize)
    session.resize(size.width, size.height, cellWidth: coord.cellWidth, cellHeight: coord.cellHeight)
    guard fontChanged || coord.lastRevision != session.revision || coord.lastBounds != size else {
      return
    }
    coord.lastRevision = session.revision
    coord.lastBounds = size
    let console = session.console
    let result = NSMutableAttributedString()
    var line = ""
    line.reserveCapacity(console.columns * 4)
    var last = -1
    func flush() {
      guard !line.isEmpty else { return }
      result.append(NSAttributedString(string: line, attributes: coord.attributes(for: last)))
      line.removeAll(keepingCapacity: true)
    }
    let lines = (console.savedScreen == nil ? console.history : []) + console.screen
    for (j, row) in lines.enumerated() {
      let cursor =
        console.visible && j == lines.count - console.rows + console.y
        ? min(console.x, console.columns - 1) : -1
      let end = max(cursor, row.lastIndex(where: { $0.glyph != " " || $0.bg >= 0 }) ?? -1)
      if j > 0 { line += "\n" }
      for i in 0..<(end + 1) {
        let cell = row[i]
        let key = cell.fg + 8 * (cell.bg + 1) + (cell.bold ? 128 : 0) + (i == cursor ? 256 : 0)
        if key != last {
          flush()
          last = key
        }
        line += cell.glyph
      }
      if last < 0 { last = 7 }
    }
    flush()
    view.textStorage?.setAttributedString(result)
    view.scrollRangeToVisible(NSRange(location: result.length, length: 0))
  }
}
struct TerminalPane: View {
  @ObservedObject var session: Session
  var body: some View {
    VStack(spacing: 10) {
      GeometryReader { geo in ConsoleView(session: session, size: geo.size) }
      if session.ended {
        HStack {
          Text("Shell disconnected").foregroundStyle(Color.muted)
          Spacer()
          Button("Reconnect") { session.connect() }.padding(8).glass(10)
        }
      }
    }.padding(16).background(Color.black, in: RoundedRectangle(cornerRadius: 15))
      .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.12)).allowsHitTesting(false))
  }
}
