// MAC-SL unified VM backend abstraction (Phase 1 — Dual-Engine Support).
// Routes Lima (`limactl`) and Native Apple Virtualization.framework (`msl-vz`)
// behind one trait so lifecycle state, stats, and CLI operations stay consistent.
use std::{
    fs,
    os::unix::process::CommandExt,
    path::{Path, PathBuf},
    process::{Command, ExitStatus},
    thread,
    time::{Duration, Instant},
};

use crate::{daemon, fastpath, guest_client, vz};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BackendKind {
    Lima,
    Vz,
}

impl BackendKind {
    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim() {
            "lima" => Some(Self::Lima),
            "vz" => Some(Self::Vz),
            _ => None,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Lima => "lima",
            Self::Vz => "vz",
        }
    }

    /// Reads the optional 15th tab-separated field (index 14) from a `.spec` row.
    /// Defaults to `BackendKind::Lima` for all existing 14-field and legacy short specs.
    pub fn from_spec(spec_text: &str) -> Self {
        spec_text
            .trim()
            .split('\t')
            .nth(14)
            .and_then(Self::parse)
            .unwrap_or(Self::Lima)
    }

    pub fn from_spec_file(root: &Path, name: &str) -> Self {
        let path = root.join(format!("{name}.spec"));
        if path.is_symlink() || !path.is_file() {
            return Self::Lima;
        }
        match fs::read_to_string(path) {
            Ok(text) => Self::from_spec(&text),
            Err(_) => Self::Lima,
        }
    }
}

/// Resolves the engine used for newly created VMs:
/// `MACSL_BACKEND` env var > `~/.mac-sl/engine.conf` > `BackendKind::Vz` (default since 0.6.0).
pub fn default_backend_kind(root: &Path) -> BackendKind {
    if let Ok(raw) = std::env::var("MACSL_BACKEND") {
        if let Some(kind) = BackendKind::parse(&raw) {
            return kind;
        }
    }
    read_engine_pref(root)
}

pub fn read_engine_pref(root: &Path) -> BackendKind {
    let p = root.join("engine.conf");
    if p.is_symlink() || !p.is_file() {
        return BackendKind::Vz;
    }
    fs::read_to_string(p)
        .ok()
        .and_then(|s| BackendKind::parse(&s))
        .unwrap_or(BackendKind::Vz)
}

pub fn write_engine_pref(root: &Path, kind: BackendKind) -> Result<(), String> {
    fs::create_dir_all(root).map_err(|e| e.to_string())?;
    let p = root.join("engine.conf");
    let tmp = root.join("engine.conf.tmp");
    fs::write(&tmp, format!("{}\n", kind.as_str())).map_err(|e| e.to_string())?;
    fs::rename(&tmp, &p).map_err(|e| e.to_string())
}

pub struct BackendContext {
    pub root: PathBuf,
    pub lima_home: PathBuf,
    pub vz_root: PathBuf,
    pub limactl_bin: PathBuf,
    pub vz_bin: PathBuf,
}

impl BackendContext {
    pub fn new(root: &Path, lima_home: &Path, limactl_bin: &Path, vz_bin: &Path) -> Self {
        Self {
            root: root.to_path_buf(),
            lima_home: lima_home.to_path_buf(),
            vz_root: root.join("vz"),
            limactl_bin: limactl_bin.to_path_buf(),
            vz_bin: vz_bin.to_path_buf(),
        }
    }

    pub fn backend(&self, kind: BackendKind) -> Box<dyn VmBackend> {
        match kind {
            BackendKind::Lima => Box::new(LimaBackend),
            BackendKind::Vz => Box::new(VzBackend),
        }
    }

    pub fn for_machine(&self, name: &str) -> Box<dyn VmBackend> {
        self.backend(BackendKind::from_spec_file(&self.root, name))
    }
}

