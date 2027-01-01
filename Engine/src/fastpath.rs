// Native Rust fast-paths (status, direct OpenSSH shell, XNU kernel telemetry)
// and parallel HTTP range image pre-fetcher with SHA-256 verification.
use crate::sha256;
use std::{
    fs::{self, OpenOptions},
    io::{self, Read, Write},
    os::unix::fs::{DirBuilderExt, FileExt},
    path::Path,
    process::{Command, Stdio},
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        Arc,
    },
    thread,
    time::{Duration, Instant},
};

#[cfg(target_os = "macos")]
extern "C" {
    fn kill(pid: i32, sig: i32) -> i32;
    fn proc_pidinfo(
        pid: i32,
        flavor: i32,
        arg: u64,
        buffer: *mut std::ffi::c_void,
        buffersize: i32,
    ) -> i32;
}

// macOS <sys/proc_info.h> struct proc_taskinfo (flavor = PROC_PIDTASKINFO = 4)
#[cfg(target_os = "macos")]
#[repr(C)]
#[derive(Default)]
struct ProcTaskInfo {
    pti_virtual_size: u64,
    pti_resident_size: u64,
    pti_total_user: u64,
    pti_total_system: u64,
    pti_threads_user: u64,
    pti_threads_system: u64,
    pti_policy: i32,
    pti_faults: i32,
    pti_pageins: i32,
    pti_cow_faults: i32,
    pti_messages_sent: i32,
    pti_messages_received: i32,
    pti_syscalls_mach: i32,
    pti_syscalls_unix: i32,
    pti_csw: i32,
    pti_threadnum: i32,
    pti_numrunning: i32,
    pti_priority: i32,
}

#[cfg(target_os = "macos")]
pub fn pid_alive(pid: i32) -> bool {
    if pid <= 0 {
        return false;
    }
    let rc = unsafe { kill(pid, 0) };
    if rc == 0 {
        return true;
    }
    // EPERM (1) means the process exists, just owned by another user.
    io::Error::last_os_error().raw_os_error() == Some(1)
}

#[cfg(not(target_os = "macos"))]
pub fn pid_alive(_pid: i32) -> bool {
    false
}

fn read_pid(path: &Path) -> Option<i32> {
    if path.is_symlink() {
        return None;
    }
    fs::read_to_string(path).ok()?.trim().parse::<i32>().ok()
}

/// Fast native status check in <0.1ms without spawning Go `limactl`.
/// Returns `None` when the VM directory has no Lima runtime artifacts yet (e.g. mock harness),
/// signaling the caller to fall back cleanly to `limactl list`.
pub fn fast_vm_status(vm_dir: &Path) -> Option<&'static str> {
    if !vm_dir.join("lima.yaml").is_file() {
        return None;
    }
    let ha_pid = vm_dir.join("ha.pid");
    if let Some(pid) = read_pid(&ha_pid) {
        return Some(if pid_alive(pid) { "Running" } else { "Stopped" });
    }
    let vz_pid = vm_dir.join("vz.pid");
    if let Some(pid) = read_pid(&vz_pid) {
        return Some(if pid_alive(pid) { "Running" } else { "Stopped" });
    }
    // A real Lima VM that has booted before keeps ssh.config after clean stop (and removes ha.pid).
    if vm_dir.join("ssh.config").is_file() {
        return Some("Stopped");
    }
    None
}

fn shell_quote(arg: &str) -> String {
    format!("'{}'", arg.replace('\'', "'\\''"))
}

/// Direct OpenSSH shell fast-path (~40ms vs ~350ms through Go `limactl shell`).
pub fn direct_ssh_command(
    vm_dir: &Path,
    name: &str,
    extra_args: &[String],
    force_tty: bool,
) -> Option<Command> {
    let ssh_cfg = vm_dir.join("ssh.config");
    if !ssh_cfg.is_file() || ssh_cfg.is_symlink() {
        return None;
    }
    let ha_pid = read_pid(&vm_dir.join("ha.pid"))?;
    if !pid_alive(ha_pid) {
        return None;
    }
    let mut ssh = Command::new("/usr/bin/ssh");
    if force_tty {
        ssh.arg("-t");
    }
    ssh.args(["-F"])
        .arg(&ssh_cfg)
        .args(["-o", "LogLevel=ERROR", "--", &format!("lima-{name}")])
        .args(extra_args.iter().map(|s| shell_quote(s)));
    Some(ssh)
}

