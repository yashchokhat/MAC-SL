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

  setInterval(function() {
    const btn = document.getElementById('noVNC_connect_button');
    if (btn && btn.offsetParent !== null) {
      btn.click();
    }
  }, 1500);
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

struct DesktopWebView: NSViewRepresentable {
  let vmID: String
  let url: URL
  let reloadToken: Int
  let snapshotToken: Int
  let keyCommand: (id: Int, combo: String)?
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
    let onDisconnect: () -> Void
    let onToast: (String) -> Void

    init(onDisconnect: @escaping () -> Void, onToast: @escaping (String) -> Void) {
      self.onDisconnect = onDisconnect
      self.onToast = onToast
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
    Coordinator(onDisconnect: onDisconnect, onToast: onToast)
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
  @ViewState private var ready = false
  @ViewState private var installing = false
  @ViewState private var statusMessage: String?
  @ViewState private var reloadToken = 0
  @ViewState private var snapshotToken = 0
  @ViewState private var keySeq = 0
  @ViewState private var keyCommand: (id: Int, combo: String)?
  @ViewState private var scaleMode: DisplayScaleMode = .autoFit
  @ViewState private var entryPath = "/vnc.html"
  @ViewState private var isWindowFullScreen = false
  @ViewState private var hudVisible = true
  @ViewState private var toast: String?

  var port: Int { vm.guiPort > 0 ? vm.guiPort : 6080 }
  var displayURL: URL {
    URL(
      string:
        "http://127.0.0.1:\(port)\(entryPath)?autoconnect=true&resize=\(scaleMode.rawValue)&reconnect=true&reconnect_delay=1000&quality=9&compression=0&show_dot=false"
    )!
  }

  private var isBusyHere: Bool { installing || store.busy?.name == vm.id }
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

  private static let probeSession: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 1.5
    config.timeoutIntervalForResource = 1.5
    return URLSession(configuration: config)
  }()

  func probe() async {
    let candidates = ["/vnc.html", "/vnc_lite.html", "/"]
    for path in candidates {
      guard let url = URL(string: "http://127.0.0.1:\(port)\(path)") else { continue }
      var req = URLRequest(url: url, timeoutInterval: 1.5)
      req.httpMethod = "HEAD"
      do {
        let (_, resp) = try await Self.probeSession.data(for: req)
        if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
          let wasReady = ready
          entryPath = path
          ready = true
          if !wasReady { reloadToken += 1 }
          return
        }
      } catch {}
    }
    ready = false
  }

  func installDesktop() {
    guard !installing else { return }
    installing = true
    statusMessage = "Installing \(vm.desktopEnv.label) inside “\(vm.id)”…"
    Task {
      do {
        _ = try await Engine.run(["desktop-setup", vm.id, vm.desktopEnv.rawValue]) { line in
          statusMessage = String(line.suffix(120))
        }
        statusMessage = nil
        await probe()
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
        reloadToken += 1
        showToast("Reconnecting display…")
      } label: {
        Image(systemName: "arrow.clockwise")
          .font(.system(size: 11.5, weight: .semibold))
          .frame(width: 26, height: 26)
          .glass(7, 0.09)
      }
      .help("Reconnect desktop display")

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
        modifiers: (isDetachedWindow ? isWindowFullScreen : store.desktopFullScreen) ? [] : [.command, .control]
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
            Text("“\(vm.id)” is running in its own full-resolution window for the best experience.")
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
      } else if ready {
        DesktopWebView(
          vmID: vm.id,
          url: displayURL,
          reloadToken: reloadToken,
          snapshotToken: snapshotToken,
          keyCommand: keyCommand,
          onDisconnect: {
            Task { @MainActor in ready = false }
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
            Image(systemName: isBusyHere ? "desktopcomputer" : "macwindow")
              .font(.system(size: 30, weight: .semibold))
              .foregroundStyle(Color.neon)
          }
          VStack(spacing: 6) {
            Text(isBusyHere ? "Setting up Linux Desktop…" : "Linux GUI Display")
              .font(.title2.bold())
            Text(
              statusMessage
                ?? (store.busy?.name == vm.id
                  ? (store.busy?.lines.last ?? store.busy?.label) : nil)
                ?? "Launch \(vm.desktopEnv.label) inside “\(vm.id)” — or switch to Terminal anytime."
            )
            .font(.system(size: 13))
            .foregroundStyle(Color.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 440)
          }
          if isBusyHere {
            ProgressView()
              .progressViewStyle(.circular)
              .controlSize(.regular)
          } else {
            HStack(spacing: 12) {
              Button {
                installDesktop()
              } label: {
                Label("Install & Start Desktop", systemImage: "play.fill")
              }
              .buttonStyle(MainButton())

              Button {
                Task {
                  await probe()
                  reloadToken += 1
                }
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

      // Floating toolbar: always compact in Full Screen & Detached modes (auto-hides gracefully)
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
              reloadToken += 1
            } label: {
              Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .glass(6, 0.12)
            }
            .help("Reconnect desktop display")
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
    .task(id: "\(vm.id)-\(port)") {
      while !Task.isCancelled {
        await probe()
        let delay: UInt64 = ready ? 6_000_000_000 : 2_000_000_000
        try? await Task.sleep(nanoseconds: delay)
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
          Image(systemName: "macwindow")
            .font(.system(size: 28))
            .foregroundStyle(Color.muted)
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
    .navigationTitle("\(vmID) · Linux Desktop")
    .onAppear {
      store.detachedVMs.insert(vmID)
    }
    .onDisappear {
      store.detachedVMs.remove(vmID)
    }
  }
}
