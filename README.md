<p align="center">
  <img src="docs/assets/file_00000000365c9211bb19b6486b9d1f34.png" alt="MAC-SL — Native ARM64 Linux Desktop &amp; Hypervisor for Apple Silicon" width="100%" />
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.6.0-27A9FF?style=for-the-badge&amp;labelColor=0B1320" alt="Version 0.6.0" />
  <img src="https://img.shields.io/badge/Lima--Free-Native%20Apple%20VZ-10B981?style=for-the-badge&amp;labelColor=0B1320" alt="Lima-Free Native Apple VZ" />
  <img src="https://img.shields.io/badge/macOS-Apple%20Silicon%20(ARM64)-111827?style=for-the-badge&amp;logo=apple&amp;logoColor=27A9FF" alt="macOS Apple Silicon ARM64" />
  <img src="https://img.shields.io/badge/Swift%205-SwiftUI%20%2B%20AppKit-F05138?style=for-the-badge&amp;logo=swift&amp;logoColor=white" alt="Swift 5" />
  <img src="https://img.shields.io/badge/Rust%20Engine-Zero%20Dependencies-27A9FF?style=for-the-badge&amp;logo=rust&amp;logoColor=white&amp;labelColor=0B1320" alt="Rust Zero Dependencies" />
  <img src="https://img.shields.io/badge/Linux%20Templates-55%20ARM64-10B981?style=for-the-badge&amp;logo=linux&amp;logoColor=white&amp;labelColor=0B1320" alt="55 ARM64 Linux Templates" />
  <img src="https://img.shields.io/badge/License-Apache--2.0%20OR%20MIT-F59E0B?style=for-the-badge&amp;labelColor=0B1320" alt="Dual License Apache-2.0 OR MIT" />
</p>

<p align="center">
  <strong>Run native, isolated ARM64 Linux machines, private GUI desktops, 248 DevOps &amp; CyberSec tools, AI/LLM labs, and SSH sessions on Apple Silicon — 100% Lima-free, powered by a zero-dependency Rust engine (<code>msl</code>), entitled Apple Virtualization runner (<code>msl-vz</code>), and static 492 KB ARM64 guest agent (<code>msl-guest</code>) over <code>AF_VSOCK</code>.</strong>
</p>

<p align="center">
  <a href="#download--install-macos-apple-silicon">Download DMG</a> ·
  <a href="#live-app-screenshots">Screenshots</a> ·
  <a href="#system-design--architecture">System Design</a> ·
  <a href="#linux-os-catalog-19-families--55-templates">55 OS Templates</a> ·
  <a href="#devops-labs-cybersec-lab--248-tools">Labs &amp; 248 Tools</a> ·
  <a href="#cli-reference-msl">CLI Reference</a> ·
  <a href="#developer--ecosystem-projects">Developer</a>
</p>

---

## Table of Contents

