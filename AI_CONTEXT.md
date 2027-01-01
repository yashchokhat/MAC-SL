# MAC-SL architecture and runtime reference

MAC-SL 0.6.0 (build 6, `com.yashchokhat.macsl`) manages ARM64 Linux environments on Apple Silicon using a **self-contained, Lima-free native Rust + Apple `Virtualization.framework` stack** (`msl` + `msl-vz` + static ARM64 Linux `msl-guest`). See [AGENTS.md](AGENTS.md) for contributor rules and commands. For an exact CLI grammar, consult `USAGE` and the dispatch branches in [main.rs](Engine/src/main.rs).

## Execution paths

| Entry point | What runs |
|---|---|
| SwiftUI workspace | `App/WorkspaceView.swift` owns the app entry point and navigation. `App/Model.swift` owns shared state and dispatches processes through the bundled `runtime/bin/msl` off Swift's cooperative pool (`DispatchQueue.global`). |
| Native VM engine (default) | `Engine/src/backend.rs` routes lifecycle, disk, exec, and shell ops through `VzBackend` → `Engine/src/vz.rs` + entitled `runtime/bin/msl-vz` (`Hypervisor/msl-vz.swift`). |
| Guest control plane | Static 490 KB `std`-only ARM64 Linux `msl-guest` (`Guest/src/main.rs`) listens on `AF_VSOCK` port `5000`, bridged by `msl-vz` to `~/.mac-sl/vz/<name>/agent.sock` for sub-ms ping, ~3 ms `exec`, unlimited concurrent PTYs, dual-stack TCP/UDP port forwarding, and dedicated `OP_DESKTOP_DIAL` (`127.0.0.1:6080`). Automatic SSH fallback remains available via `MACSL_DISABLE_GUEST_AGENT=1`. |
| Legacy Lima compatibility | `LimaBackend` remains readable for existing `~/.mac-sl/vms/<name>/` machines (external `limactl` if installed). `limactl` is **no longer bundled** in `MAC-SL.app`. Users migrate non-destructively via `msl migrate <name>`. |
| Optional daemon | `Engine/src/daemon.rs` serves `msl query` over `~/.mac-sl/msl.sock` with duplicate-start coalescing and sanitized diagnostics. |

## Storage and wire formats

Paths below are relative to `~/.mac-sl/` unless otherwise indicated.

| Path | Contents |
|---|---|
| `<name>.spec` | One tab-separated machine configuration row (14 legacy fields + optional 15th backend field `vz` \| `lima`) |
| `engine.conf` | Optional default engine override (`vz` default since 0.6.0, or `lima`) |
| `vz/<name>/` | Native VZ VM: `config.json`, `mac-address`, `id_ed25519(.pub)`, `seed.iso`, `disk.raw`, `efi-vars.fd`, `ssh.config`, `agent.sock`, `console.sock`, `vz.pid`, `vz.log`, `runtime/msl-guest` |
| `cache/images/<key>/` | Native ARM64 cloud image cache (`image.qcow2`, `base.raw` golden APFS CoW source, `url.txt`, `digest.txt`) |
| `templates/<id>.json` | Optional user-supplied custom ARM64 `.qcow2`/`.img` template definitions (e.g., Kali ARM64, NixOS ARM64) |
| `vms/<name>/` | Legacy Lima VM directory (kept untouched by `msl migrate`, with `lima.spec.bak`) |
| `default`, `<name>.project`, `<name>.ports` | Default machine, project sharing settings and guest-to-host port mappings |
| `<name>.state`, `<name>.lock`, `msl.sock` | Lifecycle state, coordination and local daemon endpoint |
| `checkpoints/<name>/<id>/` | Local stopped-machine recovery data (instant APFS `clonefile(2)` for Native VZ) |

The spec writer emits these fields in order (spaces represent tabs):

```text
template cpu ramGiB diskGiB rosetta nested mount shell sshPort dns gui guiPort desktop network [backend]
```

`msl list` prepends `name` and `status`. Swift `Machine.init` requires the first six list columns and a known template. Missing trailing fields default to disabled flags, no mount, default shell, zero ports, automatic DNS, XFCE, internet access, and `lima` (for pre-0.6.0 14-field specs). New machines created in 0.6.0 append `\tvz`.

```text
msl create NAME TEMPLATE CPUS RAM_GIB DISK_GIB [ROSETTA NESTED MOUNT [SHELL SSH_PORT DNS [GUI [DESKTOP [NETWORK]]]]]
msl edit NAME CPUS RAM_GIB DISK_GIB ROSETTA NESTED MOUNT [SHELL SSH_PORT DNS [GUI [DESKTOP [NETWORK]]]]
msl migrate NAME
msl engine-get | engine-set vz|lima
```

