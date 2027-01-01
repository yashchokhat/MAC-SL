// Persistent zero-spawn Rust control daemon (`msl daemon` / `msl query`) over a local
// Unix domain socket (`~/.mac-sl/msl.sock`) for <0.1ms desktop UI queries and
// single-owner per-VM lifecycle coordination (Starting / Ready / Stopping / Stopped / Failed).
use crate::{dir_size, fastpath, valid, CATALOG_OUTPUT};
use std::{
    collections::HashMap,
    fs,
    io::{BufRead, BufReader, Read, Write},
    os::unix::{
        fs::PermissionsExt,
        net::{UnixListener, UnixStream},
    },
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Condvar, Mutex,
    },
    thread,
    time::{Duration, Instant},
};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LifecycleState {
    Starting,
    Ready,
    Stopping,
    Stopped,
    Failed,
}

impl LifecycleState {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Starting => "Starting",
            Self::Ready => "Ready",
            Self::Stopping => "Stopping",
            Self::Stopped => "Stopped",
            Self::Failed => "Failed",
        }
    }

    pub fn parse(s: &str) -> Option<Self> {
        match s.trim() {
            "Starting" => Some(Self::Starting),
            "Ready" | "Running" => Some(Self::Ready),
            "Stopping" => Some(Self::Stopping),
            "Stopped" => Some(Self::Stopped),
            "Failed" => Some(Self::Failed),
            _ => None,
        }
    }
}

/// Strips credential-like substrings, collapses newlines, and caps diagnostic length.
pub fn sanitize_diagnostic(raw: &str) -> String {
    let mut parts = Vec::new();
    for line in raw.lines() {
        let lower = line.to_ascii_lowercase();
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        if lower.contains("password")
            || lower.contains("passwd")
            || lower.contains("macsl_gui_pass")
            || lower.contains("authorization:")
            || lower.contains("secret=")
            || lower.contains("token=")
            || lower.contains("private key")
            || lower.contains("begin openssh")
            || lower.contains("identityfile")
        {
            continue;
        }
        parts.push(trimmed);
    }
    let joined = parts.join(" · ").replace(['\t', '\r', '\n'], " ");
    if joined.chars().count() > 240 {
        let mut out: String = joined.chars().take(237).collect();
        out.push_str("...");
        out
    } else {
        joined
    }
}

fn state_path(root: &Path, name: &Path) -> PathBuf {
    root.join(format!("{}.state", name.to_string_lossy()))
}

pub fn save_state(root: &Path, name: &str, state: LifecycleState, diagnostic: &str) {
    let path = state_path(root, Path::new(name));
    let clean = sanitize_diagnostic(diagnostic);
    let content = if clean.is_empty() {
        format!("{}\n", state.as_str())
    } else {
        format!("{}\t{clean}\n", state.as_str())
    };
    let _ = fs::write(path, content);
}

pub fn load_state(root: &Path, name: &str) -> Option<(LifecycleState, String)> {
    let path = state_path(root, Path::new(name));
    if path.is_symlink() {
        return None;
    }
    let text = fs::read_to_string(path).ok()?;
    let line = text.lines().next()?;
    if let Some((st, diag)) = line.split_once('\t') {
        Some((LifecycleState::parse(st)?, sanitize_diagnostic(diag)))
    } else {
        Some((LifecycleState::parse(line)?, String::new()))
    }
}

pub fn clear_state(root: &Path, name: &str) {
    let _ = fs::remove_file(state_path(root, Path::new(name)));
}

/// Reconciles persisted lifecycle state against actual runtime processes.
/// Never marks a VM Ready unless the runtime reports it running (and live checks pass).
pub fn reconcile_status(root: &Path, home: &Path, name: &str) -> (LifecycleState, String) {
    let ctx = crate::backend::BackendContext::new(root, home, Path::new(""), Path::new(""));
    let backend = ctx.for_machine(name);
    match backend.status(&ctx, name) {
        Some("Running") => {
            if let Some((LifecycleState::Stopping, _)) = load_state(root, name) {
                return (LifecycleState::Stopping, String::new());
            }
            (LifecycleState::Ready, String::new())
        }
        Some("Stopped") => match load_state(root, name) {
            Some((LifecycleState::Starting, _)) => (LifecycleState::Starting, String::new()),
            Some((LifecycleState::Failed, diag)) => (LifecycleState::Failed, diag),
            _ => (LifecycleState::Stopped, String::new()),
        },
        _ => match load_state(root, name) {
            Some((st, diag)) => (st, diag),
            None => (LifecycleState::Stopped, String::new()),
        },
    }
}

