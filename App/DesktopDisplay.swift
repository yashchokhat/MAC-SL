import AppKit
import SwiftUI
import WebKit

private let hideNoVNCChromeScript = #"""
(function() {
  if (window.__macslInjected) return;
  window.__macslInjected = true;
  const style = document.createElement('style');
  style.textContent = `
    html, body {
      background: #000 !important;
      overflow: hidden !important;
      margin: 0 !important;
      padding: 0 !important;
      width: 100vw !important;
      height: 100vh !important;
    }
    #noVNC_control_bar_anchor,
    #noVNC_control_bar,
    #noVNC_control_bar_handle,
    #noVNC_status,
    #noVNC_transition,
    #noVNC_fallback_error,
    #noVNC_credentials_dlg,
    .noVNC_status_bar {
      display: none !important;
      visibility: hidden !important;
      pointer-events: none !important;
      opacity: 0 !important;
    }
    #noVNC_container,
    #noVNC_screen {
      width: 100vw !important;
      height: 100vh !important;
      background: #000 !important;
      margin: 0 !important;
      padding: 0 !important;
    }
    canvas {
      outline: none !important;
    }
  `;
  (document.head || document.documentElement).appendChild(style);

  window.__macslSendCombo = function(combo) {
    const canvas = document.querySelector('canvas');
    if (!canvas) return;
    canvas.focus();
    const fire = (type, key, code, keyCode, mods) => {
      canvas.dispatchEvent(new KeyboardEvent(type, {
        key, code, keyCode, which: keyCode,
        ctrlKey: !!mods.ctrl, altKey: !!mods.alt,
        shiftKey: !!mods.shift, metaKey: !!mods.meta,
        bubbles: true, cancelable: true
      }));
    };
    if (combo === 'term') {
      fire('keydown', 'Control', 'ControlLeft', 17, {ctrl: true});
      fire('keydown', 'Alt', 'AltLeft', 18, {ctrl: true, alt: true});
      fire('keydown', 't', 'KeyT', 84, {ctrl: true, alt: true});
      fire('keyup', 't', 'KeyT', 84, {ctrl: true, alt: true});
      fire('keyup', 'Alt', 'AltLeft', 18, {ctrl: true});
      fire('keyup', 'Control', 'ControlLeft', 17, {});
    } else if (combo === 'super') {
      fire('keydown', 'Meta', 'MetaLeft', 91, {meta: true});
      fire('keyup', 'Meta', 'MetaLeft', 91, {});
    } else if (combo === 'cad') {
      fire('keydown', 'Control', 'ControlLeft', 17, {ctrl: true});
      fire('keydown', 'Alt', 'AltLeft', 18, {ctrl: true, alt: true});
      fire('keydown', 'Delete', 'Delete', 46, {ctrl: true, alt: true});
      fire('keyup', 'Delete', 'Delete', 46, {ctrl: true, alt: true});
      fire('keyup', 'Alt', 'AltLeft', 18, {ctrl: true});
      fire('keyup', 'Control', 'ControlLeft', 17, {});
    } else if (combo === 'prtsc') {
      fire('keydown', 'PrintScreen', 'PrintScreen', 44, {});
      fire('keyup', 'PrintScreen', 'PrintScreen', 44, {});
    }
  };

  window.__macslApplyCredential = function(pw) {
    if (!pw) return;
    let tries = 0;
    const timer = setInterval(function() {
      tries += 1;
      const input = document.getElementById('noVNC_password_input');
      const btn = document.getElementById('noVNC_password_button')
        || document.getElementById('noVNC_credentials_button');
      if (input && btn) {
        input.value = pw;
        input.dispatchEvent(new Event('input', { bubbles: true }));
        btn.click();
        input.value = '';
        pw = '';
        clearInterval(timer);
      } else if (tries > 40) {
        pw = '';
        clearInterval(timer);
      }
    }, 150);
  };
})();
"""#

enum DisplayScaleMode: String, CaseIterable {
  case autoFit = "remote"
  case fitWindow = "scale"
  var label: String {
    switch self {
    case .autoFit: "Auto-Fit"
    case .fitWindow: "Scale"
    }
  }
  var icon: String {
    switch self {
    case .autoFit: "arrow.up.left.and.arrow.down.right"
    case .fitWindow: "rectangle.compress.vertical"
    }
  }
}

enum GuestKeyCombo: String, CaseIterable, Identifiable {
  case term = "term"
  case superKey = "super"
  case cad = "cad"
  case prtsc = "prtsc"
  var id: String { rawValue }
  var label: String {
    switch self {
    case .term: "Ctrl + Alt + T  (Terminal)"
    case .superKey: "Super  (Activities / Menu)"
    case .cad: "Ctrl + Alt + Del"
    case .prtsc: "Print Screen"
    }
  }
}

/// Manages an authenticated loopback SSH tunnel and ephemeral per-session VNC credential.
/// Credentials stay in memory only — never written to URLs, command arguments, or logs.
@MainActor final class DesktopTunnel: ObservableObject {
  @Published var localPort: Int?
  @Published var errorMessage: String?
  @Published var connecting = false

  private var process: Process?
  private var stdinPipe: Pipe?
  private var sessionPassword: String = ""
  private var currentVM: String?

  func consumeCredential() -> String {
    let pw = sessionPassword
    sessionPassword = ""
    return pw
  }

  func start(vmID: String) {
    if currentVM == vmID, localPort != nil, process?.isRunning == true {
      return
    }
    stop()
    currentVM = vmID
    connecting = true
    errorMessage = nil

    let task = Process()
    let outPipe = Pipe()
    let errPipe = Pipe()
    let inPipe = Pipe()
    task.executableURL = Engine.url
    task.arguments = ["desktop-session", vmID]
    task.standardOutput = outPipe
    task.standardError = errPipe
    task.standardInput = inPipe
    process = task
    stdinPipe = inPipe

    do {
      try task.run()
    } catch {
      connecting = false
      errorMessage = "Could not start private desktop tunnel."
      return
    }

    Task.detached(priority: .userInitiated) { [weak self] in
      var buf = Data()
      while true {
        let chunk = outPipe.fileHandleForReading.availableData
        if chunk.isEmpty { break }
        buf.append(chunk)
        if let nl = buf.firstIndex(of: 10) {
          let line = String(decoding: buf[..<nl], as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
          if line.hasPrefix("SESSION\t") {
            let parts = line.split(separator: "\t")
            if parts.count == 3, let port = Int(parts[1]) {
              let pw = String(parts[2])
              await MainActor.run { [weak self] in
                guard let self, self.process === task else { return }
                self.sessionPassword = pw
                self.localPort = port
                self.connecting = false
                self.errorMessage = nil
              }
              return
            }
          }
          break
        }
      }
      let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
      let errText = String(decoding: errData, as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      await MainActor.run { [weak self] in
        guard let self, self.process === task else { return }
        self.connecting = false
        self.localPort = nil
        self.sessionPassword = ""
        self.errorMessage = errText.isEmpty
          ? "Private desktop session closed. Click Retry or Repair Desktop."
          : String(errText.suffix(220))
      }
    }
  }

  func stop() {
    sessionPassword = ""
    localPort = nil
    connecting = false
    currentVM = nil
    if let inPipe = stdinPipe {
      try? inPipe.fileHandleForWriting.close()
      stdinPipe = nil
    }
    if let task = process {
      process = nil
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.5) {
        if task.isRunning { task.terminate() }
      }
    }
  }

  deinit {
    try? stdinPipe?.fileHandleForWriting.close()
  }
}

struct DesktopWebView: NSViewRepresentable {
  let vmID: String
  let url: URL
  let reloadToken: Int
  let snapshotToken: Int
  let keyCommand: (id: Int, combo: String)?
  let credentialProvider: () -> String
  let onDisconnect: () -> Void
  let onToast: (String) -> Void

  final class Coordinator: NSObject, WKNavigationDelegate {
    static let snapshotDateFormatter: DateFormatter = {
      let df = DateFormatter()
      df.dateFormat = "yyyy-MM-dd-HHmmss"
      return df
    }()
    var lastToken = -1
    var lastSnapshot = 0
    var lastKeyID = 0
    var lastURL: URL?
    let credentialProvider: () -> String
    let onDisconnect: () -> Void
    let onToast: (String) -> Void

    init(
      credentialProvider: @escaping () -> String,
      onDisconnect: @escaping () -> Void,
      onToast: @escaping (String) -> Void
    ) {
      self.credentialProvider = credentialProvider
      self.onDisconnect = onDisconnect
      self.onToast = onToast
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      let pw = credentialProvider()
      guard !pw.isEmpty else { return }
      let escaped = pw
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "'", with: "\\'")
      webView.evaluateJavaScript(
        "window.__macslApplyCredential && window.__macslApplyCredential('\(escaped)')")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
      onDisconnect()
    }

    func webView(
      _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
      withError error: Error
    ) {
      onDisconnect()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
      onDisconnect()
    }
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(
      credentialProvider: credentialProvider,
      onDisconnect: onDisconnect,
      onToast: onToast)
  }

  func makeNSView(context: Context) -> WKWebView {
    let config = WKWebViewConfiguration()
    let ucc = WKUserContentController()
    ucc.addUserScript(
      WKUserScript(
        source: hideNoVNCChromeScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    config.userContentController = ucc
    let web = WKWebView(frame: .zero, configuration: config)
    web.navigationDelegate = context.coordinator
    web.setValue(false, forKey: "drawsBackground")
    return web
  }

  func updateNSView(_ web: WKWebView, context: Context) {
    let coord = context.coordinator
    if coord.lastURL != url || coord.lastToken != reloadToken {
      coord.lastURL = url
      coord.lastToken = reloadToken
      web.load(URLRequest(url: url))
    }
    if snapshotToken != coord.lastSnapshot {
      coord.lastSnapshot = snapshotToken
      let name = vmID
      web.takeSnapshot(with: nil) { image, _ in
        guard let image, let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:])
        else { return }
        let stamp = Coordinator.snapshotDateFormatter.string(from: Date())
        let dest = FileManager.default.homeDirectoryForCurrentUser
          .appendingPathComponent("Desktop/MAC-SL-\(name)-\(stamp).png")
        try? png.write(to: dest)
        Task { @MainActor in
          coord.onToast("Saved screenshot to Desktop")
        }
      }
    }
    if let cmd = keyCommand, cmd.id != coord.lastKeyID {
      coord.lastKeyID = cmd.id
      web.evaluateJavaScript("window.__macslSendCombo && window.__macslSendCombo('\(cmd.combo)')")
    }
  }
}

struct LinuxDisplayPane: View {
  let vm: Machine
  @ObservedObject var store: Workspace
  var isDetachedWindow: Bool = false
  var onReattach: (() -> Void)? = nil

  @Environment(\.openWindow) private var openWindow
  @StateObject private var tunnel = DesktopTunnel()
  @ViewState private var installing = false
  @ViewState private var statusMessage: String?
  @ViewState private var reloadToken = 0
  @ViewState private var snapshotToken = 0
  @ViewState private var keySeq = 0
  @ViewState private var keyCommand: (id: Int, combo: String)?
  @ViewState private var scaleMode: DisplayScaleMode = .autoFit
  @ViewState private var isWindowFullScreen = false
  @ViewState private var hudVisible = true
  @ViewState private var toast: String?

  var ready: Bool { tunnel.localPort != nil }
  var displayURL: URL? {
    guard let port = tunnel.localPort else { return nil }
    // Zero credentials in URL — auth is injected strictly in memory over the private SSH tunnel.
    return URL(
      string:
        "http://127.0.0.1:\(port)/vnc.html?autoconnect=true&resize=\(scaleMode.rawValue)&reconnect=false&quality=9&compression=0&show_dot=false"
    )
  }

  private var isBusyHere: Bool { installing || tunnel.connecting || store.busy?.name == vm.id }
  private var isDetachedElsewhere: Bool {
    !isDetachedWindow && store.detachedVMs.contains(vm.id)
  }

  func targetWindow() -> NSWindow? {
    if isDetachedWindow {
      return NSApp.keyWindow
        ?? NSApp.windows.first { $0.title.contains(vm.id) && $0.isVisible }
    }
    return NSApp.windows.first { $0.isVisible && $0.canBecomeMain && !$0.title.contains("Desktop") }
      ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
  }

  func showToast(_ message: String) {
    toast = message
    Task {
      try? await Task.sleep(nanoseconds: 2_400_000_000)
      if toast == message { toast = nil }
    }
  }

  func reconnect() {
    tunnel.stop()
    tunnel.start(vmID: vm.id)
    reloadToken += 1
  }

  func installDesktop(repair: Bool = false) {
    guard !installing else { return }
    installing = true
    tunnel.stop()
    statusMessage = repair
      ? "Securing & repairing private desktop inside “\(vm.id)”…"
      : "Installing \(vm.desktopEnv.label) inside “\(vm.id)”…"
    Task {
      do {
        let args = repair
          ? ["desktop-repair", vm.id]
          : ["desktop-setup", vm.id, vm.desktopEnv.rawValue]
        _ = try await Engine.run(args) { line in
          statusMessage = String(line.suffix(120))
        }
        statusMessage = nil
        tunnel.start(vmID: vm.id)
        reloadToken += 1
      } catch {
        statusMessage = error.localizedDescription
      }
      installing = false
    }
  }

  func toggleFullScreen() {
    if isDetachedWindow {
      if let win = targetWindow() {
        win.toggleFullScreen(nil)
      }
      return
    }
    let entering = !store.desktopFullScreen
    store.desktopFullScreen = entering
    isWindowFullScreen = entering
    if let win = targetWindow() {
      let isNativeFull = win.styleMask.contains(.fullScreen)
      if entering && !isNativeFull {
        win.toggleFullScreen(nil)
      } else if !entering && isNativeFull {
        win.toggleFullScreen(nil)
      }
    }
  }

  func sendCombo(_ combo: GuestKeyCombo) {
    keySeq += 1
    keyCommand = (keySeq, combo.rawValue)
    showToast("Sent \(combo.label.components(separatedBy: "  ").first ?? combo.rawValue)")
  }

  var controlsBar: some View {
    HStack(spacing: 6) {
      HStack(spacing: 6) {
        Circle()
          .fill(ready ? Color.neon : Color.orange)
          .frame(width: 7, height: 7)
          .shadow(color: ready ? Color.neon.opacity(0.8) : .clear, radius: 4)
        Text(vm.id)
          .font(.system(size: 11.5, weight: .semibold))
          .lineLimit(1)
        Image(systemName: "lock.fill")
          .font(.system(size: 9.5))
          .foregroundStyle(Color.neon)
          .help("Private SSH-tunneled session with ephemeral VncAuth credential")
        Text(vm.desktopEnv.label)
          .font(.system(size: 10, design: .monospaced))
          .foregroundStyle(Color.muted)
          .lineLimit(1)
      }
      .padding(.horizontal, 8)

      Divider().frame(height: 16).opacity(0.45)

      Button {
        scaleMode = scaleMode == .autoFit ? .fitWindow : .autoFit
        reloadToken += 1
        showToast("Display scaling: \(scaleMode.label)")
      } label: {
        Image(systemName: scaleMode.icon)
          .font(.system(size: 11.5, weight: .semibold))
          .frame(width: 26, height: 26)
          .glass(7, 0.09)
      }
      .help("Toggle scaling (\(scaleMode.label))")

      Button {
        snapshotToken += 1
      } label: {
        Image(systemName: "camera.fill")
          .font(.system(size: 11.5, weight: .semibold))
          .frame(width: 26, height: 26)
          .glass(7, 0.09)
      }
      .help("Save desktop screenshot to ~/Desktop")

      Menu {
        ForEach(GuestKeyCombo.allCases) { combo in
          Button(combo.label) { sendCombo(combo) }
        }
      } label: {
        Image(systemName: "keyboard")
          .font(.system(size: 11.5, weight: .semibold))
          .frame(width: 26, height: 26)
          .glass(7, 0.09)
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .help("Send Linux key combination")

      Button {
        reconnect()
        showToast("Reconnecting private session…")
      } label: {
        Image(systemName: "arrow.clockwise")
          .font(.system(size: 11.5, weight: .semibold))
          .frame(width: 26, height: 26)
          .glass(7, 0.09)
      }
      .help("Reconnect private desktop session")

      if isDetachedWindow {
        Button {
          onReattach?()
        } label: {
          Label("Re-attach", systemImage: "rectangle.inset.filled")
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 9).frame(height: 26)
            .glass(7, 0.12)
        }
        .help("Move desktop back into the main MAC-SL window")
      } else if store.desktopFullScreen {
        Button {
          toggleFullScreen()
          store.viewMode[vm.id] = false
        } label: {
          Label("Terminal", systemImage: "apple.terminal.fill")
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 9).frame(height: 26)
            .glass(7, 0.12)
        }
      }

      Button {
        toggleFullScreen()
      } label: {
        Label(
          (isDetachedWindow ? isWindowFullScreen : store.desktopFullScreen)
            ? "Exit Full Screen" : "Full Screen",
          systemImage: (isDetachedWindow ? isWindowFullScreen : store.desktopFullScreen)
            ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
        )
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 10).frame(height: 26)
        .background(Color.neon, in: RoundedRectangle(cornerRadius: 7))
      }
      .keyboardShortcut(
        (isDetachedWindow ? isWindowFullScreen : store.desktopFullScreen) ? .escape : .init("f"),
        modifiers: (isDetachedWindow ? isWindowFullScreen : store.desktopFullScreen)
          ? [] : [.command, .control]
      )
    }
    .padding(.horizontal, 8).padding(.vertical, 6)
    .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 12))
    .glass(12, 0.1)
  }

  var body: some View {
    ZStack(alignment: .top) {
      if isDetachedElsewhere {
        VStack(spacing: 18) {
          ZStack {
            Circle()
              .fill(Color.neon.opacity(0.12))
              .frame(width: 72, height: 72)
            Image(systemName: "macwindow.on.rectangle")
              .font(.system(size: 30, weight: .semibold))
              .foregroundStyle(Color.neon)
          }
          VStack(spacing: 6) {
            Text("Desktop Detached")
              .font(.title2.bold())
            Text("“\(vm.id)” is running in its own private, full-resolution window.")
              .font(.system(size: 13))
              .foregroundStyle(Color.muted)
              .multilineTextAlignment(.center)
              .frame(maxWidth: 420)
          }
          HStack(spacing: 12) {
            Button {
              openWindow(id: "desktop-window", value: vm.id)
              if let win = NSApp.windows.first(where: { $0.title.contains(vm.id) && $0.isVisible }) {
                win.makeKeyAndOrderFront(nil)
              }
            } label: {
              Label("Focus Window", systemImage: "macwindow")
            }
            .buttonStyle(MainButton())

            Button {
              store.detachedVMs.remove(vm.id)
              if let win = NSApp.windows.first(where: { $0.title.contains(vm.id) && $0.isVisible }) {
                win.close()
              }
            } label: {
              Label("Re-attach Here", systemImage: "rectangle.inset.filled")
            }
            .buttonStyle(QuietButton())

            Button {
              store.viewMode[vm.id] = false
            } label: {
              Label("Terminal", systemImage: "apple.terminal.fill")
            }
            .buttonStyle(QuietButton())
          }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 15))
        .glass(15, 0.025)
      } else if let url = displayURL, ready {
        DesktopWebView(
          vmID: vm.id,
          url: url,
          reloadToken: reloadToken,
          snapshotToken: snapshotToken,
          keyCommand: keyCommand,
          credentialProvider: { tunnel.consumeCredential() },
          onDisconnect: {
            Task { @MainActor in tunnel.stop() }
          },
          onToast: { msg in
            showToast(msg)
          }
        )
        .background(Color.black)
        .clipShape(
          RoundedRectangle(cornerRadius: (store.desktopFullScreen || isDetachedWindow) ? 0 : 14))
      } else {
        VStack(spacing: 18) {
          ZStack {
            Circle()
              .fill(Color.neon.opacity(0.12))
              .frame(width: 72, height: 72)
            Image(systemName: isBusyHere ? "lock.shield.fill" : "macwindow")
              .font(.system(size: 30, weight: .semibold))
              .foregroundStyle(Color.neon)
          }
          VStack(spacing: 6) {
            Text(isBusyHere ? "Opening Private Desktop…" : "Private Linux GUI Display")
              .font(.title2.bold())
            Text(
              statusMessage
                ?? tunnel.errorMessage
                ?? (store.busy?.name == vm.id
                  ? (store.busy?.lines.last ?? store.busy?.label) : nil)
                ?? "Connects over an authenticated SSH tunnel with ephemeral credentials — never exposed on the LAN."
            )
            .font(.system(size: 13))
            .foregroundStyle(Color.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 460)
          }
          if isBusyHere {
            LoadingSpinner()
          } else {
            HStack(spacing: 10) {
              Button {
                installDesktop(repair: false)
              } label: {
                Label("Install & Start", systemImage: "play.fill")
              }
              .buttonStyle(MainButton())

              Button {
                installDesktop(repair: true)
              } label: {
                Label("Repair", systemImage: "wrench.and.screwdriver")
              }
              .buttonStyle(QuietButton())

              Button {
                reconnect()
              } label: {
                Label("Retry", systemImage: "arrow.clockwise")
              }
              .buttonStyle(QuietButton())

              if !isDetachedWindow {
                Button {
                  if store.desktopFullScreen { toggleFullScreen() }
                  store.viewMode[vm.id] = false
                } label: {
                  Label("Terminal", systemImage: "apple.terminal.fill")
                }
                .buttonStyle(QuietButton())
              }
            }
          }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 15))
        .glass(15, 0.025)
      }

      if (isDetachedWindow || store.desktopFullScreen) && ready {
        controlsBar
          .padding(.top, 12)
          .opacity(hudVisible ? 1 : 0.08)
          .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.18)) { hudVisible = hovering }
          }
      } else if ready && !isDetachedElsewhere {
        HStack {
          Spacer()
          HStack(spacing: 5) {
            Image(systemName: "lock.fill")
              .font(.system(size: 10))
              .foregroundStyle(Color.neon)
              .padding(.horizontal, 4)
              .help("Private SSH tunnel · ephemeral VncAuth")

            Button {
              scaleMode = scaleMode == .autoFit ? .fitWindow : .autoFit
              reloadToken += 1
              showToast("Display scaling: \(scaleMode.label)")
            } label: {
              Image(systemName: scaleMode.icon)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .glass(6, 0.12)
            }
            .help("Toggle scaling (\(scaleMode.label))")

            Button {
              snapshotToken += 1
            } label: {
              Image(systemName: "camera.fill")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .glass(6, 0.12)
            }
            .help("Save desktop screenshot to ~/Desktop")

            Menu {
              ForEach(GuestKeyCombo.allCases) { combo in
                Button(combo.label) { sendCombo(combo) }
              }
            } label: {
              Image(systemName: "keyboard")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .glass(6, 0.12)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Send Linux key combination")

            Button {
              reconnect()
            } label: {
              Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .glass(6, 0.12)
            }
            .help("Reconnect private session")
          }
          .padding(5)
          .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 9))
          .glass(9, 0.08)
          .opacity(hudVisible ? 0.96 : 0.25)
          .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.16)) { hudVisible = hovering }
          }
          .padding(10)
        }
      }

      if let toast {
        Label(toast, systemImage: "checkmark.circle.fill")
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(Color.neon)
          .padding(.horizontal, 14).padding(.vertical, 8)
          .background(Color.black.opacity(0.84), in: Capsule())
          .glass(16, 0.12)
          .padding(.top, 58)
          .allowsHitTesting(false)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .glass(
      (store.desktopFullScreen || isDetachedWindow) ? 0 : 15,
      (store.desktopFullScreen || isDetachedWindow) ? 0 : 0.02
    )
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) {
      note in
      guard let win = note.object as? NSWindow, win == targetWindow() else { return }
      isWindowFullScreen = true
      if !isDetachedWindow { store.desktopFullScreen = true }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) {
      note in
      guard let win = note.object as? NSWindow, win == targetWindow() else { return }
      isWindowFullScreen = false
      if !isDetachedWindow { store.desktopFullScreen = false }
    }
    .onAppear {
      if !isDetachedElsewhere && !installing && store.busy?.name != vm.id {
        tunnel.start(vmID: vm.id)
      }
    }
    .onDisappear {
      tunnel.stop()
    }
    .onChange(of: isDetachedElsewhere) { _, detached in
      if detached {
        tunnel.stop()
      } else if !installing && store.busy?.name != vm.id {
        tunnel.start(vmID: vm.id)
      }
    }
  }
}

struct DetachedDesktopView: View {
  let vmID: String
  @ObservedObject var store: Workspace
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Group {
      if let vm = store.machines.first(where: { $0.id == vmID }) {
        LinuxDisplayPane(
          vm: vm,
          store: store,
          isDetachedWindow: true,
          onReattach: {
            store.detachedVMs.remove(vmID)
            dismiss()
          }
        )
      } else {
        VStack(spacing: 12) {
          LoadingSpinner()
          Text("Waiting for “\(vmID)”…")
            .foregroundStyle(Color.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
      }
    }
    .frame(minWidth: 720, minHeight: 480)
    .background(Color.black)
    .preferredColorScheme(.dark)
    .tint(Color.neon)
    .buttonStyle(.plain)
    .navigationTitle("\(vmID) · Private Linux Desktop")
    .onAppear {
      store.detachedVMs.insert(vmID)
    }
    .onDisappear {
      store.detachedVMs.remove(vmID)
    }
  }
}
