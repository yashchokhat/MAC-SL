# MAC-SL — Comprehensive AI Context & Architecture Reference

This document captures the full architecture, data flows, state machines, protocols, and implementation details of **MAC-SL** so an AI assistant can understand the entire codebase immediately without re-reading every file.

---

## 1. High-Level Architecture

```
┌────────────────────────────────────────────────────────────────────┐
│  MAC-SL.app (SwiftUI + AppKit, arm64-apple-macosx14.0)             │
│  ┌──────────────┐  ┌────────────────┐  ┌─────────────────────────┐ │
│  │ Workspace    │  │ Session / PTY  │  │ Download Tracker        │ │
│  │ (Model.swift)│  │ (Terminal.swift│  │ (Activity.swift)        │ │
│  └──────┬───────┘  └───────┬────────┘  └────────────┬────────────┘ │
└─────────┼──────────────────┼────────────────────────┼──────────────┘
          │ Process (Pipe)   │ openpty() + Process    │ reads lima.yaml &
          ▼                  ▼                        │ ~/Library/Caches/lima
┌──────────────────────────────────────────────┐      │ + HTTP HEAD/Range
│  msl (Rust binary, Engine/src/main.rs)       │      │
│  - Validates names, distros, resources, SSH  │      │
│  - Manages ~/.mac-sl/<name>.spec             │      │
│  - Spawns setsid + TIOCSCTTY for tty/ssh     │      │
└──────────────┬──────────────────┬────────────┘      │
               │                  │                   │
               ▼                  ▼                   ▼
   ┌────────────────────┐  ┌─────────────┐  ┌─────────────────────┐
   │ Bundled limactl    │  │ /usr/bin/ssh│  │ ~/.mac-sl/vms/      │
   │ (Apple VZ, aarch64)│  │ (OpenSSH)   │  │ ~/Library/Caches/   │
   └────────────────────┘  └─────────────┘  └─────────────────────┘
```

### Key Design Decisions
- **No Xcode project / No SwiftPM / No Rust crates**: Fast, deterministic, offline builds via `Scripts/build.sh`.
- **Self-contained app bundle**: `MAC-SL.app/Contents/Resources/runtime/` embeds `bin/msl`, `bin/limactl`, `share/lima/templates/`, `share/lima/lima-guestagent.Linux-aarch64.gz`, `LICENSE`, and `NOTICE`.
- **Strict isolation**: VMs run with `--vm-type=vz --arch=aarch64 --mount-none --containerd=none` (no host home folder sharing).
- **Single-operation serialization**: `Workspace.busy` ensures only one VM lifecycle operation (`create`, `start`, `stop`, `restart`, `delete`) runs at a time, while existing terminal tabs remain usable when minimized to the sidebar.

---

## 2. Rust Engine (`Engine/src/main.rs`)

Binary name: `msl` (`MAC-SL.app/Contents/Resources/runtime/bin/msl`).

### CLI Interface
```
msl catalog
msl list
msl create NAME TEMPLATE CPUS RAM_GIB DISK_GIB
msl start NAME
msl stop NAME
msl delete NAME --confirm NAME
msl shell NAME [COMMAND ...]
msl tty NAME [COMMAND ...]        # internal: same as shell, but calls setsid() + ioctl(TIOCSCTTY)
msl ssh HOST USER PORT            # internal: spawns /usr/bin/ssh inside new terminal session
```

### Validation & Security Rules
- **Machine `NAME`**: 1–24 chars, starts with `[a-z]`, contains only `[a-z0-9-]`.
- **`TEMPLATE`**: Must be in `DISTROS` (18 entries):
  `ubuntu-24.04`, `debian-13`, `fedora-45`, `alpine-3.25`, `rocky-9`, `almalinux-9`, `opensuse-leap-16`, `centos-stream-10`, `ubuntu-26.04`, `oraclelinux-9`, `debian-12`, `ubuntu-22.04`, `fedora-44`, `rocky-10`, `almalinux-10`, `oraclelinux-10`, `ubuntu-26.10`, `experimental/opensuse-tumbleweed`.