Flags use `0` or `1`. Mount accepts `none`, `ro` or `rw` (VirtioFS shares in Native VZ). Shell choices are `default`, `/bin/bash`, `/bin/zsh` and `/bin/sh`. Network choices are `internet` (NAT + persistent MAC + live `SCDynamicStore` DNS proxy synthesizing `host.docker.internal` & `host.macsl.internal`) and `private` (hardware blackhole `VZFileHandleNetworkDeviceAttachment` with static non-routable link-local `169.254.254.2/30`, zero gateway, zero DNS, `optional: true`).

## Rust Engine Modules (`Engine/src/` & `Guest/src/`)

- `main.rs` — strict CLI validator, 55-template `DISTROS`/`CATALOG_OUTPUT`, dispatch boundary.
- `backend.rs` — unified `VmBackend` trait (`VzBackend`, `LimaBackend`), `default_backend_kind`.
- `catalog.rs` — all 55 ARM64 templates in exact `DISTROS` order, fallback mirrors, SHA-256/SHA-512 digests, `InitSystem` (`Systemd` / `OpenRc`), `CustomImageEntry` JSON loader.
- `fastpath.rs` & `sha256.rs` — 4-way parallel + resumable `curl -C -` downloader, pure-Rust FIPS 180-4 SHA-256 & SHA-512, PID checks, XNU telemetry.
- `qcow2.rs` — pure-Rust QCOW2 v2/v3 unpacker with RFC 1951 DEFLATE decompression.
- `vz.rs` — NoCloud ISO 9660 `cidata` generator, SELinux/OpenRC/systemd `msl-guest` installer, VirtioFS mount config, persistent MAC, APFS `clonefile(2)` golden base pooling, `spawn_vz_detached`.
- `guest_client.rs` — framed `AF_VSOCK` client (`ping`, `exec`, `pty_shell`, `list_ports`, `run_vsock_desktop_tunnel`, SSH fallback).
- `checkpoint.rs` — instant APFS `clonefile(2)` checkpoints with identity regeneration & port remapping on restore.
- `migrate.rs` — non-destructive Lima → Native VZ migrator with verification boot & rollback.
- `daemon.rs`, `labs.rs`, `workflow.rs` — lifecycle state machine, DevOps/K3s lab presets, `macsl` CLI/VS Code SSH config helpers.
- `Guest/src/main.rs` — 100% `std`-only static ARM64 Linux `msl-guest` (490 KB stripped musl ELF, `SIGPIPE`-ignored, proper `SHUT_WR` half-close on TCP/desktop tunnels).

## Hypervisor Helper (`Hypervisor/msl-vz.swift`)

- Entitled `com.apple.security.virtualization` Swift helper (`msl-vz check | dns-check | run <vm-dir>`).
- Ignores `SIGPIPE` on startup so abrupt client disconnects never tear down the VM.
- Features `AgentVsockBridge` (`agent.sock` ↔ vsock `5000`), `VsockPortForwarder` (dual-stack `127.0.0.1` + `[::1]` TCP & `127.0.0.1` UDP, blocking reserved ports `22, 5901, 6080`), `HostDNSMonitor` (`SCDynamicStore`) + `HostDNSProxy` (UDP + vsock `5353`), `GuestLeaseWatcher` (selects newest `/var/db/dhcpd_leases` entry, preferring named Linux leases over unnamed UEFI leases), VirtioFS shares, blackhole air-gap networking, `SIGUSR1` pause/resume (`state.vzm`), `SIGUSR2` balloon reclaim, and `SIGTERM` graceful ACPI stop.

## Build, packaging & CI

- `Scripts/build.sh` builds `Engine` (fat LTO), `Scripts/Icon.swift`, `App/*.swift` (WMO), `Hypervisor/msl-vz.swift`, and `Guest` (`aarch64-unknown-linux-musl` via bundled `rust-lld`). It produces a self-contained **Lima-free** `MAC-SL.app` targeting **macOS 14.0+**, verifies 55-template parity, signs `msl-vz` with `App/MAC-SL.entitlements`, signs `MAC-SL.app`, and runs `codesign --verify --deep --strict`.
- `Scripts/package-dmg.sh` builds and verifies `dist/MAC-SL-0.6.0-arm64.dmg` + `.sha256`.
- `Tests/test.sh` runs all Rust unit tests, native VZ checks, daemon queries, mocked legacy Lima lifecycle checks (`MACSL_BACKEND=lima`), and `Tests/Smoke.swift`.
- `Tests/live-vm.sh --backend vz --matrix --cycles 20` validates 4 real distro archetypes (`debian-13`, `alpine-3.25`, `fedora-45`, `docker`), 20 stop/start cycles, warm exec latency, `msl-vz` RSS, and forced-failure disk integrity.
- `.github/workflows/test.yml` builds & tests on `macos-26` (zero Homebrew/Lima), verifies `LSMinimumSystemVersion == 14.0` and zero `limactl` inside `MAC-SL.app`, and verifies 55-template parity across `msl catalog`, `msl vz-catalog`, and `App/Model.swift`.
- `.github/workflows/catalog-check.yml` checks all 55 ARM64 cloud image URLs & mirrors weekly.
