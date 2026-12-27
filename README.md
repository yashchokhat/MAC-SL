<p align="center">
  <img src="docs/assets/file_00000000365c9211bb19b6486b9d1f34.png" alt="MAC-SL — Native ARM64 Linux Desktop &amp; Hypervisor for Apple Silicon" width="100%" />
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.5.0-27A9FF?style=for-the-badge&amp;labelColor=0B1320" alt="Version 0.5.0" />
  <img src="https://img.shields.io/badge/macOS-Apple%20Silicon%20(ARM64)-111827?style=for-the-badge&amp;logo=apple&amp;logoColor=27A9FF" alt="macOS Apple Silicon ARM64" />
  <img src="https://img.shields.io/badge/Swift%205-SwiftUI%20%2B%20AppKit-F05138?style=for-the-badge&amp;logo=swift&amp;logoColor=white" alt="Swift 5" />
  <img src="https://img.shields.io/badge/Rust%20Engine-Zero%20Dependencies-27A9FF?style=for-the-badge&amp;logo=rust&amp;logoColor=white&amp;labelColor=0B1320" alt="Rust Zero Dependencies" />
  <img src="https://img.shields.io/badge/Linux%20Templates-55%20ARM64-10B981?style=for-the-badge&amp;logo=linux&amp;logoColor=white&amp;labelColor=0B1320" alt="55 ARM64 Linux Templates" />
  <img src="https://img.shields.io/badge/License-Apache--2.0%20OR%20MIT-F59E0B?style=for-the-badge&amp;labelColor=0B1320" alt="Dual License Apache-2.0 OR MIT" />
</p>

<p align="center">
  <strong>Run native, isolated ARM64 Linux machines and hardened SSH sessions on Apple Silicon — backed by a zero-dependency Rust engine and Apple's Virtualization.framework.</strong>
</p>

<p align="center">
  <a href="#download--install-macos-apple-silicon">Download DMG</a> ·
  <a href="#app-interface--visual-showcase">Interface</a> ·
  <a href="#linux-os-catalog-19-families--55-templates">Linux Catalog</a> ·
  <a href="#features">Features</a> ·
  <a href="#agentic-ai-beta-testing">Agentic AI</a> ·
  <a href="#native-hypervisor-engine-msl-vz">Native VZ Engine</a> ·
  <a href="#cli-reference-msl">CLI Reference</a> ·
  <a href="#local-development--testing">Build &amp; Test</a>
</p>

---

## Table of Contents

