import SwiftUI
import AppKit

struct ChatButton: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduced
  @ViewState private var hovered = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(Color.neon.opacity(hovered ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 11))
      .contentShape(Rectangle())
      .scaleEffect(reduced ? 1 : configuration.isPressed ? 0.94 : 1)
      .brightness(hovered ? 0.12 : 0)
      .animation(reduced ? nil : .easeOut(duration: 0.14), value: hovered)
      .animation(reduced ? nil : .spring(duration: 0.2), value: configuration.isPressed)
      .onHover { hovered = $0 }
  }
}

private struct ChatGlass: View {
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
    shape.fill(Color.black)
    .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.52), .white.opacity(0.08),
      .white.opacity(0.25), .white.opacity(0.06), .white.opacity(0.32)],
      startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
    .allowsHitTesting(false)
  }
}

private struct VertexMark: View {
  let thinking: Bool
  @Environment(\.accessibilityReduceMotion) private var reduced
  var body: some View {
    let rim = RoundedRectangle(cornerRadius: 13, style: .continuous)
    ZStack {
      rim.fill(LinearGradient(colors: [Color(hex: 0x475E77), Color(hex: 0x101C2C), Color(hex: 0x23374C)],
                              startPoint: .topLeading, endPoint: .bottomTrailing))
      if thinking {
        ThinkingOrb().scaleEffect(0.56).frame(width: 38, height: 38)
      } else {
        Image(systemName: "sparkles").font(.system(size: 19, weight: .medium))
          .foregroundStyle(Color(hex: 0x66CFFF)).shadow(color: .blue.opacity(0.6), radius: 5)
      }
    }
    .frame(width: 40, height: 40)
    .overlay(rim.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.06), .white.opacity(0.32)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing)))
    .animation(reduced ? nil : .easeInOut(duration: 0.22), value: thinking)
    .accessibilityHidden(true)
  }
}

private struct ChatBubble: View {
  let line: AgentLine
  @ViewState private var copied = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  private var user: Bool { line.role == "user" }
  private var result: Bool { line.role == "result" }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 6) {
        if result { Image(systemName: "terminal").font(.caption) }
        Text(user ? "You" : result ? "Shared result" : "VertexAI")
          .font(.system(size: 12, weight: .semibold, design: .rounded))
          .foregroundStyle(user ? Color.white.opacity(0.85) : result ? Color.mint : Color.neon)
        Spacer()
        Button {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(line.text, forType: .string)
          copied = true
        } label: {
          Image(systemName: copied ? "checkmark" : "doc.on.doc")
            .contentTransition(.symbolEffect(.replace))
            .foregroundStyle(copied ? Color.mint : Color.muted).frame(width: 24, height: 24)
        }.help(copied ? "Copied" : "Copy message").accessibilityLabel("Copy message")
         .task(id: copied) {
           if copied { try? await Task.sleep(for: .seconds(1.4)); copied = false }
         }
      }
      Text(verbatim: line.text)
        .font(result ? .system(size: 12, design: .monospaced) : .system(size: 14))
        .lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
    .padding(.horizontal, 13).padding(.top, 7).padding(.bottom, 13)
    .background(result ? Color.mint.opacity(0.045) : user ? Color.blue.opacity(0.18) : Color.white.opacity(0.045), in: shape)
    .overlay(shape.strokeBorder((user ? Color.neon : .white).opacity(user ? 0.32 : 0.10)))
    .padding(.leading, user ? 30 : 0).padding(.trailing, user ? 0 : 8)
    .transition(reduced ? .identity : .opacity.combined(with: .offset(y: 6)))
  }
}

struct TerminalAgentSettings: View {
  @AppStorage("terminalAI") private var enabled = false
  @AppStorage("terminalModel") private var model = "gemini-3.6-flash"
  @AppStorage("terminalHasKey") private var hasKey = false
  @ObservedObject private var runtime = AgentRuntime.shared
  @ObservedObject private var l10n = L10n.shared
  @ViewState private var key = ""
  @ViewState private var message: String?
  @ViewState private var saving = false

  @ViewState private var test: AgentTurn?

  private func testKey() {
    let current = AgentTurn()
    test = current
    message = "Checking Gemini…"
    Task {
      defer { if test === current { test = nil } }
      do {
        let key = try await Task.detached { try AgentKey.read() }.value
        guard test === current else { return }
        let request = AgentRequest(key: key, model: model, guest: "Connection test",
          history: [AgentLine(role: "user", text: "Reply with OK, no checks.")], checks: [:])
        try await current.start(request) { _, check in
          guard check == nil else { throw AgentIssue("Unexpected diagnostic request.") }
          message = "Connected to Gemini."
        }
      } catch {
        if test === current { message = error.localizedDescription }
      }
    }
  }

