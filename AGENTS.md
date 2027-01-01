# MAC-SL contributor guide

MAC-SL 0.6.0 is an Apple Silicon macOS app for managing ARM64 Linux VMs, graphical desktops, terminals, SSH and labs using its own **100% Lima-free native Rust + Apple `Virtualization.framework` engine** (`msl` + `msl-vz` + static ARM64 Linux `msl-guest`). Read [AI_CONTEXT.md](AI_CONTEXT.md) for runtime flows, storage formats and module ownership.

## Build, test and run

Run from the repository root on an Apple Silicon Mac with Swift and Rust (no Homebrew or Lima required).

```sh
cargo fmt --manifest-path Engine/Cargo.toml --check
cargo fmt --manifest-path Guest/Cargo.toml --check
cargo clippy --manifest-path Engine/Cargo.toml --all-targets --locked -- -D warnings
cargo clippy --manifest-path Guest/Cargo.toml --all-targets --locked -- -D warnings
./Tests/test.sh
./Scripts/build.sh
open ./MAC-SL.app
```

- The build uses Swift 5 mode and targets `arm64-apple-macosx14.0` directly (`LSMinimumSystemVersion = 14.0`). No external `limactl`, `LIMA_PREFIX`, or `.build/vendor/` bundle is required.
- Both `Engine/` (`msl`) and `Guest/` (`msl-guest`) are 100% `std`-only Rust with zero external crates and offline-buildable. Do not add crates without explicit approval. Use Apple system frameworks and direct `swiftc` builds.
- `msl-guest` cross-compiles statically for `aarch64-unknown-linux-musl` using the bundled `rust-lld` symlinked to `.build/bin/ld.lld`.
- The isolated tests (`Tests/test.sh`) use temporary `HOME` fixtures, mock legacy Lima scripts (under `MACSL_BACKEND=lima`), local sockets, and PTYs. Use `Tests/live-vm.sh --backend vz --matrix` separately for real-guest Apple Silicon checks.
- Never commit `.build/`, `Engine/target/`, `Guest/target/`, `MAC-SL.app/` or `generated_images/`.

## Contracts to preserve

### Catalog and configuration

- Keep `DISTROS` and `CATALOG_OUTPUT` in `Engine/src/main.rs`, `catalog::NATIVE_IMAGES` in `Engine/src/catalog.rs`, and `Distro.all` in `App/Model.swift` identical in order and IDs. There are 55 built-in ARM64 templates in 19 families, plus extensible custom ARM64 `.qcow2`/`.img` JSON templates under `~/.mac-sl/templates/<id>.json`.
- Update family grouping, desktop eligibility, Rust parity tests, Swift smoke assertions, the daemon count in `Tests/test.sh` and user-facing counts together. Use `msl catalog` and `msl vz-catalog` to verify order.
- Preserve the 14-field `.spec` layout plus optional 15th backend field (`vz` | `lima`, defaulting to `vz` for new VMs and `lima` when reading legacy 14-field specs). Coordinate changes across create, edit, clone, list, restore, migrate and Swift parsing.
- Preserve the Rust limits of 1–32 CPUs, 1–64 GiB RAM and 8–512 GiB disk. Machine names match `^[a-z][a-z0-9-]{0,23}$`. Validate template, mount, shell, DNS, ports, desktop and network at the process boundary. Prevent disk shrinking.

### Execution and data safety

- Route all VM lifecycle, OpenSSH, and `msl-guest` (`AF_VSOCK`) operations through the bundled Rust `msl` engine. Keep interactive PTY setup in `Terminal.swift` and Rust `terminal()`. Prefer argv.
- External SSH requires validated destinations, host key prompting, disabled agent forwarding, cleared forwards, disabled local commands and a 15-second timeout. Keep the desktop tunnel separate, loopback-only (`OP_DESKTOP_DIAL` on port `6080`, blocked on general `OP_TCP_DIAL`/`OP_UDP_RELAY`), and independent of SSH multiplexing. Keep credentials out of logs and command arguments.
- Require exact-name confirmation for reset and delete. Preserve stopped-state and ownership checks, symlink rejection on deletion, and non-destructive migration (`msl migrate <name>` preserves `~/.mac-sl/vms/<name>/` untouched until the user explicitly removes it). Restore checkpoints into a distinct machine with regenerated identity and remapped ports.
- Keep sharing opt-in (`VirtioFS`). Distinguish a shared project folder from the VM disk. Private networking uses a blackhole `VZFileHandleNetworkDeviceAttachment` with static non-routable link-local `169.254.254.2/30` (`optional: true`, zero gateway, zero DNS) while keeping host↔guest control alive over `AF_VSOCK`.
- Preserve `msl-vz` entitlements (`App/MAC-SL.entitlements`) and signing order (`msl-vz` first, then `MAC-SL.app`, then `codesign --verify --deep --strict`).

### UI and integration

- Keep shared state in the main-actor `Workspace`. Serialize foreground lifecycle work through `busy`, preserve cancellation and background progress, and keep unrelated tabs usable. Reuse one `DesktopTunnel` per VM across display modes.
- Keep `Engine.run` off Swift's cooperative thread pool (`DispatchQueue.global`) so blocking pipe reads cannot starve CI or UI tasks.
- Respect Reduce Motion, use the existing design components and `ViewState<T>` alias, and keep localization keys consistent across 12 languages.
- Keep VertexAI opt-in and scoped to machine CLI views. Bundle the Python worker as a resource and keep dependency installation optional. Store provider credentials only in Keychain, pass them over stdin and keep model text out of shell commands. Preserve separate approval for running fixed guest checks and sharing their results.
- Maintain unique tool IDs within the DevOps and CyberSec catalogs (80 and 168 entries). Preserve the running Docker VM fallback and the separate `ai-llm` launch path.
- `Scripts/build.sh` globs `App/*.swift`. Add any files needed by Smoke to the explicit compiler list in `Tests/test.sh`. Check CI in `.github/workflows/test.yml` and `.github/workflows/catalog-check.yml` when build inputs change.