pub struct CreateRequest<'a> {
    pub name: &'a str,
    pub template: &'a str,
    pub cpus: u32,
    pub ram_gib: u32,
    pub disk_gib: u32,
    pub rosetta: bool,
    pub nested: bool,
    pub gui: bool,
    pub network: &'a str,
    pub dns: &'a str,
    pub mounts: &'a [vz::VzMount],
    pub lima_args: &'a [String],
    pub vz_extras: vz::VzCreateExtras,
}

pub struct EditRequest<'a> {
    pub name: &'a str,
    pub cpus: u32,
    pub ram_gib: u32,
    pub disk_gib: u32,
    pub rosetta: bool,
    pub nested: bool,
    pub gui: bool,
    pub network: &'a str,
    pub dns: &'a str,
    pub mounts: &'a [vz::VzMount],
    pub lima_args: &'a [String],
}

pub trait VmBackend {
    fn kind(&self) -> BackendKind;
    fn exists(&self, ctx: &BackendContext, name: &str) -> bool;
    fn vm_dir(&self, ctx: &BackendContext, name: &str) -> PathBuf;
    fn create(&self, ctx: &BackendContext, req: &CreateRequest<'_>) -> Result<(), String>;
    fn start(&self, ctx: &BackendContext, name: &str) -> Result<(), String>;
    fn stop(&self, ctx: &BackendContext, name: &str) -> Result<(), String>;
    fn restart(&self, ctx: &BackendContext, name: &str) -> Result<(), String>;
    fn edit(&self, ctx: &BackendContext, req: &EditRequest<'_>) -> Result<(), String>;
    fn clone_vm(&self, ctx: &BackendContext, src: &str, dst: &str) -> Result<(), String>;
    fn reset(&self, ctx: &BackendContext, name: &str) -> Result<(), String>;
    fn delete(&self, ctx: &BackendContext, name: &str) -> Result<(), String>;
    fn status(&self, ctx: &BackendContext, name: &str) -> Option<&'static str>;
    fn wait_ready(&self, ctx: &BackendContext, name: &str, timeout: Duration)
        -> Result<(), String>;
    fn stats(&self, ctx: &BackendContext, name: &str) -> Option<(i32, u64, u64, i32)>;
    fn exec(&self, ctx: &BackendContext, name: &str, args: &[String])
        -> Result<ExitStatus, String>;
    fn shell(
        &self,
        ctx: &BackendContext,
        name: &str,
        args: &[String],
        force_tty: bool,
    ) -> Result<(), String>;
}

pub struct LimaBackend;

impl LimaBackend {
    fn limactl_cmd(&self, ctx: &BackendContext) -> Command {
        let resolved = if ctx.limactl_bin.is_file() {
            ctx.limactl_bin.clone()
        } else if let Some(ext) = crate::which_in_path("limactl") {
            PathBuf::from(ext)
        } else {
            ctx.limactl_bin.clone()
        };
        let mut cmd = Command::new(resolved);
        cmd.env("LIMA_HOME", &ctx.lima_home)
            .env("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")
            .env_remove("LIMA_TEMPLATES_PATH")
            .env_remove("SSH")
            .current_dir(&ctx.root);
        cmd
    }

    fn run_lifecycle(&self, ctx: &BackendContext, sub: &str, name: &str) -> Result<(), String> {
        let out = self
            .limactl_cmd(ctx)
            .args([sub, "-y", name])
            .output()
            .map_err(|e| format!("Failed to invoke runtime: {e}"))?;
        if !out.status.success() {
            let clean = daemon::sanitize_diagnostic(&String::from_utf8_lossy(&out.stderr));
            return Err(if clean.is_empty() {
                format!("Failed to {sub} machine.")
            } else {
                clean
            });
        }
        Ok(())
    }
}

impl VmBackend for LimaBackend {
    fn kind(&self) -> BackendKind {
        BackendKind::Lima
    }

    fn exists(&self, ctx: &BackendContext, name: &str) -> bool {
        ctx.lima_home.join(name).join("lima.yaml").is_file()
    }

    fn vm_dir(&self, ctx: &BackendContext, name: &str) -> PathBuf {
        ctx.lima_home.join(name)
    }

    fn create(&self, ctx: &BackendContext, req: &CreateRequest<'_>) -> Result<(), String> {
        let status = self
            .limactl_cmd(ctx)
            .args(req.lima_args)
            .status()
            .map_err(|e| e.to_string())?;
        if !status.success() {
            return Err("Linux setup failed.".into());
        }
        Ok(())
    }

    fn start(&self, ctx: &BackendContext, name: &str) -> Result<(), String> {
        self.run_lifecycle(ctx, "start", name)
    }

    fn stop(&self, ctx: &BackendContext, name: &str) -> Result<(), String> {
        self.run_lifecycle(ctx, "stop", name)
    }

    fn restart(&self, ctx: &BackendContext, name: &str) -> Result<(), String> {
        if self.status(ctx, name) == Some("Running") {
            self.stop(ctx, name)?;
        }
        self.start(ctx, name)
    }

    fn edit(&self, ctx: &BackendContext, req: &EditRequest<'_>) -> Result<(), String> {
        let status = self
            .limactl_cmd(ctx)
            .args(req.lima_args)
            .status()
            .map_err(|e| e.to_string())?;
        if !status.success() {
            return Err("Could not update machine settings.".into());
        }
        Ok(())
    }

    fn clone_vm(&self, ctx: &BackendContext, src: &str, dst: &str) -> Result<(), String> {
        let status = self
            .limactl_cmd(ctx)
            .args(["clone", "-y", src, dst])
            .status()
            .map_err(|e| e.to_string())?;
        if !status.success() {
            return Err("Could not clone the machine.".into());
        }
        Ok(())
    }

    fn reset(&self, ctx: &BackendContext, name: &str) -> Result<(), String> {
        let status = self
            .limactl_cmd(ctx)
            .args(["factory-reset", "-y", name])
            .status()
            .map_err(|e| e.to_string())?;
        if !status.success() {
            return Err("Factory reset failed.".into());
        }
        Ok(())
    }

    fn delete(&self, ctx: &BackendContext, name: &str) -> Result<(), String> {
        let result = self
            .limactl_cmd(ctx)
            .args(["delete", "-y", name])
            .status()
            .map_err(|e| e.to_string())?;
        if !result.success() || ctx.lima_home.join(name).exists() {
            return Err("Lima could not remove the machine. Its profile was retained.".into());
        }
        Ok(())
    }

    fn status(&self, ctx: &BackendContext, name: &str) -> Option<&'static str> {
        fastpath::fast_vm_status(&self.vm_dir(ctx, name))
    }

    fn wait_ready(
        &self,
        ctx: &BackendContext,
        name: &str,
        timeout: Duration,
    ) -> Result<(), String> {
        daemon::wait_for_guest_ready(&self.vm_dir(ctx, name), name, timeout)
    }

    fn stats(&self, ctx: &BackendContext, name: &str) -> Option<(i32, u64, u64, i32)> {
        fastpath::vm_stats(&self.vm_dir(ctx, name))
    }

    fn exec(
        &self,
        ctx: &BackendContext,
        name: &str,
        args: &[String],
    ) -> Result<ExitStatus, String> {
        let vm_dir = self.vm_dir(ctx, name);
        if let Some(mut ssh_cmd) = fastpath::direct_ssh_command(&vm_dir, name, args, false) {
            return ssh_cmd.status().map_err(|e| e.to_string());
        }
        let remote_cmdline = crate::workflow::build_remote_argv(args);
        self.limactl_cmd(ctx)
            .args(["shell", name, "--", "sh", "-c", &remote_cmdline])
            .status()
            .map_err(|e| e.to_string())
    }

    fn shell(
        &self,
        ctx: &BackendContext,
        name: &str,
        args: &[String],
        force_tty: bool,
    ) -> Result<(), String> {
        let vm_dir = self.vm_dir(ctx, name);
        if let Some(mut ssh_cmd) =
            fastpath::direct_ssh_command(&vm_dir, name, args, force_tty && !args.is_empty())
        {
            if force_tty {
                return crate::terminal(ssh_cmd);
            }
            return Err(ssh_cmd.exec().to_string());
        }
        let mut cmd = self.limactl_cmd(ctx);
        cmd.args(["shell", name]).args(args);
        if force_tty {
            return crate::terminal(cmd);
        }
        Err(cmd.exec().to_string())
    }
}

pub struct VzBackend;

fn read_vz_pid(vm_dir: &Path) -> Option<i32> {
    let pid_file = vm_dir.join("vz.pid");
    if !pid_file.is_file() || pid_file.is_symlink() {
        return None;
    }
    fs::read_to_string(pid_file)
        .ok()?
        .trim()
        .parse::<i32>()
        .ok()
}

fn read_json_string(text: &str, key: &str) -> Option<String> {
    let needle = format!("\"{key}\":");
    for line in text.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix(&needle) {
            let val = rest.trim().trim_end_matches(',').trim();
            if let Some(inner) = val.strip_prefix('"').and_then(|s| s.strip_suffix('"')) {
                return Some(inner.to_string());
            }
        }
    }
    None
}