  private func stopTest() {
    test?.stop()
    test = nil
    message = nil
  }

  private func save(_ value: String?) {
    saving = true
    message = nil
    Task {
      defer { saving = false }
      do {
        try await Task.detached { try AgentKey.update(value) }.value
        key = ""
        hasKey = value != nil
        message = hasKey ? "Saved in macOS Keychain." : "Key removed."
      } catch { message = error.localizedDescription }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      Toggle(isOn: $enabled) {
        Label(l10n.t("terminal_ai"), systemImage: "sparkles").font(.headline).foregroundStyle(Color.neon)
      }.toggleStyle(.switch)
      Text("VertexAI brings Gemini-powered assistance to Linux terminals.")
        .font(.callout).foregroundStyle(Color.muted)
      if enabled {
        Divider()
        HStack {
          Label("Gemini API", systemImage: "key").fontWeight(.medium)
          Text("Recommended").font(.caption).foregroundStyle(Color.neon)
          Spacer()
          Picker("Model", selection: $model) {
            Text("3.6 Flash").tag("gemini-3.6-flash")
            Text("3.5 Flash-Lite").tag("gemini-3.5-flash-lite")
          }.frame(maxWidth: 220)
        }
        HStack {
          SecureField(hasKey ? "Replace Gemini API key" : "Gemini API key", text: $key)
            .textFieldStyle(.roundedBorder)
          Button("Save key") { save(key.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .buttonStyle(QuietButton())
            .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          if hasKey {
            Button("Remove") { save(nil) }.foregroundStyle(.orange)
          }
        }.disabled(saving || test != nil)
        HStack {
          Label(hasKey ? "Key saved in Keychain" : "No key saved", systemImage: "key")
          Spacer()
          if runtime.ready && hasKey && !runtime.installing {
            Button(test == nil ? "Test connection" : "Cancel") {
              if test == nil { testKey() } else { stopTest() }
            }.foregroundStyle(Color.neon).disabled(saving)
          }
          Link("Get a Gemini API key ↗", destination: URL(string: "https://aistudio.google.com/apikey")!)
            .foregroundStyle(Color.neon)
        }.font(.caption).foregroundStyle(Color.muted)
        if let message { Text(message).font(.caption) }
        Divider()
        HStack {
          VStack(alignment: .leading, spacing: 4) {
            Text("LangChain + LangGraph").fontWeight(.medium)
            Text(runtime.ready ? "Local runtime ready" : "Installs Python packages from PyPI in an isolated environment.")
              .font(.caption).foregroundStyle(Color.muted)
          }
          Spacer()
          if runtime.installing { ProgressView().controlSize(.small) }
          Button(runtime.installing ? "Installing…" : runtime.ready ? "Reinstall" : "Install runtime") {
            runtime.install()
          }.buttonStyle(QuietButton()).disabled(runtime.installing || saving || test != nil)
        }
        if let issue = runtime.problem { Text(issue).foregroundStyle(.orange).font(.caption).textSelection(.enabled) }
        Text("Gemini receives your messages, recent chat, machine configuration and results you choose to share. Requests use your Mac’s network, even for private VMs. Chats are saved locally. API charges may apply.")
          .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
      }
    }.padding(15).glass(13, 0.045)
    .onChange(of: enabled) { _, on in if !on { key = ""; stopTest() } }
    .onChange(of: model) { _, _ in stopTest() }
    .onDisappear { stopTest() }
  }
}

struct MachineTerminal: View {
  let vm: Machine
  let tab: Session
  let enabled: Bool
  let canRun: Bool
  @Binding var open: Bool
  let settings: () -> Void
  @StateObject private var chat = AgentChat()
  @Environment(\.accessibilityReduceMotion) private var reduced

  var body: some View {
    let visible = enabled && open
    VStack(spacing: 8) {
      GeometryReader { area in
        let width = min(410, max(306, area.size.width * 0.37))
        HStack(spacing: 12) {
          TerminalPane(session: tab).id(tab.id)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transaction { $0.animation = nil }
            .overlay(alignment: .bottomTrailing) {
              if enabled && !visible {
                Button { open = true } label: {
                  ThinkingOrb().scaleEffect(0.78).frame(width: 54, height: 54)
                    .shadow(color: .indigo.opacity(0.35), radius: 8).contentShape(Circle())
                }
                .buttonStyle(.plain).accessibilityLabel("Open VertexAI")
                .help("Open VertexAI").padding(12)
                .transition(.opacity)
              }
            }
          if visible {
            AgentPanel(vm: vm, tab: tab, settings: settings, close: { open = false }, chat: chat)
              .frame(width: width, height: area.size.height)
              .background { ChatGlass() }
              .transition(reduced ? .identity : .opacity.combined(with: .offset(x: 18)))
          }
        }.animation(reduced ? nil : .easeOut(duration: 0.23), value: visible)
      }
      if visible, let check = chat.pending, chat.preview == nil, chat.activity == nil {
        TerminalProposal(session: tab, chat: chat, check: check, canRun: canRun).id(check)
      }
    }
    .onChange(of: enabled) { _, on in if !on { open = false } }
    .onChange(of: tab.id) { _, _ in chat.stop() }
    .onChange(of: visible) { _, showing in
      if !showing {
        chat.stop()
        if let keyboard = tab.keyboard { keyboard.window?.makeFirstResponder(keyboard) }
      }
    }
    .onDisappear { chat.stop() }
  }
}

private struct TerminalProposal: View {
  @ObservedObject var session: Session
  @ObservedObject var chat: AgentChat
  let check: GuestCheck
  let canRun: Bool
  @Environment(\.accessibilityReduceMotion) private var reduced
  @FocusState private var selected: Bool
  @ViewState private var shareReading = false
  private func submit() {
    let permission = shareReading
    shareReading = false
    chat.runCheck(in: session, shareReading: permission)
  }
  private var ready: Bool { canRun && !session.ended }
  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "apple.terminal.fill").font(.title2).foregroundStyle(Color.neon)
      VStack(alignment: .leading, spacing: 4) {
        Text("Run in \(session.machine) · Tab \(session.index)?").font(.caption).foregroundStyle(Color.muted)
        Text(check.command).font(.system(size: 13, weight: .medium, design: .monospaced))
          .textSelection(.enabled)
        if GuestCheck.automatic.contains(check) {
          Toggle("Send this reading to Gemini once", isOn: $shareReading)
            .toggleStyle(.checkbox).font(.caption).padding(.top, 3)
            .help("Only the numeric summary of this command. The next check asks again.")
        } else {
          Text("Review output before sharing").font(.caption).foregroundStyle(Color.muted)
        }
      }
      Spacer(minLength: 0)
      Button("Dismiss") { chat.stop() }.buttonStyle(QuietButton())
      Button { submit() } label: {
        Label("Run", systemImage: "return")
      }.buttonStyle(MainButton(scale: 0.82)).disabled(!ready)
    }
    .padding(14).background { ChatGlass() }
    .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(Color.neon.opacity(selected ? 0.65 : 0.18)))
    .animation(reduced ? nil : .easeOut(duration: 0.18), value: selected)
    .focusable().focusEffectDisabled().focused($selected)
    .onKeyPress(.return) {
      guard selected && ready else { return .ignored }
      submit()
      return .handled
    }
    .onKeyPress(.escape) { chat.stop(); return .handled }
    .onAppear { selected = true }
  }
}

