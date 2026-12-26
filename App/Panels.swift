import SwiftUI

struct ConfirmPanel: View {
  @ObservedObject var store: Workspace
  let request: Confirmation
  @ViewState private var typed = ""
  var vm: Machine { request.machine }
  var deleting: Bool { request.action == .delete }
  var body: some View {
    VStack(alignment: .leading, spacing: 19) {
      Image(systemName: request.action.icon).font(.system(size: 23, weight: .medium))
        .foregroundStyle(Color.neon).frame(width: 52, height: 52).glass(14)
      Text(deleting ? "Delete “\(vm.id)”?" : "\(request.action.rawValue) “\(vm.id)”?").font(
        .title2.bold()
      ).textSelection(.enabled)
      Text(
        deleting
          ? (vm.running ? "Linux will stop and its tabs will close. " : "")
            + "This permanently deletes the machine’s virtual disk, including all files, installed packages and settings. This cannot be undone."
          : "All tabs and running processes on this machine will close. Saved files, packages and settings stay on disk."
      )
      .fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.muted).lineSpacing(4)
      if deleting {
        VStack(alignment: .leading, spacing: 10) {
          Text("Type **\(vm.id)** to confirm.").textSelection(.enabled)
          TextField("Machine name", text: $typed).textFieldStyle(.plain).font(
            .system(.body, design: .monospaced)
          ).padding(12).glass(9)
        }
      }
      HStack {
        Spacer()
        Button("Cancel") { store.dialog = nil }.keyboardShortcut(.cancelAction).buttonStyle(
          QuietButton())
        Button {
          store.confirm(request, typed: typed)
        } label: {
          Label(request.action.rawValue, systemImage: request.action.icon)
        }.buttonStyle(MainButton()).disabled(!request.accepts(typed))
      }
    }.padding(28).frame(width: 440).background(.black).preferredColorScheme(.dark).tint(Color.neon)
  }
}

struct ActivityPanel: View {
  @Environment(\.accessibilityReduceMotion) var reduced
  let job: Activity
  var minimize: () -> Void
  @ViewState private var expanded = false
  @ViewState private var copied = false
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack {
        VStack(alignment: .leading, spacing: 7) {
          Cap(job.title)
          Text(job.name).font(.system(size: 23, weight: .bold))
        }
        Spacer()
        Label {
          Text(job.began, style: .timer).monospacedDigit().fixedSize()
        } icon: {
          Image(systemName: "clock")
        }.foregroundStyle(Color.muted)
        Button(action: minimize) { Image(systemName: "arrow.down.right.and.arrow.up.left") }
          .buttonStyle(QuietButton()).help("Minimize to sidebar")
      }
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text(job.label).font(.headline)
          Spacer()
          if let transfer = job.download {
            Text(transfer.indicator).font(.system(size: 26, weight: .semibold)).monospacedDigit()
              .contentTransition(.numericText())
              .foregroundStyle(Color.neon)
          } else {
            Text("Step \(job.step+1) of \(job.stages.count)").foregroundStyle(Color.muted).font(
              .caption)
          }
        }
        ProgressView(value: job.download?.fraction).progressViewStyle(.linear).tint(Color.neon)
          .animation(reduced ? nil : .smooth(duration: 0.45), value: job.download?.fraction)
        if let sample = job.download {
          Text(sample.summary).font(.system(size: 12, design: .monospaced)).foregroundStyle(
            Color.muted)
        }
      }
      VStack(spacing: 13) {
        ForEach(Array(job.stages.enumerated()), id: \.offset) { i, phase in
          HStack(spacing: 12) {
            Image(
              systemName: i < job.step
                ? "checkmark.circle.fill" : i == job.step ? "circle.inset.filled" : "circle"
            )
            .foregroundStyle(i <= job.step ? Color.neon : .white.opacity(0.32)).frame(width: 17)
            Text(i == job.step ? job.label : phase.rawValue).foregroundStyle(
              i == job.step ? .white : Color.muted)
            Spacer()
          }
        }
      }.padding(17).glass(12, 0.038)
      if expanded {
        ScrollViewReader { proxy in
          ScrollView {
            Text(
              job.lines.isEmpty ? "Waiting for runtime output…" : job.lines.joined(separator: "\n")
            )
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.muted)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(height: 1).id("last")
          }.frame(height: 105).onAppear { proxy.scrollTo("last") }.onChange(of: job.lines.last) {
            _, _ in proxy.scrollTo("last")
          }
        }
      }
      HStack {
        Button {
          expanded.toggle()
        } label: {
          Label(
            expanded ? "Hide log" : "Show log", systemImage: "chevron.\(expanded ? "up":"down")")
        }.foregroundStyle(Color.neon)
        if expanded {
          Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(job.lines.joined(separator: "\n"), forType: .string)
            copied = true
          } label: {
            Label(copied ? "Copied" : "Copy log", systemImage: copied ? "checkmark" : "doc.on.doc")
          }
          .disabled(job.lines.isEmpty)
          .onChange(of: job.lines.last) { _, _ in copied = false }
        }
        Spacer()
        Button("Run in background", action: minimize).buttonStyle(QuietButton())
      }
    }.animation(reduced ? nil : .smooth(duration: 0.24), value: expanded)
      .animation(reduced ? nil : .smooth(duration: 0.28), value: job.step)
      .padding(26).frame(width: 495).background(.black, in: RoundedRectangle(cornerRadius: 21))
      .glass(21, 0.048)
      .shadow(color: Color.neon.opacity(0.1), radius: 35)
  }
}

enum Profile: String, CaseIterable {
  case light = "Light"
  case balanced = "Balanced"
  case development = "Developer"
  var sizes: (Int, Int, Int) {
    switch self {
    case .light: (1, 1, 16)
    case .balanced: (2, 2, 24)
    case .development: (4, 4, 48)
    }
  }
}
struct Preferences: View {
  @AppStorage("terminalFont") private var font = 14
  @AppStorage("defaultProfile") private var preset = Profile.balanced.rawValue
  @AppStorage("showStatus") private var status = true
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 21) {
      HStack {
        Text("Settings").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.defaultAction)
      }
      Cap("New machines")
      Picker("Default resources", selection: $preset) {
        ForEach(Profile.allCases, id: \.rawValue) { p in Text(p.rawValue).tag(p.rawValue) }
      }.pickerStyle(.segmented)
      Divider()
      Cap("Terminal")
      HStack {
        Text("Text size")
        Spacer()
        Text("\(font) pt").monospacedDigit()
        Stepper("Text size", value: $font, in: 11...22).labelsHidden()
      }
      HStack(spacing: 7) {
        Text("$").foregroundStyle(Color.neon)
        Text("uname -sm")
        Spacer()
      }.font(.system(size: CGFloat(font), design: .monospaced)).padding(16).glass(10, 0.05)
      Toggle("Show terminal status bar", isOn: $status).toggleStyle(.switch)
      Divider()
      HStack {
        Button("Restore defaults") {
          font = 14
          preset = Profile.balanced.rawValue
          status = true
        }.foregroundStyle(Color.neon)
        Spacer()
        Text(
          "MAC-SL  "
            + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
              ?? "")
        ).foregroundStyle(Color.muted)
      }
    }.frame(width: 406).padding(27).background(.black).preferredColorScheme(.dark).tint(Color.neon)
      .buttonStyle(.plain)
  }
}