fn read_json_u64(text: &str, key: &str) -> Option<u64> {
    let needle = format!("\"{key}\":");
    for line in text.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix(&needle) {
            return rest.trim().trim_end_matches(',').trim().parse::<u64>().ok();
        }
    }
    None
}

impl VmBackend for VzBackend {
    fn kind(&self) -> BackendKind {
        BackendKind::Vz
    }

    fn exists(&self, ctx: &BackendContext, name: &str) -> bool {
        let vm_dir = self.vm_dir(ctx, name);
        !vm_dir.is_symlink() && vm_dir.join("config.json").is_file()
    }

    fn vm_dir(&self, ctx: &BackendContext, name: &str) -> PathBuf {
        ctx.vz_root.join(name)
    }

    fn create(&self, ctx: &BackendContext, req: &CreateRequest<'_>) -> Result<(), String> {
        let spec = vz::NativeVmSpec {
            name: req.name,
            template: req.template,
            cpus: req.cpus,
            ram_gib: req.ram_gib,
            disk_gib: req.disk_gib,
            rosetta: req.rosetta,
            nested: req.nested,
            gui: req.gui,
            network: req.network,
            dns: req.dns,
            mounts: req.mounts,
        };
        vz::init_native_vm_with_extras(&ctx.vz_root, &spec, &req.vz_extras)?;
        let vm_dir = self.vm_dir(ctx, req.name);
        let skip_fetch = cfg!(test)
            || std::env::var("MACSL_VZ_SKIP_IMAGE_FETCH")
                .ok()
                .is_some_and(|v| v == "1");
        if !skip_fetch {
            if let Some(entry) = crate::catalog::lookup(req.template) {
                let fetched = fastpath::fetch_native_image(&ctx.root, entry)?;
                let base_raw = fetched.with_file_name("base.raw");
                vz::ensure_golden_base_raw(&fetched, &base_raw)?;
                if let Err(err) = vz::provision_vm_from_golden(&ctx.vz_root, req.name, &base_raw) {
                    let _ = fs::remove_dir_all(&vm_dir);
                    return Err(err);
                }
            }
        }
        let guest_bin = ctx.vz_bin.with_file_name("msl-guest");
        let _ = vz::stage_guest_agent(&vm_dir, &guest_bin);
        Ok(())
    }