/// Live XNU kernel telemetry (RSS bytes, total CPU ns, thread count) for a running VM.
#[cfg(target_os = "macos")]
pub fn vm_stats(vm_dir: &Path) -> Option<(i32, u64, u64, i32)> {
    let pid = read_pid(&vm_dir.join("vz.pid"))
        .filter(|p| pid_alive(*p))
        .or_else(|| read_pid(&vm_dir.join("ha.pid")).filter(|p| pid_alive(*p)))?;
    let mut info = ProcTaskInfo::default();
    let expected = std::mem::size_of::<ProcTaskInfo>() as i32;
    let ret = unsafe {
        proc_pidinfo(
            pid,
            4, // PROC_PIDTASKINFO
            0,
            (&mut info as *mut ProcTaskInfo).cast(),
            expected,
        )
    };
    if ret != expected {
        return None;
    }
    let cpu_ns = info.pti_total_user.saturating_add(info.pti_total_system);
    Some((pid, info.pti_resident_size, cpu_ns, info.pti_threadnum))
}

#[cfg(not(target_os = "macos"))]
pub fn vm_stats(_vm_dir: &Path) -> Option<(i32, u64, u64, i32)> {
    None
}

fn unquote_yaml(raw: &str) -> String {
    let s = raw.trim();
    if s.len() >= 2
        && ((s.starts_with('"') && s.ends_with('"')) || (s.starts_with('\'') && s.ends_with('\'')))
    {
        s[1..s.len() - 1].to_string()
    } else {
        s.to_string()
    }
}

/// Extract the first `aarch64` HTTPS image `(url, optional_sha256_hex)` from a Lima YAML file.
pub fn parse_aarch64_image(yaml: &str) -> Option<(String, Option<String>)> {
    let mut cur_loc: Option<String> = None;
    let mut cur_arch: Option<String> = None;
    let mut cur_digest: Option<String> = None;

    let flush = |loc: &Option<String>, arch: &Option<String>, dig: &Option<String>| {
        if arch.as_deref() == Some("aarch64") {
            if let Some(u) = loc.as_ref().filter(|u| u.starts_with("https://")) {
                let hex = dig
                    .as_deref()
                    .and_then(|d| d.strip_prefix("sha256:"))
                    .filter(|h| h.len() == 64 && h.bytes().all(|b| b.is_ascii_hexdigit()))
                    .map(|h| h.to_ascii_lowercase());
                return Some((u.clone(), hex));
            }
        }
        None
    };

    for raw_line in yaml.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if let Some(rest) = line.strip_prefix("- location:") {
            if let Some(found) = flush(&cur_loc, &cur_arch, &cur_digest) {
                return Some(found);
            }
            cur_loc = Some(unquote_yaml(rest));
            cur_arch = None;
            cur_digest = None;
        } else if let Some(rest) = line.strip_prefix("location:") {
            if cur_loc.is_some() {
                if let Some(found) = flush(&cur_loc, &cur_arch, &cur_digest) {
                    return Some(found);
                }
            }
            cur_loc = Some(unquote_yaml(rest));
            cur_arch = None;
            cur_digest = None;
        } else if let Some(rest) = line.strip_prefix("arch:") {
            cur_arch = Some(unquote_yaml(rest));
        } else if let Some(rest) = line.strip_prefix("digest:") {
            cur_digest = Some(unquote_yaml(rest));
        }
    }
    flush(&cur_loc, &cur_arch, &cur_digest)
}

fn probe_http(url: &str) -> Option<(u64, bool)> {
    let out = Command::new("/usr/bin/curl")
        .args([
            "-fsSLI",
            "--max-time",
            "12",
            "-H",
            "Accept-Encoding: identity",
            "--",
            url,
        ])
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&out.stdout);
    let mut total = 0u64;
    let mut accepts_ranges = false;
    // Use the LAST response headers (after any 301/302 redirects).
    for line in text.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        if trimmed.to_ascii_lowercase().starts_with("http/") {
            total = 0;
            accepts_ranges = false;
            continue;
        }
        if let Some((k, v)) = trimmed.split_once(':') {
            let key = k.trim().to_ascii_lowercase();
            let val = v.trim();
            if key == "content-length" {
                if let Ok(n) = val.parse::<u64>() {
                    total = n;
                }
            } else if key == "accept-ranges" && val.to_ascii_lowercase().contains("bytes") {
                accepts_ranges = true;
            }
        }
    }
    Some((total, accepts_ranges))
}

