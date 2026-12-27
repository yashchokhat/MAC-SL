import Network
import SwiftUI

struct SSHDestination: Equatable {
  let host: String, user: String, port: UInt16
  var label: String {
    (user.isEmpty ? "" : user + "@") + (host.contains(":") ? "[\(host)]" : host)
      + (port == 22 ? "" : ":\(port)")
  }
  var arguments: [String] { ["ssh", host, user, String(port)] }

  init?(_ address: String, user: String = "", port: String = "22") {
    let pieces = address.trimmingCharacters(in: .whitespacesAndNewlines).split(
      separator: "@", omittingEmptySubsequences: false)
    guard (1...2).contains(pieces.count), let number = UInt16(port), number > 0 else { return nil }
    let typed = user.trimmingCharacters(in: .whitespacesAndNewlines)
    let login = pieces.count == 2 ? String(pieces[0]) : typed
    guard pieces.count == 1 || (!login.isEmpty && typed.isEmpty),
      login.count <= 64, !login.hasPrefix("-"),
      login.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) })
    else { return nil }
    var name = String(pieces.last!)
    if name.first == "[", name.last == "]" {
      name = String(name.dropFirst().dropLast())
      guard IPv6Address(name) != nil else { return nil }
    }
    guard !name.isEmpty, name.utf8.count <= 253, !name.contains("%"), !name.contains("\0") else {
      return nil
    }
    if IPv4Address(name) == nil && IPv6Address(name) == nil {
      guard !name.allSatisfy({ $0.isNumber || $0 == "." }),
        name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ part in
          (1...63).contains(part.count) && part.first != "-" && part.last != "-"
            && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) }
        })
      else { return nil }
    }
    self.host = name
    self.user = login
    self.port = number
  }
}

struct SSHSheet: View {
  @ObservedObject var store: Workspace
  @ViewState private var address = ""
  @ViewState private var user = ""
  @ViewState private var port = "22"
  @FocusState private var focused: Bool
  var combined: Bool { address.contains("@") }
  var target: SSHDestination? { SSHDestination(address, user: combined ? "" : user, port: port) }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        VStack(alignment: .leading, spacing: 9) {
          Text("Connect with SSH").font(.title.bold())
          Text("Open a remote shell in a new tab. The other computer needs an SSH server.")
            .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
        }
        Image(systemName: "server.rack").font(.system(size: 31, weight: .medium)).foregroundStyle(
          Color.neon
        ).frame(width: 68, height: 68).glass(18, 0.055).accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 7) {
        Text("IP address or hostname").bold()
        TextField(
          "Host", text: $address,
          prompt: Text(verbatim: "192.168.1.20 or dev@server.local").foregroundColor(Color.muted)
        ).focused($focused)
          .textFieldStyle(.plain).padding(12).glass(10)
      }
      HStack(spacing: 14) {
        VStack(alignment: .leading, spacing: 7) {
          Text("Username").bold()
          TextField(combined ? "From address" : "Optional · SSH default", text: $user).disabled(
            combined
          )
          .textFieldStyle(.plain).padding(12).glass(10)
        }
        VStack(alignment: .leading, spacing: 7) {
          Text("Port").bold()
          TextField("22", text: $port).textFieldStyle(.plain).padding(12).glass(10)
        }.frame(width: 90)
      }
      if target == nil && !address.isEmpty {
        Text("Check the address and username. Use a port from 1 to 65535 in the Port field.")
          .foregroundStyle(Color.neon)
      } else {
        Text(
          "Check the host fingerprint in the terminal before accepting. OpenSSH will use your keys or prompt for a password."
        ).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        Button("Cancel") { store.sshSheet = false }.buttonStyle(QuietButton()).keyboardShortcut(
          .cancelAction)
        Spacer()
        Button {
          if let target {
            store.sshSheet = false
            store.connect(target)
          }
        } label: {
          Label("Connect", systemImage: "arrow.right")
        }
        .keyboardShortcut(.defaultAction).buttonStyle(MainButton()).disabled(target == nil)
      }
    }.padding(28).frame(width: 465).background(Color.black).preferredColorScheme(.dark).tint(
      Color.neon
    )
    .onAppear { focused = true }.onChange(of: combined) { _, value in if value { user = "" } }
  }
}