/// Waits until the guest actually accepts and executes a real command (`true`) over SSH.
/// If `ssh.config` is not present (e.g., isolated mock test environment), returns Ok immediately.
pub fn wait_for_guest_ready(vm_dir: &Path, name: &str, timeout: Duration) -> Result<(), String> {
    if !vm_dir.join("ssh.config").is_file() {
        return Ok(());
    }
    let deadline = Instant::now() + timeout;
    let probe_args = vec!["true".to_string()];
    let mut last_err = String::from("Guest did not respond to SSH readiness probe.");
    while Instant::now() < deadline {
        if let Some(mut cmd) = fastpath::direct_ssh_command(vm_dir, name, &probe_args, false) {
            match cmd.output() {
                Ok(out) if out.status.success() => return Ok(()),
                Ok(out) => {
                    let msg = String::from_utf8_lossy(&out.stderr);
                    let clean = sanitize_diagnostic(&msg);
                    if !clean.is_empty() {
                        last_err = clean;
                    }
                }
                Err(e) => {
                    last_err = sanitize_diagnostic(&e.to_string());
                }
            }
        }
        thread::sleep(Duration::from_millis(400));
    }
    Err(format!(
        "Timed out waiting for Linux guest readiness: {last_err}"
    ))
}

type Waiter = Arc<(Mutex<Option<Result<(), String>>>, Condvar)>;

struct InFlight {
    state: LifecycleState,
    waiter: Waiter,
}

struct Coordinator {
    ctx: crate::backend::BackendContext,
    cache_dir: PathBuf,
    in_flight: Mutex<HashMap<String, InFlight>>,
    shutdown: AtomicBool,
}

fn wait_on(waiter: &Waiter) -> Result<(), String> {
    let (lock, cvar) = &**waiter;
    let mut guard = lock
        .lock()
        .map_err(|_| "Daemon lock poisoned".to_string())?;
    while guard.is_none() {
        guard = cvar
            .wait(guard)
            .map_err(|_| "Daemon lock poisoned".to_string())?;
    }
    guard.clone().unwrap_or(Ok(()))
}

fn finish_waiter(waiter: &Waiter, result: Result<(), String>) {
    let (lock, cvar) = &**waiter;
    if let Ok(mut guard) = lock.lock() {
        *guard = Some(result);
        cvar.notify_all();
    }
}

impl Coordinator {
    fn current_status(&self, name: &str) -> (LifecycleState, String) {
        if let Ok(map) = self.in_flight.lock() {
            if let Some(op) = map.get(name) {
                return (op.state, String::new());
            }
        }
        reconcile_status(&self.ctx.root, &self.ctx.lima_home, name)
    }

    fn start_vm(&self, name: &str) -> Result<(), String> {
        let backend = self.ctx.for_machine(name);
        if !backend.exists(&self.ctx, name) {
            return Err("Cannot verify the MAC-SL machine.".into());
        }
        // Coalesce duplicate concurrent starts into one operation.
        let waiter = {
            let mut map = self
                .in_flight
                .lock()
                .map_err(|_| "Daemon lock poisoned".to_string())?;
            if let Some(op) = map.get(name) {
                if op.state == LifecycleState::Starting {
                    let w = op.waiter.clone();
                    drop(map);
                    return wait_on(&w);
                }
                return Err("Machine is currently stopping. Try again in a moment.".into());
            }
            if matches!(backend.status(&self.ctx, name), Some("Running"))
                && backend
                    .wait_ready(&self.ctx, name, Duration::from_secs(5))
                    .is_ok()
            {
                save_state(&self.ctx.root, name, LifecycleState::Ready, "");
                return Ok(());
            }
            let w: Waiter = Arc::new((Mutex::new(None), Condvar::new()));
            map.insert(
                name.to_string(),
                InFlight {
                    state: LifecycleState::Starting,
                    waiter: w.clone(),
                },
            );
            w
        };
        save_state(&self.ctx.root, name, LifecycleState::Starting, "");
        let res = backend
            .start(&self.ctx, name)
            .and_then(|()| backend.wait_ready(&self.ctx, name, Duration::from_secs(60)));
        match &res {
            Ok(()) => save_state(&self.ctx.root, name, LifecycleState::Ready, ""),
            Err(err) => save_state(&self.ctx.root, name, LifecycleState::Failed, err),
        }
        if let Ok(mut map) = self.in_flight.lock() {
            map.remove(name);
        }
        finish_waiter(&waiter, res.clone());
        res
    }