fn download_parallel(url: &str, part_path: &Path, total: u64) -> Result<(), String> {
    let file = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(true)
        .open(part_path)
        .map_err(|e| format!("Cannot create download buffer: {e}"))?;
    file.set_len(total)
        .map_err(|e| format!("Cannot allocate {total} bytes: {e}"))?;
    let shared_file = Arc::new(file);
    let downloaded = Arc::new(AtomicU64::new(0));
    let done_flag = Arc::new(AtomicBool::new(false));
    let failed = Arc::new(AtomicBool::new(false));

    let chunks: u64 = 4;
    let chunk_size = total / chunks;

    let dl_mon = Arc::clone(&downloaded);
    let flag_mon = Arc::clone(&done_flag);
    let url_owned = url.to_string();
    let monitor = thread::spawn(move || {
        let mut last_bytes = 0u64;
        let mut last_time = Instant::now();
        let mut ema_rate = 0.0f64;
        while !flag_mon.load(Ordering::Relaxed) {
            thread::sleep(Duration::from_millis(250));
            let cur = dl_mon.load(Ordering::Relaxed);
            let now = Instant::now();
            let dt = now.duration_since(last_time).as_secs_f64();
            if dt > 0.05 && cur >= last_bytes {
                let inst = (cur - last_bytes) as f64 / dt;
                ema_rate = if ema_rate == 0.0 {
                    inst
                } else {
                    0.35 * inst + 0.65 * ema_rate
                };
                last_bytes = cur;
                last_time = now;
            }
            println!(
                "PROGRESS\t{}\t{}\t{}\t{}",
                cur, total, ema_rate as u64, url_owned
            );
            let _ = io::stdout().flush();
        }
    });

    let mut worker_err: Option<String> = None;
    thread::scope(|s| {
        let mut handles = Vec::with_capacity(chunks as usize);
        for i in 0..chunks {
            let start = i * chunk_size;
            let end = if i == chunks - 1 {
                total - 1
            } else {
                (i + 1) * chunk_size - 1
            };
            let f = Arc::clone(&shared_file);
            let dl = Arc::clone(&downloaded);
            let fail = Arc::clone(&failed);
            handles.push(s.spawn(move || -> Result<(), String> {
                let range = format!("{start}-{end}");
                let mut child = Command::new("/usr/bin/curl")
                    .args([
                        "-fsSL",
                        "--retry",
                        "2",
                        "--connect-timeout",
                        "15",
                        "--range",
                        &range,
                        "--",
                        url,
                    ])
                    .stdout(Stdio::piped())
                    .stderr(Stdio::null())
                    .spawn()
                    .map_err(|e| format!("Failed to start curl: {e}"))?;
                let mut stdout = child.stdout.take().ok_or("No curl stdout")?;
                let mut buf = [0u8; 65536];
                let mut offset = start;
                let expected = end - start + 1;
                let mut written = 0u64;
                loop {
                    if fail.load(Ordering::Relaxed) {
                        let _ = child.kill();
                        return Err("Aborted due to sibling chunk error.".into());
                    }
                    let n = stdout
                        .read(&mut buf)
                        .map_err(|e| format!("Read error: {e}"))?;
                    if n == 0 {
                        break;
                    }
                    f.write_all_at(&buf[..n], offset)
                        .map_err(|e| format!("Disk write error: {e}"))?;
                    offset += n as u64;
                    written += n as u64;
                    dl.fetch_add(n as u64, Ordering::Relaxed);
                }
                let status = child.wait().map_err(|e| format!("curl wait failed: {e}"))?;
                if !status.success() || written != expected {
                    fail.store(true, Ordering::Relaxed);
                    return Err(format!(
                        "Chunk {i} incomplete ({written}/{expected} bytes)."
                    ));
                }
                Ok(())
            }));
        }
        for h in handles {
            match h.join() {
                Ok(Ok(())) => {}
                Ok(Err(e)) => {
                    failed.store(true, Ordering::Relaxed);
                    if worker_err.is_none() {
                        worker_err = Some(e);
                    }
                }
                Err(_) => {
                    failed.store(true, Ordering::Relaxed);
                    if worker_err.is_none() {
                        worker_err = Some("Download worker panicked.".into());
                    }
                }
            }
        }
    });

    done_flag.store(true, Ordering::Relaxed);
    let _ = monitor.join();
    if let Some(err) = worker_err {
        return Err(err);
    }
    Ok(())
}

