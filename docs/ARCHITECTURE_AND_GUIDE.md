# MAC-SL v0.6.0 — Complete Feature Reference, Benchmarks, System Design & Implementation Guide

> **A 100% Lima-free, zero-dependency Rust + Apple `Virtualization.framework` Linux platform for Apple Silicon (macOS 14.0+).**
>
> This technical guide covers every **mid-to-major feature**, **how MAC-SL overcomes limitations of WSL 2, Lima, and top ecosystem tools**, **measured benchmarks**, **system architecture**, **module-by-module implementation details**, the **complete tech stack**, and **why zero-dependency Rust powers the engine**.

---

## Table of Contents

1. [Executive Overview & Feature Catalog (Mid → Major)](#1-executive-overview--feature-catalog-mid--major)
   - [Flagship & Major Features](#flagship--major-features)
   - [Mid-Tier & Daily-Driver Features](#mid-tier--daily-driver-features)
2. [What MAC-SL Overcomes vs Top Repos & Tools](#2-what-mac-sl-overcomes-vs-top-repos--tools)
3. [Detailed Benchmarks](#3-detailed-benchmarks)
   - [Hardware & Methodology](#hardware--methodology)
   - [MAC-SL v0.6.0 (Native VZ) vs Lima (v0.5.0 / External)](#mac-sl-v060-native-vz-vs-lima-v050--external)
   - [MAC-SL v0.6.0 vs WSL 2 (Windows 11)](#mac-sl-v060-vs-wsl-2-windows-11)
   - [4-Archetype Real-Guest Live Matrix](#4-archetype-real-guest-live-matrix)
4. [System Design & Architecture](#4-system-design--architecture)
   - [3-Layer Process Boundary](#3-layer-process-boundary)
   - [`AF_VSOCK:5000` Framed Binary Wire Protocol](#af_vsock5000-framed-binary-wire-protocol)
   - [VM Lifecycle State Machine](#vm-lifecycle-state-machine)
   - [Private Desktop Tunnel Sequence](#private-desktop-tunnel-sequence)
   - [Live VPN/Wi-Fi DNS Sync & Hardware Air-Gap Networking](#live-vpnwi-fi-dns-sync--hardware-air-gap-networking)
   - [On-Disk Storage Layout & 15-Field Spec Format](#on-disk-storage-layout--15-field-spec-format)
   - [Security Invariants](#security-invariants)
5. [Implementation Guide — How We Built MAC-SL](#5-implementation-guide--how-we-built-mac-sl)
6. [Complete Tech Stack & Codebase Footprint](#6-complete-tech-stack--codebase-footprint)
7. [How Zero-Dependency Rust Powers MAC-SL](#7-how-zero-dependency-rust-powers-mac-sl)

---

## 1. Executive Overview & Feature Catalog (Mid → Major)

MAC-SL v0.6.0 is a native macOS workspace, hypervisor controller, multi-tab terminal, private GUI desktop viewer, DevOps/CyberSec lab runner, and local AI/LLM workbench built specifically for Apple Silicon (`arm64-apple-macosx14.0+`). It compiles **offline with zero external Rust crates, zero npm packages, zero Electron, and zero bundled Lima/QEMU/Go runtimes**.

### Flagship & Major Features

| Feature | Summary & Key Capabilities |
| --- | --- |
| **100% Lima-Free Native Engine (`msl` + `msl-vz` + `msl-guest`)** | Self-contained 3-binary runtime totaling **1.56 MB** (`msl` 850 KB, `msl-guest` 492 KB, `msl-vz` 217 KB). Whole app bundle is **12 MB** (`10 MB` compressed DMG) — no Homebrew, no `limactl`, no QEMU required. |
| **55 Verified ARM64 Linux Templates (19 Families) + Custom Images** | Ubuntu (9), Debian (4), Fedora (6), Alpine (5), Arch (1), Rocky (3), AlmaLinux (4), openSUSE (3), CentOS Stream (2), Oracle Linux (3), Gentoo (1), Docker (2), Podman (2), BuildKit (1), K3s (1), Kubernetes (4), Apptainer (2), faasd (1), Linuxbrew (1). Plus extensible JSON templates under `~/.mac-sl/templates/<id>.json` for custom ARM64 `.qcow2`/`.img` images (e.g., Kali ARM64, NixOS ARM64). |
| **Zero-SSH `AF_VSOCK:5000` Control Plane** | Multiplexed framed binary protocol between host `msl` and static ARM64 `msl-guest`: sub-millisecond ping, **2.64 ms median `exec`**, unlimited concurrent PTYs with `SIGWINCH`/`Ctrl+C`/exact exit codes, dual-stack `127.0.0.1` + `[::1]` TCP and `127.0.0.1` UDP port forwarding, plus automatic SSH fallback (`MACSL_DISABLE_GUEST_AGENT=1`). |
| **4-Card Lima-Free VM Creation Customization Suite** | Expandable **Native Apple VZ Customization** panel in **New machine → Resources & Config**:<br>• **VirtioFS Shared Folder:** `Isolated` / `Read-only` / `Read & Write` with `NSOpenPanel` picker → `/mnt/project` (blank mirrors Home).<br>• **Hardware & Performance:** `Rosetta x86_64`, `Nested KVM` (M3+), `Memory Ballooning` (`MACSL_VZ_BALLOON`), `Native vsock Agent` toggle (`MACSL_VZ_GUEST_AGENT`), plus GUI-only `VirtioGPU Display Resolution` (`1920x1080`–`3840x2160`) and `VirtioSound Audio`.<br>• **Networking, DNS & Ports:** DNS presets (`Auto`, `Cloudflare 1.1.1.1`, `Quad9 9.9.9.9`, `Google 8.8.8.8`, custom IPv4/IPv6), `host.docker.internal` alias toggle, persistent unicast MAC address with randomizer, and initial `vsock` port forwards (blocking `22, 5901, 6080`).<br>• **Shell, SSH Key & First-Boot Packages:** Login shell (`Default`/`bash`/`zsh`/`sh`), extra SSH public key (`ssh-ed25519`, `ssh-rsa`, `ecdsa-sha2-nistp256`), and up to 12 quick dev package chips (auto-disabled in Private mode). |
| **Private GUI + CLI Desktops** | Choice of **XFCE4**, **Ubuntu / GNOME**, or **KDE Plasma** alongside headless CLI. Dedicated `OP_DESKTOP_DIAL` (`127.0.0.1:6080`) tunnel with rotated ephemeral `VncAuth` credentials injected in memory (never in URLs, CLI args, or logs). Shared per-VM `DesktopTunnel` supports **inline**, **Full Screen**, and **Detach Window** modes without dropping sessions. |
| **Hardware Air-Gap Private Networking & Live VPN/DNS Sync** | **Private (Offline)** mode attaches a blackhole `VZFileHandleNetworkDeviceAttachment` socketpair sink with static non-routable `169.254.254.2/30` (`optional: true`, zero gateway, zero DNS) while keeping host↔guest `AF_VSOCK` control alive. **Internet (NAT)** mode monitors macOS `SCDynamicStore` changes live so corporate VPN/Wi-Fi switches propagate without VM restarts. |
| **DevOps Labs (80) & CyberSec Lab (168) — 248 CLI Tools** | **10 reusable `macsl.json` lab presets** and **248 categorized CLI tools** running inside an opt-in isolated `macsl-tools` ARM64 sandbox VM (disabled by default until the user clicks **Download Sandbox**). Includes vertical category navigation, preset-to-tool jump linking, and invisible `OSC 999` loading markers in Terminal. |
| **AI / LLM Lab (VM-Only Ollama & vLLM)** | Guided 3-step wizard (`Provider & Model → OS & Resources → Review & Launch`) featuring **35 Ollama models** (`0.5B`–`70B` + embeddings) and **17 vLLM checkpoints**, parameter/size sorting, Mac RAM-fit indicator, resumable verified downloads (`curl -C -`, stall detection, `zstd -t`), live progress bar, and auto-launch straight into Terminal. |
| **Instant APFS `clonefile(2)` Checkpoints (~7 ms)** | Stopped-VM recovery snapshots clone `disk.raw` + `efi-vars.fd` copy-on-write in **~7 ms** using zero extra blocks until written. Restoring creates a **distinct machine** with regenerated MAC/`machine-id` and remapped ports while leaving the original VM intact. |
| **Non-Destructive Lima → Native VZ Migrator** | `msl migrate <name>` converts stopped legacy Lima QCOW2 `diffdisk` images into `~/.mac-sl/vz/<name>/disk.raw`, runs a real boot & readiness probe, rolls back automatically on failure, and keeps `~/.mac-sl/vms/<name>/` untouched until you explicitly delete it. |

### Mid-Tier & Daily-Driver Features

- **Smart `Auto` Resource Sizing & Presets:** Computes optimal CPU/RAM/disk from host hardware and currently running VMs, plus `Light`, `Balanced`, `Developer`, and `Pro` presets with granular `1–32 vCPU / 1–64 GiB RAM / 8–512 GiB disk` controls and strict anti-shrink disk guards.
- **Built-in 60 FPS Multi-Tab VT100/ANSI Terminal:** Coalesced 16 ms rendering, UTF-8 boundary safety, 1,200-line scrollback, alt-screen buffer, SGR colors/bold, `TIOCSWINSZ` resize propagation, `Cmd+V` paste, and instant reconnect.
- **Hardened External OpenSSH (`⇧⌘S`):** Dedicated SSH workspace enforcing `StrictHostKeyChecking=ask`, `ConnectTimeout=15`, `ForwardAgent=no`, `ClearAllForwardings=yes`, and `PermitLocalCommand=no`.
- **VS Code Remote SSH & `macsl` CLI Workflow:** `macsl default <vm>`, `macsl shell`, `macsl run <vm> -- <cmd...>` (exact argv + exit code preservation), and `macsl ssh-config <vm> [--apply]` (safe preview/update preserving existing `~/.ssh/config` aliases).
- **VM Pause / Resume & Memory Balloon Reclaim:** Exposes Apple `VZVirtualMachine.saveMachineStateTo` via `SIGUSR1` (`state.vzm`) and dynamic memory balloon reclaim via `SIGUSR2`.
- **Live XNU Kernel Telemetry & Menu Bar Companion:** Queries `proc_pidinfo(PROC_PIDTASKINFO)` directly in Rust for real-time RSS RAM, CPU ns, and threads, surfaced in Machine Overview and the native macOS `MenuBarExtra` companion.
- **Opt-In VertexAI Diagnostic Assistant:** Scoped to machine terminal panes with Keychain-stored credentials, 28 predefined read-only checks, explicit per-command approval, and single-use output sharing.
- **12-Language UI Localization:** Instant switching across English, Marathi, Hindi, Japanese, German, Chinese, Korean, Spanish, French, Portuguese, Russian, and Polish (**130 core keys × 12 = 1,560 strings** verified in CI).
- **Anodized Metallic UI, Reduce Motion & Benchmark View:** Full-page non-modal workflows (`New machine`, `Labs`, `Settings`, `Benchmark`, `Edit`, `Clone`, `SSH`), keyboard shortcuts, accessibility traits, and live Swift→Rust CLI benchmarking.

---

## 2. What MAC-SL Overcomes vs Top Repos & Tools

| Capability | **MAC-SL v0.6.0** | **WSL 2** | **Lima** | **OrbStack** | **UTM** | **Docker Desktop** | **Colima** | **SwiftVM / Tart** |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **Platform** | macOS ARM64 (14+) | Windows 10/11 | macOS / Linux | macOS ARM64/Intel | macOS / iOS | macOS / Win / Linux | macOS / Linux | macOS ARM64 |
| **License / Open Source** | **Dual `Apache-2.0 OR MIT`** | Proprietary components | Apache-2.0 | Proprietary (paid Pro) | Apache-2.0 | Proprietary (paid org) | MIT | MIT / BSL-ish |
| **External Host Dependencies** | **None (10 MB DMG)** | Windows feature | Homebrew + Go/QEMU | Standalone app | Standalone app | Standalone (heavy) | Homebrew + Lima | Homebrew / CLI |
| **Runtime Payload Size** | **1.56 MB (`msl` + `msl-vz` + `msl-guest`)** | OS-integrated | **~100 MB** (`limactl` + guestagent) | ~500+ MB app | ~1+ GB (QEMU bundled) | ~1.5+ GB (Electron) | ~100+ MB (Lima stack) | CLI / framework |
| **Per-VM Isolation** | **Dedicated VZ VM per distro** | Shared single VM | Dedicated VM | Shared Linux engine | Dedicated VM | Single VM | Single/profile VM | Dedicated VM |
| **Hypervisor RSS Overhead** | **19.4 MiB (`msl-vz`)** | ~200–500+ MiB (`vmmem`) | ~120–220 MiB | Low (~shared) | High (QEMU) | High (Electron + VM) | ~120–220 MiB | Low |
| **Guest Control Channel** | **`AF_VSOCK:5000` (2.64 ms)** | Hyper-V HVSocket | SSH / `lima-guestagent` | Custom agent | QEMU/SPICE | Custom daemon | SSH via Lima | SSH / VZ |
| **Hardware Air-Gap Private Net** | **Yes (blackhole VZ sink)** | No (shared NAT/mirror) | Route-drop only | Limited | User-mode / host-only | Limited | No | Manual |
| **Instant CoW Checkpoints** | **~7 ms APFS `clonefile(2)`** | Export/import tarball | Disk copy (`clone`) | Manual / images | Snapshots (QCOW2) | Volumes only | No | Tart clone |
| **Built-in GUI Desktop + Detach** | **XFCE / GNOME / KDE + Detach** | WSLg | Manual VNC | Minimal | Full SPICE/Metal | No | No | VZ display |
| **Built-in Terminal & Hardened SSH** | **60 FPS VT100 + `⇧⌘S`** | External WT | External terminal | External terminal | External / console | Basic exec | External terminal | External terminal |
| **DevOps / CyberSec / AI Labs** | **248 tools + Ollama/vLLM UI** | Manual | Manual | Containers only | Manual | Docker Extensions | Manual | Manual |
| **Zero-Dependency Rust Engine** | **Yes (0 external crates)** | C/C++/C# | Go (many deps) | Closed source | C/Obj-C/Swift | Go + Electron | Go | Swift |

### Concrete Gaps MAC-SL Overcomes

1. **Lima's ~100 MB Go/SSH Overhead & Startup Tax:** By retiring `limactl` and `lima-guestagent` in favor of `msl` (850 KB), `msl-vz` (217 KB), and static ARM64 `msl-guest` (492 KB), MAC-SL shrinks its DMG **67% (30 MB → 10 MB)**, drops hypervisor RSS from **~120–220 MiB → 19.4 MiB**, and cuts warm command latency from **~150–350 ms → 2.64 ms**.
2. **WSL 2's Shared-VM Coupling:** WSL 2 shares one kernel and `.wslconfig` ceiling across all distros. MAC-SL gives every Linux machine its own VM, disk, MAC address, CPU/RAM limits, network mode, and ~7 ms APFS checkpoint — while offering `Auto` sizing and `Memory Ballooning`.
3. **Closed-Source & Heavy Desktop Apps:** Unlike proprietary commercial tools or Electron-heavy Docker Desktop installs, MAC-SL is dual-licensed (`Apache-2.0 OR MIT`), 12 MB on disk, and ships native SwiftUI + pure-Rust binaries with zero external crates.
4. **Fragmented Security, DevOps & LLM Setups:** Instead of installing Homebrew, Lima, Docker Desktop, VNC clients, and Ollama scripts separately, users get **55 ARM64 OS templates**, **10 `macsl.json` labs**, **248 CLI tools**, **private GUI desktops**, and **Ollama/vLLM VM provisioning** in one macOS app.

### Honest Scope & Tradeoffs

- **Windows-only workflows:** WSL 2 remains the right tool on Windows 11.
- **Full x86_64 guest OS emulation:** Apple `Virtualization.framework` boots ARM64 Linux natively (with optional **Rosetta x86_64** user-space Linux binary translation inside ARM64 guests); booting a full x86_64 Linux kernel requires QEMU TCG emulation (e.g., UTM).
- **Commercial Finder/container polish:** OrbStack has years of commercial macOS Finder filesystem and container daemon polish; MAC-SL prioritizes open-source hackability, strict privacy/air-gap isolation, multi-distro labs, and zero external dependencies.

---

## 3. Detailed Benchmarks

### Hardware & Methodology

- **MAC-SL v0.6.0 (Native VZ) — Measured Live:** Mac mini M4 (`Mac16,10`), macOS 27.3.1, ARM64, tested via `./Tests/live-vm.sh --backend vz --matrix --cycles 20` on disposable `HOME` directories with cached ARM64 cloud images.
- **Lima (v0.5.0 baseline) & WSL 2 (Windows 11) — Reference Baselines:** Lima figures reflect MAC-SL's prior v0.5.0 Lima-backed measurements and typical `limactl` overhead on Apple Silicon; WSL 2 figures reflect commonly observed Windows 11 ARM64/x64 `wsl.exe` + `vmmem` ranges (not run on identical Windows hardware).

### MAC-SL v0.6.0 (Native VZ) vs Lima (v0.5.0 / External)

| Metric | **MAC-SL v0.6.0 (Native VZ)** | **Lima (v0.5.0 / External)** | Improvement |
| --- | --- | --- | --- |
| **Cached cold boot (`debian-13`)** | **3.85 s median · 4.25 s p95** (20/20 cycles) | ~12–20 s | **3×–5× faster** |
| **Warm command `exec` (n=25)** | **2.64 ms median · 3.29 ms p95** (`AF_VSOCK`) | ~150–350 ms (`limactl` + SSH) | **~55×–130× faster** |
| **Hypervisor process RSS** | **19.4 MiB** (`msl-vz`) | ~120–220 MiB | **~6×–11× lower RAM** |
| **Bundled runtime binaries** | **1.56 MB** (`msl` 850 KB + `msl-guest` 492 KB + `msl-vz` 217 KB) | ~100 MB (`limactl` + guestagent + share) | **98.4% smaller** |
| **Compressed DMG installer** | **10 MB** (`MAC-SL.app` 12 MB) | 30 MB (v0.5.0) | **67% smaller** |
| **Disk provision from golden cache** | **< 50 ms** (APFS `clonefile(2)` CoW, 0 extra bytes) | Multi-second QCOW2 copy/resize | **Orders of magnitude faster** |
| **Local checkpoint create** | **~7 ms** (APFS `clonefile(2)`) | Multi-second GB disk clone | **> 100× faster** |
| **Swift → Rust CLI bridge (`Benchmark`)** | **145.7–150.2 calls/s · 2.94–3.05 ms median** | ~20 calls/s (prior cooperative-pool run) | **~7.5× higher throughput** |
| **Host prerequisites** | **None (offline macOS 14.0+)** | `limactl` / Homebrew (external) | **Self-contained** |
| **Private air-gap isolation** | **Blackhole VZ device (no route, no NAT)** | Guest `ip route del default` | **Hardware-enforced** |

### MAC-SL v0.6.0 vs WSL 2 (Windows 11)

| Dimension | **MAC-SL v0.6.0 (Apple Silicon)** | **WSL 2 (Windows 11 Reference)** |
| --- | --- | --- |
| **VM Isolation Model** | Dedicated VM per Linux machine | Single shared lightweight VM |
| **Cached Cold Boot → Ready** | **3.85 s median** (4.25 s p95) | ~2–6 s (first VM start) |
| **Warm Guest Command Latency** | **2.64 ms median** (`AF_VSOCK:5000`) | ~15–45 ms (`wsl.exe` relay) |
| **Idle Host Hypervisor Overhead** | **19.4 MiB** (`msl-vz` RSS) | ~200–500+ MiB (`vmmem`) |
| **Checkpoint / Clone Speed** | **~7 ms** APFS `clonefile(2)` | Seconds–minutes (`wsl --export` tar) |
| **Resource Control** | Per-VM `Auto` + CPU/RAM/disk/balloon | Global `.wslconfig` |
| **Private Offline Networking** | Hardware blackhole air-gap (`169.254.254.2/30`) | Shared NAT / mirrored |
| **GUI Desktop** | XFCE4 / GNOME / KDE + Detach & Full Screen | WSLg (Wayland/X11) |
| **OS Catalog** | 55 ARM64 templates + custom `.qcow2`/`.img` | Microsoft Store distros |
| **Built-in Labs & AI Setup** | 248 CLI tools + Ollama/vLLM 3-step wizard | Manual setup |

### 4-Archetype Real-Guest Live Matrix

Measured on **Mac mini M4 (`Mac16,10`) · macOS 27.3.1**:

| Archetype | Distro Characteristics | Result | Measured Highlights |
| --- | --- | --- | --- |
| `debian-13` | glibc + `systemd` | **PASS (20/20 cycles)** | Cached boot **3.85 s median / 4.25 s p95**; warm exec **2.64 ms median / 3.29 ms p95**; `msl-vz` RSS **19.4 MiB**; RO mount, host aliases, PTY resize/`Ctrl+C`, forced-failure disk integrity verified. |
| `alpine-3.25` | `musl` + OpenRC | **PASS** | Static `msl-guest` runs natively with zero packages; ~179 MiB guest RAM. |
| `fedora-45` | RPM + SELinux | **PASS** | First boot **8.24 s**; SELinux labeling handled cleanly (`restorecon`/`chcon`). |
| `docker` | Ubuntu 26.04 + Docker | **PASS** | Create from cache **2.11 s**, ready **10.29 s**, `vz-ping` OK, `exec` OK. |
| `msl migrate` | Legacy Lima → Native VZ | **PASS** | **11.52 s** end-to-end incl. verification boot; original Lima VM preserved untouched. |

---

## 4. System Design & Architecture

### 3-Layer Process Boundary

MAC-SL enforces a strict process boundary: SwiftUI **never** invokes Apple `Virtualization.framework` or `/usr/bin/ssh` directly. All lifecycle, disk, networking, lab, checkpoint, telemetry, and shell requests flow through the bundled zero-dependency Rust engine (`msl`), running off Swift's cooperative thread pool on `DispatchQueue.global`.

```mermaid
flowchart TB
    subgraph UI["Layer 1 — Native macOS App (App/*.swift · 3.5 MB)"]
        SWIFT["SwiftUI + AppKit Workspace\nAnodized Metallic UI · 12 Languages"]
        TERM["60 FPS VT100 Terminal\nOSC 999 Load Markers · 1,200 Scrollback"]
        WEB["WKWebView Private Desktop\nIn-Memory Auth · Detach & Full Screen"]
        BAR["MenuBarExtra Companion\nLive XNU RSS Telemetry"]
    end

    subgraph ENGINE["Layer 2 — Zero-Dependency Rust Engine (msl · 850 KB)"]
        VAL["Strict CLI Boundary & 55-Template Catalog\nCustom ~/.mac-sl/templates/*.json"]
        BACK["VmBackend Trait (VzBackend / LimaBackend)\nDaemon Control Socket (~/.mac-sl/msl.sock)"]
        DISK["Pure-Rust QCOW2 · ISO 9660 · SHA-256/512\nAPFS clonefile(2) Golden Pool & Checkpoints"]
        CLIENT["AF_VSOCK Client (guest_client.rs)\n~2.6 ms Exec · PTYs · OP_DESKTOP_DIAL"]
    end

    subgraph RT["Layer 3 — Entitled Hypervisor & Static Guest Agent"]
        MSLVZ["msl-vz Helper (217 KB · 19.4 MiB RSS)\nVirtioFS · HostDNSProxy · Blackhole Air-Gap"]
        GUESTAGENT["msl-guest (492 KB musl ARM64)\nAF_VSOCK:5000 · SIGPIPE-Safe · SHUT_WR"]
        SSH["/usr/bin/ssh\nHardened External SSH & VZ Fallback"]
    end

    APPLE["Apple Virtualization.framework (macOS 14.0+)\nM1 / M2 / M3 / M4+ · Rosetta x86_64 · Nested KVM"]
    GUEST["ARM64 Linux Guests\n55 Templates + Custom Images"]

    UI -->|"DispatchQueue.global · openpty() · argv"| ENGINE
    VAL --> BACK
    BACK --> CLIENT
    DISK --> MSLVZ
    CLIENT -->|"agent.sock <-> AF_VSOCK:5000"| MSLVZ
    MSLVZ --> APPLE
    APPLE --> GUEST
    GUEST --- GUESTAGENT
    CLIENT -.->|"MACSL_DISABLE_GUEST_AGENT=1"| SSH
```

### `AF_VSOCK:5000` Framed Binary Wire Protocol

All host↔guest traffic rides over one multiplexed Unix-socket-to-`VZVirtioSocketDevice` bridge (`~/.mac-sl/vz/<name>/agent.sock` ↔ guest `AF_VSOCK` port `5000`). Both `Guest/src/main.rs` and `Hypervisor/msl-vz.swift` ignore `SIGPIPE` at startup so abrupt tab closes never tear down the VM, and TCP/desktop relays call `shutdown(fd, SHUT_WR)` on upstream EOF to avoid half-close deadlocks.

| Opcode | Name | Direction | Purpose |
| --- | --- | --- | --- |
| `1` | `OP_PING` | Host → Guest | Sub-millisecond health/readiness probe |
| `2` | `OP_PONG` | Guest → Host | Readiness acknowledgement |
| `3` | `OP_EXEC` | Host → Guest | Non-interactive argv command execution (exact escaping) |
| `4` | `OP_STDIN` | Host → Guest | Raw stdin stream bytes |
| `5` | `OP_STDOUT` | Guest → Host | Captured stdout stream bytes |
| `6` | `OP_STDERR` | Guest → Host | Captured stderr stream bytes |
| `7` | `OP_EXIT` | Guest → Host | Exact guest process exit code propagation |
| `8` | `OP_PTY` | Host → Guest | Spawn interactive Linux PTY session (`openpty`) |
| `9` | `OP_RESIZE` | Host → Guest | Propagate terminal `TIOCSWINSZ` (`SIGWINCH`) |
| `10` | `OP_PORTS_LIST` | Host → Guest | Query `/proc/net/tcp{,6}` & `/proc/net/udp{,6}` |
| `11` | `OP_PORTS_RESP` | Guest → Host | Active non-reserved loopback listening ports |
| `12` | `OP_TCP_DIAL` | Host → Guest | Tunnel TCP port (blocks `22`, `5901`, `6080`) |
| `13` | `OP_UDP_RELAY` | Host → Guest | Relay UDP loopback traffic (blocks reserved ports) |
| `14` | `OP_DIAL_OK` | Guest → Host | Stream established acknowledgement |
| `15` | `OP_ERR` | Guest → Host | Sanitized RPC error message |
| `16` | `OP_UDP_DGRAM` | Bidirectional | Framed UDP datagram payload |
| `17` | `OP_DESKTOP_DIAL` | Host → Guest | **Loopback-only** desktop tunnel pinned strictly to `127.0.0.1:6080` |

### VM Lifecycle State Machine

A VM is marked **`Ready`** only when a real guest readiness probe succeeds — never merely because `msl-vz` spawned. Duplicate concurrent starts coalesce inside `Engine/src/daemon.rs`.

```mermaid
stateDiagram-v2
    [*] --> Stopped: create / clone / restore
    Stopped --> Starting: start (coalesces duplicates)
    Starting --> Ready: guest probe succeeds
    Starting --> Failed: timeout or boot error (disk intact)
    Failed --> Starting: Retry
    Ready --> Stopping: stop / restart
    Stopping --> Stopped: clean ACPI shutdown
    Ready --> Ready: reconcile (live PID confirmed)
    Stopped --> [*]: delete --confirm NAME
```

### Private Desktop Tunnel Sequence

```mermaid
sequenceDiagram
    participant UI as LinuxDisplayPane (WKWebView)
    participant T as DesktopTunnel (Shared per VM)
    participant MSL as msl desktop-session
    participant VM as Guest (127.0.0.1:6080 -> :5901)

    UI->>T: start(vmID)
    T->>T: await prior exiting session
    T->>MSL: spawn msl desktop-session
    MSL->>VM: rotate ~/.vnc/macsl.passwd via stdin
    MSL->>VM: open loopback tunnel (OP_DESKTOP_DIAL or ControlMaster=no SSH)
    MSL-->>T: stdout: SESSION port ephemeral_pass
    T-->>UI: load http://127.0.0.1:port/vnc.html (no secret in URL)
    UI->>UI: inject secret in memory on didFinish
    Note over UI,VM: Closing view closes stdin, tears down tunnel, rotates secret
```

### Live VPN/Wi-Fi DNS Sync & Hardware Air-Gap Networking

- **Internet (NAT) Mode:** Attaches `VZNATNetworkDeviceAttachment` with a persistent unicast MAC (`52:54:00:xx:xx:xx`). `HostDNSMonitor` watches macOS `SCDynamicStore` resolver changes and feeds `HostDNSProxy` (listening on UDP + `vsock` port `5353`), dynamically updating guest DNS and synthesizing `host.docker.internal` / `host.macsl.internal` (toggleable in v0.6.0 creation options) without restarting the VM.
- **Private (Offline) Mode:** Attaches a blackhole `VZFileHandleNetworkDeviceAttachment` socketpair sink paired with static non-routable link-local `169.254.254.2/30` (`optional: true`, zero gateway, zero DNS). Cloud-init suppresses `packages:` and host aliases in Private mode, while host↔guest `AF_VSOCK` remains fully functional.

### On-Disk Storage Layout & 15-Field Spec Format

All state lives under `~/.mac-sl/`:

| Path | Contents |
| --- | --- |
| `<name>.spec` | TSV config: 14 legacy fields + optional 15th backend field (`vz` default since 0.6.0, or `lima`) |
| `engine.conf` | Optional default engine override (`vz` \| `lima`) |
| `vz/<name>/` | `config.json`, `mac-address`, `id_ed25519(.pub)`, `seed.iso`, `disk.raw`, `efi-vars.fd`, `ssh.config`, `agent.sock`, `console.sock`, `vz.pid`, `vz.log`, `runtime/msl-guest` |
| `cache/images/<key>/` | `image.qcow2`, golden APFS CoW `base.raw`, `url.txt`, `digest.txt` |
| `templates/<id>.json` | Optional custom ARM64 `.qcow2`/`.img` template manifests |
| `checkpoints/<name>/<id>/` | Local stopped-VM APFS `clonefile(2)` checkpoints + metadata |
| `vms/<name>/` | Legacy Lima VM directory (kept untouched by `msl migrate`, with `lima.spec.bak`) |
| `default`, `<name>.project`, `<name>.ports` | Default VM, VirtioFS project share, guest→host loopback port mappings |
| `<name>.state`, `<name>.lock`, `msl.sock` | Lifecycle state, lock coordination, local daemon Unix socket |

15-field `.spec` layout (tab-separated):

```text
template  cpu  ramGiB  diskGiB  rosetta  nested  mount  shell  sshPort  dns  gui  guiPort  desktop  network  [backend]
```

### Security Invariants

1. **Strict Process Boundary:** UI never spawns hypervisors or `/usr/bin/ssh` directly.
2. **Input & Path Validation:** Names match `^[a-z][a-z0-9-]{0,23}$`, CPU `1–32`, RAM `1–64 GiB`, disk `8–512 GiB` (no shrink), mounts forbid system roots (`/`, `/System`, `/usr`, `/bin`, `/sbin`, `/etc`, `/var`, `/private`), MACs must be unicast, SSH keys single-line without quotes/control chars, package names strict lowercase allowlist (`<= 12`).
3. **Reserved Port Isolation:** General `OP_TCP_DIAL` / `OP_UDP_RELAY` block `22`, `5901`, `6080`; only `OP_DESKTOP_DIAL` accesses guest `127.0.0.1:6080`.
4. **Symlink & Destructive Action Guards:** `delete`, `reset`, `edit`, `clone`, `migrate`, and `prune` reject symlinks and require stopped state + exact-name confirmation for reset/delete.
5. **Credential Hygiene:** VNC/GUI passwords pass over stdin/env, never URLs or argv; VertexAI API keys live only in macOS Keychain.

---

## 5. Implementation Guide — How We Built MAC-SL

| Subsystem | Source Files | How It Works |
| --- | --- | --- |
| **Pure-Rust ISO 9660 `cidata` Builder** | [`Engine/src/vz.rs`](../Engine/src/vz.rs) | `build_cidata_iso_with_options` emits a spec-compliant ECMA-119 dual-endian ISO (`meta-data`, `user-data`, `network-config`) with zero `mkisofs`/`hdiutil`. Configures `growpart`/`resize_rootfs`, `systemd` vs `OpenRC` autologin, SELinux `restorecon`/`chcon`, VirtioFS mounts, custom DNS, `host.docker.internal`, extra SSH keys, login shell, and first-boot packages. |
| **QCOW2 Unpacker, DEFLATE & SHA-256/512** | [`Engine/src/qcow2.rs`](../Engine/src/qcow2.rs), [`Engine/src/sha256.rs`](../Engine/src/sha256.rs), [`Engine/src/fastpath.rs`](../Engine/src/fastpath.rs) | `unpack_qcow2_to_raw` parses QCOW2 v2/v3 headers and inflates stored/fixed-Huffman DEFLATE clusters directly into sparse RAW. `verify_digest` implements FIPS 180-4 SHA-256/512. `prefetch_image` handles 4-way parallel & resumable downloads with mirror failover and atomic commit. |
| **APFS Golden Pool & Instant Checkpoints** | [`Engine/src/vz.rs`](../Engine/src/vz.rs), [`Engine/src/checkpoint.rs`](../Engine/src/checkpoint.rs) | `ensure_golden_base_raw` converts each image once into `base.raw`. `provision_vm_from_golden` and `snapshot_native_vm` invoke macOS `clonefile(2)` for `< 50 ms` disk provisioning and `~7 ms` checkpoints. Restore clears `machine-id`, assigns a fresh MAC, and remaps busy host ports. |
| **Unified Backend, Daemon & Migrator** | [`Engine/src/backend.rs`](../Engine/src/backend.rs), [`Engine/src/daemon.rs`](../Engine/src/daemon.rs), [`Engine/src/migrate.rs`](../Engine/src/migrate.rs) | `VmBackend` trait unifies `VzBackend` and legacy `LimaBackend`. `daemon.rs` serves `~/.mac-sl/msl.sock` with lock coalescing and sanitized diagnostics. `migrate.rs` non-destructively converts stopped Lima VMs, boots to verify readiness, rolls back on failure, and keeps `vms/<name>/` intact. |
| **Entitled `msl-vz` Hypervisor Runner** | [`Hypervisor/msl-vz.swift`](../Hypervisor/msl-vz.swift) | Lightweight Swift helper signed with `com.apple.security.virtualization` (`App/MAC-SL.entitlements`). Decodes `NativeConfig` (including `balloon`, `audio`, `displayWidth`, `displayHeight`, `hostAliases`), wires `VZEFIBootLoader`, `VZVirtioFileSystem`, `VZVirtioSocket`, `VZVirtioBalloon`, `VZVirtioGraphics`, `VZVirtioSound`, `HostDNSMonitor`, `HostDNSProxy`, `GuestLeaseWatcher`, `AgentVsockBridge`, `VsockPortForwarder`, and `SIGUSR1`/`SIGUSR2`/`SIGTERM` handlers. |
| **Static ARM64 Guest Agent (`msl-guest`)** | [`Guest/src/main.rs`](../Guest/src/main.rs) | 100% `std`-only Rust cross-compiled statically to `aarch64-unknown-linux-musl` using bundled `rust-lld` symlinked to `.build/bin/ld.lld`. Uses raw `AF_VSOCK` & `openpty` FFI, ignores `SIGPIPE`, enforces `SHUT_WR` half-close, and parses `/proc/net/{tcp,tcp6,udp,udp6}` so one 492 KB binary works on glibc and musl distros alike. |
| **Native SwiftUI + AppKit App** | [`App/Model.swift`](../App/Model.swift), [`App/WorkspaceView.swift`](../App/WorkspaceView.swift), [`App/Terminal.swift`](../App/Terminal.swift), [`App/DesktopDisplay.swift`](../App/DesktopDisplay.swift), [`App/LabTools.swift`](../App/LabTools.swift), [`App/AILab.swift`](../App/AILab.swift) | Dispatches `Engine.run` off Swift's cooperative pool onto `DispatchQueue.global(qos: .userInitiated)` (7.5× bridge speedup). `Setup` presents the 4-card Native Apple VZ customization suite; `DesktopDisplay` reuses one `DesktopTunnel` across inline/Full Screen/Detach modes; `Localization.swift` maintains 12 languages. |
| **Build, Signing & 2-Tier CI** | [`Scripts/build.sh`](../Scripts/build.sh), [`Scripts/package-dmg.sh`](../Scripts/package-dmg.sh), [`Tests/test.sh`](../Tests/test.sh), [`Tests/live-vm.sh`](../Tests/live-vm.sh), [`.github/workflows/test.yml`](../.github/workflows/test.yml), [`.github/workflows/catalog-check.yml`](../.github/workflows/catalog-check.yml) | Offline build compiles Engine (fat LTO), Guest (`musl`), `msl-vz`, Icon, and App (WMO) targeting `arm64-apple-macosx14.0`, checks 55-template parity, signs `msl-vz` first then `MAC-SL.app`, verifies with `codesign --verify --deep --strict`, and packages `dist/MAC-SL-0.6.0-arm64.dmg`. Weekly CI validates all 55 upstream image URLs & mirrors. |

---

## 6. Complete Tech Stack & Codebase Footprint

| Layer | Technology / Framework | Build Profile | Output Size |
| --- | --- | --- | --- |
| **Desktop UI** | Swift 5 + SwiftUI + AppKit (`NSTextView`) + WebKit (`WKWebView`) | `swiftc` Whole-Module Optimization, `arm64-apple-macosx14.0` | `MAC-SL` **3.5 MB** (`MAC-SL.app` **12 MB**, `.dmg` **10 MB**) |
| **Host Engine CLI & Daemon** | Pure `std`-only Rust (0 external crates) | `opt-level = 3`, `lto = "fat"`, `codegen-units = 1`, `panic = "abort"`, `strip = true` | `msl` **850 KB** |
| **Guest Agent** | Pure `std`-only Rust (`aarch64-unknown-linux-musl`) | Static musl ELF via bundled `rust-lld`, release stripped | `msl-guest` **492 KB** |
| **Hypervisor Helper** | Swift + Apple `Virtualization.framework` + `SystemConfiguration` | Signed with `App/MAC-SL.entitlements` | `msl-vz` **217 KB** |
| **Optional VertexAI Worker** | Bundled Python 3.11–3.14 worker (opt-in venv) | User-installed only when enabled | Zero default bloat |
| **External Dependencies** | **0 Rust crates · 0 npm packages · 0 Electron · 0 Homebrew/Lima runtime deps** | 100% offline-buildable | — |

### Source Code Breakdown (31,789 Lines Across 38 Files)

| Directory | Files | Lines of Code | Role |
| --- | ---: | ---: | --- |
| `App/*.swift` | 19 | 16,280 | Native macOS UI, terminal, desktop viewer, labs, AI wizard, l10n |
| `Engine/src/*.rs` | 13 | 12,456 | Rust engine CLI, backend, catalog, QCOW2, ISO 9660, daemon, checkpoints, migrator |
| `Hypervisor/*.swift` | 1 | 1,505 | Entitled Apple `Virtualization.framework` runner & DNS/vsock bridges |
| `Guest/src/*.rs` | 1 | 1,019 | Static ARM64 Linux `msl-guest` agent (`AF_VSOCK:5000`) |
| `Tests/*.sh` | 2 | 417 | Isolated mock/PTY/agent suite & 4-archetype live Apple Silicon matrix |
| `Scripts/*.sh` | 2 | 112 | Offline build, signing, parity check, and DMG packaging |

---

## 7. How Zero-Dependency Rust Powers MAC-SL

Writing the entire host engine (`Engine/`) and guest agent (`Guest/`) in **100% `std`-only Rust** was the single highest-leverage architectural choice behind v0.6.0:

1. **Zero Supply-Chain Bloat & Guaranteed Offline Builds:** With zero crates in `Cargo.toml`, `cargo build --offline --locked` builds deterministically anywhere with no network access, no transitive CVEs, and zero dependency churn.
2. **Microscopic Binaries & Instant Process Startup:** Fat LTO + `panic = "abort"` + `strip = true` produces an **850 KB** host engine and **492 KB** guest agent with zero garbage-collector pauses or runtime warmup — powering `< 1 ms` `msl list`, `2.64 ms` warm guest `exec`, and `150 calls/s` Swift→Rust bridge throughput.
3. **One Static `musl` Binary Across All 55 Distros:** Cross-compiling `Guest/src/main.rs` to `aarch64-unknown-linux-musl` produces a single dependency-free ELF that runs identically on glibc (`debian`, `ubuntu`, `fedora`, `rocky`, `arch`) and musl (`alpine`) without installing distro packages.
4. **Memory-Safe Low-Level Format Parsing:** Parsing untrusted remote images and binary wire protocols — QCOW2 v2/v3 headers, RFC 1951 DEFLATE decompression, FIPS 180-4 SHA-256/512, ECMA-119 ISO 9660 creation, and framed `AF_VSOCK` RPCs — happens safely with bounds checks and zero C buffer-overflow risk.
5. **Direct OS Kernel FFI Without Wrapper Layers:** Rust talks directly to macOS `proc_pidinfo(PROC_PIDTASKINFO)`, APFS `clonefile(2)`, Linux `AF_VSOCK`, `openpty`/`TIOCSWINSZ`, `shutdown(SHUT_WR)`, and `/proc/net/*` — cutting out entire layers of shell scripts and third-party daemons.
6. **Single Source of Truth & Fast Verification:** One Rust crate enforces identical validation, state transitions, and error handling across the SwiftUI app, CLI (`msl`/`macsl`), daemon, and tests — running all **52 `Engine` + 3 `Guest` unit tests in under 0.1 seconds**.

---

*For contributor rules and build commands, see [AGENTS.md](../AGENTS.md) and [AI_CONTEXT.md](../AI_CONTEXT.md). For the original hypervisor migration blueprint, see [VZ_HYPERVISOR_PLAN.md](VZ_HYPERVISOR_PLAN.md).*