struct AgentPanel: View {
  let vm: Machine
  let tab: Session
  let settings: () -> Void
  let close: () -> Void
  @ObservedObject var chat: AgentChat
  @ObservedObject private var runtime = AgentRuntime.shared
  @ObservedObject private var l10n = L10n.shared
  @AppStorage("terminalModel") private var model = "gemini-3.6-flash"
  @AppStorage("terminalHasKey") private var hasKey = false
  @ViewState private var confirming = false
  @ViewState private var focusRequest = 0
  @Environment(\.accessibilityReduceMotion) private var reduced

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        VertexMark(thinking: chat.activity != nil)
        VStack(alignment: .leading, spacing: 2) {
          Text(l10n.t("terminal_ai")).font(.system(size: 21, weight: .bold, design: .rounded))
            .foregroundStyle(LinearGradient(colors: [Color(hex: 0x64CFFF), Color(hex: 0x3996FF)], startPoint: .topLeading, endPoint: .bottomTrailing))
          Label(vm.id, systemImage: "terminal").font(.caption).foregroundStyle(Color.muted).lineLimit(1)
        }
        Spacer(minLength: 0)
        Menu {
          ForEach(GuestCheck.allCases, id: \.rawValue) { check in
            Button(check.command) {
              chat.draft = "Run " + check.command
              focusRequest += 1
            }
          }
        } label: {
          Image(systemName: "terminal").frame(width: 30, height: 30).background(.white.opacity(0.06), in: Circle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .disabled(!chat.agentEnabled || chat.activity != nil || chat.pending != nil || !chat.draft.isEmpty || !runtime.ready || !hasKey)
        .help("Insert a supported check into an empty message").accessibilityLabel("Supported checks")
        Button { confirming = true } label: { Image(systemName: "trash").frame(width: 30, height: 30).background(.white.opacity(0.06), in: Circle()) }
          .disabled(chat.lines.isEmpty && !chat.storageIssue).help("Clear saved conversation")
          .accessibilityLabel("Clear chat")
        Button(action: close) { Image(systemName: "xmark").frame(width: 30, height: 30).background(.white.opacity(0.06), in: Circle()) }
          .help("Close and stop this request").accessibilityLabel("Close assistant")
      }
      modeBar
      if chat.storageIssue {
        Text("Chat storage unavailable. New messages will not be saved.").font(.caption).foregroundStyle(.orange)
      }
      transcript
      if let error = chat.issue {
        Text(error).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        if chat.pending == nil, let last = chat.lines.last(where: { $0.role == "user" }) {
          Button("Edit last request") {
            chat.draft = last.text
            chat.issue = nil
            focusRequest += 1
          }.foregroundStyle(Color.neon)
        }
      }
      if let activity = chat.activity {
        HStack(spacing: 10) {
          if chat.pending == nil {
            ProgressView().controlSize(.small).padding(.horizontal, 4)
          } else {
            Image(systemName: "terminal").foregroundStyle(Color.neon)
          }
          VStack(alignment: .leading, spacing: 4) {
            Text(activity).font(.system(size: 14, weight: .semibold))
            Text(chat.steps == 0 ? "Gemini" : "Check \(chat.steps) of up to 6")
              .font(.caption).foregroundStyle(Color.muted)
          }
          Spacer(minLength: 0)
          Button { chat.stop() } label: {
            Image(systemName: "stop.fill").font(.caption).frame(width: 30, height: 30)
              .background(.white.opacity(0.09), in: Circle())
          }.accessibilityLabel(chat.pending == nil ? "Stop assistant" : "Stop watching output")
            .help(chat.pending == nil ? "Stop assistant" : "Stop watching output. Use Ctrl+C in Linux to interrupt the command.")
        }.padding(8).glass(14, 0.045)
      } else if let check = chat.pending {
        if let preview = chat.preview {
          review(check, result: preview)
        } else {
          Label("Approve below the terminal · " + check.command, systemImage: "arrow.down.left")
            .font(.callout).foregroundStyle(Color.neon)
        }
      } else if !runtime.ready || !hasKey || runtime.installing {
        Text("Set up VertexAI with a Gemini key and the local runtime in Settings.").font(.callout).foregroundStyle(Color.muted)
        Button("Open Settings", action: settings).buttonStyle(QuietButton())
      } else {
        composer
      }
    }
    .padding(16).buttonStyle(ChatButton())
    .animation(reduced ? nil : .easeOut(duration: 0.18), value: chat.activity)
    .animation(reduced ? nil : .easeOut(duration: 0.18), value: chat.lines.last?.id)
    .onAppear { chat.load(vm) }
    .alert("Clear chat for \(vm.id)?", isPresented: $confirming) {
      Button("Clear chat", role: .destructive) { chat.clear() }
      Button("Cancel", role: .cancel) {}
    } message: { Text("This removes the saved conversation from this Mac and stops the current request.") }
    .onChange(of: chat.activity) { _, newValue in
      if newValue == nil && chat.pending == nil { focusRequest += 1 }
    }
  }

  private var modeBar: some View {
    let busy = chat.activity != nil || chat.pending != nil
    return HStack(spacing: 8) {
      HStack(spacing: 3) {
        ForEach([true, false], id: \.self) { agent in
          let selected = agent == chat.agentEnabled
          Button { chat.agentEnabled = agent } label: {
            Label(agent ? "Agent" : "Ask", systemImage: agent ? "terminal" : "bubble.left")
              .font(.system(size: 12, weight: .semibold))
              .foregroundStyle(selected ? Color.neon : Color.muted)
              .padding(.horizontal, 10).padding(.vertical, 6)
              .background(selected ? Color.neon.opacity(0.16) : Color.clear, in: Capsule())
          }
          .accessibilityAddTraits(selected ? .isSelected : [])
          .help(agent ? "Propose checks and analyze approved results" : "Answer without running commands")
        }
      }.padding(3).background(.white.opacity(0.06), in: Capsule()).disabled(busy)
      Spacer(minLength: 0)
      if busy && chat.steps > 0 {
        HStack(spacing: 3) {
          ForEach(1...6, id: \.self) { n in
            Capsule().fill(n <= chat.steps ? Color.neon : Color.white.opacity(0.17)).frame(width: 9, height: 4)
          }
        }.accessibilityElement(children: .ignore).accessibilityLabel("Check \(chat.steps) of up to 6")
      } else if chat.agentEnabled {
        Menu {
          ForEach(["Review machine health", "Diagnose Docker", "Investigate disk usage", "Check developer tools"], id: \.self) { goal in
            Button(goal) { chat.draft = goal; focusRequest += 1 }
          }
        } label: {
          Label("Tasks", systemImage: "list.bullet").font(.callout)
        }.menuStyle(.borderlessButton).fixedSize()
          .disabled(busy || !chat.draft.isEmpty || !runtime.ready || !hasKey)
      }
    }
    .animation(reduced ? nil : .easeOut(duration: 0.2), value: chat.agentEnabled)
    .animation(reduced ? nil : .easeOut(duration: 0.2), value: chat.steps)
  }

  private var transcript: some View {
    ScrollViewReader { reader in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 11) {
          if chat.lines.isEmpty {
            Text("Explore \(vm.distro.name)").font(.system(size: 19, weight: .semibold))
            Text("Ask about this machine or paste an error. You decide what runs and what gets shared.")
              .font(.callout).foregroundStyle(Color.muted)
            if runtime.ready && hasKey && chat.agentEnabled {
              ForEach(["Review machine health", "Check disk space", "Diagnose high memory use", "Explain failed services"], id: \.self) { title in
                Button {
                  chat.draft = title
                  focusRequest += 1
                } label: {
                  HStack {
                    Image(systemName: title == "Review machine health" ? "waveform.path.ecg" : title == "Check disk space" ? "internaldrive" : title == "Diagnose high memory use" ? "memorychip" : "gearshape.2")
                      .foregroundStyle(Color.neon).frame(width: 18)
                    Text(title)
                    Spacer()
                    Image(systemName: "arrow.up.left").foregroundStyle(Color.muted)
                  }
                    .padding(12).glass(14, 0.08)
                }
              }
            }
          }
          ForEach(chat.lines) { line in
            ChatBubble(line: line).id(line.id)
          }
          Color.clear.frame(height: 1).id("end")
        }.padding(.trailing, 3)
      }
      .defaultScrollAnchor(chat.lines.isEmpty ? .top : .bottom)
      .onChange(of: chat.lines.last?.id, initial: true) { _, id in
        guard id != nil else { return }
        withAnimation(reduced ? nil : .easeOut(duration: 0.16)) { reader.scrollTo("end", anchor: .bottom) }
      }
      .onChange(of: chat.pending) { _, value in
        if value != nil { reader.scrollTo("end", anchor: .bottom) }
      }
    }
  }

  private func review(_ check: GuestCheck, result: String) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      Label("Share output with Gemini?", systemImage: "lock.shield").font(.headline)
      Text(check.command).font(.system(size: 12, design: .monospaced)).foregroundStyle(Color.neon)
      let output = Text(verbatim: result).font(.system(size: 12, design: .monospaced))
        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
      if result.count <= 36 && !result.contains("\n") {
        output.padding(.vertical, 4)
      } else {
        ScrollView { output }.frame(maxHeight: 126)
      }
      HStack {
        Button("Keep private") { chat.stop() }.buttonStyle(QuietButton())
        Spacer()
        Button("Share once") { chat.share() }.buttonStyle(MainButton(scale: 0.8))
      }
    }.padding(13).glass(17, 0.065)
  }

  private var composer: some View {
    VStack(alignment: .leading, spacing: 8) {
      MentionField(text: $chat.draft, machine: vm.id, focusRequest: focusRequest) {
        chat.ask(model: model, tab: tab)
      }
      if chat.draft.count > 4000 {
        Text("Message exceeds 4,000 characters.").foregroundStyle(.orange).font(.caption)
      } else {
        Label(vm.privateNetwork ? "Private VM · Gemini uses your Mac’s internet connection." : (chat.agentEnabled ? "Built-in checks only · Approval required" : "Chat only · No commands will run"), systemImage: "lock")
          .font(.caption).foregroundStyle(Color.muted)
      }
    }
  }
}