fn download_single_attempt(
    url: &str,
    part_path: &Path,
    total: u64,
    resume: bool,
) -> Result<(), String> {
    let mut cmd = Command::new("/usr/bin/curl");
    cmd.args(["-fsSL"]);
    if resume {
        cmd.args(["-C", "-"]);
    }
    let mut child = cmd
        .args(["--retry", "2", "--connect-timeout", "15", "-o"])
        .arg(part_path)
        .args(["--", url])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("Failed to start curl: {e}"))?;

    let mut last_bytes = fs::metadata(part_path).map(|m| m.len()).unwrap_or(0);
    let mut last_time = Instant::now();
    let mut ema_rate = 0.0f64;
    loop {
        if let Some(status) = child.try_wait().map_err(|e| e.to_string())? {
            if !status.success() {
                return Err("Image download failed.".into());
            }
            break;
        }
        thread::sleep(Duration::from_millis(250));
        let cur = fs::metadata(part_path).map(|m| m.len()).unwrap_or(0);
        let now = Instant::now();
        let dt = now.duration_since(last_time).as_secs_f64();
        if dt > 0.05 && cur >= last_bytes {
            let inst = (cur - last_bytes) as f64 / dt;
            ema_rate = if ema_rate == 0.0 {
                inst
            } else {
                0.35 * inst + 0.65 * ema_rate
            };
            last_bytes = cur;
            last_time = now;
        }
        println!("PROGRESS\t{cur}\t{total}\t{}\t{url}", ema_rate as u64);
        let _ = io::stdout().flush();
    }
    Ok(())
}

fn download_single(url: &str, part_path: &Path, total: u64) -> Result<(), String> {
    let existing = fs::metadata(part_path).map(|m| m.len()).unwrap_or(0);
    let should_resume = existing > 0 && (total == 0 || existing < total);
    if should_resume {
        if download_single_attempt(url, part_path, total, true).is_ok() {
            return Ok(());
        }
        let _ = fs::remove_file(part_path);
    }
    download_single_attempt(url, part_path, total, false)
}

#[cfg(test)]
pub fn parse_progress_line(line: &str) -> Option<(u64, u64, u64, String)> {
    let rest = line.strip_prefix("PROGRESS\t")?;
    let mut parts = rest.splitn(4, '\t');
    let bytes = parts.next()?.parse::<u64>().ok()?;
    let total = parts.next()?.parse::<u64>().ok()?;
    let rate = parts.next()?.parse::<u64>().ok()?;
    let url = parts.next()?.to_string();
    if url.is_empty() {
        return None;
    }
    Some((bytes, total, rate, url))
}

pub fn verify_and_commit_download(
    part_path: &Path,
    dest_path: &Path,
    expected_digest: Option<&str>,
) -> Result<u64, String> {
    if let Some(expected) = expected_digest {
        if let Err(err) = sha256::verify_digest(part_path, expected) {
            let _ = fs::remove_file(part_path);
            return Err(err);
        }
    }
    let final_size = fs::metadata(part_path).map(|m| m.len()).unwrap_or(0);
    fs::rename(part_path, dest_path).map_err(|e| format!("Could not commit cached image: {e}"))?;
    Ok(final_size)
}

/// Fetches a native ARM64 cloud image into `~/.mac-sl/cache/images/<key>/image.qcow2`
/// with resumable downloads, mirror failover, and SHA-256/SHA-512 verification.
pub fn fetch_native_image(
    root: &Path,
    entry: &crate::catalog::NativeImageEntry,
) -> Result<std::path::PathBuf, String> {
    let entry_dir = root
        .join("cache")
        .join("images")
        .join(crate::catalog::cache_key(entry));
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&entry_dir)
        .map_err(|e| e.to_string())?;

    let image_path = entry_dir.join("image.qcow2");
    if image_path.is_file() {
        if entry.digest.is_empty() || sha256::verify_digest(&image_path, entry.digest).is_ok() {
            println!("CACHE_HIT\t{}", entry.primary.url);
            return Ok(image_path);
        }
        let _ = fs::remove_file(&image_path);
    }
    if entry_dir.join("base.raw").is_file() {
        println!("CACHE_HIT\t{}", entry.primary.url);
        return Ok(image_path);
    }

    let part_path = entry_dir.join("image.part");
    let mut errors = Vec::new();
    for src in entry.sources() {
        let _ = fs::write(entry_dir.join("url.txt"), src.url.as_bytes());
        let (total, accepts_ranges) = probe_http(src.url).unwrap_or((0, false));
        let dl_res = if accepts_ranges && total >= 8 * 1024 * 1024 {
            download_parallel(src.url, &part_path, total).or_else(|_| {
                let _ = fs::remove_file(&part_path);
                download_single(src.url, &part_path, total)
            })
        } else {
            download_single(src.url, &part_path, total)
        };
        if let Err(err) = dl_res {
            let _ = fs::remove_file(&part_path);
            errors.push(format!("{}: {err}", src.url));
            continue;
        }
        let expected = if src.verify_digest {
            Some(entry.digest)
        } else {
            None
        };
        match verify_and_commit_download(&part_path, &image_path, expected) {
            Ok(final_size) => {
                let _ = fs::write(entry_dir.join("digest.txt"), entry.digest.as_bytes());
                println!("PREFETCH_DONE\t{}\t{final_size}", src.url);
                return Ok(image_path);
            }
            Err(err) => {
                errors.push(format!("{}: {err}", src.url));
            }
        }
    }
    Err(format!(
        "Failed to download native image '{}': {}",
        entry.id,
        errors.join("; ")
    ))
}