- [Download & Install (macOS Apple Silicon)](#download--install-macos-apple-silicon)
- [Overview](#overview)
- [MAC-SL vs WSL 2](#mac-sl-vs-wsl-2)
- [App Interface & Visual Showcase](#app-interface--visual-showcase)
- [Features](#features)
  - [Linux OS Catalog (19 Families · 55 Templates)](#linux-os-catalog-19-families--55-templates)
  - [GUI + CLI Linux Desktops & Detach Mode](#gui--cli-linux-desktop-workspace-xfce4-ubuntu--gnome--kde-plasma)
  - [VM Creation, Presets & Live Resource Editing](#vm-creation-presets--live-resource-editing)
  - [Built-in 60 FPS Multi-Tab Terminal](#built-in-60-fps-multi-tab-terminal)
  - [Hardened Remote OpenSSH Client](#hardened-remote-openssh-client)
  - [macOS Top Menu Bar Companion & Live Telemetry](#macos-top-menu-bar-companion--live-telemetry)
  - [Zero-Dependency Rust Engine & Performance](#zero-dependency-rust-engine--performance)
  - [Engine Benchmark, Progress Tracking & Settings](#engine-benchmark-progress-tracking--settings)
  - [DevOps Labs, CyberSec Lab & 200 Tools](#devops-labs-cybersec-lab--200-tools)
  - [12-Language Localization & All-Linux GUI Support](#12-language-localization--all-linux-gui-support)
- [Native Hypervisor Engine (`msl-vz`)](#native-hypervisor-engine-msl-vz)
- [Agentic AI](#agentic-ai-beta-testing)
- [System Architecture](#system-architecture)
- [On-Disk State & Storage Layout](#on-disk-state--storage-layout)
- [CLI Reference (`msl`)](#cli-reference-msl)
- [Keyboard Shortcuts](#keyboard-shortcuts)
- [Local Development & Testing](#local-development--testing)
- [Security Invariants & Limitations](#security-invariants--limitations)
- [Author & Repository](#author--repository)

---

## Download & Install (macOS Apple Silicon)

Download the ready-to-install macOS Apple Silicon (ARM64) disk image directly from this repository:

| File | Size | Purpose |
|---|---|---|
| **[`dist/MAC-SL-0.5.0-arm64.dmg`](dist/MAC-SL-0.5.0-arm64.dmg)** | 27 MB | Compressed macOS installer (`MAC-SL.app` + `/Applications` shortcut + `LICENSE`) |
| **[`dist/MAC-SL-0.5.0-arm64.dmg.sha256`](dist/MAC-SL-0.5.0-arm64.dmg.sha256)** | — | SHA-256 verification checksum |

### Install Steps
1. Open **`dist/MAC-SL-0.5.0-arm64.dmg`**.
2. Drag **`MAC-SL.app`** into **`Applications`**.
3. Verify the checksum if desired:
   ```sh
   shasum -a 256 -c dist/MAC-SL-0.5.0-arm64.dmg.sha256
   ```
4. Launch **MAC-SL** from Applications. *(Local builds are ad-hoc signed; if macOS Gatekeeper warns on first launch, right-click → **Open** or run `xattr -dr com.apple.quarantine /Applications/MAC-SL.app`.)*

---

## Overview

**MAC-SL** is a native macOS desktop manager, multi-tab terminal, and hypervisor controller designed specifically for **Apple Silicon (M1 / M2 / M3 / M4+)**. No Docker Desktop, no Homebrew prerequisite for end users, no third-party Rust crates, and no bloated Electron wrapper.

Every part of MAC-SL is split cleanly across three tightly scoped layers:

1. **Native Desktop UI (`App/*.swift`)** — Swift 5, SwiftUI, and AppKit (`NSTextView`) compiled directly with `swiftc` into a crisp, dark-mode macOS app with a pure vector `MAC-SL` logo, live sidebar progress, and a macOS top menu bar companion.
2. **Zero-Dependency Rust Engine (`Engine/src/`)** — A fat-LTO stripped Rust binary (`msl`) using only `std` that acts as the security and process boundary: validates all arguments, runs fast-path status/telemetry checks (`< 1 ms`), handles 4-way parallel SHA-256 image downloads, generates ISO 9660 cloud-init seed images, and isolates runtime execution without ever invoking a shell.
3. **Hardware Virtualization (`Apple Virtualization.framework`)** — Runs ARM64 Linux at near-native hardware speed via bundled **Lima 2.3.2 (`limactl`)** with `--vm-type=vz --arch=aarch64`, alongside the entitled native **`msl-vz`** direct hypervisor runner (`Hypervisor/msl-vz.swift`).

---

## MAC-SL vs WSL 2

| Feature | MAC-SL | WSL 2 |
|---|---|---|
| **Platform** | macOS · Apple Silicon (ARM64) | Windows 10 / 11 |
| **VM Isolation** | Dedicated VM per Linux machine | Single shared lightweight VM |
| **Hypervisor** | Apple `Virtualization.framework` (`vz`) | Microsoft Hyper-V |
| **Resource Limits** | Editable per machine (CPU, RAM, disk, Rosetta, KVM) | Global `.wslconfig` file |
| **Linux Catalog** | **55 verified ARM64 templates** across 19 families | Microsoft Store distributions |
| **Desktop GUI** | **XFCE4, Ubuntu / GNOME & KDE Plasma** + Detach Mode & Full Screen | WSLg |
| **Terminal & SSH** | Built-in 60 FPS multi-tab VT100 + hardened OpenSSH | External terminal client |
| **x86_64 Emulation** | Optional native Apple Rosetta (`--rosetta`) | N/A |
| **Nested Virtualization** | Optional KVM inside guest (M3 or newer) | Hardware-dependent |
| **Host Monitoring** | Native macOS Menu Bar Extra + XNU `proc_pidinfo` RAM | External task manager |

---

## App Interface & Visual Showcase

### New Machine — OS Platform & Pre-Launch Customization

Choose from **19 Linux families (55 ARM64 templates)** — all visible by default in a responsive **anodized metallic** UI — and step through a clean **3-step guided flow** (`Select OS → Resources & Config → Review & Launch`) with hardware presets (`Light`, `Balanced`, `Developer`, `Pro`), fine-grained CPU/RAM/disk steppers, **CLI Only vs GUI + CLI** mode (XFCE4 / Ubuntu GNOME / KDE Plasma + optional Linux account), **Internet (NAT) vs Private (Offline)** network isolation, and Rosetta x86_64 / nested virtualization toggles before booting.

<p align="center">
  <img src="docs/assets/app-os-platform.svg" alt="MAC-SL New Machine — OS Platform &amp; Pre-Launch Customization" width="100%" />
</p>

### Machine Overview, Resource Editor & Live XNU Telemetry

Inspect running state, live kernel RSS RAM, thread count, and active virtualization flags — or open **Edit Machine Settings** to tune CPU, RAM, disk limit (up to 512 GiB), Rosetta, and nested KVM.

<p align="center">
  <img src="docs/assets/app-overview-customization.svg" alt="MAC-SL Machine Overview, Resource Editor &amp; Live Telemetry" width="100%" />
</p>

### GUI + CLI Linux Desktop Workspace (XFCE4, Ubuntu / GNOME & KDE Plasma)

Choose **GUI + CLI** on any Linux VM to run a full desktop right inside MAC-SL over a **private SSH-tunneled session** (`ControlMaster=no` + serialized tunnel handoff + ephemeral per-session `VncAuth` credentials) with **zero VNC chrome**, lock-safe auto-healing `systemd` display services (waits for `apt/dpkg` locks and auto-recovers), live install logs with elapsed/estimated time, **one-click Run in Terminal**, **Detach Mode** (dedicated full-resolution window), seamless **Full Screen**, scaling toggle, one-click desktop screenshots, and guest key combos (`Ctrl+Alt+T`, `Super`, `Ctrl+Alt+Del`). Optional username and password fields keep your desktop screen visible while enabling `sudo` and lock-screen authentication.

<p align="center">
  <img src="docs/assets/app-gui-desktop.svg" alt="MAC-SL GUI + CLI Linux Desktop Workspace with Detach Mode &amp; Full Screen" width="100%" />
</p>

### Multi-Tab 60 FPS Terminal & Hardened SSH Workspace

Work across parallel local Linux PTY sessions and remote hardened OpenSSH servers side by side in a single dark-mode window with a live ARM64 status bar.

<p align="center">
  <img src="docs/assets/app-terminal-ssh.svg" alt="MAC-SL Multi-Tab 60 FPS Terminal &amp; Hardened SSH Workspace" width="100%" />
</p>

### macOS Top Menu Bar Companion

Monitor total live RAM, active vCPUs, and memory pressure from your macOS top bar — and click any running VM to jump straight into its terminal tab.

<p align="center">
  <img src="docs/assets/menubar-preview.svg" alt="MAC-SL macOS Top Menu Bar Companion Preview" width="100%" />
</p>

---

## Features

### Linux OS Catalog (19 Families · 55 Templates)

Every Linux family appears in **New machine** (showing **All** by default) with a **Version** picker right above the grid. Template IDs are strictly synchronized between `Engine/src/main.rs` (`DISTROS`), `App/Model.swift` (`Distro.all`), and the bundled Lima YAML definitions — verified automatically on every build and CI run.

| OS Family | Versions Included | Template IDs |
|---|---|---|
| **Ubuntu** | 27.04 · Preview, 26.10, 26.04 LTS, 25.10, 25.04, 24.10, 24.04 LTS, 22.04 LTS, 20.04 LTS | `experimental/ubuntu-27.04`, `ubuntu-26.10`, `ubuntu-26.04`, `ubuntu-25.10`, `ubuntu-25.04`, `ubuntu-24.10`, `ubuntu-24.04`, `ubuntu-22.04`, `ubuntu-20.04` |
| **Debian** | 13 · Trixie, 12 · Bookworm, 11 · Bullseye, Sid · Unstable | `debian-13`, `debian-12`, `debian-11`, `experimental/debian-sid` |
| **Fedora** | 45 · Cloud, 44 · Cloud, 43 · Cloud, 42 · Cloud, 41 · Cloud, Rawhide · Preview | `fedora-45`, `fedora-44`, `fedora-43`, `fedora-42`, `fedora-41`, `experimental/fedora-rawhide` |
| **Alpine** | 3.25, 3.24, 3.23, 3.22, 3.21 · Minimal | `alpine-3.25`, `alpine-3.24`, `alpine-3.23`, `alpine-3.22`, `alpine-3.21` |
| **Arch Linux** | Rolling | `archlinux` |
| **Gentoo** | Rolling · Source | `experimental/gentoo` |
| **Rocky Linux** | 10, 9, 8 | `rocky-10`, `rocky-9`, `rocky-8` |
| **AlmaLinux** | Kitten 10 · Preview, 10, 9, 8 | `experimental/almalinux-kitten-10`, `almalinux-10`, `almalinux-9`, `almalinux-8` |
| **Oracle Linux** | 10, 9, 8 | `oraclelinux-10`, `oraclelinux-9`, `oraclelinux-8` |
| **CentOS** | Stream 10, Stream 9 | `centos-stream-10`, `centos-stream-9` |
| **openSUSE** | Leap 16, Leap 15, Tumbleweed · Preview | `opensuse-leap-16`, `opensuse-leap-15`, `experimental/opensuse-tumbleweed` |
| **Docker** | Rootless Engine, Rootful Engine | `docker`, `docker-rootful` |
| **Podman** | Rootless Engine, Rootful Engine | `podman`, `podman-rootful` |
| **BuildKit** | Container Builder | `buildkit` |
| **Apptainer** | Rootless HPC, Rootful HPC | `apptainer`, `apptainer-rootful` |
| **faasd** | Serverless Linux | `faasd` |
| **Linuxbrew** | Homebrew on Linux | `homebrew-linux` |
| **K3s** | Lightweight Kubernetes | `k3s` |
| **Kubernetes** | Full Cluster, k0s, RKE2 · Preview, Usernetes · Rootless | `k8s`, `k0s`, `experimental/rke2`, `experimental/u7s` |

> **Container Note:** `docker`, `docker-rootful`, `podman`, `podman-rootful`, `k3s`, `k8s`, `k0s`, and `experimental/rke2` automatically preserve `containerd` inside the guest; standard Linux OS templates disable it (`--containerd=none`) for maximum boot speed and minimal RAM usage. First boot requires internet access to fetch the upstream cloud image.

---

### VM Creation, Presets & Live Resource Editing

Create, tune, duplicate, and manage every Linux VM cleanly from the **New machine** screen, machine **Overview**, `…` menu, or sidebar context menu:

- **4 Built-in Resource Presets**
  - **Light** — `1 vCPU · 1 GiB RAM · 16 GiB disk`
  - **Balanced** — `2 vCPU · 2 GiB RAM · 24 GiB disk`
  - **Developer** — `4 vCPU · 4 GiB RAM · 48 GiB disk`
  - **Pro** — `8 vCPU · 8 GiB RAM · 64 GiB disk`
- **Granular Allocation Steppers** — `1–32 vCPU`, `1–64 GiB RAM`, and `8–512 GiB` growing virtual disk limit (automatically capped to your Mac's available CPU cores and memory).
- **Pre-Launch & Post-Launch Options**
  - **Network Access (`internet` | `private`)** — Choose standard **Internet (NAT)** or isolated **Private (Offline)** mode (disables `.hostResolver` and drops default IPv4/IPv6 routes on boot while preserving host-guest SSH/GUI loopback).
  - **Rosetta x86_64 Emulation (`--rosetta`)** — Run Intel (`x86_64`) Linux binaries seamlessly on Apple Silicon using Apple's Rosetta translation layer.
  - **Nested Virtualization (`--nested-virt`)** — Enable KVM hardware virtualization inside the Linux guest (requires Apple M3 or newer).
- **Dedicated Full-Page Workflows (Zero Modal Popups)** — **Settings**, **Benchmark**, **Edit resources**, **Clone**, **VS Code SSH**, and **Launch & Setup** all open as spacious full-page views with minimal motion-blur transitions and seamless sidebar backgrounding (clicking any sidebar item minimizes an active setup into the sidebar progress card automatically).
- **Edit Resources Anytime** — Open **Edit resources** from Overview or the context menu to change CPU, RAM, disk limit (with strict anti-shrink protection so virtual disks cannot be corrupted), Rosetta, or nested virtualization. Running machines stop safely before saving changes.
- **Clone Machine** — Duplicate any VM (disk, installed packages, and config) into a new independent environment via `limactl clone`.
- **Factory Reset** — Wipe a VM's disk and reinstall a clean OS image while keeping its name and resource spec (requires typing the exact machine name).
- **Safe Save & Stop / Restart / Delete** — Confirmations close shell tabs cleanly before stopping or restarting. Deletion refuses symlinks, verifies the VM is `Stopped`, requires exact name confirmation, and only cleans up `<name>.spec` after the runtime succeeds.
- **Copy Shell Command** — Copies the exact escaped `msl shell <name>` command for use inside Apple Terminal.app or iTerm2.

> Guest disks persist files, installed packages, and configuration across shutdowns. Closing a terminal tab or quitting the app never forces a VM shutdown — always use **Save & Stop** before turning off your Mac.

---

### Built-in 60 FPS Multi-Tab Terminal

MAC-SL ships a fast, native VT100/ANSI terminal (`App/Terminal.swift`) attached to real macOS pseudo-terminals (`openpty` + `setsid` + `TIOCSCTTY`):

- **60 FPS Coalesced Rendering** — Buffers rapid output with a 16 ms redraw window, caches regular/bold `NSFont` and glyph cell dimensions in `ConsoleView.Coordinator`, and skips redundant `NSAttributedString` rebuilds when `revision` and view bounds are unchanged.
- **Full Multi-Tab Isolation** — Open unlimited independent shells per running VM or remote SSH host; closing one tab never disturbs another.
- **Terminal Capabilities** — Multi-byte UTF-8 boundary preservation across reads, 1,200-line scrollback buffer (with **Clear scrollback**), alternate screen buffer (`?47`, `?1047`, `?1049`), cursor movement & erase CSI sequences, SGR colors & bold styling, window resize propagation via `TIOCSWINSZ`, Cmd+V paste, and automatic **Reconnect** banner if a shell exits.
- **Customizable** — Adjust terminal font size (`11–22 pt`) and toggle the bottom ARM64 resource status bar in **Settings (`⌘,`)**.

---

### Hardened Remote OpenSSH Client

Press **`⇧⌘S`** or click **Connect SSH** to launch remote Linux sessions in the same tab strip alongside local VMs:

- **Flexible Input Parsing** — Accepts hostnames, IPv4, IPv6, `user@host`, `dev@[::1]`, and custom ports (`1–65535`). Validated identically in Swift (`App/SSH.swift`) and Rust (`Engine/src/main.rs`).
- **Hardened OpenSSH Flags** — Always invokes `/usr/bin/ssh` directly (never a shell) with:
  - `StrictHostKeyChecking=ask` (verify fingerprints manually before trusting)
  - `ConnectTimeout=15`
  - `ForwardAgent=no`
  - `ClearAllForwardings=yes`
  - `PermitLocalCommand=no`
- **Zero Credential Storage** — MAC-SL never stores SSH passwords or private keys; interactive auth prompts appear directly inside the terminal tab.
- **Multi-Tab Remote Sessions** — Press **`⌘T`** inside an SSH tab to open another parallel shell to the same remote host.

---

### macOS Top Menu Bar Companion & Live Telemetry

Always accessible from the top-right macOS menu bar (`App/MenuBar.swift`):

- **Crisp Status Icon** — Displays Apple's hierarchical `apple.terminal` / `apple.terminal.fill` SF Symbol with a live count of running Linux VMs.
- **Real-Time XNU Resource Telemetry** — Polls the Rust engine (`msl stats`) every 2.5 seconds to show:
  - Total **LIVE RAM** (resident set size / RSS from the macOS kernel)
  - **ACTIVE vCPU** count across running machines
  - **ALLOC RAM** total and a live **Memory Pressure** progress bar
  - Per-machine live RSS RAM, vCPU, and thread count
- **One-Click Terminal Jump** — Clicking any running machine activates MAC-SL, brings the workspace window to the front, and immediately focuses or opens that machine's terminal tab.
- **Inline Controls** — Start, Save & Stop, Refresh, open **New VM**, launch **SSH**, or **Quit** directly from the popover.

---

### Zero-Dependency Rust Engine & Performance

The `msl` CLI (`Engine/src/`) compiles with **zero external crates** using aggressive release optimizations (`opt-level = 3`, `lto = "fat"`, `codegen-units = 1`, `panic = "abort"`, `strip = true`):

| Optimization | Implementation | Impact |
|---|---|---|
| **Fast-Path `msl list`** | Checks `ha.pid` / `vz.pid` with POSIX `kill(pid, 0)` + `ssh.config` instead of spawning Go `limactl` | **`< 1 ms`** vs `~150–300 ms` (with automatic `limactl` fallback) |
| **Direct OpenSSH Shell** | `msl tty` / `msl shell` directly `exec`s `/usr/bin/ssh -F ssh.config lima-<name>` when running | **`~40 ms`** vs `~350 ms` tab open |
| **Live Kernel Telemetry** | `msl stats <name>` calls macOS `proc_pidinfo(PROC_PIDTASKINFO)` directly in Rust | Real-time RSS RAM, CPU ns & threads with zero overhead |
| **4-Way Parallel Prefetcher** | `msl prefetch <name>` downloads cloud images over 4 byte-range streams via `pwrite` (`write_all_at`) | Faster first-boot downloads + live `PROGRESS` streaming |
| **FIPS 180-4 SHA-256** | Pure-Rust `Engine/src/sha256.rs` (verified against NIST vectors & Lima URL hashes) | Cryptographic integrity verification before cache commit |
| **Buffered I/O & Storage Ops** | `BufWriter<StdoutLock>` + native `msl info` & `msl prune` | Measured **`160+ calls/s · 2.78 ms median`** on Apple Silicon |

---

### Engine Benchmark, Progress Tracking & Settings

- **Live Download & Boot Progress** — Structured `PROGRESS\t<bytes>\t<total>\t<rate>\t<url>` lines from `msl prefetch` (plus fallback Lima cache inspection and HTTP `HEAD`/`Range` size probing) feed a staged activity panel with bytes transferred, smoothed EMA speed, ETA, sidebar mini-card (**Run in background**), and Dock badge percentage.
- **Engine Benchmark** — Open **Benchmark → Run test** to run 24 batches × 8 = **192 local `msl catalog` invocations** with a live animated `SpeedDial` showing calls/sec, median latency, 95th percentile latency, peak speed, and batch history chart.
- **Settings (`⌘,`)** — Configure app language (12 languages), default allocation preset for new machines, terminal font size (`11–22 pt`) with live preview, terminal status bar toggle, and live **Storage (Rust Engine)** panel displaying **Virtual disks** and **Image cache** sizes with one-click **Clear cache** (`msl prune`).

### DevOps Labs, CyberSec Lab & 200 Tools

- **Expandable `LABS` Sidebar Category** — Full-page **`DevOps Labs`** (`⌘L`, 6 presets: `docker-dev`, `k3s-dev`, `podman-dev`, `linux-sysadmin`, `devops-ci`, `web-stack`) and **`CyberSec Lab`** (`⇧⌘L`, 4 presets: `linux-sec`, `sec-net`, `sec-forensics`, `sec-redblue`) with a **3-step guided flow** (`Select Lab → Configure → Review & Launch`), `macsl.json` import, **Auto (Recommended) vs Custom (Lab Name, OS, CPU/RAM/Disk & Internet/Private Network)** setup, and matching tools preview that jumps directly into the `Tools` tab.
- **Dedicated `Tools` Section (200 Tools, Vertical Category Sidebar & In-App Sandbox)** — Independently scrollable vertical category sidebar paired with a responsive tool grid covering **144 CyberSec tools** (9 categories: Network & Recon, Web & API Security, Exploitation & Red Team, OSINT & Threat Intel, Container & Cloud Sec, Code, Secrets & SAST, Host Hardening & EDR, Forensics, RE & Malware, Crypto & Identity) and **56 DevOps tools** (6 categories: Containers & Registries, Kubernetes & Mesh, CI/CD & GitOps, IaC & Config, Linux & Sysadmin, Observability & Load). Pre-install MAC-SL's built-in ARM64 sandbox (`macsl-tools`) once with zero external Docker Desktop dependency — each tool pulls on demand and launches inside an interactive PTY tab with live OSC loading indicators, **Clear**, **Restart**, and **New tab** controls.
- **Full-Page Hardened SSH (`⇧⌘S`)** — Dedicated SSH workspace matching `New machine`, with inline validation, persisted recent hosts, active remote tab switcher, and enforced OpenSSH hardening defaults.

### 12-Language Localization & All-Linux GUI Support

- **Instant Language Switching** — Choose from **12 languages** in Settings: English, Marathi, Hindi, Japanese, German, Chinese, Korean, Spanish, French, Portuguese, Russian, and Polish.
- **All-Linux GUI + CLI Support** — Every Linux template exposes `GUI + CLI` (XFCE4, Ubuntu / GNOME, and KDE Plasma on full distros; XFCE4 on Alpine, container, HPC, Linuxbrew, and Gentoo images) with lock-safe automated setup, live logs, elapsed/estimated timers, and one-click **Run in Terminal** fallback for interactive permissions or prompts.

---

## Native Hypervisor Engine (`msl-vz`)

Alongside the stable Lima backend, MAC-SL includes the foundation for **Option 3 — our own direct Rust + Apple `Virtualization.framework` hypervisor engine** designed to eliminate the ~100 MB Go `limactl` dependency completely.

See the full engineering specification and phased rollout plan in **[docs/VZ_HYPERVISOR_PLAN.md](docs/VZ_HYPERVISOR_PLAN.md)**.

### Implemented Components
- **[App/MAC-SL.entitlements](App/MAC-SL.entitlements)** — Grants `com.apple.security.virtualization = true`.
- **[Engine/src/vz.rs](Engine/src/vz.rs)** — Pure-Rust provisioning engine:
  - **ISO 9660 (ECMA-119) `CIDATA` Seed Generator** — Builds NoCloud `seed.iso` images with zero external tools (`mkisofs`/`hdiutil`), auto-configuring `macsl` login on `serial-getty@hvc0` and optional Rosetta VirtioFS mount.
  - **QCOW2 v2/v3 Header Inspector** — Parses image magic, version, cluster bits, and virtual disk size.
  - **Sparse APFS `disk.raw` Manager** — Instant zero-block sparse disk creation and expansion with anti-shrink guards.
  - **Unix-Socket Console Bridge** — Attaches stdin/stdout directly to `console.sock` with zero SSH handshake.
- **[Hypervisor/msl-vz.swift](Hypervisor/msl-vz.swift)** — ~200 KB entitled ARM64 runner using `VZEFIBootLoader` (persistent `efi-vars.fd`), `VZVirtioBlockDevice`, `VZNATNetworkDeviceAttachment`, `VZVirtioTraditionalMemoryBalloonDevice`, `VZVirtioSocketDevice` (`vsock`), `VZVirtioConsoleDeviceSerialPort` (`hvc0`), optional `VZLinuxRosettaDirectoryShare` & `isNestedVirtualizationEnabled`, and graceful ACPI `requestStop()` on `SIGTERM`/`SIGINT`.

### Target Gains vs Bundled Lima
- **Runtime Size**: `~200 KB` (`msl-vz`) + `~500 KB` (`msl`) vs `~100 MB` Go `limactl` bundle.
- **Cold Boot Time**: `~2–4s` (direct UEFI + `hvc0`) vs `~12–20s`.
- **Shell Open Latency**: `< 10 ms` (Unix socket) vs `~350 ms`.
- **Idle Overhead**: `~8 MB` + dynamic `VirtioBalloon` reclaim vs `+100–200 MB` per VM.
- **Next Phases**: Pure-Rust QCOW2 cluster unpacker, `vsock` multi-tab PTY multiplexer, and instant `< 5 ms` APFS `clonefile(2)` VM snapshots.

---

## Agentic AI (beta testing)

MAC-SL's integrated **Agentic AI** mode brings context-aware Linux assistance directly into your terminal workflow — built with strict privacy, user control, and dual model execution options:

### Two Flexible Model Backends
1. **Local LLM (On-Device Apple Silicon)**
   - Run open-weight LLMs privately on your Mac's Apple Silicon GPU / Neural Engine.
   - **100% offline & private** — no prompts, command histories, logs, or terminal output ever leave your device.
   - Ideal for air-gapped environments, confidential repos, and zero API cost.
2. **Bring Your Own API Key (Cloud Models)**
   - Connect frontier cloud LLMs using your own provider API key when you want deeper multi-step reasoning, complex script synthesis, or large log analysis.
   - Keys are supplied by the user — MAC-SL ships with no hidden telemetry or hardcoded endpoints.

### Core Capabilities
- **Pre-Execution Command Explainer** — Select or paste a shell command to break down every flag, pipe, redirect, and potential side effect (especially destructive commands like `rm`, `chmod`, `dd`, or `systemctl`) before you press Enter.
- **Error Diagnostics & Recovery** — When a command fails with a non-zero exit code, inspect the stderr and recent output to surface the root cause and concrete copy-ready fix commands.
- **Distro-Aware Workflows** — Tailors package installation, service management, and troubleshooting steps to the active VM's OS family (`apt` for Ubuntu/Debian, `dnf` for Fedora/Rocky/Alma/Oracle/CentOS, `apk` for Alpine, `pacman` for Arch, `zypper` for openSUSE).
- **Security-First Design** — Never auto-executes commands silently; every proposed action requires explicit user review and approval. On the native `msl-vz` backend, diagnostics are designed to travel over an isolated **`VZVirtioSocket` (`vsock`)** channel rather than exposing network ports.

> **Current Build Status:** This release showcases the Agentic AI preview slide and reserves the `vsock` transport inside `msl-vz`. Active API credential prompts and automated terminal-output transmission are intentionally disabled in the current build until the local LLM / BYO-key runner is toggled on.

---

## System Architecture

<p align="center">
  <img src="docs/assets/architecture.svg" alt="MAC-SL 3-Layer System Architecture" width="100%" />
</p>

```mermaid
flowchart LR
    UI["MAC-SL.app\n(SwiftUI + AppKit)"] -->|"Process / openpty()"| MSL["msl (Rust Engine)\nValidation · Fast-Path · Prefetch · VZ Init"]
    MSL -->|"Stable VM Ops"| LIMA["Bundled limactl 2.3.2\n(Apple VZ, aarch64)"]
    MSL -->|"Direct Shell / Remote"| SSH["/usr/bin/ssh\n(Hardened OpenSSH)"]
    MSL -->|"Native VZ Ops"| VZ["msl-vz Runner\n(VZEFIBootLoader · hvc0 · vsock)"]
    LIMA --> APPLE["Apple Virtualization.framework"]
    VZ --> APPLE
    APPLE --> LINUX["ARM64 Linux Guests\n(55 Templates)"]
```

---

## On-Disk State & Storage Layout

All user data stays cleanly separated from the app bundle and source repository:

| Path | Contents |
|---|---|
| `~/.mac-sl/<name>.spec` | TSV machine profile (`<template>\t<cpu>\t<ram>\t<disk>\t<rosetta>\t<nested>\t<mount>\t<shell>\t<ssh_port>\t<dns>\t<gui>\t<gui_port>\t<desktop>\t<network>`) |
| `~/.mac-sl/vms/<name>/` | Lima VM data, `lima.yaml`, virtual disk, `ha.pid`, and `ssh.config` (`LIMA_HOME`) |
| `~/.mac-sl/vz/<name>/` | Native `msl-vz` directory (`config.json`, sparse `disk.raw`, `seed.iso`, `efi-vars.fd`, `machine-id`, `vz.pid`, `console.sock`) |
| `~/Library/Caches/lima/download/by-url-sha256/` | Shared downloaded cloud image cache (`data`, `url`, `sha256.digest`) |

---

## CLI Reference (`msl`)

The bundled Rust CLI is located at `MAC-SL.app/Contents/Resources/runtime/bin/msl`:

```sh
msl="$PWD/MAC-SL.app/Contents/Resources/runtime/bin/msl"

# Catalog & diagnostics
"$msl" catalog                                        # List all 55 verified ARM64 template IDs
"$msl" list                                           # Fast <1ms VM listing with live status
"$msl" stats <name>                                   # Live XNU PID, RSS bytes, CPU ns, threads
"$msl" info                                           # Version, VM count, disk & cache byte totals
"$msl" prune                                          # Safely clear shared image download cache

# Lifecycle & resource management
"$msl" create <name> <template> <cpu> <ram> <disk> [rosetta nested mount [shell ssh_port dns [gui [desktop [internet|private]]]]]
"$msl" edit <name> <cpu> <ram> <disk> <rosetta> <nested> <mount> [shell ssh_port dns [gui [desktop [internet|private]]]]
"$msl" desktop-setup <name> [xfce|gnome|kde] [user]   # Lock-safe desktop setup (MACSL_GUI_PASS via env)
"$msl" desktop-session <name>                         # Dedicated SSH-tunneled private desktop session (ControlMaster=no)
"$msl" clone <old-name> <new-name>                    # Clone stopped VM into new instance
"$msl" start <name>                                   # Boot VM via Apple VZ
"$msl" stop <name>                                    # Cleanly save & stop VM
"$msl" reset <name> --confirm <name>                  # Factory-reset disk & reinstall OS
"$msl" delete <name> --confirm <name>                 # Delete stopped VM & profile (refuses symlinks)

# Downloads & shells
"$msl" prefetch <name>                                # 4-way parallel range download + SHA-256 verify
"$msl" shell <name> [command ...]                     # Open shell (direct SSH fast-path when running)
"$msl" ssh <host> <user> <port>                       # Hardened OpenSSH session in new PTY

# Native Apple Virtualization.framework (Option 3)
"$msl" vz-check                                       # Probe host VZ limits, Rosetta & nested KVM
"$msl" vz-init <name> <template> <cpu> <ram> <disk> [rosetta nested]
"$msl" vz-run <name>                                  # Launch entitled msl-vz runner
"$msl" vz-console <name>                              # Attach directly to hvc0 console.sock (no SSH)
```

---

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘N` | Create a new Linux machine |
| `⇧⌘S` | Open full-page Connect SSH workspace |
| `⌘L` | Open DevOps Labs & 56 DevOps tools |
| `⇧⌘L` | Open CyberSec Lab & 144 security tools |
| `⌘T` | Open a new terminal tab in the active VM or SSH host |
| `⌘1` – `⌘9` | Switch directly to terminal tab 1–9 |
| `⇧⌘W` | Close the active shell tab |
| `⌘R` | Refresh machine status list |
| `⌘,` | Open Settings (presets, font size, status bar, cache) |
| `←` / `→` | Navigate tour slides |

---

## Local Development & Testing

### Prerequisites
- Apple Silicon Mac with Xcode Command Line Tools, Rust (`cargo`, `rustfmt`, `clippy`), and Lima 2.3.2 (via Homebrew, `LIMA_PREFIX`, or verified cached bottle).

### Build, Test & Run

```sh
# 1. Build full MAC-SL.app bundle (Rust fat-LTO + Swift app + msl-vz + AppIcon + Lima + codesign)
./Scripts/build.sh

# 2. Run Rust checks (enforced in CI)
cargo fmt --manifest-path Engine/Cargo.toml --check
cargo clippy --manifest-path Engine/Cargo.toml --all-targets --locked -- -D warnings

# 3. Run full isolated test suite (33 Rust unit tests + mock runtime + PTY + SSH + VZ Smoke tests)
./Tests/test.sh

# 4. Probe native Apple Virtualization capabilities on this Mac
./MAC-SL.app/Contents/Resources/runtime/bin/msl vz-check

# 5. Package production DMG installer + SHA-256 checksum (dist/MAC-SL-0.5.0-arm64.dmg)
./Scripts/package-dmg.sh

# 6. Launch the app
open MAC-SL.app
```

### Continuous Integration
[`.github/workflows/test.yml`](.github/workflows/test.yml) runs on every push, pull request, and manual dispatch on macOS, verifying `cargo fmt`, `cargo clippy -D warnings`, Swift compilation, icon generation, `Info.plist` linting, and the full `./Tests/test.sh` harness.

---

## Security Invariants & Limitations

- **Strict Process Boundary** — The Swift app never executes `limactl` or `/usr/bin/ssh` directly; every call passes through `msl`.
- **Zero Shell Evaluation** — All subprocesses receive explicit argument arrays validated against whitelists (`^[a-z][a-z0-9-]{0,23}$` names, 55 allowed templates, bounded CPU/RAM/disk ranges, validated DNS/IP/user/port SSH targets).
- **Symlink & State Guards** — `msl delete`, `msl edit`, `msl clone`, `msl reset`, and `msl prune` reject symlinks and verify stopped states before destructive operations.
- **No Host Home Sharing by Default** — VMs launch with `--mount-none` for strong host filesystem isolation.
- **Known Limitations**
  - Upstream availability for all 55 cloud images depends on each distro's mirrors; Tumbleweed, Debian Sid, Fedora Rawhide, Ubuntu 27.04, AlmaLinux Kitten 10, Gentoo, RKE2, and Usernetes (`u7s`) are experimental previews.
  - The built-in VT100 terminal handles common ANSI controls with 1,200-line scrollback; for complex full-screen TUI tools or true-color rendering, use **Copy shell command** in Terminal.app.
  - Local builds use ad-hoc signing (`codesign --sign -`). Public distribution requires Developer ID signing, license review, and notarization.
  - While the SwiftUI layer targets macOS 14+, the bundled Homebrew `limactl` runtime sets `LSMinimumSystemVersion` dynamically from `otool -l` during packaging.

---

## License

MAC-SL is **dual-licensed** under your choice of open-source license (**`Apache-2.0 OR MIT`**):

- **[Apache License 2.0](LICENSE-APACHE)** — Includes an explicit **patent grant** with defensive patent-litigation termination (Section 3) and trademark reservation (Section 6).
- **[MIT License](LICENSE-MIT)** — Permissive copyright license for broad compatibility.
- **Commercial / Enterprise License** — Available upon request for custom patent terms, OEM distribution, SLA support, or proprietary extensions. See [LICENSE](LICENSE) and [NOTICE](NOTICE) for full multi-license, trademark, and patent-filing details.

Bundled third-party runtimes (including Lima under Apache-2.0) retain their own licenses inside `MAC-SL.app/Contents/Resources/runtime/`.

---

## Author & Repository

<p align="center">
  <strong>Developed by Yash P. Chokhat</strong><br/>
  <a href="https://github.com/yashchokhat/MAC-SL">github.com/yashchokhat/MAC-SL</a>
</p>