- **Resources**: `CPUS` in `1..=32`, `RAM_GIB` in `1..=64`, `DISK_GIB` in `8..=512`.
- **`limactl` environment**: `LIMA_HOME=~/.mac-sl/vms`, `PATH=/usr/bin:/bin:/usr/sbin:/sbin`, removes `LIMA_TEMPLATES_PATH` and `SSH`, cwd `~/.mac-sl` (created with mode `0o700`).
- **List output format**: `<name>\t<status>\t<template>\t<cpu>\t<ram>\t<disk>` (joins `limactl list` with `~/.mac-sl/<name>.spec`; ignores unknown/unmanaged VMs).
- **Create atomicity**: Reserves `~/.mac-sl/<name>.spec` with `create_new(true)`. If `lima.yaml` is not created by `limactl`, deletes the `.spec` file.
- **Delete safety**: Requires `--confirm <name>`, rejects symlinks on `.spec` or VM directory, verifies `limactl list <name>` outputs `<name>\tStopped`, runs `limactl delete -y <name>`, verifies directory is gone, then removes `.spec`.
- **PTY Session (`terminal()`)**: Uses `pre_exec` to call `setsid()` and `ioctl(0, 0x20007461 /* TIOCSCTTY */, 0)` so child processes have a controlling terminal.
- **SSH (`ssh_command()`)**: Validates DNS hostname or `IpAddr`, username (`<=64`, not starting with `-`, `[A-Za-z0-9._-]`), port (`1..=65535`). Invokes `/usr/bin/ssh` directly with `-o StrictHostKeyChecking=ask -o ConnectTimeout=15 -o ForwardAgent=no -o ClearAllForwardings=yes -o PermitLocalCommand=no -p <port> [-l <user>] -- <host>`.

---

## 3. Swift Desktop Application (`App/`)

### State Management (`App/Model.swift`)
- **`Distro`**: 18 releases grouped into 9 `families` (Ubuntu, Debian, Fedora, Alpine, Rocky Linux, AlmaLinux, openSUSE, CentOS, Oracle Linux). Versions per family are sorted descending via `localizedStandardCompare`.
- **`Machine`**: Parsed from TSV rows returned by `msl list` (`id`, `status`, `distro`, `cpu`, `ram`, `disk`, `running`).
- **`Engine.run(_:onLine:)`**: Runs `msl` in a detached task, streams stdout+stderr line-by-line (splitting on `\n` or `\r`), caps buffered log at 32 KB, and throws an `NSError` with the last 4 lines on non-zero exit.
- **`Workspace` (`@MainActor ObservableObject`)**:
  - `machines: [Machine]`, `selected: String?` (VM name or `"ssh:<label>"` for remote tabs)
  - `tabs: [Session]`, `current: UUID?`
  - `busy: Activity?`, `minimized: Bool`
  - Sheets/modals: `dialog: Confirmation?`, `sshSheet`, `settings`, `benchmark`, `showTour` (persisted via `UserDefaults` key `"tour4Finished"`), `error: String?`, `notice: String?` (auto-dismissed after 3s)
  - **Lifecycle (`perform`)**: Builds ordered `Activity.Phase` stages dynamically (`[.configure, .stop, .delete, .image, .boot, .shell, .refresh]`), starts a concurrent `observeDownload` task when `.image` is present, tracks `msl` output lines into `Activity.received(_:)`, refreshes machine list, and opens a shell tab on successful boot.

### Terminal Emulator (`App/Terminal.swift`)
- **`Console`**: Pure-Swift VT100/ANSI screen buffer (default 80x24, scrollback capped at 1,200 lines, alternate screen buffer via CSI `?47`/`?1047`/`?1049`).
  - Handles UTF-8 multi-byte boundaries across reads (`bytes` buffer).
  - Supports CSI cursor movement (`A/B/C/D/G/d/H/f`), erase (`J/K`), insert/delete chars/lines (`P/@/X/L/M`), save/restore cursor (`s/u`, `ESC 7/8`), cursor visibility (`?25h/l`), SGR colors (8-color, bright, 256-color mapped mod 8, bold, reset), OSC/DCS skip (`]`/`P`).
- **`Session` (`@MainActor ObservableObject`)**:
  - Spawns `msl tty <machine>` or `msl ssh <host> <user> <port>` attached to a real `openpty()` pair with `TERM=xterm`.
  - Coalesces redraws (`dirty` flag + 30ms delay incrementing `revision`) to avoid flooding SwiftUI during heavy output.
  - Serializes PTY writes on a dedicated `DispatchQueue("macsl.pty.write")`.
  - Sends `ioctl(TIOCSWINSZ)` on view resize (clamped to `20..500` cols × `4..180` rows).
- **`KeyboardView` (`NSTextView`) & `ConsoleView` (`NSViewRepresentable`)**:
  - Intercepts `keyDown` for arrows, backspace, delete, Home/End, PageUp/PageDown, Enter, Esc, Tab, and Cmd+V paste.
  - Renders history + screen + neon block cursor into `NSAttributedString`.

### Activity & Download Tracking (`App/Activity.swift`)
- **`Download.sample(_:home:since:)`**: Reads `~/.mac-sl/vms/<name>/lima.yaml` and scans `~/Library/Caches/lima/download/by-url-sha256/*/data.part` whose `url` file matches an HTTPS URL in `lima.yaml`.
- **`Download.contentLength(_:)`**: Probes total image size via HTTP `HEAD` (`Accept-Encoding: identity`), falling back to `GET` with `Range: bytes=0-0` and parsing `Content-Range: bytes 0-0/<total>`.
- **`Workspace.observeDownload`**: Polls every 750ms, computes exponential moving average download speed (`0.35 * rate + 0.65 * oldRate`), updates ETA, sidebar badge, and `NSApp.dockTile.badgeLabel`.
- **`Activity.received(_:)`**: Parses `limactl` log keywords (`"starting vz"`, `"starting host agent"`, `"ssh local port"` → `.boot`; `"ssh is ready"`, `"ready. run"` → `.shell`).

