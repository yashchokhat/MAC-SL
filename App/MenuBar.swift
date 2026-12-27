import AppKit
import SwiftUI

struct MenuBarPanel: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  @Environment(\.openWindow) private var openWindow
  @ViewState private var stats = [String: (pid: Int, rss: Int64, threads: Int)]()

  var runningCount: Int { store.machines.filter(\.running).count }
  var totalLiveRAM: Int64 { stats.values.reduce(0) { $0 + $1.rss } }
  var totalAllocatedCPU: Int { store.machines.filter(\.running).reduce(0) { $0 + $1.cpu } }
  var totalAllocatedRAM: Int { store.machines.filter(\.running).reduce(0) { $0 + $1.ram } }
  var ramUsageFraction: Double {
    guard totalAllocatedRAM > 0 else { return 0 }
    return min(1.0, Double(totalLiveRAM) / Double(Int64(totalAllocatedRAM) * 1_073_741_824))
  }

  func bringToFront() {
    openWindow(id: "workspace")
    NSApp.activate(ignoringOtherApps: true)
    if let win = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
      win.makeKeyAndOrderFront(nil)
    }
  }

  var sortedMachines: [Machine] {
    store.machines.sorted {
      if $0.running != $1.running { return $0.running && !$1.running }
      return $0.id.localizedStandardCompare($1.id) == .orderedAscending
    }
  }
  func openMachineTerminal(_ vm: Machine, preferDesktop: Bool? = nil) {
    store.showTour = false
    if let preferDesktop {
      store.viewMode[vm.id] = preferDesktop
    } else if vm.gui {
      store.viewMode[vm.id] = true
    }
    if vm.running {
      if let existing = store.tabs.first(where: { $0.machine == vm.id && $0.remote == nil }) {
        store.focus(existing)
      } else {
        store.open(vm.id)
      }
    } else {
      store.select(vm.id)
    }
    bringToFront()
  }

  func refreshStats() async {
    var updated = [String: (pid: Int, rss: Int64, threads: Int)]()
    if let out = try? await Engine.run(["stats"]) {
      for line in out.split(separator: "\n") {
        let parts = line.split(separator: "\t")
        if parts.count >= 5, let pid = Int(parts[1]), let rss = Int64(parts[2]),
          let threads = Int(parts[4])
        {
          updated[String(parts[0])] = (pid, rss, threads)
        }
      }
    }
    stats = updated
  }

  func statTile(_ title: String, _ value: String, accent: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title)
        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
        .tracking(0.8)
        .foregroundStyle(Color.muted)
      Text(value)
        .font(.system(size: 14.5, weight: .bold, design: .rounded))
        .foregroundStyle(accent ? Color.neon : .white)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 11).padding(.vertical, 9)
    .glass(11, 0.045)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      // Top header
      HStack(spacing: 12) {
        BrandLogo(width: 68)
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 6) {
            Circle()
              .fill(runningCount > 0 ? Color.neon : Color.white.opacity(0.32))
              .frame(width: 7, height: 7)
              .shadow(color: runningCount > 0 ? Color.neon.opacity(0.8) : .clear, radius: 4)
            Text(runningCount > 0 ? "\(runningCount) Running" : "Idle")
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(runningCount > 0 ? Color.neon : .white.opacity(0.85))
          }
          Text("\(store.machines.count) Linux \(store.machines.count == 1 ? "machine" : "machines")")
            .font(.system(size: 11.5))
            .foregroundStyle(Color.muted)
        }
        Spacer()
        Button {
          Task {
            await store.refresh()
            await refreshStats()
          }
        } label: {
          Image(systemName: "arrow.clockwise")
            .font(.system(size: 12, weight: .semibold))
            .frame(width: 30, height: 30)
            .glass(9, 0.055)
        }
        .disabled(store.refreshing || store.busy != nil)
        .help("Refresh machines & live stats")

        Button {
          bringToFront()
        } label: {
          Label(l10n.t("open"), systemImage: "macwindow")
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 11).frame(height: 30)
            .glass(9, 0.085)
        }
      }

      // Live resource telemetry panel
      VStack(spacing: 9) {
        HStack(spacing: 8) {
          statTile(
            "LIVE RAM",
            totalLiveRAM > 0
              ? ByteCountFormatter.string(fromByteCount: totalLiveRAM, countStyle: .memory)
              : "0 MB",
            accent: totalLiveRAM > 0)
          statTile("ACTIVE vCPU", "\(totalAllocatedCPU) cores")
          statTile("ALLOC RAM", "\(totalAllocatedRAM) GiB")
        }
        if runningCount > 0 {
          VStack(spacing: 4) {
            GeometryReader { geo in
              ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.09))
                Capsule()
                  .fill(
                    LinearGradient(
                      colors: [Color.neon.opacity(0.75), Color.neon],
                      startPoint: .leading, endPoint: .trailing))
                  .frame(width: max(8, geo.size.width * ramUsageFraction))
              }
            }
            .frame(height: 4)
            HStack {
              Text(l10n.t("memory_pressure"))
              Spacer()
              Text("\(Int(ramUsageFraction * 100))% of allocated")
                .monospacedDigit()
            }
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(Color.muted)
          }
          .padding(.horizontal, 2)
        }
      }

      // Machines list — one click opens app & focuses terminal
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Text(l10n.t("machines").uppercased())
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .tracking(1.2)
            .foregroundStyle(Color.muted)
          Spacer()
          Text(l10n.t("click_open_terminal"))
            .font(.system(size: 10.5))
            .foregroundStyle(Color.muted.opacity(0.8))
        }
        .padding(.horizontal, 2)

        if store.machines.isEmpty {
          HStack(spacing: 10) {
            Image(systemName: "apple.terminal")
              .font(.system(size: 18))
              .foregroundStyle(Color.neon.opacity(0.8))
            Text("No Linux machines yet. Create one below to get started.")
              .font(.system(size: 12))
              .foregroundStyle(Color.muted)
          }
          .padding(13)
          .frame(maxWidth: .infinity, alignment: .leading)
          .glass(11, 0.035)
        } else {
          ScrollView {
            VStack(spacing: 7) {
              ForEach(sortedMachines) { vm in
                HStack(spacing: 10) {
                  Button {
                    openMachineTerminal(vm)
                  } label: {
                    HStack(spacing: 10) {
                      DistroIcon(d: vm.distro).scaleEffect(0.84)
                      VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                          Text(vm.id)
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                          Circle()
                            .fill(vm.running ? Color.neon : Color.white.opacity(0.3))
                            .frame(width: 6, height: 6)
                            .shadow(color: vm.running ? Color.neon : .clear, radius: 4)
                          if vm.gui {
                            Image(systemName: "macwindow")
                              .font(.system(size: 9.5, weight: .semibold))
                              .foregroundStyle(Color.neon.opacity(0.85))
                          }
                        }
                        if let st = stats[vm.id], vm.running {
                          Text(
                            "\(ByteCountFormatter.string(fromByteCount: st.rss, countStyle: .memory)) RAM · \(vm.cpu) vCPU · \(st.threads) thr"
                          )
                          .font(.system(size: 11, design: .monospaced))
                          .foregroundStyle(Color.neon)
                          .lineLimit(1)
                        } else {
                          Text("\(vm.distro.name) · \(vm.cpu) vCPU · \(vm.ram) GiB")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.muted)
                            .lineLimit(1)
                        }
                      }
                      Spacer(minLength: 4)
                      Image(
                        systemName: vm.running
                          ? (vm.gui ? "macwindow" : "apple.terminal.fill") : "arrow.right.circle"
                      )
                      .font(.system(size: 14, weight: .medium))
                      .foregroundStyle(vm.running ? Color.neon : Color.muted)
                    }
                    .contentShape(Rectangle())
                  }

                  if vm.running {
                    if vm.gui {
                      Button {
                        openMachineTerminal(vm, preferDesktop: false)
                      } label: {
                        Image(systemName: "apple.terminal.fill")
                          .font(.system(size: 10))
                          .foregroundStyle(Color.neon)
                          .frame(width: 26, height: 26)
                          .glass(8, 0.06)
                      }
                      .help("Open terminal in \(vm.id)")
                    }
                    Button {
                      store.stop(vm.id)
                    } label: {
                      Image(systemName: "stop.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 26, height: 26)
                        .glass(8, 0.06)
                    }
                    .disabled(store.busy != nil)
                    .help("Save & Stop \(vm.id)")
                  } else {
                    Button {
                      store.showTour = false
                      store.launch(vm.id)
                      bringToFront()
                    } label: {
                      Image(systemName: "play.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.neon)
                        .frame(width: 26, height: 26)
                        .glass(8, 0.07)
                    }
                    .disabled(store.busy != nil)
                    .help("Start \(vm.id)")
                  }
                }
                .padding(.horizontal, 11).padding(.vertical, 9)
                .modifier(Highlight(active: vm.running))
              }
            }
            .padding(1)
          }
          .frame(maxHeight: 245)
        }
      }

      Divider()

      // Footer actions
      HStack(spacing: 8) {
        Button {
          store.showTour = false
          store.select(nil)
          bringToFront()
        } label: {
          Label(l10n.t("new_vm"), systemImage: "plus")
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 11).frame(height: 31)
            .glass(9, 0.065)
        }
        Button {
          store.showTour = false
          store.openPage(.ssh)
          bringToFront()
        } label: {
          Label("SSH", systemImage: "server.rack")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.neon)
            .padding(.horizontal, 11).frame(height: 31)
            .glass(9, 0.065)
        }
        Spacer()
        Button {
          NSApp.terminate(nil)
        } label: {
          Text(l10n.t("quit"))
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.muted)
            .padding(.horizontal, 11).frame(height: 31)
            .glass(9, 0.04)
        }
      }
    }
    .padding(16)
    .frame(width: 356)
    .background(
      ZStack {
        Color.black
        RadialGradient(
          colors: [Color.neon.opacity(0.09), .clear],
          center: .topLeading, startRadius: 10, endRadius: 260)
      }
    )
    .preferredColorScheme(.dark)
    .tint(Color.neon)
    .buttonStyle(.plain)
    .onAppear {
      Task {
        if store.busy == nil && !store.refreshing { await store.refresh() }
        await refreshStats()
      }
    }
    .task {
      if store.busy == nil && !store.refreshing { await store.refresh() }
      await refreshStats()
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        if store.busy == nil && !store.refreshing { await store.refresh() }
        await refreshStats()
      }
    }
  }
}