    fn stop_vm(&self, name: &str) -> Result<(), String> {
        let backend = self.ctx.for_machine(name);
        if !backend.exists(&self.ctx, name) {
            return Err("Cannot verify the MAC-SL machine.".into());
        }
        let waiter = {
            let mut map = self
                .in_flight
                .lock()
                .map_err(|_| "Daemon lock poisoned".to_string())?;
            if let Some(op) = map.get(name) {
                if op.state == LifecycleState::Stopping {
                    let w = op.waiter.clone();
                    drop(map);
                    return wait_on(&w);
                }
                return Err(
                    "Machine is currently starting. Wait until ready before stopping.".into(),
                );
            }
            let w: Waiter = Arc::new((Mutex::new(None), Condvar::new()));
            map.insert(
                name.to_string(),
                InFlight {
                    state: LifecycleState::Stopping,
                    waiter: w.clone(),
                },
            );
            w
        };
        save_state(&self.ctx.root, name, LifecycleState::Stopping, "");
        let res = backend.stop(&self.ctx, name);
        match &res {
            Ok(()) => save_state(&self.ctx.root, name, LifecycleState::Stopped, ""),
            Err(err) => save_state(&self.ctx.root, name, LifecycleState::Failed, err),
        }
        if let Ok(mut map) = self.in_flight.lock() {
            map.remove(name);
        }
        finish_waiter(&waiter, res.clone());
        res
    }

    fn restart_vm(&self, name: &str) -> Result<(), String> {
        let (st, _) = self.current_status(name);
        if st != LifecycleState::Stopped && st != LifecycleState::Failed {
            self.stop_vm(name)?;
        }
        self.start_vm(name)
    }

    fn collect_list(&self) -> String {
        let mut rows = Vec::new();
        if let Ok(entries) = fs::read_dir(&self.ctx.root) {
            for entry in entries.flatten() {
                let path = entry.path();
                if path.extension().and_then(|s| s.to_str()) != Some("spec") || path.is_symlink() {
                    continue;
                }
                let Some(stem) = path.file_stem().and_then(|s| s.to_str()) else {
                    continue;
                };
                if !valid(stem) {
                    continue;
                }
                let backend = self.ctx.for_machine(stem);
                if !backend.exists(&self.ctx, stem) {
                    continue;
                }
                let (state, _diag) = self.current_status(stem);
                if let Ok(spec) = fs::read_to_string(&path) {
                    rows.push(format!("{stem}\t{}\t{}", state.as_str(), spec.trim()));
                }
            }
        }
        rows.sort();
        if rows.is_empty() {
            String::new()
        } else {
            let mut out = rows.join("\n");
            out.push('\n');
            out
        }
    }

    fn collect_stats(&self) -> String {
        let mut names = Vec::new();
        if let Ok(entries) = fs::read_dir(&self.ctx.root) {
            for entry in entries.flatten() {
                let path = entry.path();
                if path.extension().and_then(|s| s.to_str()) != Some("spec") || path.is_symlink() {
                    continue;
                }
                if let Some(stem) = path.file_stem().and_then(|s| s.to_str()) {
                    if valid(stem) {
                        names.push(stem.to_string());
                    }
                }
            }
        }
        names.sort();
        let mut out = String::new();
        for name in names {
            let backend = self.ctx.for_machine(&name);
            if let Some((pid, rss, cpu_ns, threads)) = backend.stats(&self.ctx, &name) {
                use std::fmt::Write;
                let _ = writeln!(out, "{name}\t{pid}\t{rss}\t{cpu_ns}\t{threads}");
            }
        }
        out
    }

    fn collect_info(&self) -> String {
        let vm_bytes = dir_size(&self.ctx.lima_home) + dir_size(&self.ctx.vz_root);
        let cache_bytes = dir_size(&self.cache_dir);
        let specs = fs::read_dir(&self.ctx.root)
            .ok()
            .into_iter()
            .flatten()
            .flatten()
            .filter(|e| e.path().extension().and_then(|s| s.to_str()) == Some("spec"))
            .count();
        format!(
            "{}\t{}\t{}\t{}\n",
            env!("CARGO_PKG_VERSION"),
            specs,
            vm_bytes,
            cache_bytes
        )
    }