### SSH Support (`App/SSH.swift`)
- **`SSHDestination`**: Parses `user@host`, `host`, IPv4, IPv6, `[::1]`, `user@[::1]`, and port `1..=65535` (mirroring Rust's validation).
- **`SSHSheet`**: Modal form (`⇧⌘S`) with live validation.
- **`RemoteShell`**: Tab header with destination label, "New tab", "Disconnect"/"Close", and `TerminalPane`.

### Views & UI (`App/WorkspaceView.swift`, `App/Panels.swift`, `App/Design.swift`, `App/Tour.swift`, `App/Scenes.swift`, `App/Benchmark.swift`)
- **Theme (`Design.swift`)**: Dark-only UI (`Color.black` background, `Color.neon = #27A9FF`, `Color.muted = white 65%`, `.glass()` continuous rounded rects, macOS 26 `.glassEffect` with `.ultraThinMaterial` fallback via `navigationGlass`).
- **Keyboard Shortcuts**:
  - `⌘N` New machine, `⇧⌘S` Connect SSH, `⌘R` Refresh machines
  - `⌘T` New terminal tab (in active VM or SSH host), `⇧⌘W` Close active shell, `⌘1`–`⌘9` Switch tabs
  - `⌘,` Settings
- **Settings (`Preferences`)**: Persisted via `@AppStorage`: `terminalFont` (11–22 pt, default 14), `defaultProfile` (`Light` 1/1/16, `Balanced` 2/2/24, `Developer` 4/4/48), `showStatus` (bool, default true).
- **Onboarding Tour (`Tour.swift`, `Scenes.swift`)**: 6 responsive slides (`TourLayout`), slide 4 embeds interactive `EngineWalkthrough` (4 steps, auto-advances every 2.2s unless paused or Reduce Motion is enabled).
- **Benchmark (`Benchmark.swift`)**: Runs 24 batches × 8 = 192 invocations of `msl catalog`, displaying live `SpeedDial` (calls/s), median & p95 latency (ms), peak speed, and bar history.

---

## 4. Build, Packaging & Testing

### Build Pipeline (`Scripts/build.sh`)
1. Locates Lima 2.3.2 from `.build/vendor`, `LIMA_PREFIX`, `/opt/homebrew/opt/lima`, or verified Homebrew bottle (`~/Library/Caches/Homebrew/lima--2.3.2`).
2. `cargo build --offline --release --manifest-path Engine/Cargo.toml`
3. Compiles and runs `Scripts/Icon.swift` → `.build/AppIcon.icns` (composites `App/Assets/Stack.png` onto a rounded dark gradient icon).
4. Copies assets, `Info.plist` (updates `LSMinimumSystemVersion` from `otool -l limactl` `minos` if ≥ 14), `msl`, `limactl`, `LICENSE`, `NOTICE`, `templates`, and `lima-guestagent.Linux-aarch64.gz`.
5. Verifies every ID from `msl catalog` has a corresponding `.yaml` template.
6. Compiles `App/*.swift` with `swiftc -target arm64-apple-macosx14.0 -swift-version 5 -O -whole-module-optimization`.
7. Ad-hoc signs (`codesign --force --sign -`) and verifies (`codesign --verify --strict`).

### Test Suite (`Tests/test.sh` + `Tests/Smoke.swift`)
- Runs `cargo test --offline` (tests name validation, SSH argument construction, offline `ssh -G` parsing, and Lima config args).
- Creates an isolated temp `HOME` with a mock `limactl` script and a mock `msl` SSH wrapper.
- Tests CLI duplicate creation, delete confirmation/running/blocked/path-traversal rejections, and name reuse after deletion.
- Compiles and runs `Tests/Smoke.swift`, which verifies:
  - Distro family/version grouping & exact catalog parity with `msl catalog`
  - Benchmark math & live `BenchSample.collect()`
  - `Download.rangeTotal`, `Download.sample`, `Activity` phase transitions
  - `TourLayout`, `Tour.pages`, `EngineWalkthrough`, PNG headers for `Slide1..5`
  - `SSHDestination` parsing & rejection cases
  - `Console` ANSI colors, alt screen, UTF-8 streaming, scrollback cap
  - Full `Workspace` flow with 2 real PTYs (tab isolation, SSH tab, focus/close, stop, reload, start, restart, delete confirmation).