- [Download & Install (macOS Apple Silicon)](#download--install-macos-apple-silicon)
- [Overview & Design Philosophy](#overview--design-philosophy)
- [Complete Technical Guide & Benchmarks (`docs/ARCHITECTURE_AND_GUIDE.md`)](docs/ARCHITECTURE_AND_GUIDE.md)
- [MAC-SL vs WSL 2, Lima & Top Tools](#mac-sl-vs-wsl-2-lima--top-tools)
- [Live App Screenshots](#live-app-screenshots)
- [System Design & Architecture](#system-design--architecture)
  - [3-Layer Process Boundary](#3-layer-process-boundary-100-lima-free-native-stack)
  - [VM Lifecycle State Machine](#vm-lifecycle-state-machine)
  - [Private Desktop SSH Tunnel Sequence](#private-desktop-ssh-tunnel-sequence)
  - [In-App Sandbox & 248-Tool Execution Flow](#in-app-sandbox--248-tool-execution-flow)
  - [Download Prefetch & SHA-256 Integrity Pipeline](#download-prefetch--sha-256-integrity-pipeline)
  - [Performance Fast-Paths](#performance-fast-paths)
- [Features](#features)
  - [Linux OS Catalog (19 Families · 55 Templates)](#linux-os-catalog-19-families--55-templates)
  - [VM Creation, Presets, Networking & Resource Editing](#vm-creation-presets-networking--resource-editing)
  - [Built-in 60 FPS Multi-Tab Terminal & Hardened OpenSSH](#built-in-60-fps-multi-tab-terminal--hardened-openssh)
- [Native Hypervisor Engine (`msl-vz`)](#native-hypervisor-engine-msl-vz)
- [Tech Stack & Why Zero-Dependency Rust](#tech-stack--why-zero-dependency-rust)
- [Agentic AI (beta testing)](#agentic-ai-beta-testing)
- [On-Disk State & Storage Layout](#on-disk-state--storage-layout)
- [CLI Reference (`msl`)](#cli-reference-msl)
- [Keyboard Shortcuts](#keyboard-shortcuts)
- [Local Development, Testing & GitHub Actions CI](#local-development-testing--github-actions-ci)
- [Security Invariants & Limitations](#security-invariants--limitations)
- [License](#license)
- [Developer & Ecosystem Projects](#developer--ecosystem-projects)

---

## Download & Install (macOS Apple Silicon)

Download the ready-to-install macOS Apple Silicon (ARM64) disk image directly from this repository:

| File | Size | Purpose |
|---|---|---|
| **[`dist/MAC-SL-0.6.0-arm64.dmg`](dist/MAC-SL-0.6.0-arm64.dmg)** | 10 MB | Compressed Lima-free macOS installer (`MAC-SL.app` 12 MB + `/Applications` shortcut + `LICENSE`) — **67% smaller** than v0.5.0! |
| **[`dist/MAC-SL-0.6.0-arm64.dmg.sha256`](dist/MAC-SL-0.6.0-arm64.dmg.sha256)** | — | SHA-256 verification checksum (`baf958822321d693d7402169cad468df7ce6dddd9bcb537b48a3329b312ca2e2`) |

### Install Steps
1. Open **`dist/MAC-SL-0.6.0-arm64.dmg`**.
2. Drag **`MAC-SL.app`** into **`Applications`**.
3. Verify the checksum if desired:
   ```sh
   shasum -a 256 -c dist/MAC-SL-0.6.0-arm64.dmg.sha256
   ```
4. Launch **MAC-SL** from Applications (macOS 14.0+ Apple Silicon). *(Local builds are ad-hoc signed; if macOS Gatekeeper warns on first launch, right-click → **Open** or run `xattr -dr com.apple.quarantine /Applications/MAC-SL.app`.)*

### Measured Apple Silicon Benchmarks (Mac mini M4 · `Mac16,10` · macOS 27.3.1)

| Metric | Measured Result | Target |
|---|---|---|
| Cached cold boot (`debian-13`, 20/20 cycles) | **3.85 s median** · **4.25 s p95** | ≤ 5 s |
| Warm `AF_VSOCK` guest `exec` (n=25) | **2.64 ms median** · **3.29 ms p95** | ≤ 50 ms |
| Hypervisor process RSS (`msl-vz`) | **19.4 MiB** | — |
| Instant APFS CoW checkpoint create | **~7 ms** | — |
| App bundle / DMG size | **12 MB `.app` / 10 MB `.dmg`** (runtime: **1.56 MB**) | Lima-free |
| Non-destructive `msl migrate` (with real boot check) | **11.5 s** (preserves original Lima VM untouched) | Zero loss |
| Local Swift→Rust CLI bridge (`Benchmark`) | **145.7 calls/s** (**2.94 ms median**) | — |
| **4-Archetype Live Matrix** | `debian-13` (glibc+systemd), `alpine-3.25` (musl+OpenRC), `fedora-45` (RPM+SELinux), `docker` (Ubuntu 26.04 + Docker) — **4/4 PASS** | 4/4 |

---

## Overview & Design Philosophy

**MAC-SL** is a native macOS Linux workspace, multi-tab terminal, security/DevOps lab platform, and hypervisor controller built specifically for **Apple Silicon (M1 / M2 / M3 / M4+)**.

- **Zero External Host Prerequisites** — No Docker Desktop, no Homebrew required for end users, no Electron wrapper, and zero third-party Rust crates.
- **Dedicated Full-Page Workflows** — **New machine**, **Labs**, **Settings**, **Benchmark**, **Edit**, **Clone**, **VS Code SSH**, and **Launch progress** all run as clean full-page anodized metallic views with minimal motion-blur transitions and seamless sidebar backgrounding.
- **Private & Isolated by Default** — Host folders stay unmounted until requested, **Private (Offline)** VMs drop outbound internet routes on boot, and GUI desktops bind strictly to guest loopback over dedicated SSH tunnels with ephemeral `VncAuth` secrets.
- **Single Source of Truth** — The Swift UI, CLI (`msl` / `macsl`), and bundled runtimes share the exact same Rust engine boundary and on-disk state.

---

## MAC-SL vs WSL 2, Lima & Top Tools

> **Deep dive:** For the complete mid-to-major feature catalog, full competitive matrix (vs WSL 2, Lima, OrbStack, UTM, Docker Desktop, Colima, SwiftVM/Tart), architecture diagrams, `AF_VSOCK` wire protocol, module-by-module implementation guide, and Rust deep dive, see **[`docs/ARCHITECTURE_AND_GUIDE.md`](docs/ARCHITECTURE_AND_GUIDE.md)**.

### MAC-SL v0.6.0 vs WSL 2

| Feature | MAC-SL v0.6.0 (Native VZ) | WSL 2 (Windows 11) |
|---|---|---|
| **Platform** | macOS · Apple Silicon (ARM64) | Windows 10 / 11 |
| **VM Isolation** | Dedicated VM per Linux machine | Single shared lightweight VM |
| **Hypervisor** | Apple `Virtualization.framework` (`msl-vz`) | Microsoft Hyper-V |
| **Warm Guest `exec` Latency** | **2.64 ms median · 3.29 ms p95** (`AF_VSOCK:5000`) | ~15–45 ms (`wsl.exe` relay) |
| **Idle Hypervisor RAM** | **19.4 MiB** (`msl-vz` RSS) | ~200–500+ MiB (`vmmem`) |
| **Checkpoints / Cloning** | **~7 ms** APFS `clonefile(2)` CoW | Export/import tarballs |
| **Resource Limits** | **Smart `Auto` mode** + editable per VM + ballooning | Global `.wslconfig` file |
| **Network Isolation** | Hardware blackhole **Private (Offline)** or **NAT** | Shared NAT / mirrored |
| **Linux Catalog** | **55 verified ARM64 templates** (19 families) + custom images | Microsoft Store distributions |
| **Desktop GUI** | **XFCE4, Ubuntu / GNOME & KDE Plasma** + Detach & Full Screen | WSLg |
| **AI / LLM Lab** | **Ollama (35 models) & vLLM (17 models)** — VM-only wizard | Manual setup |
| **Built-In Labs & Tools** | **10 lab presets + 248 CLI tools** in opt-in `macsl-tools` sandbox | Manual setup |
| **Terminal & SSH** | Built-in 60 FPS multi-tab VT100 + hardened OpenSSH | External terminal client |
| **x86_64 Emulation** | Optional native Apple Rosetta (`--rosetta`) | N/A |

### MAC-SL v0.6.0 (Native VZ) vs Lima (v0.5.0 / External)

| Metric | **MAC-SL v0.6.0 (Native VZ)** | **Lima (v0.5.0 / External)** |
|---|---|---|
| **Cached cold boot (`debian-13`)** | **3.85 s median · 4.25 s p95** (20/20 cycles) | ~12–20 s |
| **Warm command `exec` (n=25)** | **2.64 ms median · 3.29 ms p95** (`AF_VSOCK`) | ~150–350 ms (`limactl` + SSH) |
| **Hypervisor RSS** | **19.4 MiB** | ~120–220 MiB |
| **Runtime payload** | **1.56 MB** (`msl` + `msl-guest` + `msl-vz`) | ~100 MB (`limactl` + guestagent) |
| **DMG installer** | **10 MB** (**67% smaller**) | 30 MB |
| **Disk provision / checkpoint** | **< 50 ms / ~7 ms** (APFS `clonefile(2)`) | Multi-second disk copy |
| **External host deps** | **None (offline macOS 14.0+)** | Homebrew / external `limactl` |

### MAC-SL vs Top Ecosystem Tools (Summary)

| Tool | Key Gap MAC-SL Overcomes |
|---|---|
| **OrbStack** | Dual-licensed open source (`Apache-2.0 OR MIT`), hardware blackhole air-gap, built-in GUI/terminal/248-tool labs & AI wizard |
| **UTM** | 12 MB app (no bundled QEMU), **19.4 MiB** runner RSS, `2.64 ms` `AF_VSOCK` agent, cloud-init automation & DevOps/Sec labs |
| **Docker Desktop** | Zero Electron bloat, permissive OSS license, 55 full Linux distros + GUI desktops + K3s/AI labs |
| **Colima** | Zero Homebrew/Lima dependencies, native SwiftUI workspace, 60 FPS terminal, private desktops & instant APFS checkpoints |
| **SwiftVM / Tart** | Full-featured multi-lab GUI workspace, 248 CLI tools, Ollama/vLLM wizard, 12 languages & live VPN/DNS sync |

---

## Live App Screenshots

### New Machine — All 19 OS Families & Pre-Launch Customization

Select from **55 ARM64 Linux templates** (all shown by default), pick a release version, apply resource presets, toggle **CLI Only** vs **GUI + CLI**, choose **Internet (NAT)** vs **Private (Offline)**, and step through the clean guided flow (`Select OS → Resources & Config → Review & Launch`).

<p align="center">
  <img src="docs/assets/ss-new-machine.jpg" alt="MAC-SL New Machine — OS Platform &amp; Resource Setup" width="100%" />
</p>

### Machine Overview — Anodized Metallic UI, Live XNU Telemetry & Controls

Monitor live kernel RSS RAM, PID/threads, Rosetta & Nested KVM state, **Shared project folder** (`Off` / `Read-only` / `Writable`), **Forwarded service URLs**, **Local checkpoints**, and one-click **VS Code SSH** — all in a unified anodized metallic workspace.

<p align="center">
  <img src="docs/assets/ss-machine-overview.jpg" alt="MAC-SL Machine Overview — Anodized Metallic UI &amp; Telemetry" width="100%" />
</p>

### CyberSec Lab — Isolated Sandboxes, Network Modes & Matching Tools

Deploy dedicated security sandboxes (`linux-sec`, `sec-net`, `sec-forensics`, `sec-redblue`) with **Auto (Recommended)** or **Custom OS/Resources**, **Internet (NAT)** or **Private (Offline)** isolation, and jump straight to any of the **168 security tools** inside the vertical category browser. Labs are **disabled by default** until you click **Download Sandbox** to save disk and memory.

<p align="center">
  <img src="docs/assets/ss-cybersec-lab.jpg" alt="MAC-SL CyberSec Lab — Templates, Network Isolation &amp; Security Tools" width="100%" />
</p>

### DevOps Labs — Reusable Container, Kubernetes & Linux Stacks

Spin up reproducible Docker, K3s, Podman, Linux Sysadmin, CI/CD, and Web/DB labs backed by `macsl.json`, complete with **80 DevOps CLI tools** running inside MAC-SL's own opt-in `macsl-tools` ARM64 sandbox.

<p align="center">
  <img src="docs/assets/ss-devops-labs.jpg" alt="MAC-SL DevOps Labs — Presets &amp; Deployment Preview" width="100%" />
</p>

### AI / LLM Lab — Ollama & vLLM Dedicated Linux VMs

Launch an isolated ARM64 Linux VM (`ai-llm`) through a guided 3-step wizard (`Provider & Model → OS & Resources → Review & Launch`) featuring **35 Ollama models** and **17 vLLM checkpoints** with parameter counts (`0.5B`–`70B`), download sizes, brand logos, smart `Auto` RAM/CPU tuning, **resumable archive downloads with live progress bar**, and automatic launch straight into Terminal.

<p align="center">
  <img src="docs/assets/ss-ai-llm-lab.jpg" alt="MAC-SL AI / LLM Lab — Ollama &amp; vLLM Dedicated VM Setup" width="100%" />
</p>

### Private GUI + CLI Desktop Workspace & Multi-Tab Terminal

<p align="center">
  <img src="docs/assets/app-gui-desktop.svg" alt="MAC-SL GUI + CLI Linux Desktop Workspace with Detach Mode &amp; Full Screen" width="100%" />
</p>

<p align="center">
  <img src="docs/assets/app-terminal-ssh.svg" alt="MAC-SL Multi-Tab 60 FPS Terminal &amp; Hardened SSH Workspace" width="100%" />
</p>

### macOS Top Menu Bar Companion

<p align="center">
  <img src="docs/assets/menubar-preview.svg" alt="MAC-SL macOS Top Menu Bar Companion Preview" width="100%" />
</p>

---

## System Design & Architecture

<p align="center">
  <img src="docs/assets/architecture.svg" alt="MAC-SL 3-Layer System Architecture" width="100%" />
</p>

### 3-Layer Process Boundary (100% Lima-Free Native Stack)

MAC-SL enforces a strict security and performance boundary: the SwiftUI desktop app **never** invokes hypervisors or `/usr/bin/ssh` directly. Every lifecycle, networking, lab, checkpoint, migration, telemetry, and PTY call passes through the zero-dependency Rust engine (`Engine/src/`), backed directly by `msl-vz` and the static 492 KB ARM64 Linux `msl-guest` agent over `AF_VSOCK`.

```mermaid
flowchart TB
    subgraph UI["Layer 1 — Native Desktop UI (App/*.swift)"]
        SWIFT["SwiftUI + AppKit (NSTextView)\nMetallic UI · Motion-Blur Transitions"]
        TERM["60 FPS VT100 Console\nOSC 999 Load Protocol · 1,200 Scrollback"]
        WEB["WKWebView Private Desktop\nIn-Memory Credential Injection"]
        BAR["MenuBarExtra Companion\nLive RSS RAM & One-Click Jump"]
    end

    subgraph ENGINE["Layer 2 — Zero-Dependency Rust Engine (msl · 850 KB)"]
        VAL["Strict Input Validator & 55-Template Catalog\nCustom ~/.mac-sl/templates/*.json · msl migrate"]
        DAEMON["Unix Socket Control Daemon\n~/.mac-sl/msl.sock · Lock Coalescing"]
        FAST["Fast-Path, APFS CoW & XNU Telemetry\nQCOW2 Unpack · ISO 9660 Seed · Checkpoints"]
        PREF["4-Way Parallel & Resumable Prefetcher\nSHA-256 / SHA-512 Verification · Mirror Failover"]
        VC["AF_VSOCK Client (guest_client.rs)\n~3 ms Exec · PTYs · OP_DESKTOP_DIAL (6080)"]
    end

    subgraph RT["Layer 3 — Native Hypervisor & Guest Agent"]
        MSLVZ["Entitled msl-vz Runner (217 KB · 19 MiB RSS)\nVirtioFS · HostDNSProxy · Blackhole Air-Gap · Dual-Stack Ports"]
        GUESTAGENT["Static msl-guest Agent (492 KB musl ARM64)\nAF_VSOCK:5000 · SIGPIPE-Safe · SHUT_WR Half-Close"]
        SSH["/usr/bin/ssh\n(Hardened External SSH · Optional VZ Fallback)"]
    end

    APPLE["Apple Virtualization.framework (macOS 14.0+)\n(M1 / M2 / M3 / M4+ · Rosetta x86_64 · Nested KVM)"]
    GUEST["ARM64 Linux Guests\n(55 Templates + Custom Images · Private Air-Gap / NAT)"]

    UI -->|"DispatchQueue.global · openpty() · argv"| ENGINE
    VAL --> DAEMON
    DAEMON --> VC
    FAST --> MSLVZ
    VC -->|"agent.sock <-> AF_VSOCK:5000"| MSLVZ
    MSLVZ --> APPLE
    APPLE --> GUEST
    GUEST --- GUESTAGENT
    FAST --> SSH
```

> **Migrating older Lima VMs:** MAC-SL 0.6.0 no longer bundles `limactl`, while still reading legacy 14-field `.spec` files. Run `msl migrate <name>` to convert a stopped Lima VM into Native VZ via QCOW2→RAW / APFS CoW, automatically boot-verify guest readiness, and preserve `~/.mac-sl/vms/<name>/` untouched until you explicitly remove it.

> **Custom ARM64 templates:** Drop a JSON manifest at `~/.mac-sl/templates/<id>.json` (`id`, `url`, `fallback_urls`, `digest`, `init_system`, `cloud_init_extra`) to boot custom ARM64 `.qcow2`/`.img` images (such as Kali Linux ARM64 or NixOS ARM64).

### VM Lifecycle State Machine

Every Start, Stop, Restart, and reconciliation check routes through the per-machine state machine in `Engine/src/daemon.rs`. A VM is marked **`Ready`** only after a real guest SSH readiness probe (`true`) succeeds — never solely because a hypervisor process spawned.

```mermaid
stateDiagram-v2
    [*] --> Stopped: create / clone
    Stopped --> Starting: start (coalesces duplicate starts)
    Starting --> Ready: SSH readiness probe succeeds
    Starting --> Failed: timeout / boot error (disk intact)
    Failed --> Starting: Retry
    Ready --> Stopping: stop / restart
    Stopping --> Stopped: clean shutdown
    Ready --> Ready: reconcile (live PID confirmed)
    Stopped --> [*]: delete --confirm NAME
```

### Private Desktop SSH Tunnel Sequence

Desktop sessions bind `Xvnc` (`:5901`) and `websockify` (`:6080`) **strictly to guest loopback (`127.0.0.1`)**. When the UI opens a desktop view (inline, Full Screen, or detached window), a single shared per-VM `DesktopTunnel` serializes shutdown before startup so credentials never race or leak into URLs, CLI arguments, or logs.

```mermaid
sequenceDiagram
    participant UI as LinuxDisplayPane (WKWebView)
    participant T as DesktopTunnel (Shared per VM)
    participant MSL as msl desktop-session
    participant SSH as /usr/bin/ssh (ControlMaster=no)
    participant VM as Guest (127.0.0.1:6080 -> :5901)

    UI->>T: start(vmID)
    T->>T: wait for prior exiting session (prevents password race)
    T->>MSL: spawn msl desktop-session <vm>
    MSL->>VM: rotate ~/.vnc/macsl.passwd via stdin (random secret)
    MSL->>SSH: -N -o ControlMaster=no -o ControlPath=none -L 127.0.0.1:port:127.0.0.1:6080
    SSH->>VM: authenticated loopback forward
    MSL-->>T: stdout: SESSION\t<port>\t<ephemeral_pass>
    T-->>UI: load http://127.0.0.1:<port>/vnc.html (zero credentials in URL)
    UI->>UI: inject credential in memory on didFinish
    Note over UI,VM: Closing view closes stdin -> kills tunnel -> rotates & discards VNC password
```

### In-App Sandbox & 248-Tool Execution Flow

All **248 CyberSec & DevOps CLI tools** run inside MAC-SL's own opt-in ARM64 sandbox VM (`macsl-tools`, downloaded once when you click **Download Sandbox**, or any running container VM in MAC-SL):

1. **Pre-Install Once** — Clicking **Enable Lab Tools** creates `macsl-tools` (`docker` template, 2 vCPU / 2 GiB / 24 GiB), prefetches its image, boots it, and waits until the runtime answers.
2. **Pull on Demand** — Clicking a tool opens a dedicated tab (`ToolShell`), emits invisible **OSC 999** loading markers (`\033]999;LOAD:...\007` / `READY`) into `Console`, checks image availability, and streams live download progress inside the terminal.
3. **Interactive PTY Session** — `msl tty` allocates a real remote PTY (`ssh -t` with POSIX-quoted arguments) and launches either an interactive shell inside the tool container or a built-in argument REPL for distroless images.

### Download Prefetch & SHA-256 Integrity Pipeline

```mermaid
flowchart LR
    A["msl prefetch / vz-fetch"] --> B["Resolve ARM64 URL & digest\nfrom Engine/src/catalog.rs"]
    B --> C["Mirror Failover + HTTP Range\n(Resumable curl -C -)"]
    C --> D["Pure-Rust FIPS 180-4\nSHA-256 / SHA-512 Check"]
    D -->|Match| E["Cache in ~/.mac-sl/cache/images/\nUnpack QCOW2 -> golden base.raw"]
    E --> F["Instant APFS clonefile(2)\n(< 50 ms per new VM)"]
    D -->|Mismatch| G["Delete .part & Abort Safely"]
```

### Performance Fast-Paths

The `msl` binary compiles with **zero external crates**, `opt-level = 3`, `lto = "fat"`, `codegen-units = 1`, `panic = "abort"`, and `strip = true`:

| Operation | Mechanism | Measured Latency |
|---|---|---|
| **`msl list`** | Checks `vz.pid` / `ha.pid` (`kill(pid, 0)`) + `config.json` directly | **`< 1 ms`** |
| **Warm guest `exec`** | Framed `AF_VSOCK:5000` to static 492 KB `msl-guest` | **`2.64 ms median · 3.29 ms p95`** |
| **VM disk provision / checkpoint** | Direct macOS APFS `clonefile(2)` from golden `base.raw` | **`< 50 ms` / `~7 ms`** |
| **`msl stats [name]`** | Direct macOS `proc_pidinfo(PROC_PIDTASKINFO)` syscall | Real-time RSS RAM, CPU ns, threads |
| **Swift → Rust CLI bridge** | Static catalog + `DispatchQueue.global` off-pool dispatch | **`145.7–150.2 calls/s · ~3.0 ms median`** |
| **`msl daemon`** | Persistent Unix-socket control daemon (`~/.mac-sl/msl.sock`) | Zero-spawn repeated status/catalog reads |

---

## Features

### Linux OS Catalog (19 Families · 55 Templates)

Every Linux family appears immediately in **New machine** (`All` selected by default) with a **Release version** dropdown. Template IDs are strictly synchronized between `Engine/src/main.rs` (`DISTROS`), `App/Model.swift` (`Distro.all`), and bundled Lima templates — verified automatically in `Scripts/build.sh`, `Tests/Smoke.swift`, and CI.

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

### GUI + CLI Linux Desktops & Detach Mode

- **All-Linux GUI Support** — Every Linux distribution offers `GUI + CLI` (`XFCE4`, `Ubuntu / GNOME`, and `KDE Plasma` on full distros; lightweight `XFCE4` on Alpine, container, HPC, Linuxbrew, and Gentoo images).
- **Lock-Safe Automated Setup** — Waits up to 3 minutes for `apt/dpkg` locks, automatically repairs partial packages (`dpkg --configure -a`, `apt-get install -f`), passes `DPkg::Lock::Timeout=300`, and falls back cleanly to `xfce4` if heavy metapackages fail.
- **Live Logs, Timer & One-Click Terminal Fix** — Streams real-time guest install output with elapsed timer and estimated time (`~1–3 min`). If interactive permissions or prompts are ever needed, click **Run in Terminal** to run the command directly inside the VM's terminal tab.
- **Detach Mode & Full Screen** — Share one persistent `DesktopTunnel` across inline, full-screen (`⌃⌘F`), and dedicated full-resolution detached windows with zero VNC chrome, screenshot capture (`~/Desktop`), scaling toggle, and guest key combos (`Ctrl+Alt+T`, `Super`, `Ctrl+Alt+Del`, `Print Screen`).

### DevOps Labs, CyberSec Lab & 248 Tools

- **3-Step Guided Lab Flow** — Both **`DevOps Labs`** (`⌘L`, 6 presets: `docker-dev`, `k3s-dev`, `podman-dev`, `linux-sysadmin`, `devops-ci`, `web-stack`) and **`CyberSec Lab`** (`⇧⌘L`, 4 presets: `linux-sec`, `sec-net`, `sec-forensics`, `sec-redblue`) guide users through `Select Lab → Configure → Review & Launch` with **Auto (Recommended)** or **Custom (Lab Name, OS, CPU/RAM/Disk, Internet/Private Network)**.
- **248 Built-In CLI Tools** — Disabled by default until you download the sandbox; vertically scrollable category sidebar + responsive 2-column grid with crisp vector brand icons:
  - **168 CyberSec Tools (9 categories):** Network & Recon, Web & API Security, Exploitation & Red Team, OSINT & Threat Intel, Container & Cloud Sec, Code, Secrets & SAST, Host Hardening & EDR, Forensics, RE & Malware, Crypto & Identity.
  - **80 DevOps Tools (6 categories):** Containers & Registries, Kubernetes & GitOps, IaC & Secrets, Proxies, Mesh & Edge, CI/CD, Linting & Data, Observability & Load.
- **Smart Preset-to-Tool Linking** — Clicking any tool listed under a lab preset opens the **Tools** tab filtered to that category with the tool scrolled into view and highlighted. Clicking any tool inside the **Tools** tab pulls its image and launches an interactive PTY session with **Clear**, **Restart**, **New tab**, and **Stop & Close** controls.

### VM Creation, Presets, Networking & Resource Editing

- **4 Resource Presets:** `Light` (1c/1G/16G), `Balanced` (2c/2G/24G), `Developer` (4c/4G/48G), `Pro` (8c/8G/64G), plus granular steppers up to `32 vCPU / 64 GiB RAM / 512 GiB disk`.
- **Network Access:** **Internet (NAT)** or **Private (Offline)** (disables `.hostResolver` and drops default IPv4/IPv6 routes on boot while preserving host–guest SSH/GUI loopback).
- **Virtualization Toggles:** Apple **Rosetta x86_64** emulation and **Nested Virtualization (KVM)** on M3+.
- **Native Apple VZ Creation Customizations (Lima-Free):** Expandable **Native Apple VZ Customization** suite during VM creation covering **VirtioFS shared folders** (`Isolated` / `Read-only` / `Read & Write` with host folder picker → `/mnt/project`), **Memory Ballooning**, **Native `msl-guest` vsock agent** toggle (off = SSH fallback), **VirtioGPU display resolution** (`1920x1080`–`3840x2160`) & **VirtioSound audio** for GUI desktops, **DNS resolver presets** (`Auto`, `1.1.1.1`, `9.9.9.9`, `8.8.8.8`, custom IPv4/IPv6), **`host.docker.internal` alias toggle**, **persistent unicast MAC address** with randomizer, **initial `vsock` port forwards** (blocking reserved `22`, `5901`, `6080`), **default login shell** (`bash` / `zsh` / `sh`), **extra SSH public key**, and up to **12 first-boot dev packages** (automatically disabled in Private mode).
- **Post-Launch Management:** Dedicated full-page **Edit resources** (with anti-shrink disk guard), **Clone**, **Local Checkpoints**, **Shared project folder** (`Off` / `Read-only` / `Writable`), **Forwarded service URLs** (auto-remaps busy host ports), **Factory Reset**, and **Safe Delete**.

### Built-in 60 FPS Multi-Tab Terminal & Hardened OpenSSH

- **VT100/ANSI PTY Emulator** — 16 ms coalesced rendering, UTF-8 boundary safety, 1,200-line scrollback, alt-screen buffers, SGR colors/bold, `TIOCSWINSZ` resize propagation, `Cmd+V` paste, and instant reconnect.
- **Hardened Remote SSH (`⇧⌘S`)** — Full-page SSH workspace enforcing `StrictHostKeyChecking=ask`, `ConnectTimeout=15`, `ForwardAgent=no`, `ClearAllForwardings=yes`, and `PermitLocalCommand=no`.
- **VS Code Remote SSH** — Full-page preview and safe apply for `Host macsl-<name>` in `~/.ssh/config` without touching existing aliases or keys.

### VertexAI

1. In **Settings**, turn on **VertexAI**. Choose a Gemini model and save a [Gemini API key](https://aistudio.google.com/apikey) in macOS Keychain.
2. Select **Install runtime**. This optional step needs Python 3.11–3.14 (Homebrew, python.org or an Apple Silicon uv installation) and access to PyPI. MAC-SL creates a private virtual environment under `~/.mac-sl/assistant/runtime` and tests LangChain and LangGraph locally. **Test connection** sends a short sample request to Gemini.
3. Click the animated orb inside the Linux terminal. VertexAI opens in a separate pane beside the shell. Ask a question or choose **Review machine health**.
4. Review each command under the terminal. Press Return or click **Run** to approve it, or Escape to dismiss it. Results stay private until you approve sharing.
5. For supported numeric checks, **Send this reading to Gemini once** authorizes one parsed summary when the command finishes. The next check starts unchecked. Other output requires review. Choose **Share once** or **Keep private**.

Saved command outputs stay visible in local history but are excluded from later questions. Earlier assistant messages can include summaries of findings.

Gemini receives the guest configuration, up to 16 recent messages and results you explicitly share. Your Mac connects to Gemini even for a private guest. API charges may apply. Keep secrets out of messages. Local chat files are plain JSON under `~/.mac-sl/assistant/history` with owner-only permissions. Turning off VertexAI hides it and keeps saved data.

**Agent** offers 28 built-in diagnostics. The terminal icon inserts a single command. **Tasks** offers machine health, Docker, disk usage and developer tool checks. Send a task to review its first command. Gemini uses each shared result to decide whether to stop or propose a follow-up. **Ask** disables command proposals. Neither mode executes arbitrary shell text.

The agent can request up to six distinct read-only checks per question in the active machine terminal. The app sends only predefined commands to that tab. Linux prompts stay in the terminal. Use a clean shell prompt and review the preview before sharing, as concurrent terminal output can appear there. Typing or switching tabs stops capture. Closing the assistant stops observation but leaves an already submitted Linux command alone. Use Ctrl+C in the shell to interrupt it. Custom prompts may prevent automatic capture. External SSH, custom commands, lab tool tabs and graphical desktops have no assistant panel.

Type `@` or click the mention button to reference VertexAI, the active VM or a Linux topic. Use the arrow keys and Return or Tab to choose a suggestion, Escape to dismiss, and Shift+Return for a new line. Mentions add text only. They never authorize commands or result sharing.

The mention field and thinking indicator adapt Saivion Hayes’ wave orb. Its terms are included in [NOTICE](NOTICE).

### macOS Top Menu Bar Companion & Live Telemetry

Monitor total **Live RSS RAM**, **Active vCPUs**, **Allocated RAM**, and **Memory Pressure** directly from the macOS menu bar (`App/MenuBar.swift`) — click any running VM to jump straight into its terminal tab.

### 12-Language Localization & Anodized Metallic UI

- **12 Instant UI Languages:** English, Marathi, Hindi, Japanese, German, Chinese, Korean, Spanish, French, Portuguese, Russian, and Polish.
- **Anodized Metallic Finish:** Brushed dark-titanium gradients, top-edge bevel rims, responsive adaptive grids, single-indicator loading states, and minimal `0.22s` motion-blur page transitions (respects Reduce Motion).

---

## Native Hypervisor Engine (`msl-vz`)

Since v0.6.0, **MAC-SL's default engine is 100% Lima-free**, powered by its own native **Rust + Apple `Virtualization.framework`** stack (`Hypervisor/msl-vz.swift` + `Engine/src/vz.rs` + `Engine/src/qcow2.rs` + `Guest/src/main.rs`), documented in **[`docs/ARCHITECTURE_AND_GUIDE.md`](docs/ARCHITECTURE_AND_GUIDE.md)** and **[`docs/VZ_HYPERVISOR_PLAN.md`](docs/VZ_HYPERVISOR_PLAN.md)**:

- Pure-Rust **ISO 9660 `CIDATA`** seed generator (no `mkisofs` / `hdiutil`) with VirtioFS, DNS, shell, SSH keys, and first-boot packages.
- Pure-Rust **QCOW2 v2/v3 header parser & RFC 1951 DEFLATE unpacker**.
- Instant sparse APFS `disk.raw` creation, golden base pooling, and **~7 ms APFS `clonefile(2)` checkpoints**.
- **217 KB** entitled ARM64 runner (`19.4 MiB` RSS) with `VZEFIBootLoader`, `VZVirtioBalloon`, `VZVirtioSocket` (`AF_VSOCK:5000`), `VZVirtioGraphics`, `VZVirtioSound`, `HostDNSProxy`, blackhole air-gap networking, Rosetta, pause/resume (`SIGUSR1`), and graceful ACPI stop.
- Static **492 KB** `std`-only ARM64 Linux `msl-guest` agent running identically across glibc and musl distros with automatic SSH fallback.

---

## Tech Stack & Why Zero-Dependency Rust

| Layer | Technology | Size |
|---|---|---|
| **Desktop App** | Swift 5 + SwiftUI + AppKit (`NSTextView`) + `WKWebView` (WMO, macOS 14.0+) | **3.5 MB** binary (**12 MB** `.app` / **10 MB** `.dmg`) |
| **Host Engine** | Pure `std`-only Rust (0 external crates, fat LTO, `panic = "abort"`) | **850 KB** (`msl`) |
| **Guest Agent** | Pure `std`-only Rust (`aarch64-unknown-linux-musl`, static via `rust-lld`) | **492 KB** (`msl-guest`) |
| **Hypervisor Helper** | Swift + Apple `Virtualization.framework` + `SystemConfiguration` | **217 KB** (`msl-vz`) |
| **Codebase** | 38 source/script files (**31,789 LOC**) · **0 crates · 0 npm · 0 Electron** | 100% offline-buildable |

**Why Rust?** Zero transitive crates eliminate supply-chain risk and guarantee deterministic offline builds; fat LTO produces sub-megabyte binaries with `< 1 ms` CLI dispatch and `2.64 ms` `AF_VSOCK` guest execution; memory safety protects QCOW2/DEFLATE/ISO 9660/wire-protocol parsing; and direct FFI gives zero-overhead access to `proc_pidinfo`, APFS `clonefile(2)`, `AF_VSOCK`, and `openpty`. See **[`docs/ARCHITECTURE_AND_GUIDE.md`](docs/ARCHITECTURE_AND_GUIDE.md)** for the full deep dive.

---

## Agentic AI (beta testing)

MAC-SL's **Agentic AI** roadmap brings privacy-first terminal assistance with two backends:
1. **Local LLM (On-Device Apple Silicon)** — 100% offline & private inference on Apple Silicon GPU/ANE.
2. **Bring Your Own API Key** — Connect your own cloud LLM endpoint when deeper multi-step reasoning is needed.

Designed for pre-execution command explanation, distro-aware error diagnosis, and explicit user-approved fixes over an isolated `vsock` channel on `msl-vz`. *(Current build showcases the preview slide; active API credentials and automatic output transmission remain disabled.)*

---

## On-Disk State & Storage Layout

| Path | Contents |
|---|---|
| `~/.mac-sl/<name>.spec` | 15-field TSV profile (`template`, `cpu`, `ram`, `disk`, `rosetta`, `nested`, `mount`, `shell`, `ssh_port`, `dns`, `gui`, `gui_port`, `desktop`, `network`, optional `backend`: `vz` \| `lima`) |
| `~/.mac-sl/engine.conf` | Optional default engine override (`vz` default since 0.6.0, or `lima`) |
| `~/.mac-sl/vz/<name>/` | Native `msl-vz` directory (`config.json`, `mac-address`, `id_ed25519(.pub)`, `seed.iso`, `disk.raw`, `efi-vars.fd`, `agent.sock`, `console.sock`, `vz.pid`, `vz.log`, `runtime/msl-guest`) |
| `~/.mac-sl/cache/images/<key>/` | Native ARM64 cloud image cache (`image.qcow2`, golden APFS CoW `base.raw`, `url.txt`, `digest.txt`) |
| `~/.mac-sl/templates/<id>.json` | Optional custom ARM64 `.qcow2`/`.img` template definitions (e.g., Kali ARM64, NixOS ARM64) |
| `~/.mac-sl/checkpoints/<name>/<id>/` | Local stopped-VM APFS `clonefile(2)` checkpoints and metadata |
| `~/.mac-sl/vms/<name>/` | Legacy Lima VM directory (kept untouched by `msl migrate`, with `lima.spec.bak`) |
| `~/.mac-sl/msl.sock` | Local Unix-domain control socket for the persistent `msl daemon` |

---

## CLI Reference (`msl`)

```sh
msl="$PWD/MAC-SL.app/Contents/Resources/runtime/bin/msl"

# Catalog, daemon & diagnostics
"$msl" catalog                                        # List all 55 verified ARM64 template IDs
"$msl" list                                           # Fast <1ms VM listing with reconciled state
"$msl" stats [name]                                   # Live XNU PID, RSS bytes, CPU ns, threads
"$msl" host-resources                                 # Host RAM, free disk, allocated & live RSS
"$msl" info                                           # Version, VM count, disk & cache byte totals
"$msl" prune                                          # Safely clear shared image download cache

# Lifecycle & resource management
"$msl" create <name> <template> <cpu> <ram> <disk> [rosetta nested mount [shell ssh_port dns [gui [desktop [internet|private]]]]]
"$msl" edit <name> <cpu> <ram> <disk> <rosetta> <nested> <mount> [shell ssh_port dns [gui [desktop [internet|private]]]]
"$msl" desktop-setup <name> [xfce|gnome|kde] [user]   # Lock-safe desktop setup (MACSL_GUI_PASS via env)
"$msl" desktop-session <name>                         # Dedicated SSH-tunneled private desktop (ControlMaster=no)
"$msl" desktop-repair <name>                          # Re-secure & repair existing guest desktop
"$msl" clone <old-name> <new-name>                    # Clone stopped VM into new instance
"$msl" start <name> | stop <name> | restart <name>    # Serialized lifecycle via daemon
"$msl" reset <name> --confirm <name>                  # Factory-reset disk & reinstall OS
"$msl" delete <name> --confirm <name>                 # Delete stopped VM & profile (refuses symlinks)

# Workflow, labs, checkpoints & shells
"$msl" default [name]                                 # Get or set default VM
"$msl" run [name] -- <cmd...>                         # Run command preserving argv, stdio & exit status
"$msl" ssh-config <name> [--apply]                    # Preview or write VS Code Remote SSH block
"$msl" lab presets | preview | apply | export         # Manage DevOps & CyberSec labs
"$msl" checkpoint create | list | restore | delete    # Local stopped-VM checkpoints
"$msl" project-get <name> | project-set <name> none|ro|rw [PATH]
"$msl" ports <name> | port-add <name> <guest> [host] | port-remove <name> <guest>
"$msl" prefetch <name>                                # 4-way parallel download + SHA-256 verify
"$msl" shell [name] [command ...]                     # Direct SSH fast-path shell
"$msl" ssh <host> <user> <port>                       # Hardened OpenSSH session in new PTY

# Native Apple Virtualization.framework (msl-vz — Default Engine)
"$msl" vz-check                                       # Probe host VZ limits, Rosetta & nested KVM
"$msl" vz-catalog                                     # List all 55 native ARM64 image manifest entries
"$msl" vz-init <name> <template> <cpu> <ram> <disk> [rosetta nested [gui [network [dns [mount [path]]]]]]
"$msl" vz-run <name> | vz-stop <name> | vz-resume <name> | vz-pause <name> | vz-reclaim <name>
"$msl" vz-ping <name> | vz-exec <name> -- <cmd...> | vz-shell <name> [cmd...] | vz-ports <name>
"$msl" vz-console <name> | vz-snapshot <old> <new>
"$msl" engine-get | engine-set vz|lima                # Inspect or switch default backend
"$msl" migrate <name>                                 # Non-destructive Lima -> Native VZ migration
```

---

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘N` | Create a new Linux machine |
| `⇧⌘S` | Open full-page Connect SSH workspace |
| `⌘L` | Open DevOps Labs & 80 DevOps tools |
| `⇧⌘L` | Open CyberSec Lab & 168 security tools |
| `⇧⌘A` | Open **AI / LLM Lab** (Ollama & vLLM) |
| `⌘T` | Open a new terminal tab in the active VM or SSH host |
| `⌘1` – `⌘9` | Switch directly to terminal tab 1–9 |
| `⇧⌘W` | Close the active shell tab |
| `⌃⌘F` | Toggle desktop Full Screen |
| `⌘R` | Refresh machine status list |
| `⌘,` | Open full-page Settings |
| `←` / `→` | Navigate About / Onboarding slides |

---

### AI / LLM Lab (Ollama & vLLM — VM-Only)

- **Guided 3-Step Wizard** (`Provider & Model → OS & Resources → Review & Launch`) using MAC-SL's unified `ActivityPanel` setup screen with cancel, background minimize, and live log streaming.
- **Full Model Catalogs with Official-Style Logos & Sorting** — **35 Ollama models** (`0.5B`–`70B` + embeddings) and **17 vLLM Hugging Face checkpoints**, displaying parameter count (`B`), download size, category filter pills, search, custom tag input, Mac RAM-fit indicator, and **Sort menu** (`Recommended`, `Size: Low → High / High → Low`, `Params (B): Low → High / High → Low`, `Latest`).
- **Curated LLM-Compatible Linux OS Picker** — 6 verified ARM64 distributions (`Ubuntu 24.04/22.04`, `Debian 13/12`, `Fedora 45`, `Rocky Linux 9`) with **`Auto` / `Light` / `Balanced` / `Developer` / `Pro`** compute modes tuned to the selected model's RAM requirement.
- **Resumable Verified Downloads with Live Progress** — downloads `ollama-linux-arm64.tar.zst` to `/var/tmp` using `curl -C -` with stall detection (`--speed-limit 8192 --speed-time 45`), no premature timeout kill, `zstd -t` integrity checks, live `%` + `MB / MB` progress bar inside `ActivityPanel`, and automatic fallback to `.tgz`.
- **Zero-Spawn Native Rust Fast-Paths** — pure-Rust `which_in_path()` binary lookup, loopback `TcpStream` HTTP health probes, XNU `proc_pidinfo` live RAM/CPU/thread telemetry, and direct OpenSSH (`guest_sh_command`) across all 8 guest shell paths (`desktop-setup`, `desktop-session`, `llm-setup`, `llm-status`, `llm-models`, `llm-pull`, `llm-rm`, `llm-prompt`).
- **Auto-Run in Terminal** — opens `ai-llm` directly in **Terminal mode**, running `ollama run <model>` automatically when a model is selected, or a clean environment shell if *No model (Environment only)*.

## Multi-Language Support (12 Languages)

Switch languages instantaneously from **Settings → Language** — verified by CI across **130 core UI keys × 12 languages (1,560 translated strings)**:

| Code | Language | Code | Language | Code | Language |
|---|---|---|---|---|---|
| `en` | English | `de` | Deutsch (German) | `fr` | Français (French) |
| `mr` | मराठी (Marathi) | `zh` | 中文 (Chinese) | `pt` | Português (Portuguese) |
| `hi` | हिन्दी (Hindi) | `ko` | 한국어 (Korean) | `ru` | Русский (Russian) |
| `ja` | 日本語 (Japanese) | `es` | Español (Spanish) | `pl` | Polski (Polish) |

## Local Development, Testing & GitHub Actions CI

### Build, Test & Package

```sh
# 1. Build self-contained Lima-free MAC-SL.app (no Homebrew or Lima required!)
./Scripts/build.sh

# 2. Run Rust checks for both Host Engine and Static Guest Agent (enforced in CI)
cargo fmt --manifest-path Engine/Cargo.toml --check
cargo fmt --manifest-path Guest/Cargo.toml --check
cargo clippy --manifest-path Engine/Cargo.toml --all-targets --locked -- -D warnings
cargo clippy --manifest-path Guest/Cargo.toml --all-targets --locked -- -D warnings

# 3. Run full isolated test suite (52 Engine + 3 Guest unit tests + daemon + VZ + PTY + SSH + Swift Smoke)
./Tests/test.sh

# 4. Run real-guest 4-archetype live matrix + 20 stop/start cycles (Apple Silicon)
./Tests/live-vm.sh --backend vz --matrix --cycles 20

# 5. Probe native Apple Virtualization capabilities on this Mac
./MAC-SL.app/Contents/Resources/runtime/bin/msl vz-check

# 6. Package production DMG installer + SHA-256 checksum
./Scripts/package-dmg.sh

# 7. Launch the app
open MAC-SL.app
```

### GitHub Actions CI (`.github/workflows/test.yml` & `catalog-check.yml`)

Every push and pull request runs on `macos-26` with **zero Homebrew or Lima**:
- **`macos-ci`** — `cargo fmt --check`, `cargo clippy --all-targets --locked -- -D warnings`, **52 Engine + 3 Guest unit tests**, Swift & entitled `msl-vz` compilation, **full Lima-free `./Scripts/build.sh`** (`LSMinimumSystemVersion == 14.0`, verifies zero `limactl` in bundle, strict `codesign`), **55-template parity check** (`msl catalog` == `msl vz-catalog` == `Distro.all`), SVG/README asset validation, and `./Tests/test.sh`.
- **`live-vm`** (manual dispatch) — runs `./Tests/live-vm.sh` against real Apple Silicon VZ hardware (skips cleanly if VZ is unavailable).
- **`catalog-check.yml`** (weekly Monday 06:00 UTC + manual) — verifies HTTP reachability, mirrors, and SHA-256/SHA-512 digest validity across all **55** ARM64 cloud image entries.

---

## Security Invariants & Limitations

- **Strict Process Boundary** — Swift UI never calls hypervisors or `/usr/bin/ssh` directly; all calls flow through `msl`.
- **Hardware Air-Gap Private Networking** — `private` VMs attach a blackhole `VZFileHandleNetworkDeviceAttachment` with static non-routable `169.254.254.2/30` (`optional: true`, zero gateway, zero DNS) while keeping host↔guest control alive over `AF_VSOCK`.
- **Zero Shell Evaluation** — Whitelist-validated argument arrays (`^[a-z][a-z0-9-]{0,23}$` names, 55 allowed templates, bounded CPU/RAM/disk ranges, validated SSH targets).
- **Private Desktop Isolation** — General `OP_TCP_DIAL`/`OP_UDP_RELAY` block reserved ports `22, 5901, 6080`; only dedicated `OP_DESKTOP_DIAL` tunnels guest loopback `127.0.0.1:6080`.
- **Symlink & State Guards** — `delete`, `edit`, `clone`, `reset`, `migrate`, and `prune` reject symlinks and verify `Stopped` state where destructive.
- **No Default Host Folder Sharing** — VMs launch without host shares unless explicitly enabled (`VirtioFS`).
- **Known Limitations**
  - Upstream cloud image availability depends on each distro's mirrors; Tumbleweed, Debian Sid, Fedora Rawhide, Ubuntu 27.04, AlmaLinux Kitten 10, Gentoo, RKE2, and Usernetes (`u7s`) are experimental previews.
  - Tool container availability on `arm64` depends on upstream registries; missing images print their exact pull error inside the tab without affecting other tools.
  - Local builds use ad-hoc signing (`codesign --sign -`). Public distribution requires Developer ID signing and notarization.

---

## License

MAC-SL is **dual-licensed** under **`Apache-2.0 OR MIT`**:

- **[Apache License 2.0](LICENSE-APACHE)** — Explicit **patent grant** with defensive patent-litigation termination (Section 3) and trademark reservation (Section 6).
- **[MIT License](LICENSE-MIT)** — Permissive open-source copyright license.
- **Commercial / Enterprise License** — Available upon request for custom patent terms, OEM distribution, or SLA support. See [LICENSE](LICENSE) and [NOTICE](NOTICE).

MAC-SL 0.6.0 ships **zero bundled third-party virtualization binaries** (`limactl` retired).

---

## Developer & Ecosystem Projects

<table width="100%">
  <tr>
    <td width="64%" valign="top">
      <h3>Yash P. Chokhat</h3>
      <p><strong>Dev&amp;SecOps · Cloud · Golang &amp; Rust Developer · Agentic AI Integration</strong></p>
      <p>Engineer focused on DevSecOps, cloud-native systems, high-performance Golang &amp; Rust tooling, edge runtimes, and practical Agentic AI integrations for modern developer workflows — creator of MAC-SL and the Vertex / Container-ON ecosystem.</p>
      <p>
        <a href="https://github.com/yashchokhat/"><img src="https://img.shields.io/badge/GitHub-@yashchokhat-181717?style=for-the-badge&amp;logo=github&amp;logoColor=white" alt="GitHub" /></a>
        <a href="https://www.linkedin.com/in/y%C4%81sh/"><img src="https://img.shields.io/badge/LinkedIn-Yash%20P.%20Chokhat-0A66C2?style=for-the-badge&amp;logo=linkedin&amp;logoColor=white" alt="LinkedIn" /></a>
      </p>
      <h4>Other Projects</h4>
      <ul>
        <li><strong><a href="https://github.com/yashchokhat/Vertex-onCloud">Vertex onCloud</a></strong> — Cloud-native distributed infrastructure &amp; orchestration platform.</li>
        <li><strong><a href="https://github.com/yashchokhat/Vertex-On-Edge">Vertex onEdge</a></strong> — Lightweight edge-computing runtime extending Vertex to local &amp; edge clusters.</li>
        <li><strong><a href="https://github.com/yashchokhat/ContainerON-Agent">Container-ON Agent</a></strong> — Autonomous container telemetry &amp; agentic operations helper.</li>
      </ul>
    </td>
    <td width="36%" align="center" valign="middle">
      <img src="docs/assets/creator.png" alt="Yash P. Chokhat — Cool Dev Wojak Illustration" width="280" />
    </td>
  </tr>
</table>