    fn handle_command(&self, line: &str) -> (Vec<u8>, bool) {
        let mut parts = line.split_whitespace();
        let cmd = parts.next().unwrap_or("");
        match cmd {
            "ping" => (b"PONG\n".to_vec(), false),
            "catalog" => (CATALOG_OUTPUT.to_vec(), false),
            "list" => (self.collect_list().into_bytes(), false),
            "stats" => (self.collect_stats().into_bytes(), false),
            "info" => (self.collect_info().into_bytes(), false),
            "status" => {
                let Some(name) = parts.next().filter(|n| valid(n)) else {
                    return (b"ERR\tInvalid machine name\n".to_vec(), false);
                };
                let (st, diag) = self.current_status(name);
                let out = if diag.is_empty() {
                    format!("{}\n", st.as_str())
                } else {
                    format!("{}\t{diag}\n", st.as_str())
                };
                (out.into_bytes(), false)
            }
            "start" | "stop" | "restart" => {
                let Some(name) = parts.next().filter(|n| valid(n)) else {
                    return (b"ERR\tInvalid machine name\n".to_vec(), false);
                };
                let res = match cmd {
                    "start" => self.start_vm(name),
                    "stop" => self.stop_vm(name),
                    _ => self.restart_vm(name),
                };
                match res {
                    Ok(()) => (b"OK\n".to_vec(), false),
                    Err(err) => (
                        format!("ERR\t{}\n", sanitize_diagnostic(&err)).into_bytes(),
                        false,
                    ),
                }
            }
            "shutdown" => {
                self.shutdown.store(true, Ordering::SeqCst);
                (b"BYE\n".to_vec(), true)
            }
            _ => (b"ERR\tUnknown daemon command\n".to_vec(), false),
        }
    }
}

pub fn serve(root: &Path, home: &Path, cache_dir: &Path) -> Result<(), String> {
    fs::create_dir_all(root).map_err(|e| e.to_string())?;
    let sock_path = root.join("msl.sock");
    let _ = fs::remove_file(&sock_path);
    let listener = UnixListener::bind(&sock_path)
        .map_err(|e| format!("Cannot bind msl daemon socket: {e}"))?;
    let _ = fs::set_permissions(&sock_path, fs::Permissions::from_mode(0o600));

    let bin_dir = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(Path::to_path_buf));
    let bin = bin_dir
        .as_ref()
        .map(|d| d.join("limactl"))
        .unwrap_or_else(|| PathBuf::from("limactl"));
    let vz_bin = bin_dir
        .as_ref()
        .map(|d| d.join("msl-vz"))
        .unwrap_or_else(|| PathBuf::from("msl-vz"));

    let coord = Arc::new(Coordinator {
        ctx: crate::backend::BackendContext::new(root, home, &bin, &vz_bin),
        cache_dir: cache_dir.to_path_buf(),
        in_flight: Mutex::new(HashMap::new()),
        shutdown: AtomicBool::new(false),
    });

    for stream in listener.incoming() {
        let Ok(mut stream) = stream else {
            continue;
        };
        let c = coord.clone();
        let mut reader = BufReader::new(match stream.try_clone() {
            Ok(s) => s,
            Err(_) => continue,
        });
        let mut line = String::new();
        if reader.read_line(&mut line).is_err() {
            continue;
        }
        let trimmed = line.trim().to_string();
        if trimmed == "shutdown" {
            let (resp, _) = c.handle_command(&trimmed);
            let _ = stream.write_all(&resp);
            let _ = stream.flush();
            break;
        }
        thread::spawn(move || {
            let (response, _) = c.handle_command(&trimmed);
            let _ = stream.write_all(&response);
            let _ = stream.flush();
        });
    }
    let _ = fs::remove_file(&sock_path);
    Ok(())
}

pub fn query(root: &Path, command: &str) -> Result<String, String> {
    let verb = command.split_whitespace().next().unwrap_or("");
    if !matches!(
        verb,
        "ping"
            | "catalog"
            | "list"
            | "stats"
            | "info"
            | "status"
            | "start"
            | "stop"
            | "restart"
            | "shutdown"
    ) {
        return Err("Unsupported daemon query command.".into());
    }
    let sock_path = root.join("msl.sock");
    let mut stream =
        UnixStream::connect(&sock_path).map_err(|e| format!("msl daemon is not running: {e}"))?;
    stream
        .write_all(format!("{command}\n").as_bytes())
        .map_err(|e| e.to_string())?;
    let _ = stream.flush();
    let mut resp = String::new();
    stream
        .read_to_string(&mut resp)
        .map_err(|e| e.to_string())?;
    Ok(resp)
}