struct SSHPage: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  @ViewState private var address = ""
  @ViewState private var user = ""
  @ViewState private var port = "22"
  @ViewState private var recents: [String] =
    UserDefaults.standard.stringArray(forKey: "recentSSH") ?? []
  @FocusState private var focused: Bool

  private var combined: Bool { address.contains("@") }
  private var target: SSHDestination? { SSHDestination(address, user: combined ? "" : user, port: port) }
  private var openRemoteTabs: [Session] { store.tabs.filter { $0.remote != nil } }

  private static let securityFlags: [(flag: String, detail: String)] = [
    ("StrictHostKeyChecking=ask", "Verify host fingerprint before trusting"),
    ("ForwardAgent=no", "Keep local SSH agent keys private"),
    ("ClearAllForwardings=yes", "Disable unexpected port tunnels"),
    ("PermitLocalCommand=no", "Prevent remote-triggered Mac commands"),
    ("ConnectTimeout=15", "Fail cleanly on unreachable hosts"),
  ]

  private func saveRecent(_ dest: SSHDestination) {
    var updated = recents.filter { $0 != dest.label }
    updated.insert(dest.label, at: 0)
    if updated.count > 8 { updated = Array(updated.prefix(8)) }
    recents = updated
    UserDefaults.standard.set(updated, forKey: "recentSSH")
  }

  private func connectRecent(_ label: String) {
    if let colon = label.lastIndex(of: ":"), !label[...colon].contains("]"),
      let portNum = UInt16(label[label.index(after: colon)...]),
      let dest = SSHDestination(String(label[..<colon]), port: String(portNum))
    {
      store.connect(dest)
    } else if let dest = SSHDestination(label) {
      store.connect(dest)
    }
  }

  private func removeRecent(_ label: String) {
    recents.removeAll { $0 == label }
    UserDefaults.standard.set(recents, forKey: "recentSSH")
  }

  private func connectTarget() {
    guard let target else { return }
    saveRecent(target)
    store.connect(target)
  }

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          // Header
          HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
              Text(l10n.t("connect_ssh")).font(.system(size: 28, weight: .bold))
              Text("Open a hardened remote OpenSSH shell directly inside MAC-SL tabs.")
                .font(.system(size: 13.5))
                .foregroundStyle(Color.muted)
            }
            Spacer()
            HStack(spacing: 6) {
              Image(systemName: "lock.shield.fill").foregroundStyle(Color.neon)
              Text("OpenSSH · Hardened")
            }
            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.84))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .glass(999, 0.05)
          }

          // Connection Form Card
          VStack(alignment: .leading, spacing: 14) {
            Cap("Remote host")
            VStack(alignment: .leading, spacing: 7) {
              Text("IP address or hostname")
                .font(.system(size: 12.5, weight: .semibold))
              HStack(spacing: 8) {
                Image(systemName: "server.rack")
                  .font(.system(size: 13))
                  .foregroundStyle(target != nil ? Color.neon : Color.muted)
                TextField(
                  "Host", text: $address,
                  prompt: Text(verbatim: "192.168.1.20 or dev@server.local")
                    .foregroundColor(Color.muted)
                )
                .focused($focused)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, design: .monospaced))
                .onSubmit { connectTarget() }
                if !address.isEmpty {
                  Image(
                    systemName: target != nil
                      ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                  )
                  .font(.system(size: 13))
                  .foregroundStyle(target != nil ? Color.neon : Color.orange)
                }
              }
              .padding(.horizontal, 13)
              .frame(height: 42)
              .glass(10, 0.055)
            }

            HStack(spacing: 12) {
              VStack(alignment: .leading, spacing: 7) {
                Text("Username")
                  .font(.system(size: 12.5, weight: .semibold))
                TextField(combined ? "Included in address" : "Optional · SSH default", text: $user)
                  .disabled(combined)
                  .textFieldStyle(.plain)
                  .font(.system(size: 13, design: .monospaced))
                  .padding(.horizontal, 13)
                  .frame(height: 40)
                  .glass(10, combined ? 0.025 : 0.05)
              }
              VStack(alignment: .leading, spacing: 7) {
                Text("Port")
                  .font(.system(size: 12.5, weight: .semibold))
                TextField("22", text: $port)
                  .textFieldStyle(.plain)
                  .font(.system(size: 13, design: .monospaced))
                  .padding(.horizontal, 13)
                  .frame(width: 110, height: 40)
                  .glass(10, 0.05)
              }
            }

            if target == nil && !address.isEmpty {
              Label(
                "Check the address and username. Use a valid port from 1 to 65535.",
                systemImage: "exclamationmark.triangle.fill"
              )
              .font(.caption)
              .foregroundStyle(Color.orange)
            } else {
              Text(
                "Verify the host fingerprint inside the terminal before accepting. OpenSSH uses your local keys or prompts for a password."
              )
              .font(.caption)
              .foregroundStyle(Color.muted)
            }
          }
          .padding(18)
          .glass(14, 0.04)

          // Active SSH Tabs Quick Jump
          if !openRemoteTabs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
              Cap("Active SSH sessions")
              VStack(spacing: 7) {
                ForEach(openRemoteTabs) { tab in
                  HStack(spacing: 10) {
                    Circle()
                      .fill(tab.ended ? Color.muted : Color.neon)
                      .frame(width: 7, height: 7)
                    Text(tab.remote?.label ?? tab.machine)
                      .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    Text(tab.ended ? "Disconnected" : "Connected")
                      .font(.caption)
                      .foregroundStyle(Color.muted)
                    Spacer()
                    Button("Open Tab") { store.focus(tab) }
                      .buttonStyle(QuietButton())
                  }
                  .padding(.horizontal, 13).padding(.vertical, 9)
                  .glass(10, 0.04)
                }
              }
            }
          }

          // Recent Hosts
          VStack(alignment: .leading, spacing: 10) {
            Cap("Recent hosts")
            if recents.isEmpty {
              HStack(spacing: 10) {
                Image(systemName: "clock")
                  .foregroundStyle(Color.muted)
                Text("Connections you launch will appear here for one-click reconnect.")
                  .font(.caption)
                  .foregroundStyle(Color.muted)
              }
              .padding(14)
              .frame(maxWidth: .infinity, alignment: .leading)
              .glass(12, 0.03)
            } else {
              LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10
              ) {
                ForEach(recents, id: \.self) { label in
                  HStack(spacing: 10) {
                    Button {
                      connectRecent(label)
                    } label: {
                      HStack(spacing: 9) {
                        Image(systemName: "server.rack")
                          .foregroundStyle(Color.neon)
                        Text(label)
                          .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                          .lineLimit(1)
                          .truncationMode(.middle)
                        Spacer(minLength: 0)
                      }
                      .contentShape(Rectangle())
                    }
                    Button {
                      removeRecent(label)
                    } label: {
                      Image(systemName: "xmark")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.muted)
                        .frame(width: 22, height: 22)
                    }
                    .help("Remove \(label)")
                  }
                  .padding(.horizontal, 12)
                  .frame(height: 44)
                  .glass(11, 0.04)
                }
              }
            }
          }

          // Enforced Security Profile
          VStack(alignment: .leading, spacing: 10) {
            Cap("Enforced OpenSSH hardening")
            LazyVGrid(
              columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 2), spacing: 9
            ) {
              ForEach(Self.securityFlags, id: \.flag) { item in
                HStack(alignment: .top, spacing: 9) {
                  Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.neon)
                    .padding(.top, 2)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(item.flag)
                      .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    Text(item.detail)
                      .font(.caption2)
                      .foregroundStyle(Color.muted)
                  }
                  Spacer(minLength: 0)
                }
                .padding(11)
                .glass(10, 0.03)
              }
            }
          }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 22)
        .frame(maxWidth: 980)
        .frame(maxWidth: .infinity)
      }

      Divider()

      // Sticky Footer Bar
      HStack(spacing: 12) {
        Image(systemName: "server.rack")
          .foregroundStyle(target != nil ? Color.neon : Color.muted)
          .frame(width: 26, height: 26)
        VStack(alignment: .leading, spacing: 2) {
          Text(target?.label ?? "Enter a remote host")
            .font(.system(size: 13, weight: .semibold, design: target != nil ? .monospaced : .default))
            .lineLimit(1)
          Text(target != nil ? "ssh \(target!.arguments.dropFirst().joined(separator: " "))" : "OpenSSH · Hardened defaults")
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Color.muted)
            .lineLimit(1)
        }
        Spacer()
        Button {
          connectTarget()
        } label: {
          Label(l10n.t("connect_ssh"), systemImage: "arrow.right")
        }
        .buttonStyle(MainButton())
        .disabled(target == nil)
        .keyboardShortcut(.defaultAction)
      }
      .padding(.horizontal, 32)
      .padding(.vertical, 14)
      .background(Color.black.opacity(0.45))
    }
    .onAppear { focused = true }
    .onChange(of: combined) { _, value in if value { user = "" } }
  }
}

struct RemoteShell: View {
  let destination: SSHDestination
  @ObservedObject var tab: Session
  @ObservedObject var store: Workspace
  var body: some View {
    VStack(spacing: 14) {
      HStack(spacing: 10) {
        Image(systemName: "server.rack").foregroundStyle(Color.neon)
        VStack(alignment: .leading, spacing: 3) {
          Text(destination.label).font(.headline).lineLimit(1).truncationMode(.middle)
            .textSelection(.enabled)
          Text("SSH · Remote shell").font(.caption).foregroundStyle(Color.muted)
        }
        Spacer()
        Button("New tab") { store.connect(destination) }.buttonStyle(QuietButton())
        Button(tab.ended ? "Close" : "Disconnect") { store.close(tab) }.buttonStyle(QuietButton())
      }
      TerminalPane(session: tab).id(tab.id)
    }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 17)
  }
}
