# AGENTS.md — MAC-SL

Instructions and key invariants for AI coding agents working in this repository.

## Project Overview

**MAC-SL** (v0.5.0) is a native macOS Apple Silicon (ARM64) Linux desktop manager and terminal app.
It has three layers:
1. **Desktop UI (`App/*.swift`)** — Swift 5, SwiftUI + AppKit (`NSTextView`), targeting `arm64-apple-macosx14.0` (compiled directly with `swiftc`, no Xcode project or SwiftPM).
2. **Process Boundary / Engine (`Engine/src/main.rs`)** — Zero-dependency Rust binary (`msl`) that validates all arguments, manages `~/.mac-sl/*.spec` metadata, executes bundled `limactl` or `/usr/bin/ssh`, and sets up PTY sessions (`setsid` + `TIOCSCTTY`).
3. **Virtualization Runtime (bundled)** — Lima 2.3.2 (`limactl`, `lima-guestagent.Linux-aarch64.gz`, templates) using Apple's Virtualization.framework (`--vm-type=vz`, `--arch=aarch64`, `--mount-none`, `--containerd=none`).

For deep module-by-module documentation, data flows, and state machines, read [AI_CONTEXT.md](AI_CONTEXT.md).

## Commands

Run from the repository root (`/Users/yash/Desktop/MAC-SL`):

```sh
# Build the full MAC-SL.app bundle (Rust release + Swift app + AppIcon + Lima bundling + ad-hoc codesign)
./Scripts/build.sh

# Run full test suite (cargo test + isolated mock-limactl/mock-ssh Swift Smoke tests)
./Tests/test.sh

# Launch the built macOS app
open MAC-SL.app

# Rust checks (also enforced in CI)
cargo fmt --manifest-path Engine/Cargo.toml --check
cargo clippy --manifest-path Engine/Cargo.toml --all-targets --locked -- -D warnings
```

## Critical Invariants & Rules

1. **Distro Catalog Sync (Strict)**
   - `Engine/src/main.rs` (`const DISTROS`) and `App/Model.swift` (`Distro.all`) **must match in exact order and IDs** (currently 18 templates across 9 OS families).
   - Every ID must correspond to a bundled Lima template at `runtime/share/lima/templates/<id>.yaml`.
   - `Tests/Smoke.swift` and `Scripts/build.sh` verify this automatically.

2. **Security & Process Boundary**
   - The Swift app never invokes `limactl` or `/usr/bin/ssh` directly; all calls go through `Engine/src/main.rs` (`msl`).
   - `msl` validates machine names (`^[a-z][a-z0-9-]{0,23}$`), templates (whitelist), resource ranges (`cpus: 1..=32`, `ram: 1..=64`, `disk: 8..=512`), and SSH destinations (hostname/IP, user, port) without ever invoking a shell.
   - `msl delete` requires `--confirm <name>`, refuses symlinks, verifies the VM is `Stopped`, and only removes `<name>.spec` after `limactl delete` succeeds.
   - SSH sessions force `StrictHostKeyChecking=ask`, `ForwardAgent=no`, `ClearAllForwardings=yes`, `PermitLocalCommand=no`, `ConnectTimeout=15`.

3. **Zero External Dependencies**
   - `Engine/Cargo.toml` uses only Rust `std` (built with `--offline`). Do not add crates without explicit approval.
   - `App/*.swift` uses only Apple system frameworks (`SwiftUI`, `AppKit`, `Foundation`, `Network`, `Darwin`) and compiles via a single `swiftc` invocation.

4. **On-Disk State**
   - Machine specs: `~/.mac-sl/<name>.spec` (TSV: `<template>\t<cpu>\t<ram>\t<disk>`)
   - Lima VM data/disks: `~/.mac-sl/vms/<name>/` (`LIMA_HOME`)
   - Shared download cache: `~/Library/Caches/lima/download/by-url-sha256/`
   - Never commit `.build/`, `Engine/target/`, `MAC-SL.app/`, or `generated_images/`.

5. **UI & Code Style**
   - Compact, flat Swift files in `App/` with `@MainActor` `Workspace` as the single source of truth.
   - Respect `@Environment(\.accessibilityReduceMotion)` for animations.
   - `typealias ViewState<T> = SwiftUI.State<T>` is used in `App/Model.swift` to avoid name clashes.
   - When adding a new `.swift` file in `App/`, update the explicit file list in `Tests/test.sh` (line 42) if needed by `Tests/Smoke.swift` (`Scripts/build.sh` globs `App/*.swift`).

## Repository Map

| Path | Role |
|---|---|
| `Engine/src/main.rs` | Rust `msl` CLI: validation, Lima & SSH wrapper, PTY session leader, unit tests |
| `Engine/Cargo.toml` | Rust package config (`msl` v0.5.0, edition 2021, thin LTO, stripped release) |
| `App/WorkspaceView.swift` | `@main MacSLApp`, `Root`, `Sidebar`, `Setup`, `Overview`, `MachineView`, `TabStrip`, `Actions`, menu shortcuts |
| `App/Model.swift` | `Distro`, `Machine`, `Engine` process runner, `Workspace` (`ObservableObject` state & lifecycle) |
| `App/Terminal.swift` | `Console` (VT100/ANSI emulator), `Session` (PTY manager), `KeyboardView` (`NSTextView`), `ConsoleView`, `TerminalPane` |
| `App/SSH.swift` | `SSHDestination` parser/validator, `SSHSheet`, `RemoteShell` |
| `App/Activity.swift` | `Download` (Lima cache progress & HTTP size probe), `MachineAction`, `Confirmation`, `Activity` (staged progress & log parser) |
| `App/Panels.swift` | `ConfirmPanel`, `ActivityPanel`, `Profile` presets, `Preferences` (Settings) |
| `App/Benchmark.swift` | `BenchSample`, `SpeedDial`, `BenchmarkPanel` (192 local `msl catalog` calls) |
| `App/Tour.swift` | 6-slide onboarding tour (`Tour`, `TourLayout`, `Asset`, `navigationGlass`) |
| `App/Scenes.swift` | Interactive 4-step `EngineWalkthrough` view for Tour slide 4 |
| `App/Design.swift` | Theme colors (`neon` `#27A9FF`, `muted`, `ink`), `Sky`, `.glass()`, `MainButton`, `QuietButton`, `DistroIcon`, `Highlight`, `MachineArt` |
| `App/Info.plist` | macOS bundle metadata (`com.yashchokhat.macsl`, v0.5.0) |
| `App/Assets/` | `Stack.png` + `Slide1.png`..`Slide5.png` |
| `Scripts/build.sh` | Full build & bundling pipeline |
| `Scripts/Icon.swift` | Generates `.build/AppIcon.icns` from `App/Assets/Stack.png` |
| `Tests/test.sh` | End-to-end isolated test harness (Rust tests + fake `limactl`/SSH + Swift `Smoke`) |
| `Tests/Smoke.swift` | Swift integration/smoke test runner |
| `.github/workflows/test.yml` | GitHub Actions CI (`macos-26`: rustfmt, clippy, swiftc, Icon, plutil, `Tests/test.sh`) |