/// Pre-fetches the VM's ARM64 cloud image into Lima's exact cache directory with
/// 4-way parallel byte-range downloads and cryptographic SHA-256 verification.
pub fn prefetch_image(vm_yaml: &Path, cache_root: &Path) -> Result<(), String> {
    let yaml = fs::read_to_string(vm_yaml).map_err(|e| e.to_string())?;
    let Some((url, expected_digest)) = parse_aarch64_image(&yaml) else {
        // No resolvable HTTPS aarch64 image in lima.yaml (e.g. mock harness or custom local image).
        println!("PREFETCH_SKIP");
        return Ok(());
    };
    let url_hash = sha256::hash_bytes(url.as_bytes());
    let entry_dir = cache_root.join("by-url-sha256").join(&url_hash);
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&entry_dir)
        .map_err(|e| e.to_string())?;

    let data_path = entry_dir.join("data");
    if data_path.is_file() {
        if let Some(ref expected) = expected_digest {
            if sha256::hash_file(&data_path).is_ok_and(|actual| actual == *expected) {
                println!("CACHE_HIT\t{url}");
                return Ok(());
            }
            let _ = fs::remove_file(&data_path);
        } else {
            println!("CACHE_HIT\t{url}");
            return Ok(());
        }
    }

    let part_path = entry_dir.join("data.part");
    let _ = fs::write(entry_dir.join("url"), url.as_bytes());

    let (total, accepts_ranges) = probe_http(&url).unwrap_or((0, false));
    if accepts_ranges && total >= 8 * 1024 * 1024 {
        if download_parallel(&url, &part_path, total).is_err() {
            let _ = fs::remove_file(&part_path);
            download_single(&url, &part_path, total)?;
        }
    } else {
        download_single(&url, &part_path, total)?;
    }

    let actual_hash =
        sha256::hash_file(&part_path).map_err(|e| format!("Hash verification failed: {e}"))?;
    if let Some(expected) = expected_digest {
        if actual_hash != expected {
            let _ = fs::remove_file(&part_path);
            return Err("Downloaded Linux image failed SHA-256 integrity verification.".into());
        }
    }
    let final_size = fs::metadata(&part_path).map(|m| m.len()).unwrap_or(0);
    let _ = fs::write(
        entry_dir.join("sha256.digest"),
        format!("sha256:{actual_hash}"),
    );
    fs::rename(&part_path, &data_path)
        .map_err(|e| format!("Could not commit cached image: {e}"))?;
    println!("PREFETCH_DONE\t{url}\t{final_size}");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_aarch64_image_and_digest() {
        let yaml = r#"
images:
- location: "https://example.org/ubuntu-amd64.img"
  arch: "x86_64"
  digest: "sha256:0000000000000000000000000000000000000000000000000000000000000000"
- location: "https://example.org/ubuntu-arm64.img"
  arch: "aarch64"
  digest: "sha256:ea34206e23c020547e9545654f3ac9369bfd6e02b5d29e0686b143a14cbe73a7"
"#;
        let (url, digest) = parse_aarch64_image(yaml).unwrap();
        assert_eq!(url, "https://example.org/ubuntu-arm64.img");
        assert_eq!(
            digest.as_deref(),
            Some("ea34206e23c020547e9545654f3ac9369bfd6e02b5d29e0686b143a14cbe73a7")
        );
    }

    #[test]
    fn fast_status_and_stats_with_current_process() {
        let tmp = std::env::temp_dir().join(format!("macsl-fastpath-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();
        fs::write(tmp.join("lima.yaml"), "arch: aarch64\n").unwrap();
        // No pid or ssh.config -> returns None (triggers limactl fallback)
        assert_eq!(fast_vm_status(&tmp), None);
        // Write our own live PID -> Running + valid XNU stats
        fs::write(tmp.join("ha.pid"), format!("{}\n", std::process::id())).unwrap();
        assert_eq!(fast_vm_status(&tmp), Some("Running"));
        let stats = vm_stats(&tmp).unwrap();
        assert_eq!(stats.0, std::process::id() as i32);
        assert!(stats.1 > 0 && stats.3 >= 1);
        // Direct SSH fast-path requires ssh.config too
        assert!(direct_ssh_command(&tmp, "demo", &[], false).is_none());
        fs::write(tmp.join("ssh.config"), "Host lima-demo\n").unwrap();
        let ssh = direct_ssh_command(&tmp, "demo", &[], false).unwrap();
        assert_eq!(ssh.get_program(), "/usr/bin/ssh");
        let args_no_tty: Vec<String> = ssh
            .get_args()
            .map(|a| a.to_string_lossy().into_owned())
            .collect();
        assert!(!args_no_tty.contains(&"-t".to_string()));
        let ssh_tty = direct_ssh_command(
            &tmp,
            "demo",
            &["sh".into(), "-lc".into(), "echo 'hi there'".into()],
            true,
        )
        .unwrap();
        let args_tty: Vec<String> = ssh_tty
            .get_args()
            .map(|a| a.to_string_lossy().into_owned())
            .collect();
        assert!(args_tty.contains(&"-t".to_string()));
        assert!(args_tty.contains(&"'sh'".to_string()));
        assert!(args_tty.contains(&"'-lc'".to_string()));
        assert!(args_tty.contains(&"'echo '\\''hi there'\\'''".to_string()));
        // Clean stop (ha.pid removed, ssh.config kept) -> Stopped
        fs::remove_file(tmp.join("ha.pid")).unwrap();
        assert_eq!(fast_vm_status(&tmp), Some("Stopped"));
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn parses_resumable_progress_lines() {
        let p =
            parse_progress_line("PROGRESS\t512\t1024\t256\thttps://example.org/img.qcow2").unwrap();
        assert_eq!(p, (512, 1024, 256, "https://example.org/img.qcow2".into()));
        let unknown =
            parse_progress_line("PROGRESS\t100\t0\t50\thttps://example.org/img.qcow2").unwrap();
        assert_eq!(unknown.1, 0);
        assert!(parse_progress_line("PROGRESS\tbad\t0\t0\thttps://example.org").is_none());
        assert!(parse_progress_line("PROGRESS\t1\t2\t3\t").is_none());
        assert!(parse_progress_line("OTHER\t1\t2\t3\thttps://example.org").is_none());
    }

    #[test]
    fn verify_and_commit_rejects_checksum_mismatch_and_cleans_part_file() {
        let tmp = std::env::temp_dir().join(format!("macsl-commit-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();

        let part = tmp.join("image.part");
        let dest = tmp.join("image.qcow2");
        let payload = b"macsl-verified-image-bytes";
        fs::write(&part, payload).unwrap();

        let good_sha256 = format!("sha256:{}", sha256::hash_bytes(payload));
        let size = verify_and_commit_download(&part, &dest, Some(&good_sha256)).unwrap();
        assert_eq!(size, payload.len() as u64);
        assert!(dest.is_file() && !part.exists());

        let part2 = tmp.join("image2.part");
        let dest2 = tmp.join("image2.qcow2");
        fs::write(&part2, payload).unwrap();
        let good_sha512 = format!("sha512:{}", sha256::hash_bytes_512(payload));
        assert!(verify_and_commit_download(&part2, &dest2, Some(&good_sha512)).is_ok());
        assert!(dest2.is_file());

        let bad_part = tmp.join("bad.part");
        let bad_dest = tmp.join("bad.qcow2");
        fs::write(&bad_part, b"tampered-bytes").unwrap();
        assert!(verify_and_commit_download(&bad_part, &bad_dest, Some(&good_sha256)).is_err());
        assert!(!bad_part.exists() && !bad_dest.exists());

        let _ = fs::remove_dir_all(&tmp);
    }
}