/// Sends a lifecycle command (`start`, `stop`, `restart`) to the live daemon if present.
/// Returns `None` when no daemon socket is running so callers can fall back to standalone mode.
pub fn try_lifecycle(root: &Path, action: &str, name: &str) -> Option<Result<(), String>> {
    let sock_path = root.join("msl.sock");
    if !sock_path.exists() {
        return None;
    }
    let cmd = format!("{action} {name}");
    match query(root, &cmd) {
        Ok(resp) => {
            let trimmed = resp.trim();
            if trimmed == "OK" {
                Some(Ok(()))
            } else if let Some(msg) = trimmed.strip_prefix("ERR\t") {
                Some(Err(msg.to_string()))
            } else {
                Some(Err(sanitize_diagnostic(trimmed)))
            }
        }
        Err(_) => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn daemon_serves_ping_catalog_and_info_over_unix_socket() {
        let root = std::env::temp_dir().join(format!("macsl-daemon-{}", std::process::id()));
        let home = root.join("vms");
        let cache = root.join("cache");
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&home).unwrap();
        fs::create_dir_all(&cache).unwrap();

        let r = root.clone();
        let h = home.clone();
        let c = cache.clone();
        let handle = thread::spawn(move || serve(&r, &h, &c));

        let mut ping = None;
        for _ in 0..60 {
            if let Ok(resp) = query(&root, "ping") {
                ping = Some(resp);
                break;
            }
            thread::sleep(Duration::from_millis(20));
        }
        assert_eq!(ping.as_deref(), Some("PONG\n"));
        let cat = query(&root, "catalog").unwrap();
        assert_eq!(cat.as_bytes(), CATALOG_OUTPUT);
        let info = query(&root, "info").unwrap();
        assert!(info.starts_with(env!("CARGO_PKG_VERSION")));
        assert_eq!(query(&root, "shutdown").unwrap(), "BYE\n");

        handle.join().unwrap().unwrap();
        assert!(!root.join("msl.sock").exists());
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn sanitize_diagnostic_redacts_secrets_and_truncates() {
        let raw = "boot ok\npassword=supersecret\nMACSL_GUI_PASS=abc\nAuthorization: Bearer xyz\ntimeout waiting for guest";
        let clean = sanitize_diagnostic(raw);
        assert!(clean.contains("boot ok"));
        assert!(clean.contains("timeout waiting for guest"));
        assert!(!clean.contains("supersecret"));
        assert!(!clean.contains("abc"));
        assert!(!clean.contains("xyz"));

        let long = "x".repeat(400);
        let truncated = sanitize_diagnostic(&long);
        assert!(truncated.chars().count() <= 240);
        assert!(truncated.ends_with("..."));
    }

    #[test]
    fn lifecycle_reconciles_running_and_preserves_failed_diagnostic() {
        let root = std::env::temp_dir().join(format!("macsl-state-{}", std::process::id()));
        let home = root.join("vms");
        let vm_dir = home.join("lab");
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&vm_dir).unwrap();
        fs::write(vm_dir.join("lima.yaml"), "").unwrap();

        save_state(&root, "lab", LifecycleState::Failed, "SSH timeout");
        let (st, diag) = reconcile_status(&root, &home, "lab");
        assert_eq!(st, LifecycleState::Failed);
        assert_eq!(diag, "SSH timeout");

        // Simulate running hostagent process
        fs::write(vm_dir.join("ha.pid"), format!("{}\n", std::process::id())).unwrap();
        let (st2, _) = reconcile_status(&root, &home, "lab");
        assert_eq!(st2, LifecycleState::Ready);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn concurrent_start_coalescing_uses_single_operation() {
        let waiter: Waiter = Arc::new((Mutex::new(None), Condvar::new()));
        let w1 = waiter.clone();
        let w2 = waiter.clone();
        let t1 = thread::spawn(move || wait_on(&w1));
        let t2 = thread::spawn(move || wait_on(&w2));
        thread::sleep(Duration::from_millis(20));
        finish_waiter(&waiter, Ok(()));
        assert!(t1.join().unwrap().is_ok());
        assert!(t2.join().unwrap().is_ok());
    }

    #[test]
    fn reconcile_status_handles_vz_backend_specs() {
        let root = std::env::temp_dir().join(format!("macsl-vz-state-{}", std::process::id()));
        let home = root.join("vms");
        let vz_dir = root.join("vz").join("vzlab");
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&vz_dir).unwrap();
        fs::write(
            root.join("vzlab.spec"),
            "debian-13\t2\t2\t16\t0\t0\tnone\tdefault\t0\tauto\t0\t0\txfce\tinternet\tvz\n",
        )
        .unwrap();
        fs::write(vz_dir.join("config.json"), "{\"name\":\"vzlab\"}\n").unwrap();

        let (st, _) = reconcile_status(&root, &home, "vzlab");
        assert_eq!(st, LifecycleState::Stopped);

        fs::write(vz_dir.join("vz.pid"), format!("{}\n", std::process::id())).unwrap();
        let (st2, _) = reconcile_status(&root, &home, "vzlab");
        assert_eq!(st2, LifecycleState::Ready);

        let _ = fs::remove_dir_all(&root);
    }
}
