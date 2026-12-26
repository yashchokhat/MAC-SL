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