    fn start(&self, ctx: &BackendContext, name: &str) -> Result<(), String> {
        let vm_dir = self.vm_dir(ctx, name);
        if !self.exists(ctx, name) {
            return Err("Cannot verify the native VZ machine.".into());
        }
        vz::spawn_vz_detached(&ctx.vz_bin, &vm_dir)
    }

    fn stop(&self, ctx: &BackendContext, name: &str) -> Result<(), String> {
        let vm_dir = self.vm_dir(ctx, name);
        vz::signal_native_vm(&ctx.vz_root, name, 15)?;
        let deadline = Instant::now() + Duration::from_secs(12);
        while Instant::now() < deadline {
            match read_vz_pid(&vm_dir) {
                Some(pid) if fastpath::pid_alive(pid) => thread::sleep(Duration::from_millis(100)),
                _ => return Ok(()),
            }
        }
        Err("Timed out waiting for native VZ machine to stop.".into())
    }

    fn restart(&self, ctx: &BackendContext, name: &str) -> Result<(), String> {
        if self.status(ctx, name) == Some("Running") {
            self.stop(ctx, name)?;
        }
        self.start(ctx, name)
    }

    fn edit(&self, ctx: &BackendContext, req: &EditRequest<'_>) -> Result<(), String> {
        let vm_dir = self.vm_dir(ctx, req.name);
        if !self.exists(ctx, req.name) {
            return Err("Cannot verify the native VZ machine.".into());
        }
        if self.status(ctx, req.name) == Some("Running") {
            return Err("Stop the machine before editing its resources.".into());
        }
        if !(1..=32).contains(&req.cpus)
            || !(1..=64).contains(&req.ram_gib)
            || !(8..=512).contains(&req.disk_gib)
        {
            return Err("Resources must be 1–32 CPUs, 1–64 GiB RAM, and 8–512 GiB disk.".into());
        }
        if req.network != "internet" && req.network != "private" {
            return Err("Network mode must be 'internet' or 'private'.".into());
        }
        for m in req.mounts {
            vz::validate_vz_mount(m)?;
        }
        let cfg_path = vm_dir.join("config.json");
        let existing = fs::read_to_string(&cfg_path).map_err(|e| e.to_string())?;
        let template =
            read_json_string(&existing, "template").unwrap_or_else(|| "debian-13".into());
        let mac = vz::parse_config_field_str(&existing, "macAddress")
            .or_else(|| {
                fs::read_to_string(vm_dir.join("mac-address"))
                    .ok()
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty())
            })
            .unwrap_or_else(|| vz::generate_persistent_mac(req.name));
        if let Some(old_disk) = read_json_u64(&existing, "diskGiB") {
            if u64::from(req.disk_gib) < old_disk {
                return Err(format!(
                    "Virtual disks cannot be shrunk below their current size ({old_disk} GiB)."
                ));
            }
        }
        vz::ensure_sparse_raw_disk(&vm_dir.join("disk.raw"), u64::from(req.disk_gib))?;
        let ssh_pub = vz::ensure_vz_ssh_key(&vm_dir, req.name).ok();
        let opts = vz::CidataOptions {
            rosetta: req.rosetta,
            network: req.network.to_string(),
            dns_servers: vz::parse_dns_list(req.dns),
            mounts: req.mounts.to_vec(),
            ssh_public_key: ssh_pub,
            install_guest_agent: true,
            ..vz::CidataOptions::default()
        };
        vz::build_cidata_iso_with_options(req.name, &template, &opts, &vm_dir.join("seed.iso"))?;
        let spec = vz::NativeVmSpec {
            name: req.name,
            template: &template,
            cpus: req.cpus,
            ram_gib: req.ram_gib,
            disk_gib: req.disk_gib,
            rosetta: req.rosetta,
            nested: req.nested,
            gui: req.gui,
            network: req.network,
            dns: req.dns,
            mounts: req.mounts,
        };
        let _ = fs::write(vm_dir.join("mac-address"), format!("{mac}\n"));
        vz::write_vz_config(&vm_dir, &spec, &mac)
    }

    fn clone_vm(&self, ctx: &BackendContext, src: &str, dst: &str) -> Result<(), String> {
        vz::snapshot_native_vm(&ctx.vz_root, src, dst)
    }

    fn reset(&self, ctx: &BackendContext, name: &str) -> Result<(), String> {
        let vm_dir = self.vm_dir(ctx, name);
        if !self.exists(ctx, name) {
            return Err("Cannot verify the native VZ machine.".into());
        }
        if self.status(ctx, name) == Some("Running") {
            return Err("Stop the machine before factory resetting it.".into());
        }
        let existing = fs::read_to_string(vm_dir.join("config.json")).map_err(|e| e.to_string())?;
        let disk_gib = read_json_u64(&existing, "diskGiB").unwrap_or(16);
        for file in ["disk.raw", "efi-vars.fd", "state.vzm"] {
            let p = vm_dir.join(file);
            if p.exists() && !p.is_symlink() {
                fs::remove_file(&p).map_err(|e| e.to_string())?;
            }
        }
        vz::ensure_sparse_raw_disk(&vm_dir.join("disk.raw"), disk_gib)
    }

    fn delete(&self, ctx: &BackendContext, name: &str) -> Result<(), String> {
        let vm_dir = self.vm_dir(ctx, name);
        if vm_dir.is_symlink() || !vm_dir.join("config.json").is_file() {
            return Err("Cannot verify the native VZ machine. Nothing was deleted.".into());
        }
        if self.status(ctx, name) == Some("Running") {
            return Err("The machine must be stopped before it can be deleted. Refresh its status and try again.".into());
        }
        fs::remove_dir_all(&vm_dir).map_err(|e| format!("Could not remove native VZ machine: {e}"))
    }

    fn status(&self, ctx: &BackendContext, name: &str) -> Option<&'static str> {
        let vm_dir = self.vm_dir(ctx, name);
        if vm_dir.is_symlink() || !vm_dir.join("config.json").is_file() {
            return None;
        }
        match read_vz_pid(&vm_dir) {
            Some(pid) if fastpath::pid_alive(pid) => Some("Running"),
            _ => Some("Stopped"),
        }
    }

    fn wait_ready(
        &self,
        ctx: &BackendContext,
        name: &str,
        timeout: Duration,
    ) -> Result<(), String> {
        let vm_dir = self.vm_dir(ctx, name);
        let agent_sock = vm_dir.join("agent.sock");
        let console_sock = vm_dir.join("console.sock");
        let probe = vec!["true".to_string()];
        let deadline = Instant::now() + timeout;
        while Instant::now() < deadline {
            if matches!(read_vz_pid(&vm_dir), Some(pid) if fastpath::pid_alive(pid)) {
                if guest_client::ping(&agent_sock, Duration::from_secs(1)).is_ok() {
                    return Ok(());
                }
                if let Some(mut ssh_cmd) =
                    guest_client::direct_vz_ssh_command(&vm_dir, name, &probe, false)
                {
                    if ssh_cmd.output().is_ok_and(|o| o.status.success()) {
                        return Ok(());
                    }
                }
                if console_sock.exists() && !vm_dir.join("runtime").join("msl-guest").is_file() {
                    return Ok(());
                }
            }
            thread::sleep(Duration::from_millis(150));
        }
        Err("Timed out waiting for native VZ guest readiness.".into())
    }

    fn stats(&self, ctx: &BackendContext, name: &str) -> Option<(i32, u64, u64, i32)> {
        fastpath::vm_stats(&self.vm_dir(ctx, name))
    }

    fn exec(
        &self,
        ctx: &BackendContext,
        name: &str,
        args: &[String],
    ) -> Result<ExitStatus, String> {
        use std::os::unix::process::ExitStatusExt;
        let vm_dir = self.vm_dir(ctx, name);
        let agent_sock = vm_dir.join("agent.sock");
        // Primary path: static musl `msl-guest` over vsock (zero SSH overhead).
        if let Ok(code) = guest_client::exec(&agent_sock, args) {
            return Ok(ExitStatus::from_raw((code & 0xff) << 8));
        }
        // Automatic fallback: OpenSSH over NAT/vsock via per-machine Ed25519 key.
        if let Some(mut ssh_cmd) = guest_client::direct_vz_ssh_command(&vm_dir, name, args, false) {
            return ssh_cmd.status().map_err(|e| e.to_string());
        }
        Err("Neither msl-guest nor SSH fallback is ready for this native VZ machine.".into())
    }

    fn shell(
        &self,
        ctx: &BackendContext,
        name: &str,
        args: &[String],
        force_tty: bool,
    ) -> Result<(), String> {
        let vm_dir = self.vm_dir(ctx, name);
        let agent_sock = vm_dir.join("agent.sock");
        // Primary path: native PTY over vsock (`msl-guest`).
        if let Ok(code) = guest_client::pty_shell(&agent_sock, args) {
            if code == 0 {
                return Ok(());
            }
            return Err(format!("Shell exited with status {code}."));
        }
        // Automatic fallback: OpenSSH over NAT/vsock.
        if let Some(mut ssh_cmd) =
            guest_client::direct_vz_ssh_command(&vm_dir, name, args, force_tty && !args.is_empty())
        {
            if force_tty {
                return crate::terminal(ssh_cmd);
            }
            return Err(ssh_cmd.exec().to_string());
        }
        // Final fallback: direct serial VirtioConsole (`hvc0`).
        vz::attach_console(&vm_dir.join("console.sock"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_backend_from_14_and_15_field_specs() {
        let spec14 = "ubuntu-24.04\t2\t2\t24\t0\t0\tnone\tdefault\t0\tauto\t0\t0\txfce\tinternet";
        assert_eq!(BackendKind::from_spec(spec14), BackendKind::Lima);

        let spec15_lima = format!("{spec14}\tlima");
        assert_eq!(BackendKind::from_spec(&spec15_lima), BackendKind::Lima);

        let spec15_vz = format!("{spec14}\tvz\n");
        assert_eq!(BackendKind::from_spec(&spec15_vz), BackendKind::Vz);

        let legacy = "ubuntu-24.04\t2\t2\t24";
        assert_eq!(BackendKind::from_spec(legacy), BackendKind::Lima);
        assert_eq!(BackendKind::parse("vz"), Some(BackendKind::Vz));
        assert_eq!(BackendKind::parse("lima"), Some(BackendKind::Lima));
        assert_eq!(BackendKind::parse("unknown"), None);
    }

    #[test]
    fn context_routes_by_spec_file() {
        let root = std::env::temp_dir().join(format!("macsl-backend-route-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&root).unwrap();

        let lima_spec = "debian-13\t2\t2\t16\t0\t0\tnone\tdefault\t0\tauto\t0\t0\txfce\tinternet\n";
        let vz_spec =
            "debian-13\t2\t2\t16\t0\t0\tnone\tdefault\t0\tauto\t0\t0\txfce\tinternet\tvz\n";
        fs::write(root.join("lima-vm.spec"), lima_spec).unwrap();
        fs::write(root.join("vz-vm.spec"), vz_spec).unwrap();

        let ctx = BackendContext::new(
            &root,
            &root.join("vms"),
            Path::new("/bin/echo"),
            Path::new("/bin/echo"),
        );
        assert_eq!(ctx.for_machine("lima-vm").kind(), BackendKind::Lima);
        assert_eq!(ctx.for_machine("vz-vm").kind(), BackendKind::Vz);
        assert_eq!(ctx.for_machine("missing").kind(), BackendKind::Lima);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn vz_backend_lifecycle_disk_ops_roundtrip() {
        let root = std::env::temp_dir().join(format!("macsl-vz-backend-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&root).unwrap();

        let ctx = BackendContext::new(
            &root,
            &root.join("vms"),
            Path::new("/bin/echo"),
            Path::new("/bin/echo"),
        );
        let backend = ctx.backend(BackendKind::Vz);

        let create_req = CreateRequest {
            name: "nlab",
            template: "debian-13",
            cpus: 2,
            ram_gib: 2,
            disk_gib: 16,
            rosetta: false,
            nested: false,
            gui: false,
            network: "internet",
            dns: "auto",
            mounts: &[],
            lima_args: &[],
            vz_extras: vz::VzCreateExtras::default(),
        };
        backend.create(&ctx, &create_req).unwrap();
        assert!(backend.exists(&ctx, "nlab"));
        assert_eq!(backend.status(&ctx, "nlab"), Some("Stopped"));
        let orig_cfg =
            fs::read_to_string(backend.vm_dir(&ctx, "nlab").join("config.json")).unwrap();
        let orig_mac = vz::parse_config_field_str(&orig_cfg, "macAddress").unwrap();

        // Reject disk shrinking
        let shrink_req = EditRequest {
            name: "nlab",
            cpus: 2,
            ram_gib: 2,
            disk_gib: 8,
            rosetta: false,
            nested: false,
            gui: false,
            network: "internet",
            dns: "auto",
            mounts: &[],
            lima_args: &[],
        };
        assert!(backend.edit(&ctx, &shrink_req).is_err());

        // Grow disk and update config (including RO mount, DNS, and private mode)
        let shared = root.join("proj");
        fs::create_dir_all(&shared).unwrap();
        let mounts = [vz::VzMount {
            tag: "project".into(),
            host_path: shared.to_string_lossy().into_owned(),
            guest_path: "/mnt/project".into(),
            read_only: true,
        }];
        let grow_req = EditRequest {
            name: "nlab",
            cpus: 4,
            ram_gib: 4,
            disk_gib: 24,
            rosetta: true,
            nested: true,
            gui: true,
            network: "private",
            dns: "1.1.1.1,8.8.8.8",
            mounts: &mounts,
            lima_args: &[],
        };
        backend.edit(&ctx, &grow_req).unwrap();
        let cfg = fs::read_to_string(backend.vm_dir(&ctx, "nlab").join("config.json")).unwrap();
        assert!(cfg.contains("\"cpus\": 4"));
        assert!(cfg.contains("\"diskGiB\": 24"));
        assert!(cfg.contains("\"gui\": true"));
        assert!(cfg.contains("\"network\": \"private\""));
        assert!(cfg.contains("\"1.1.1.1\""));
        assert!(cfg.contains("\"readOnly\": true"));
        assert_eq!(
            vz::parse_config_field_str(&cfg, "macAddress").as_deref(),
            Some(orig_mac.as_str())
        );

        // Clone gets a fresh distinct MAC address
        backend.clone_vm(&ctx, "nlab", "nlab-copy").unwrap();
        assert!(backend.exists(&ctx, "nlab-copy"));
        let copy_cfg =
            fs::read_to_string(backend.vm_dir(&ctx, "nlab-copy").join("config.json")).unwrap();
        assert_ne!(
            vz::parse_config_field_str(&copy_cfg, "macAddress").as_deref(),
            Some(orig_mac.as_str())
        );

        // Reset
        fs::write(backend.vm_dir(&ctx, "nlab").join("efi-vars.fd"), b"nvram").unwrap();
        backend.reset(&ctx, "nlab").unwrap();
        assert!(!backend.vm_dir(&ctx, "nlab").join("efi-vars.fd").exists());
        assert!(backend.vm_dir(&ctx, "nlab").join("disk.raw").is_file());

        // Exec placeholder returns clear Phase 4 error
        assert!(backend.exec(&ctx, "nlab", &[]).is_err());

        // Delete both
        backend.delete(&ctx, "nlab-copy").unwrap();
        backend.delete(&ctx, "nlab").unwrap();
        assert!(!backend.exists(&ctx, "nlab"));
        assert!(!backend.exists(&ctx, "nlab-copy"));

        let _ = fs::remove_dir_all(&root);
    }
}
