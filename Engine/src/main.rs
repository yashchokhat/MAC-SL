// MAC-SL's process boundary. Only known templates and validated arguments reach Lima or VZ.
mod backend;
mod catalog;
mod checkpoint;
mod daemon;
mod fastpath;
mod guest_client;
mod labs;
mod migrate;
mod qcow2;
mod sha256;
mod vz;
mod workflow;

use std::{
    env, fs, io,
    os::unix::{fs::DirBuilderExt, process::CommandExt},
    path::{Path, PathBuf},
    process::{Command, ExitCode},
};

const DISTROS: &[&str] = &[
    "ubuntu-24.04",
    "debian-13",
    "fedora-45",
    "alpine-3.25",
    "archlinux",
    "rocky-9",
    "almalinux-9",
    "opensuse-leap-16",
    "centos-stream-10",
    "oraclelinux-9",
    "docker",
    "k3s",
    "ubuntu-26.04",
    "ubuntu-26.10",
    "ubuntu-25.10",
    "ubuntu-22.04",
    "debian-12",
    "debian-11",
    "experimental/debian-sid",
    "fedora-44",
    "fedora-43",
    "experimental/fedora-rawhide",
    "alpine-3.24",
    "rocky-10",
    "rocky-8",
    "almalinux-10",
    "almalinux-8",
    "oraclelinux-10",
    "oraclelinux-8",
    "centos-stream-9",
    "opensuse-leap-15",
    "experimental/opensuse-tumbleweed",
    "docker-rootful",
    "podman",
    "k8s",
    "experimental/gentoo",
    "podman-rootful",
    "k0s",
    "experimental/rke2",
    "ubuntu-25.04",
    "ubuntu-24.10",
    "ubuntu-20.04",
    "experimental/ubuntu-27.04",
    "fedora-42",
    "fedora-41",
    "alpine-3.23",
    "alpine-3.22",
    "alpine-3.21",
    "experimental/almalinux-kitten-10",
    "buildkit",
    "apptainer",
    "apptainer-rootful",
    "faasd",
    "homebrew-linux",
    "experimental/u7s",
];
const CATALOG_OUTPUT: &[u8] = b"\
ubuntu-24.04\n\
debian-13\n\
fedora-45\n\
alpine-3.25\n\
archlinux\n\
rocky-9\n\
almalinux-9\n\
opensuse-leap-16\n\
centos-stream-10\n\
oraclelinux-9\n\
docker\n\
k3s\n\
ubuntu-26.04\n\
ubuntu-26.10\n\
ubuntu-25.10\n\
ubuntu-22.04\n\
debian-12\n\
debian-11\n\
experimental/debian-sid\n\
fedora-44\n\
fedora-43\n\
experimental/fedora-rawhide\n\
alpine-3.24\n\
rocky-10\n\
rocky-8\n\
almalinux-10\n\
almalinux-8\n\
oraclelinux-10\n\
oraclelinux-8\n\
centos-stream-9\n\
opensuse-leap-15\n\
experimental/opensuse-tumbleweed\n\
docker-rootful\n\
podman\n\
k8s\n\
experimental/gentoo\n\
podman-rootful\n\
k0s\n\
experimental/rke2\n\
ubuntu-25.04\n\
ubuntu-24.10\n\
ubuntu-20.04\n\
experimental/ubuntu-27.04\n\
fedora-42\n\
fedora-41\n\
alpine-3.23\n\
alpine-3.22\n\
alpine-3.21\n\
experimental/almalinux-kitten-10\n\
buildkit\n\
apptainer\n\
apptainer-rootful\n\
faasd\n\
homebrew-linux\n\
experimental/u7s\n";
const DESKTOPS: &[&str] = &["xfce", "gnome", "kde"];
const SHELLS: &[&str] = &["default", "/bin/bash", "/bin/zsh", "/bin/sh"];
const USAGE: &str = "msl list | status NAME | default [NAME] | run [NAME] -- CMD... | ssh-config NAME [--apply] | install-cli | cli-status | host-resources | host-llm-status ollama|vllm | host-llm-install ollama|vllm | host-llm-start ollama|vllm [MODEL] | host-llm-stop ollama|vllm | lab presets|preview|apply|export ... | checkpoint create|list|restore|delete ... | project-get NAME | project-set NAME none|ro|rw [PATH] | ports NAME | port-add NAME GUEST_PORT [HOST_PORT] | port-remove NAME GUEST_PORT | create NAME TEMPLATE CPUS RAM_GIB DISK_GIB [ROSETTA NESTED MOUNT [SHELL SSH_PORT DNS [GUI [DESKTOP [NETWORK]]]]] | edit NAME CPUS RAM_GIB DISK_GIB ROSETTA NESTED MOUNT [SHELL SSH_PORT DNS [GUI [DESKTOP [NETWORK]]]] | clone OLD NEW | reset NAME --confirm NAME | start NAME | stop NAME | restart NAME | delete NAME --confirm NAME | desktop-setup NAME [DESKTOP] [USERNAME] | desktop-session NAME | desktop-repair NAME | llm-setup NAME ollama|vllm [MODEL] | llm-status NAME ollama|vllm | llm-models NAME ollama|vllm | llm-pull NAME ollama|vllm MODEL | llm-rm NAME ollama|vllm MODEL | llm-prompt NAME ollama|vllm MODEL | shell [NAME] [COMMAND ...] | ssh HOST USER PORT | stats [NAME] | prefetch NAME | vz-check | vz-catalog | vz-fetch TEMPLATE | vz-init NAME TEMPLATE CPUS RAM_GIB DISK_GIB [ROSETTA NESTED [GUI [NETWORK [DNS [MOUNT_MODE [MOUNT_PATH]]]]]] | vz-edit NAME CPUS RAM_GIB DISK_GIB ROSETTA NESTED [GUI [NETWORK [DNS [MOUNT_MODE [MOUNT_PATH]]]]] | vz-run NAME | vz-resume NAME | vz-ping NAME | vz-exec NAME -- CMD... | vz-shell NAME [CMD...] | vz-ports NAME | vz-console NAME | vz-snapshot OLD NEW | vz-unpack QCOW2 RAW [SIZE_GIB] | vz-prepare NAME QCOW2 | vz-pause NAME | vz-reclaim NAME | vz-stop NAME | engine-get | engine-set lima|vz | migrate NAME | daemon | query CMD | info | prune | catalog";
type Result<T> = std::result::Result<T, String>;

fn valid(name: &str) -> bool {
    (1..=24).contains(&name.len())
        && name.as_bytes()[0].is_ascii_lowercase()
        && name
            .bytes()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-')
}
fn check_resources(cpus: &str, ram: &str, disk: &str) -> Result<(u32, u32, u32)> {
    let parsed: Vec<u32> = [cpus, ram, disk]
        .iter()
        .zip([1..=32, 1..=64, 8..=512])
        .map(|(s, range)| {
            s.parse::<u32>()
                .ok()
                .filter(|x| range.contains(x))
                .ok_or_else(|| "Resource allocation out of range.".to_string())
        })
        .collect::<Result<_>>()?;
    Ok((parsed[0], parsed[1], parsed[2]))
}
fn valid_linux_user(u: &str) -> bool {
    (1..=32).contains(&u.len())
        && (u.as_bytes()[0].is_ascii_lowercase() || u.as_bytes()[0] == b'_')
        && u.bytes()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'_' || c == b'-')
}
fn parse_desktop(s: &str) -> Result<&'static str> {
    match s {
        "xfce" => Ok("xfce"),
        "gnome" => Ok("gnome"),
        "kde" => Ok("kde"),
        _ => Err("Invalid desktop environment.".into()),
    }
}
fn which_in_path(binary: &str) -> Option<String> {
    use std::os::unix::fs::PermissionsExt;
    let paths = env::var_os("PATH")?;
    for dir in env::split_paths(&paths) {
        let cand = dir.join(binary);
        if let Ok(meta) = fs::metadata(&cand) {
            if meta.is_file() && (meta.permissions().mode() & 0o111 != 0) {
                return Some(cand.to_string_lossy().into_owned());
            }
        }
    }
    None
}

/// Fast-path guest `sh -s`: routes native VZ machines through `msl vz-exec` (`msl-guest` vsock
/// with automatic SSH fallback) and Lima machines through direct OpenSSH (~35ms) or `limactl`.
fn guest_sh_command(root: &Path, bin: &Path, home: &Path, name: &str) -> Command {
    if backend::BackendKind::from_spec_file(root, name) == backend::BackendKind::Vz
        || root.join("vz").join(name).join("config.json").is_file()
    {
        let exe = env::current_exe().unwrap_or_else(|_| bin.to_path_buf());
        let mut cmd = Command::new(exe);
        cmd.args(["vz-exec", name, "--", "sh", "-s"]);
        return cmd;
    }
    if let Some(ssh) =
        fastpath::direct_ssh_command(&home.join(name), name, &["sh".into(), "-s".into()], false)
    {
        return ssh;
    }
    let mut cmd = Command::new(bin);
    cmd.env("LIMA_HOME", home)
        .args(["shell", name, "--", "sh", "-s"]);
    cmd
}

fn find_host_llm_bin(provider: &str, home_root: &Path) -> Option<String> {
    if provider == "ollama" {
        let candidates = [
            PathBuf::from("/opt/homebrew/bin/ollama"),
            PathBuf::from("/usr/local/bin/ollama"),
            PathBuf::from("/Applications/Ollama.app/Contents/Resources/ollama"),
            home_root.join("Applications/Ollama.app/Contents/Resources/ollama"),
            home_root.join(".local/bin/ollama"),
        ];
        for c in candidates {
            if c.is_file() {
                return Some(c.to_string_lossy().into_owned());
            }
        }
        which_in_path("ollama")
    } else {
        let venv_py = home_root.join(".mac-sl/vllm/bin/python");
        if venv_py.is_file() {
            let ok = Command::new(&venv_py)
                .args(["-c", "import vllm"])
                .output()
                .map(|o| o.status.success())
                .unwrap_or(false);
            if ok {
                return Some(
                    home_root
                        .join(".mac-sl/vllm/bin/vllm")
                        .to_string_lossy()
                        .into_owned(),
                );
            }
        }
        which_in_path("vllm")
    }
}

fn probe_loopback_http(port: u16, path: &str) -> bool {
    use io::{Read, Write};
    use std::net::{SocketAddr, TcpStream};
    use std::time::Duration;
    let addr = SocketAddr::from(([127, 0, 0, 1], port));
    let Ok(mut stream) = TcpStream::connect_timeout(&addr, Duration::from_millis(600)) else {
        return false;
    };
    let _ = stream.set_read_timeout(Some(Duration::from_millis(800)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(600)));
    let req = format!("GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nConnection: close\r\n\r\n");
    if stream.write_all(req.as_bytes()).is_err() {
        return false;
    }
    let mut buf = [0u8; 64];
    let n = stream.read(&mut buf).unwrap_or(0);
    let head = String::from_utf8_lossy(&buf[..n]);
    head.starts_with("HTTP/1.1 200") || head.starts_with("HTTP/1.0 200")
}

fn start_host_llm(provider: &str, model: &str, home_root: &Path) -> Result<()> {
    use std::process::Stdio;
    let log_dir = home_root.join(".mac-sl");
    let _ = fs::create_dir_all(&log_dir);
    if provider == "ollama" {
        if probe_loopback_http(11434, "/api/tags") {
            return Ok(());
        }
        let bin = find_host_llm_bin("ollama", home_root)
            .ok_or_else(|| "Ollama is not installed on this Mac yet.".to_string())?;
        let log_file = fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(log_dir.join("host-ollama.log"))
            .map_err(|e| format!("Could not open Ollama log: {e}"))?;
        let log_err = log_file
            .try_clone()
            .map_err(|e| format!("Could not open Ollama log: {e}"))?;
        Command::new(&bin)
            .arg("serve")
            .env("OLLAMA_HOST", "127.0.0.1:11434")
            .stdin(Stdio::null())
            .stdout(Stdio::from(log_file))
            .stderr(Stdio::from(log_err))
            .spawn()
            .map_err(|e| format!("Could not start Ollama: {e}"))?;
        for _ in 0..24 {
            if probe_loopback_http(11434, "/api/tags") {
                return Ok(());
            }
            std::thread::sleep(std::time::Duration::from_millis(250));
        }
        Err("Ollama started but did not respond on 127.0.0.1:11434.".into())
    } else {
        if probe_loopback_http(8000, "/v1/models") {
            return Ok(());
        }
        let py = home_root.join(".mac-sl/vllm/bin/python");
        if !py.is_file() {
            return Err("vLLM is not installed on this Mac yet.".into());
        }
        let target_model = if model.is_empty() {
            "Qwen/Qwen2.5-0.5B-Instruct"
        } else {
            model
        };
        let log_file = fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(log_dir.join("host-vllm.log"))
            .map_err(|e| format!("Could not open vLLM log: {e}"))?;
        let log_err = log_file
            .try_clone()
            .map_err(|e| format!("Could not open vLLM log: {e}"))?;
        Command::new(&py)
            .args([
                "-m",
                "vllm.entrypoints.openai.api_server",
                "--model",
                target_model,
                "--host",
                "127.0.0.1",
                "--port",
                "8000",
            ])
            .stdin(Stdio::null())
            .stdout(Stdio::from(log_file))
            .stderr(Stdio::from(log_err))
            .spawn()
            .map_err(|e| format!("Could not start vLLM: {e}"))?;
        Ok(())
    }
}

fn parse_llm_provider(value: &str) -> Result<&'static str> {
    match value {
        "ollama" => Ok("ollama"),
        "vllm" => Ok("vllm"),
        _ => Err("Choose provider 'ollama' or 'vllm'.".into()),
    }
}

fn parse_llm_model(value: &str) -> Result<&str> {
    if value.is_empty() || value.len() > 80 || value.starts_with('-') {
        return Err("Invalid model name.".into());
    }
    if !value
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b':' | b'/' | b'-'))
    {
        return Err("Invalid model name characters.".into());
    }
    Ok(value)
}

fn base64_encode(input: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(input.len().div_ceil(3) * 4);
    for chunk in input.chunks(3) {
        let b0 = chunk[0] as u32;
        let b1 = if chunk.len() > 1 { chunk[1] as u32 } else { 0 };
        let b2 = if chunk.len() > 2 { chunk[2] as u32 } else { 0 };
        let n = (b0 << 16) | (b1 << 8) | b2;
        out.push(TABLE[((n >> 18) & 63) as usize] as char);
        out.push(TABLE[((n >> 12) & 63) as usize] as char);
        out.push(if chunk.len() > 1 {
            TABLE[((n >> 6) & 63) as usize] as char
        } else {
            '='
        });
        out.push(if chunk.len() > 2 {
            TABLE[(n & 63) as usize] as char
        } else {
            '='
        });
    }
    out
}

fn sh_quote(s: &str) -> String {
    format!("'{}'", s.replace('\'', "'\\''"))
}
fn random_session_password() -> Result<String> {
    use io::Read;
    const CHARSET: &[u8] = b"abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    let mut file = fs::File::open("/dev/urandom").map_err(|e| format!("CSPRNG error: {e}"))?;
    let mut buf = [0u8; 16];
    file.read_exact(&mut buf)
        .map_err(|e| format!("CSPRNG read error: {e}"))?;
    let mut out = String::with_capacity(12);
    for b in buf.iter().take(12) {
        out.push(CHARSET[(*b as usize) % CHARSET.len()] as char);
    }
    Ok(out)
}
fn ssh_alias_from_config(vm_dir: &std::path::Path, fallback: &str) -> String {
    let cfg = vm_dir.join("ssh.config");
    if let Ok(text) = fs::read_to_string(cfg) {
        for line in text.lines() {
            let trimmed = line.trim();
            if let Some(rest) = trimmed.strip_prefix("Host ") {
                let alias = rest.split_whitespace().next().unwrap_or("");
                if !alias.is_empty() && !alias.contains('*') {
                    return alias.to_string();
                }
            }
        }
    }
    format!("lima-{fallback}")
}
fn strip_legacy_gui_port_forward(yaml_path: &std::path::Path) -> Result<bool> {
    if !yaml_path.is_file() || yaml_path.is_symlink() {
        return Ok(false);
    }
    let original = fs::read_to_string(yaml_path).map_err(|e| e.to_string())?;
    let lines: Vec<&str> = original.lines().collect();
    let mut out: Vec<&str> = Vec::with_capacity(lines.len());
    let mut changed = false;
    let mut i = 0;
    while i < lines.len() {
        let line = lines[i];
        let trimmed = line.trim();
        if trimmed == "- guestPort: \"6080\"" || trimmed == "- guestPort: 6080" {
            changed = true;
            i += 1;
            while i < lines.len() {
                let next_t = lines[i].trim();
                if next_t.starts_with("hostPort:") || next_t.starts_with("hostIP:") {
                    i += 1;
                } else {
                    break;
                }
            }
            continue;
        }
        out.push(line);
        i += 1;
    }
    if changed {
        // Remove dangling empty `portForwards:` header if no list items follow it
        let mut cleaned: Vec<&str> = Vec::with_capacity(out.len());
        for idx in 0..out.len() {
            if out[idx].trim() == "portForwards:" {
                let has_item = out
                    .get(idx + 1)
                    .is_some_and(|next| next.trim_start().starts_with('-'));
                if !has_item {
                    continue;
                }
            }
            cleaned.push(out[idx]);
        }
        let mut text = cleaned.join("\n");
        if original.ends_with('\n') {
            text.push('\n');
        }
        fs::write(yaml_path, text).map_err(|e| e.to_string())?;
    }
    Ok(changed)
}
#[cfg(target_os = "macos")]
fn with_vm_lock<T>(root: &std::path::Path, name: &str, f: impl FnOnce() -> Result<T>) -> Result<T> {
    use std::os::unix::io::AsRawFd;
    const LOCK_EX: i32 = 2;
    const LOCK_UN: i32 = 8;
    let lock_path = root.join(format!("{name}.lock"));
    let file = fs::OpenOptions::new()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(&lock_path)
        .map_err(|e| format!("Cannot acquire machine lock: {e}"))?;
    unsafe {
        if flock(file.as_raw_fd(), LOCK_EX) != 0 {
            return Err("Failed to lock machine operation.".into());
        }
    }
    let result = f();
    unsafe {
        let _ = flock(file.as_raw_fd(), LOCK_UN);
    }
    result
}
#[cfg(not(target_os = "macos"))]
fn with_vm_lock<T>(
    _root: &std::path::Path,
    _name: &str,
    f: impl FnOnce() -> Result<T>,
) -> Result<T> {
    f()
}
struct ExtraOpts {
    rosetta: &'static str,
    nested: &'static str,
    mount: String,
    shell: String,
    ssh_port: u16,
    dns: String,
    gui: &'static str,
    desktop: &'static str,
    network: &'static str,
}
fn gui_port_for(name: &str) -> u16 {
    let mut hash: u32 = 2166136261;
    for b in name.bytes() {
        hash ^= u32::from(b);
        hash = hash.wrapping_mul(16777619);
    }
    6080 + (hash % 100) as u16
}
fn parse_extra(a: &[String]) -> Result<ExtraOpts> {
    if a.is_empty() {
        return Ok(ExtraOpts {
            rosetta: "0",
            nested: "0",
            mount: "none".into(),
            shell: "default".into(),
            ssh_port: 0,
            dns: "auto".into(),
            gui: "0",
            desktop: "xfce",
            network: "internet",
        });
    }
    if !matches!(a.len(), 3 | 6 | 7 | 8 | 9) {
        return Err(USAGE.into());
    }
    let rosetta = match a[0].as_str() {
        "0" => "0",
        "1" => "1",
        _ => return Err("Invalid Rosetta option.".into()),
    };
    let nested = match a[1].as_str() {
        "0" => "0",
        "1" => "1",
        _ => return Err("Invalid nested virtualization option.".into()),
    };
    let mount = match a[2].as_str() {
        "none" | "ro" | "rw" => a[2].clone(),
        _ => return Err("Invalid shared folder mode.".into()),
    };
    let (shell, ssh_port, dns) = if a.len() >= 6 {
        if !SHELLS.contains(&a[3].as_str()) {
            return Err("Invalid guest login shell.".into());
        }
        let port = a[4]
            .parse::<u16>()
            .ok()
            .filter(|p| *p == 0 || *p >= 1024)
            .ok_or("SSH port must be 0 (auto) or 1024–65535.")?;
        let dns_val = a[5].as_str();
        if dns_val != "auto" && dns_val.parse::<std::net::IpAddr>().is_err() {
            return Err("Enter a valid DNS IP address or leave Auto.".into());
        }
        (a[3].clone(), port, dns_val.to_string())
    } else {
        ("default".into(), 0, "auto".into())
    };
    let gui = if a.len() >= 7 {
        match a[6].as_str() {
            "0" => "0",
            "1" => "1",
            _ => return Err("Invalid GUI mode option.".into()),
        }
    } else {
        "0"
    };
    let desktop = if a.len() >= 8 {
        parse_desktop(&a[7])?
    } else {
        "xfce"
    };
    let network = if a.len() >= 9 {
        match a[8].as_str() {
            "internet" => "internet",
            "private" => "private",
            _ => return Err("Invalid network mode. Use internet or private.".into()),
        }
    } else {
        "internet"
    };
    Ok(ExtraOpts {
        rosetta,
        nested,
        mount,
        shell,
        ssh_port,
        dns,
        gui,
        desktop,
        network,
    })
}
fn append_extra(args: &mut Vec<String>, opts: &ExtraOpts, name: &str, home_dir: &str) {
    args.push(format!(
        "--rosetta={}",
        if opts.rosetta == "1" { "true" } else { "false" }
    ));
    args.push(format!(
        "--nested-virt={}",
        if opts.nested == "1" { "true" } else { "false" }
    ));
    match opts.mount.as_str() {
        "none" => args.push("--mount-none".into()),
        "ro" => {
            args.push("--mount-type=virtiofs".into());
            args.push(format!("--mount-only={home_dir}"));
        }
        "rw" => {
            args.push("--mount-type=virtiofs".into());
            args.push(format!("--mount-only={home_dir}:w"));
        }
        _ => {}
    }
    if opts.shell != "default" {
        args.push(format!("--shell={}", opts.shell));
    }
    if opts.ssh_port > 0 {
        args.push(format!("--ssh-port={}", opts.ssh_port));
    }
    if opts.dns != "auto" {
        args.push(format!("--dns={}", opts.dns));
    }
    if opts.network == "private" {
        args.push("--set=.hostResolver.enabled=false".into());
    }
    let _ = name;
}
fn config(a: &[String], home_dir: &str) -> Result<(Vec<String>, ExtraOpts)> {
    if !matches!(a.len(), 5 | 8 | 11 | 12 | 13 | 14)
        || !valid(&a[0])
        || !DISTROS.contains(&a[1].as_str())
    {
        return Err("Invalid instance name or Linux distribution.".into());
    }
    let _ = check_resources(&a[2], &a[3], &a[4])?;
    let extra = parse_extra(&a[5..])?;
    let mut args = vec![
        "create".into(),
        "-y".into(),
        format!("--name={}", a[0]),
        "--vm-type=vz".into(),
        "--arch=aarch64".into(),
        format!("--cpus={}", a[2]),
        format!("--memory={}", a[3]),
        format!("--disk={}", a[4]),
    ];
    if !matches!(
        a[1].as_str(),
        "docker"
            | "docker-rootful"
            | "podman"
            | "podman-rootful"
            | "k3s"
            | "k8s"
            | "k0s"
            | "experimental/rke2"
    ) {
        args.push("--containerd=none".into());
    }
    append_extra(&mut args, &extra, &a[0], home_dir);
    args.push(format!("template:{}", a[1]));
    Ok((args, extra))
}
fn edit_args(a: &[String], home_dir: &str) -> Result<(Vec<String>, u32, ExtraOpts)> {
    if !matches!(a.len(), 7 | 10 | 11 | 12 | 13) || !valid(&a[0]) {
        return Err(USAGE.into());
    }
    let (cpus, ram, disk) = check_resources(&a[1], &a[2], &a[3])?;
    let extra = parse_extra(&a[4..])?;
    let mut args = vec![
        "edit".into(),
        "-y".into(),
        a[0].clone(),
        format!("--cpus={cpus}"),
        format!("--memory={ram}"),
        format!("--disk={disk}"),
    ];
    append_extra(&mut args, &extra, &a[0], home_dir);
    Ok((args, disk, extra))
}
fn terminal(mut cmd: Command) -> Result<()> {
    // Foundation creates a process group. Spawn a child to lead a new terminal session.
    unsafe {
        cmd.pre_exec(|| {
            if setsid() < 0 || ioctl(0, 0x20007461, 0) < 0 {
                return Err(io::Error::last_os_error());
            }
            Ok(())
        });
    }
    let status = cmd.status().map_err(|e| format!("Terminal error: {e}"))?;
    std::process::exit(status.code().unwrap_or(1));
}

// Pass a destination as individual arguments. Never evaluate a shell command.
fn ssh_command(host: &str, user: &str, port: &str) -> Result<Command> {
    let dns = !host.is_empty()
        && host.len() <= 253
        && host.split('.').all(|part| {
            !part.is_empty()
                && part.len() <= 63
                && !part.starts_with('-')
                && !part.ends_with('-')
                && part
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_')
        })
        && !host.bytes().all(|c| c.is_ascii_digit() || c == b'.');
    if !dns && host.parse::<std::net::IpAddr>().is_err() {
        return Err("Enter a valid IP address or hostname.".into());
    }
    if user.len() > 64
        || user.starts_with('-')
        || !user
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"._-".contains(&c))
    {
        return Err("Invalid SSH username.".into());
    }
    let port = port
        .parse::<u16>()
        .ok()
        .filter(|p| *p > 0)
        .ok_or("Invalid SSH port.")?;
    let mut ssh = Command::new("/usr/bin/ssh");
    ssh.args([
        "-o",
        "StrictHostKeyChecking=ask",
        "-o",
        "ConnectTimeout=15",
        "-o",
        "ForwardAgent=no",
        "-o",
        "ClearAllForwardings=yes",
        "-o",
        "PermitLocalCommand=no",
        "-p",
        &port.to_string(),
    ]);
    if !user.is_empty() {
        ssh.args(["-l", user]);
    }
    ssh.args(["--", host]);
    Ok(ssh)
}
fn dir_size(path: &std::path::Path) -> u64 {
    let Ok(entries) = fs::read_dir(path) else {
        return 0;
    };
    let mut total = 0u64;
    for entry in entries.flatten() {
        let Ok(meta) = entry.metadata() else {
            continue;
        };
        if meta.is_symlink() {
            continue;
        }
        if meta.is_dir() {
            total = total.saturating_add(dir_size(&entry.path()));
        } else {
            total = total.saturating_add(meta.len());
        }
    }
    total
}
fn verify_stopped(bin: &std::path::Path, home: &std::path::Path, name: &str) -> Result<bool> {
    if let Some(status) = fastpath::fast_vm_status(&home.join(name)) {
        return Ok(status == "Stopped");
    }
    let state = Command::new(bin)
        .env("LIMA_HOME", home)
        .args(["list", "--format", "{{.Name}}\t{{.Status}}", name])
        .output()
        .map_err(|e| e.to_string())?;
    Ok(state.status.success()
        && String::from_utf8_lossy(&state.stdout).trim() == format!("{name}\tStopped"))
}
fn run(a: &[String]) -> Result<()> {
    let op = a.first().map(String::as_str).unwrap_or("help");
    if op == "catalog" {
        use io::Write;
        let _ = io::stdout().lock().write_all(CATALOG_OUTPUT);
        return Ok(());
    }
    if matches!(op, "--help" | "help" | "-h") {
        println!("{USAGE}");
        return Ok(());
    }
    if op == "ssh" {
        if a.len() != 4 {
            return Err(USAGE.into());
        }
        return terminal(ssh_command(&a[1], &a[2], &a[3])?);
    }
    let home_root = PathBuf::from(env::var_os("HOME").ok_or("No home folder")?);
    let root = home_root.join(".mac-sl");
    let home = root.join("vms");
    let cache_dir = home_root.join("Library/Caches/lima/download");
    if op == "info" {
        let vm_bytes = dir_size(&home);
        let cache_bytes = dir_size(&cache_dir);
        let specs = fs::read_dir(&root)
            .ok()
            .into_iter()
            .flatten()
            .flatten()
            .filter(|e| e.path().extension().and_then(|s| s.to_str()) == Some("spec"))
            .count();
        println!(
            "{}\t{}\t{}\t{}",
            env!("CARGO_PKG_VERSION"),
            specs,
            vm_bytes,
            cache_bytes
        );
        return Ok(());
    }
    if op == "prune" {
        if cache_dir.is_dir() && !cache_dir.is_symlink() {
            fs::remove_dir_all(&cache_dir).map_err(|e| format!("Could not clear cache: {e}"))?;
        }
        return Ok(());
    }
    if op == "host-llm-status" && a.len() == 2 {
        let provider = parse_llm_provider(&a[1])?;
        let bin_path = find_host_llm_bin(provider, &home_root);
        let installed = bin_path.is_some();
        let (port, health_path) = if provider == "ollama" {
            (11434u16, "/api/tags")
        } else {
            (8000u16, "/v1/models")
        };
        let running = probe_loopback_http(port, health_path);
        let endpoint = if provider == "ollama" {
            "http://127.0.0.1:11434"
        } else {
            "http://127.0.0.1:8000/v1"
        };
        println!(
            "{}\t{}\t{}\t{}",
            if installed { "INSTALLED" } else { "MISSING" },
            if running { "RUNNING" } else { "STOPPED" },
            bin_path.unwrap_or_default(),
            endpoint
        );
        return Ok(());
    }
    if op == "host-llm-install" && a.len() == 2 {
        let provider = parse_llm_provider(&a[1])?;
        if provider == "ollama" {
            if find_host_llm_bin("ollama", &home_root).is_none() {
                let brew = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
                    .into_iter()
                    .find(|p| Path::new(p).is_file());
                if let Some(brew_bin) = brew {
                    let status = Command::new(brew_bin)
                        .args(["install", "ollama"])
                        .status()
                        .map_err(|e| format!("Could not run Homebrew: {e}"))?;
                    if !status.success() {
                        return Err("Homebrew failed to install Ollama.".into());
                    }
                } else {
                    let script = r#"set -e
TMPDIR_LLM="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_LLM"' EXIT
curl -fsSL "https://ollama.com/download/Ollama-darwin.zip" -o "$TMPDIR_LLM/Ollama.zip"
unzip -q "$TMPDIR_LLM/Ollama.zip" -d "$TMPDIR_LLM"
DEST="/Applications"
[ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
rm -rf "$DEST/Ollama.app"
mv "$TMPDIR_LLM/Ollama.app" "$DEST/Ollama.app"
mkdir -p "$HOME/.local/bin"
if [ -x "$DEST/Ollama.app/Contents/Resources/ollama" ]; then
  ln -sf "$DEST/Ollama.app/Contents/Resources/ollama" "$HOME/.local/bin/ollama"
fi
"#;
                    let status = Command::new("/bin/sh")
                        .args(["-c", script])
                        .status()
                        .map_err(|e| format!("Could not download Ollama for macOS: {e}"))?;
                    if !status.success() {
                        return Err("Could not install Ollama on macOS.".into());
                    }
                }
            }
            start_host_llm("ollama", "", &home_root)?;
            println!("HOST_LLM_READY\tollama");
            return Ok(());
        } else {
            let venv = home_root.join(".mac-sl/vllm");
            if !venv.join("bin/python").is_file() {
                let status = Command::new("/usr/bin/python3")
                    .args(["-m", "venv", &venv.to_string_lossy()])
                    .status()
                    .map_err(|e| format!("Could not create Python venv: {e}"))?;
                if !status.success() {
                    return Err("Could not create ~/.mac-sl/vllm environment.".into());
                }
            }
            let status = Command::new(venv.join("bin/pip"))
                .args(["install", "--upgrade", "vllm"])
                .status()
                .map_err(|e| format!("Could not run pip: {e}"))?;
            if !status.success() {
                return Err(
                    "vLLM could not be installed on this Mac (try Ollama on Host Mac, or run inside a Linux VM)."
                        .into(),
                );
            }
            println!("HOST_LLM_READY\tvllm");
            return Ok(());
        }
    }
    if op == "host-llm-start" && (2..=3).contains(&a.len()) {
        let provider = parse_llm_provider(&a[1])?;
        let model = match a.get(2) {
            Some(m) if !m.trim().is_empty() => parse_llm_model(m.trim())?,
            _ => "",
        };
        start_host_llm(provider, model, &home_root)?;
        println!("HOST_LLM_STARTED\t{provider}");
        return Ok(());
    }
    if op == "host-llm-stop" && a.len() == 2 {
        let provider = parse_llm_provider(&a[1])?;
        if provider == "ollama" {
            let _ = Command::new("/usr/bin/pkill")
                .args(["-f", "ollama serve"])
                .status();
        } else {
            let _ = Command::new("/usr/bin/pkill")
                .args(["-f", "vllm.entrypoints.openai.api_server"])
                .status();
        }
        println!("HOST_LLM_STOPPED\t{provider}");
        return Ok(());
    }
    if op == "host-resources" {
        let host_ram = labs::host_ram_bytes();
        let free_disk = labs::free_disk_bytes(&root);
        let mut alloc_ram_gib = 0u64;
        let mut live_rss = 0u64;
        if let Ok(entries) = fs::read_dir(&root) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p.extension().and_then(|s| s.to_str()) != Some("spec") || p.is_symlink() {
                    continue;
                }
                let Some(stem) = p.file_stem().and_then(|s| s.to_str()) else {
                    continue;
                };
                if !valid(stem) {
                    continue;
                }
                if let Some((_, rss, _, _)) = fastpath::vm_stats(&home.join(stem)) {
                    live_rss = live_rss.saturating_add(rss);
                    if let Ok(txt) = fs::read_to_string(&p) {
                        if let Some(ram) = txt
                            .trim()
                            .split('\t')
                            .nth(2)
                            .and_then(|v| v.parse::<u64>().ok())
                        {
                            alloc_ram_gib = alloc_ram_gib.saturating_add(ram);
                        }
                    }
                }
            }
        }
        println!("{host_ram}\t{free_disk}\t{alloc_ram_gib}\t{live_rss}");
        return Ok(());
    }
    if op == "lab" {
        let sub = a.get(1).map(String::as_str).ok_or(USAGE)?;
        match sub {
            "presets" => {
                for id in labs::BUILTIN_PRESETS {
                    if let Some(p) = labs::builtin_preset(id) {
                        let total_cpus: u32 = p.machines.iter().map(|m| m.cpus).sum();
                        let total_ram: u32 = p.machines.iter().map(|m| m.ram).sum();
                        let total_disk: u32 = p.machines.iter().map(|m| m.disk).sum();
                        let template_summary = if p.machines.len() == 1 {
                            p.machines[0].template.clone()
                        } else {
                            p.machines
                                .iter()
                                .map(|m| m.template.as_str())
                                .collect::<Vec<_>>()
                                .join(" + ")
                        };
                        println!(
                            "{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}",
                            p.name,
                            template_summary,
                            total_cpus,
                            total_ram,
                            total_disk,
                            p.description,
                            p.machines.len(),
                            labs::preset_category(id)
                        );
                    }
                }
                return Ok(());
            }
            "preview" if a.len() == 3 => {
                let profile = labs::load_profile(&a[2])?;
                for action in labs::preview_lab(&root, &home, &profile) {
                    let m = action.machine();
                    let note = match &action {
                        labs::LabAction::Update(_, reason) => reason.as_str(),
                        labs::LabAction::Reuse(_) => "Matches existing VM",
                        labs::LabAction::Create(_) => "New VM will be created",
                    };
                    println!(
                        "{}\t{}\t{}\t{}\t{}\t{}\t{note}",
                        action.label(),
                        m.name,
                        m.template,
                        m.cpus,
                        m.ram,
                        m.disk
                    );
                }
                return Ok(());
            }
            "apply" if a.len() >= 3 => {
                let profile = labs::load_profile(&a[2])?;
                let replace = a.iter().any(|x| x == "--replace");
                let only = a
                    .windows(2)
                    .find(|w| w[0] == "--only")
                    .map(|w| w[1].as_str());
                let exe = env::current_exe().map_err(|e| e.to_string())?;
                for action in labs::preview_lab(&root, &home, &profile) {
                    let m = action.machine();
                    if let Some(target) = only {
                        if m.name != target {
                            continue;
                        }
                    }
                    match action {
                        labs::LabAction::Reuse(_) => {
                            let mut mapped = Vec::new();
                            for gp in &m.ports {
                                if let Ok(pair) =
                                    workflow::add_port_mapping(&root, &home, &m.name, *gp, None)
                                {
                                    mapped.push(pair);
                                }
                            }
                            let _ = labs::write_lab_env(
                                &root,
                                &profile.name,
                                &m.name,
                                &m.template,
                                &mapped,
                            );
                            println!("REUSED\t{}", m.name);
                        }
                        labs::LabAction::Update(_, ref reason) if !replace => {
                            return Err(format!(
                                "VM '{}' differs from profile ({reason}). Re-run with --replace to recreate.",
                                m.name
                            ));
                        }
                        labs::LabAction::Create(_) | labs::LabAction::Update(_, _) => {
                            if matches!(action, labs::LabAction::Update(_, _)) {
                                let _ = Command::new(&exe).args(["stop", &m.name]).status();
                                let del = Command::new(&exe)
                                    .args(["delete", &m.name, "--confirm", &m.name])
                                    .status()
                                    .map_err(|e| e.to_string())?;
                                if !del.success() {
                                    return Err(format!("Could not replace '{}'.", m.name));
                                }
                            }
                            let status = Command::new(&exe)
                                .args([
                                    "create",
                                    &m.name,
                                    &m.template,
                                    &m.cpus.to_string(),
                                    &m.ram.to_string(),
                                    &m.disk.to_string(),
                                ])
                                .status()
                                .map_err(|e| e.to_string())?;
                            if !status.success() {
                                return Err(format!("Failed to create '{}'.", m.name));
                            }
                            let mut mapped = Vec::new();
                            for gp in &m.ports {
                                if let Ok(pair) =
                                    workflow::add_port_mapping(&root, &home, &m.name, *gp, None)
                                {
                                    mapped.push(pair);
                                }
                            }
                            let _ = labs::write_lab_env(
                                &root,
                                &profile.name,
                                &m.name,
                                &m.template,
                                &mapped,
                            );
                            println!("CREATED\t{}", m.name);
                        }
                    }
                }
                return Ok(());
            }
            "export" if a.len() == 4 && valid(&a[2]) => {
                let json = labs::export_vm_profile(&root, &a[2])?;
                fs::write(&a[3], json).map_err(|e| e.to_string())?;
                println!("EXPORTED\t{}", a[3]);
                return Ok(());
            }
            _ => return Err(USAGE.into()),
        }
    }
    if op == "checkpoint" {
        let sub = a.get(1).map(String::as_str).ok_or(USAGE)?;
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let bin = exe.parent().unwrap().join("limactl");
        match sub {
            "list" if a.len() == 3 && valid(&a[2]) => {
                for cp in checkpoint::list_checkpoints(&root, &a[2]) {
                    print!("{}", cp.to_tsv());
                }
                return Ok(());
            }
            "create" if (a.len() == 3 || a.len() == 4) && valid(&a[2]) => {
                fs::DirBuilder::new()
                    .recursive(true)
                    .mode(0o700)
                    .create(&home)
                    .map_err(|e| e.to_string())?;
                if backend::BackendKind::from_spec_file(&root, &a[2]) == backend::BackendKind::Lima
                    && !verify_stopped(&bin, &home, &a[2])?
                {
                    return Err("Stop the machine before creating a checkpoint.".into());
                }
                let meta = checkpoint::create_checkpoint(
                    &root,
                    &home,
                    &bin,
                    &a[2],
                    a.get(3).map(String::as_str),
                )?;
                print!("{}", meta.to_tsv());
                return Ok(());
            }
            "restore" if a.len() == 5 && valid(&a[2]) && valid(&a[4]) => {
                let remapped = checkpoint::restore_checkpoint(&root, &home, &a[2], &a[3], &a[4])?;
                println!("RESTORED\t{}\t{}", a[4], remapped.len());
                return Ok(());
            }
            "delete" if a.len() == 4 && valid(&a[2]) => {
                checkpoint::delete_checkpoint(&root, &a[2], &a[3])?;
                return Ok(());
            }
            _ => return Err(USAGE.into()),
        }
    }
    if op == "default" {
        if a.len() == 1 {
            match workflow::get_default_optional(&root, &home) {
                Some(name) => println!("{name}"),
                None => return Err("No default machine set. Run 'macsl default <name>'.".into()),
            }
            return Ok(());
        }
        if a.len() == 2 {
            workflow::set_default(&root, &home, &a[1])?;
            println!("{}", a[1]);
            return Ok(());
        }
        return Err(USAGE.into());
    }
    if op == "cli-status" {
        let user_home = env::var("HOME").map_err(|_| "No home folder".to_string())?;
        let link = PathBuf::from(user_home).join(".local/bin/macsl");
        if link.symlink_metadata().is_ok() {
            println!("INSTALLED\t{}", link.display());
        } else {
            println!("MISSING\t{}", link.display());
        }
        return Ok(());
    }
    if op == "install-cli" {
        let user_home = env::var("HOME").map_err(|_| "No home folder".to_string())?;
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let bin_dir = PathBuf::from(user_home).join(".local/bin");
        let dest = workflow::install_cli_symlink(&exe, &bin_dir)?;
        println!("INSTALLED\t{}", dest.display());
        return Ok(());
    }
    if op == "ssh-config" {
        if !(a.len() == 2 || (a.len() == 3 && a[2] == "--apply")) || !valid(&a[1]) {
            return Err(USAGE.into());
        }
        let block = workflow::format_ssh_config(&home, &a[1])?;
        if a.len() == 3 {
            let user_home = env::var("HOME").map_err(|_| "No home folder".to_string())?;
            let cfg = PathBuf::from(user_home).join(".ssh/config");
            workflow::install_ssh_config_block(&cfg, &a[1], &block)?;
            println!("SAVED\t{}", cfg.display());
        } else {
            print!("{block}");
        }
        return Ok(());
    }
    if op == "project-get" && a.len() == 2 && valid(&a[1]) {
        let (mode, path) = workflow::load_project(&root, &a[1]);
        if path.is_empty() {
            println!("{mode}");
        } else {
            println!("{mode}\t{path}");
        }
        return Ok(());
    }
    if op == "ports" && a.len() == 2 && valid(&a[1]) {
        for (g, h) in workflow::load_ports(&root, &a[1]) {
            println!("{g}\t{h}");
        }
        return Ok(());
    }
    if op == "port-add" && (a.len() == 3 || a.len() == 4) && valid(&a[1]) {
        let guest: u16 = a[2]
            .parse()
            .map_err(|_| "Guest port must be between 1 and 65535.".to_string())?;
        let host: Option<u16> = match a.get(3) {
            Some(s) => Some(
                s.parse()
                    .map_err(|_| "Host port must be between 1 and 65535.".to_string())?,
            ),
            None => None,
        };
        let (g, h) = workflow::add_port_mapping(&root, &home, &a[1], guest, host)?;
        println!("MAPPED\t{g}\t{h}");
        return Ok(());
    }
    if op == "port-remove" && a.len() == 3 && valid(&a[1]) {
        let guest: u16 = a[2]
            .parse()
            .map_err(|_| "Guest port must be between 1 and 65535.".to_string())?;
        workflow::remove_port_mapping(&root, &home, &a[1], guest)?;
        return Ok(());
    }
    if op == "run" {
        let sep = a
            .iter()
            .position(|x| x == "--")
            .ok_or("Usage: macsl run [NAME] -- <COMMAND...>")?;
        let cmd_args = &a[sep + 1..];
        if cmd_args.is_empty() {
            return Err("Provide a command after '--'.".into());
        }
        let name = if sep == 1 {
            workflow::get_default(&root, &home)?
        } else if sep == 2 && valid(&a[1]) {
            a[1].clone()
        } else {
            return Err(USAGE.into());
        };
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let exe_dir = exe.parent().unwrap();
        let ctx = backend::BackendContext::new(
            &root,
            &home,
            &exe_dir.join("limactl"),
            &exe_dir.join("msl-vz"),
        );
        let backend = ctx.for_machine(&name);
        if !backend.exists(&ctx, &name) {
            return Err(format!("Machine '{name}' does not exist."));
        }
        // Auto-start stopped VM through the same readiness check
        let (st, _) = daemon::reconcile_status(&root, &home, &name);
        if st != daemon::LifecycleState::Ready {
            let status = Command::new(&exe)
                .args(["start", &name])
                .status()
                .map_err(|e| e.to_string())?;
            if !status.success() {
                return Err(format!("Could not start '{name}'."));
            }
        }
        let status = backend.exec(&ctx, &name, cmd_args)?;
        std::process::exit(status.code().unwrap_or(1));
    }
    if op == "shell" && a.len() == 1 {
        let name = workflow::get_default(&root, &home)?;
        let (st, _) = daemon::reconcile_status(&root, &home, &name);
        if st != daemon::LifecycleState::Ready {
            let exe = env::current_exe().map_err(|e| e.to_string())?;
            let status = Command::new(exe)
                .args(["start", &name])
                .status()
                .map_err(|e| e.to_string())?;
            if !status.success() {
                return Err(format!("Could not start '{name}'."));
            }
        }
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let err = Command::new(exe).args(["shell", &name]).exec();
        return Err(err.to_string());
    }
    if op == "vz-check" {
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let runner = exe.parent().unwrap().join("msl-vz");
        if !runner.is_file() {
            return Err("Native VZ hypervisor binary (msl-vz) is missing. Rebuild MAC-SL.".into());
        }
        let status = Command::new(&runner)
            .arg("check")
            .status()
            .map_err(|e| format!("Failed to invoke msl-vz: {e}"))?;
        if !status.success() {
            return Err("Apple Virtualization check failed.".into());
        }
        return Ok(());
    }
    if op == "vz-init" {
        if !(a.len() == 6 || (8..=13).contains(&a.len()))
            || !valid(&a[1])
            || !DISTROS.contains(&a[2].as_str())
        {
            return Err(USAGE.into());
        }
        let (cpus, ram, disk) = check_resources(&a[3], &a[4], &a[5])?;
        let rosetta = a.get(6).map(String::as_str) == Some("1");
        let nested = a.get(7).map(String::as_str) == Some("1");
        let gui = a.get(8).map(String::as_str) == Some("1");
        let network = a.get(9).map(String::as_str).unwrap_or("internet");
        let dns = a.get(10).map(String::as_str).unwrap_or("auto");
        let mut mounts = Vec::new();
        if let Some(mode) = a.get(11).map(String::as_str) {
            if mode == "ro" || mode == "rw" {
                let host_path = a
                    .get(12)
                    .map(String::as_str)
                    .ok_or("Provide a host folder path for the shared mount.")?;
                mounts.push(vz::VzMount {
                    tag: "project".into(),
                    host_path: host_path.to_string(),
                    guest_path: "/mnt/project".into(),
                    read_only: mode == "ro",
                });
            } else if mode != "none" {
                return Err("Mount mode must be 'none', 'ro', or 'rw'.".into());
            }
        }
        let vz_root = root.join("vz");
        return vz::init_native_vm(
            &vz_root,
            &vz::NativeVmSpec {
                name: &a[1],
                template: &a[2],
                cpus,
                ram_gib: ram,
                disk_gib: disk,
                rosetta,
                nested,
                gui,
                network,
                dns,
                mounts: &mounts,
            },
        );
    }
    if op == "vz-edit" {
        if !(6..=12).contains(&a.len()) || !valid(&a[1]) {
            return Err(USAGE.into());
        }
        let (cpus, ram, disk) = check_resources(&a[2], &a[3], &a[4])?;
        let rosetta = a[5] == "1";
        let nested = a.get(6).map(String::as_str) == Some("1");
        let gui = a.get(7).map(String::as_str) == Some("1");
        let network = a.get(8).map(String::as_str).unwrap_or("internet");
        let dns = a.get(9).map(String::as_str).unwrap_or("auto");
        let mut mounts = Vec::new();
        if let Some(mode) = a.get(10).map(String::as_str) {
            if mode == "ro" || mode == "rw" {
                let host_path = a
                    .get(11)
                    .map(String::as_str)
                    .ok_or("Provide a host folder path for the shared mount.")?;
                mounts.push(vz::VzMount {
                    tag: "project".into(),
                    host_path: host_path.to_string(),
                    guest_path: "/mnt/project".into(),
                    read_only: mode == "ro",
                });
            } else if mode != "none" {
                return Err("Mount mode must be 'none', 'ro', or 'rw'.".into());
            }
        }
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let exe_dir = exe.parent().unwrap();
        let ctx = backend::BackendContext::new(
            &root,
            &home,
            &exe_dir.join("limactl"),
            &exe_dir.join("msl-vz"),
        );
        let req = backend::EditRequest {
            name: &a[1],
            cpus,
            ram_gib: ram,
            disk_gib: disk,
            rosetta,
            nested,
            gui,
            network,
            dns,
            mounts: &mounts,
            lima_args: &[],
        };
        return backend::VmBackend::edit(&backend::VzBackend, &ctx, &req);
    }
    if op == "vz-run" || op == "vz-resume" {
        let name = a.get(1).filter(|v| valid(v)).ok_or(USAGE)?;
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let runner = exe.parent().unwrap().join("msl-vz");
        let vm_dir = root.join("vz").join(name);
        if !vm_dir.join("config.json").is_file() {
            return Err("Native VZ machine not found. Run `msl vz-init` first.".into());
        }
        return vz::spawn_vz_runner(&runner, &vm_dir);
    }
    if op == "vz-ping" {
        let name = a.get(1).filter(|v| valid(v)).ok_or(USAGE)?;
        let sock = root.join("vz").join(name).join("agent.sock");
        let h = guest_client::ping(&sock, std::time::Duration::from_secs(3))?;
        println!(
            "ok\t{}\t{}\t{}\t{}\t{}",
            h.uptime_ms, h.mem_total_kb, h.mem_avail_kb, h.load1, h.cpus
        );
        return Ok(());
    }
    if op == "vz-ports" {
        let name = a.get(1).filter(|v| valid(v)).ok_or(USAGE)?;
        let sock = root.join("vz").join(name).join("agent.sock");
        for (proto, port) in guest_client::list_ports(&sock)? {
            println!("{proto}\t{port}");
        }
        return Ok(());
    }
    if op == "vz-exec" {
        let name = a.get(1).filter(|v| valid(v)).ok_or(USAGE)?;
        let sep = a
            .iter()
            .position(|x| x == "--")
            .ok_or("Usage: msl vz-exec NAME -- <COMMAND...>")?;
        let cmd_args = &a[sep + 1..];
        if cmd_args.is_empty() {
            return Err("Provide a command after '--'.".into());
        }
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let exe_dir = exe.parent().unwrap();
        let ctx = backend::BackendContext::new(
            &root,
            &home,
            &exe_dir.join("limactl"),
            &exe_dir.join("msl-vz"),
        );
        let status = backend::VmBackend::exec(&backend::VzBackend, &ctx, name, cmd_args)?;
        std::process::exit(status.code().unwrap_or(1));
    }
    if op == "vz-shell" {
        let name = a.get(1).filter(|v| valid(v)).ok_or(USAGE)?;
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let exe_dir = exe.parent().unwrap();
        let ctx = backend::BackendContext::new(
            &root,
            &home,
            &exe_dir.join("limactl"),
            &exe_dir.join("msl-vz"),
        );
        return backend::VmBackend::shell(&backend::VzBackend, &ctx, name, &a[2..], true);
    }
    if op == "stats" && a.len() == 1 {
        use io::Write;
        let mut names = Vec::new();
        if let Ok(entries) = fs::read_dir(&root) {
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
        let mut stdout = io::BufWriter::new(io::stdout().lock());
        for name in names {
            if let Some((pid, rss, cpu_ns, threads)) = fastpath::vm_stats(&home.join(&name)) {
                let _ = writeln!(stdout, "{name}\t{pid}\t{rss}\t{cpu_ns}\t{threads}");
            }
        }
        let _ = stdout.flush();
        return Ok(());
    }
    if op == "vz-console" {
        let name = a.get(1).filter(|v| valid(v)).ok_or(USAGE)?;
        let sock = root.join("vz").join(name).join("console.sock");
        return vz::attach_console(&sock);
    }
    if op == "vz-snapshot" {
        if a.len() != 3 || !valid(&a[1]) || !valid(&a[2]) || a[1] == a[2] {
            return Err("Enter unique valid source and snapshot machine names.".into());
        }
        let vz_root = root.join("vz");
        return vz::snapshot_native_vm(&vz_root, &a[1], &a[2]);
    }
    if op == "vz-unpack" {
        if !(a.len() == 3 || a.len() == 4) {
            return Err(USAGE.into());
        }
        let min_gib = match a.get(3) {
            Some(s) => Some(
                s.parse::<u64>()
                    .ok()
                    .filter(|v| (1..=512).contains(v))
                    .ok_or("Disk size must be 1–512 GiB.")?,
            ),
            None => None,
        };
        let size = qcow2::unpack_qcow2_to_raw(
            std::path::Path::new(&a[1]),
            std::path::Path::new(&a[2]),
            min_gib,
        )?;
        println!("UNPACKED\t{size}");
        return Ok(());
    }
    if op == "engine-get" {
        println!("{}", backend::default_backend_kind(&root).as_str());
        return Ok(());
    }
    if op == "engine-set" {
        let Some(kind) = a.get(1).and_then(|s| backend::BackendKind::parse(s)) else {
            return Err("Engine must be 'lima' or 'vz'.".into());
        };
        backend::write_engine_pref(&root, kind)?;
        println!("{}", kind.as_str());
        return Ok(());
    }
    if op == "migrate" {
        if a.len() != 2 || !valid(&a[1]) {
            return Err(USAGE.into());
        }
        let user_home = PathBuf::from(env::var("HOME").map_err(|_| "No home folder".to_string())?);
        let exe_dir = env::current_exe()
            .map_err(|e| e.to_string())?
            .parent()
            .unwrap()
            .to_path_buf();
        let limactl = exe_dir.join("limactl");
        let vz_bin = exe_dir.join("msl-vz");
        let ctx = backend::BackendContext::new(&root, &home, &limactl, &vz_bin);
        return migrate::migrate_lima_to_vz(&ctx, &a[1], &user_home);
    }
    if op == "vz-catalog" {
        print!("{}", catalog::dump_manifest_tsv());
        return Ok(());
    }
    if op == "vz-fetch" {
        if a.len() != 2 {
            return Err(USAGE.into());
        }
        let resolved = catalog::lookup_with_custom(&root, &a[1])
            .ok_or_else(|| format!("Template '{}' is not in the native VZ catalog.", a[1]))?;
        match resolved {
            catalog::ResolvedTemplate::Builtin(entry) => {
                let image_path = fastpath::fetch_native_image(&root, entry)?;
                let base_raw = image_path.with_file_name("base.raw");
                let size = vz::ensure_golden_base_raw(&image_path, &base_raw)?;
                println!("GOLDEN_READY\t{}\t{size}", entry.id);
            }
            catalog::ResolvedTemplate::Custom(custom) => {
                println!(
                    "CUSTOM_TEMPLATE\t{}\t{}\t{}",
                    custom.id,
                    custom.url,
                    custom.fallback_urls.len()
                );
            }
        }
        return Ok(());
    }
    if op == "vz-prepare" {
        if a.len() != 3 || !valid(&a[1]) {
            return Err(USAGE.into());
        }
        let size = vz::prepare_vm_disk_from_qcow2(
            &root.join("vz"),
            &cache_dir,
            &a[1],
            std::path::Path::new(&a[2]),
        )?;
        println!("PREPARED\t{}\t{size}", a[1]);
        return Ok(());
    }
    if matches!(op, "vz-pause" | "vz-reclaim" | "vz-stop") {
        let name = a.get(1).filter(|v| valid(v)).ok_or(USAGE)?;
        let sig = match op {
            "vz-pause" => 30,   // SIGUSR1: pause & saveMachineStateTo(state.vzm)
            "vz-reclaim" => 31, // SIGUSR2: VirtioBalloon dynamic RAM reclaim
            _ => 15,            // SIGTERM: graceful ACPI requestStop()
        };
        return vz::signal_native_vm(&root.join("vz"), name, sig);
    }
    if op == "daemon" {
        return daemon::serve(&root, &home, &cache_dir);
    }
    if op == "query" {
        let cmd_name = a.get(1).map(String::as_str).ok_or(USAGE)?;
        let resp = daemon::query(&root, cmd_name)?;
        print!("{resp}");
        return Ok(());
    }
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&home)
        .map_err(|e| e.to_string())?;
    let exe = env::current_exe().map_err(|e| e.to_string())?;
    let exe_dir = exe.parent().unwrap();
    let bin = exe_dir.join("limactl");
    let vz_bin = exe_dir.join("msl-vz");
    if !vz_bin.is_file() && !bin.is_file() {
        return Err("The native hypervisor runtime (msl-vz) is missing. Rebuild MAC-SL.".into());
    }
    let ctx = backend::BackendContext::new(&root, &home, &bin, &vz_bin);
    let mut cmd = Command::new(&bin);
    cmd.env("LIMA_HOME", &home)
        .env("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")
        .env_remove("LIMA_TEMPLATES_PATH")
        .env_remove("SSH")
        .current_dir(&root);
    if op == "list" {
        cmd.args(["list", "--format", "{{.Name}}\t{{.Status}}"]);
    } else {
        let name = a.get(1).filter(|v| valid(v)).ok_or(USAGE)?;
        let spec = root.join(format!("{name}.spec"));
        let yaml = home.join(name).join("lima.yaml");
        match op {
            "create" => {
                let user_home = env::var("HOME").map_err(|_| "No home folder".to_string())?;
                let (args, extra) = config(&a[1..], &user_home)?;
                let kind = backend::default_backend_kind(&root);
                let backend = ctx.backend(kind);
                if yaml.exists() || backend.exists(&ctx, name) {
                    return Err("An environment already uses this name.".into());
                }
                use io::Write;
                let mut file = fs::OpenOptions::new()
                    .create_new(true)
                    .write(true)
                    .open(&spec)
                    .map_err(|e| format!("Cannot reserve {name}: {e}"))?;
                let gui_port = if extra.gui == "1" {
                    gui_port_for(name)
                } else {
                    0
                };
                if kind == backend::BackendKind::Vz {
                    writeln!(
                        file,
                        "{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\tvz",
                        a[2],
                        a[3],
                        a[4],
                        a[5],
                        extra.rosetta,
                        extra.nested,
                        extra.mount,
                        extra.shell,
                        extra.ssh_port,
                        extra.dns,
                        extra.gui,
                        gui_port,
                        extra.desktop,
                        extra.network
                    )
                    .map_err(|e| e.to_string())?;
                } else {
                    writeln!(
                        file,
                        "{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}",
                        a[2],
                        a[3],
                        a[4],
                        a[5],
                        extra.rosetta,
                        extra.nested,
                        extra.mount,
                        extra.shell,
                        extra.ssh_port,
                        extra.dns,
                        extra.gui,
                        gui_port,
                        extra.desktop,
                        extra.network
                    )
                    .map_err(|e| e.to_string())?;
                }
                let mut mounts = Vec::new();
                let mut vz_extras = vz::VzCreateExtras::default();
                let mut initial_ports = Vec::<u16>::new();
                if kind == backend::BackendKind::Vz {
                    if extra.mount == "ro" || extra.mount == "rw" {
                        let custom_mount = env::var("MACSL_VZ_MOUNT_PATH")
                            .ok()
                            .map(|s| s.trim().to_string())
                            .filter(|s| !s.is_empty());
                        let (tag, host_path, guest_path) = if let Some(mp) = custom_mount {
                            ("project".into(), mp, "/mnt/project".into())
                        } else {
                            ("home".into(), user_home.clone(), user_home.clone())
                        };
                        mounts.push(vz::VzMount {
                            tag,
                            host_path,
                            guest_path,
                            read_only: extra.mount == "ro",
                        });
                    }
                    if let Ok(mac) = env::var("MACSL_VZ_MAC") {
                        let m = mac.trim();
                        if !m.is_empty() {
                            vz_extras.custom_mac = Some(vz::validate_mac_address(m)?);
                        }
                    }
                    if let Ok(v) = env::var("MACSL_VZ_BALLOON") {
                        vz_extras.balloon = v.trim() != "0";
                    }
                    if let Ok(v) = env::var("MACSL_VZ_AUDIO") {
                        vz_extras.audio = v.trim() != "0";
                    }
                    if let Ok(res) = env::var("MACSL_VZ_DISPLAY_RES") {
                        let r = res.trim();
                        if !r.is_empty() {
                            vz_extras.display_res = vz::parse_display_res(r)?;
                        }
                    }
                    if let Ok(v) = env::var("MACSL_VZ_HOST_ALIASES") {
                        vz_extras.host_aliases = v.trim() != "0";
                    }
                    if let Ok(v) = env::var("MACSL_VZ_GUEST_AGENT") {
                        vz_extras.install_guest_agent = v.trim() != "0";
                    }
                    if extra.shell != "default" {
                        vz_extras.user_shell = Some(extra.shell.to_string());
                    }
                    if let Ok(pk) = env::var("MACSL_VZ_SSH_PUBKEY") {
                        let p = pk.trim();
                        if !p.is_empty() {
                            vz_extras.extra_ssh_pubkey = Some(vz::validate_ssh_pubkey(p)?);
                        }
                    }
                    if let Ok(pkgs) = env::var("MACSL_VZ_PACKAGES") {
                        vz_extras.packages = vz::parse_package_list(&pkgs)?;
                    }
                    if let Ok(ports_raw) = env::var("MACSL_VZ_PORTS") {
                        for tok in ports_raw.split(',') {
                            let s = tok.trim();
                            if s.is_empty() {
                                continue;
                            }
                            let p: u16 = s
                                .parse()
                                .map_err(|_| format!("Invalid port forward '{s}'."))?;
                            if p < 1024 || matches!(p, 22 | 5901 | 6080) {
                                return Err(format!(
                                    "Port {p} is reserved or privileged; choose 1024–65535."
                                ));
                            }
                            if !initial_ports.contains(&p) {
                                initial_ports.push(p);
                            }
                        }
                    }
                }
                let create_req = backend::CreateRequest {
                    name,
                    template: &a[2],
                    cpus: a[3].parse().unwrap_or(2),
                    ram_gib: a[4].parse().unwrap_or(2),
                    disk_gib: a[5].parse().unwrap_or(24),
                    rosetta: extra.rosetta == "1",
                    nested: extra.nested == "1",
                    gui: extra.gui == "1",
                    network: extra.network,
                    dns: &extra.dns,
                    mounts: &mounts,
                    lima_args: &args,
                    vz_extras,
                };
                let res = backend.create(&ctx, &create_req);
                if !backend.exists(&ctx, name) {
                    let _ = fs::remove_file(&spec);
                }
                res?;
                for gport in initial_ports {
                    let _ = workflow::add_port_mapping(&root, &home, name, gport, None);
                }
                if kind == backend::BackendKind::Lima
                    && extra.network == "private"
                    && yaml.is_file()
                    && !yaml.is_symlink()
                {
                    let priv_block = "\nprovision:\n- mode: system\n  script: |\n    #!/bin/sh\n    ip route del default 2>/dev/null || true\n    ip -6 route del default 2>/dev/null || true\n";
                    if let Ok(existing_yaml) = fs::read_to_string(&yaml) {
                        if !existing_yaml.contains("ip route del default") {
                            let _ = fs::write(&yaml, format!("{existing_yaml}{priv_block}"));
                        }
                    }
                }
                return Ok(());
            }
            "edit" => {
                let user_home = env::var("HOME").map_err(|_| "No home folder".to_string())?;
                let (args, new_disk, extra) = edit_args(&a[1..], &user_home)?;
                let backend = ctx.for_machine(name);
                if !spec.is_file()
                    || !yaml.is_file()
                    || spec.is_symlink()
                    || home.join(name).is_symlink()
                {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                let existing = fs::read_to_string(&spec).map_err(|e| e.to_string())?;
                let parts: Vec<&str> = existing.trim().split('\t').collect();
                if parts.len() < 4 || !DISTROS.contains(&parts[0]) {
                    return Err("Machine profile is corrupted.".into());
                }
                if let Ok(old_disk) = parts[3].parse::<u32>() {
                    if new_disk < old_disk {
                        return Err(format!(
                            "Virtual disks cannot be shrunk below their current size ({old_disk} GiB)."
                        ));
                    }
                }
                if !verify_stopped(&bin, &home, name)? {
                    return Err("Stop the machine before editing its resources.".into());
                }
                let gui_flag = if a.len() >= 12 {
                    extra.gui
                } else if parts.get(10) == Some(&"1") {
                    "1"
                } else {
                    "0"
                };
                let edit_req = backend::EditRequest {
                    name,
                    cpus: a[2].parse().unwrap_or(2),
                    ram_gib: a[3].parse().unwrap_or(2),
                    disk_gib: new_disk,
                    rosetta: extra.rosetta == "1",
                    nested: extra.nested == "1",
                    gui: gui_flag == "1",
                    network: extra.network,
                    dns: &extra.dns,
                    mounts: &[],
                    lima_args: &args,
                };
                backend.edit(&ctx, &edit_req)?;
                let gui_port = if gui_flag == "1" {
                    gui_port_for(name)
                } else {
                    0
                };
                let desktop_val = if a.len() >= 13 {
                    extra.desktop
                } else if let Some(d) = parts.get(12) {
                    if DESKTOPS.contains(d) {
                        *d
                    } else {
                        "xfce"
                    }
                } else {
                    "xfce"
                };
                let net_val = if a.len() >= 14 {
                    extra.network
                } else if parts.get(13) == Some(&"private") {
                    "private"
                } else {
                    "internet"
                };
                let backend_suffix = if backend.kind() == backend::BackendKind::Vz {
                    format!("\t{}", backend.kind().as_str())
                } else {
                    String::new()
                };
                let updated = format!(
                    "{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}{}\n",
                    parts[0],
                    a[2],
                    a[3],
                    a[4],
                    extra.rosetta,
                    extra.nested,
                    extra.mount,
                    extra.shell,
                    extra.ssh_port,
                    extra.dns,
                    gui_flag,
                    gui_port,
                    desktop_val,
                    net_val,
                    backend_suffix
                );
                fs::write(&spec, updated).map_err(|e| e.to_string())?;
                return Ok(());
            }
            "clone" => {
                if a.len() != 3 || !valid(&a[2]) || a[2] == *name {
                    return Err("Enter a unique valid name for the cloned machine.".into());
                }
                let target_name = &a[2];
                let target_spec = root.join(format!("{target_name}.spec"));
                let target_yaml = home.join(target_name).join("lima.yaml");
                if !spec.is_file()
                    || !yaml.is_file()
                    || spec.is_symlink()
                    || home.join(name).is_symlink()
                {
                    return Err("Cannot verify the source machine.".into());
                }
                if target_spec.exists() || target_yaml.exists() {
                    return Err("An environment already uses this name.".into());
                }
                if !verify_stopped(&bin, &home, name)? {
                    return Err("Stop the machine before cloning it.".into());
                }
                let backend = ctx.for_machine(name);
                backend.clone_vm(&ctx, name, target_name)?;
                fs::copy(&spec, &target_spec).map_err(|e| e.to_string())?;
                return Ok(());
            }
            "reset" => {
                if a.len() != 4 || a[2] != "--confirm" || &a[3] != name {
                    return Err("Type the exact machine name to confirm factory reset.".into());
                }
                if !spec.is_file()
                    || !yaml.is_file()
                    || spec.is_symlink()
                    || home.join(name).is_symlink()
                {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                if !verify_stopped(&bin, &home, name)? {
                    return Err("Stop the machine before factory resetting it.".into());
                }
                let backend = ctx.for_machine(name);
                backend.reset(&ctx, name)?;
                return Ok(());
            }
            "status" if a.len() == 2 => {
                if let Ok(resp) = daemon::query(&root, &format!("status {name}")) {
                    print!("{resp}");
                    return Ok(());
                }
                let (st, diag) = daemon::reconcile_status(&root, &home, name);
                if diag.is_empty() {
                    println!("{}", st.as_str());
                } else {
                    println!("{}\t{diag}", st.as_str());
                }
                return Ok(());
            }
            "start" | "stop" | "restart" if a.len() == 2 => {
                if let Some(res) = daemon::try_lifecycle(&root, op, name) {
                    return res;
                }
                let backend = ctx.for_machine(name);
                if !backend.exists(&ctx, name) {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                return with_vm_lock(&root, name, || {
                    if op == "stop" {
                        daemon::save_state(&root, name, daemon::LifecycleState::Stopping, "");
                        let res = backend.stop(&ctx, name);
                        match &res {
                            Ok(()) => {
                                daemon::save_state(&root, name, daemon::LifecycleState::Stopped, "")
                            }
                            Err(e) => {
                                daemon::save_state(&root, name, daemon::LifecycleState::Failed, e)
                            }
                        }
                        return res;
                    }
                    if op == "restart" {
                        daemon::save_state(&root, name, daemon::LifecycleState::Starting, "");
                        let res = backend.restart(&ctx, name).and_then(|()| {
                            backend.wait_ready(&ctx, name, std::time::Duration::from_secs(60))
                        });
                        match &res {
                            Ok(()) => {
                                daemon::save_state(&root, name, daemon::LifecycleState::Ready, "")
                            }
                            Err(e) => {
                                daemon::save_state(&root, name, daemon::LifecycleState::Failed, e)
                            }
                        }
                        return res;
                    }
                    daemon::save_state(&root, name, daemon::LifecycleState::Starting, "");
                    let res = backend.start(&ctx, name).and_then(|()| {
                        backend.wait_ready(&ctx, name, std::time::Duration::from_secs(60))
                    });
                    match &res {
                        Ok(()) => {
                            daemon::save_state(&root, name, daemon::LifecycleState::Ready, "")
                        }
                        Err(e) => {
                            daemon::save_state(&root, name, daemon::LifecycleState::Failed, e)
                        }
                    }
                    res
                });
            }
            "delete" => {
                if a.len() != 4 || a[2] != "--confirm" || &a[3] != name {
                    return Err("Type the exact machine name to confirm deletion.".into());
                }
                let backend = ctx.for_machine(name);
                if !spec.is_file()
                    || !yaml.is_file()
                    || spec.is_symlink()
                    || home.join(name).is_symlink()
                {
                    return Err("Cannot verify the MAC-SL machine. Nothing was deleted.".into());
                }
                if !verify_stopped(&bin, &home, name)? {
                    return Err("The machine must be stopped before it can be deleted. Refresh its status and try again.".into());
                }
                backend.delete(&ctx, name)?;
                fs::remove_file(spec)
                    .map_err(|e| format!("Machine removed, but profile cleanup failed: {e}"))?;
                daemon::clear_state(&root, name);
                workflow::cleanup_vm_metadata(&root, name);
                let _ = fs::remove_file(root.join(format!("{name}.lock")));
                return Ok(());
            }
            "project-set" if (a.len() == 3 || a.len() == 4) => {
                let mode = a[2].as_str();
                if !matches!(mode, "none" | "ro" | "rw") {
                    return Err("Project mode must be none, ro, or rw.".into());
                }
                if !verify_stopped(&bin, &home, name)? {
                    return Err(
                        "Stop the machine before changing its shared project folder.".into(),
                    );
                }
                let canon = if mode == "none" {
                    None
                } else {
                    let raw = a.get(3).ok_or("Choose a host project folder.")?;
                    Some(workflow::validate_project_path(raw)?)
                };
                cmd.args(["edit", "-y", name]);
                match (mode, &canon) {
                    ("none", _) => cmd.arg("--mount-none"),
                    ("ro", Some(p)) => cmd
                        .arg("--mount-type=virtiofs")
                        .arg(format!("--mount-only={}", p.display())),
                    ("rw", Some(p)) => cmd
                        .arg("--mount-type=virtiofs")
                        .arg(format!("--mount-only={}:w", p.display())),
                    _ => unreachable!(),
                };
                let status = cmd.status().map_err(|e| e.to_string())?;
                if !status.success() {
                    return Err("Could not update shared project folder.".into());
                }
                workflow::save_project(&root, name, mode, canon.as_deref())?;
                if let Some(p) = canon {
                    println!("{mode}\t{}", p.display());
                } else {
                    println!("none");
                }
                return Ok(());
            }
            "desktop-repair" if a.len() == 2 => {
                if !ctx.for_machine(name).exists(&ctx, name) {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                let stripped = strip_legacy_gui_port_forward(&yaml)?;
                if stripped {
                    println!("Removed legacy public GUI port forward from lima.yaml.");
                }
                if !verify_stopped(&bin, &home, name)? {
                    let default_de = fs::read_to_string(&spec)
                        .ok()
                        .and_then(|s| s.trim().split('\t').nth(12).map(String::from))
                        .filter(|d| DESKTOPS.contains(&d.as_str()))
                        .unwrap_or_else(|| "xfce".into());
                    let exe = env::current_exe().map_err(|e| e.to_string())?;
                    let status = Command::new(exe)
                        .args(["desktop-setup", name, &default_de])
                        .status()
                        .map_err(|e| format!("Desktop repair failed: {e}"))?;
                    if !status.success() {
                        return Err("Desktop repair failed inside the Linux guest.".into());
                    }
                }
                println!("DESKTOP_REPAIRED");
                return Ok(());
            }
            "desktop-session" if a.len() == 2 => {
                use io::{Read, Write};
                use std::net::TcpListener;
                use std::process::Stdio;
                let backend = ctx.for_machine(name);
                let is_vz = backend.kind() == backend::BackendKind::Vz;
                let vm_dir = backend.vm_dir(&ctx, name);
                if !backend.exists(&ctx, name) {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                let use_vsock =
                    is_vz && vm_dir.join("agent.sock").exists() && !guest_client::is_disabled();
                if !use_vsock && !vm_dir.join("ssh.config").is_file() {
                    return Err(
                        "Start the machine before opening a private desktop session.".into(),
                    );
                }
                let pass = random_session_password()?;
                let rotate_script = r#"set -e
TARGET_USER="$(id -un)"
TARGET_HOME="$HOME"
if [ -f /etc/systemd/system/macsl-xvnc.service ]; then
  U="$(awk -F= '/^User=/{print $2;exit}' /etc/systemd/system/macsl-xvnc.service)"
  if [ -n "$U" ]; then
    TARGET_USER="$U"
    H="$(getent passwd "$U" | cut -d: -f6)"
    [ -n "$H" ] && TARGET_HOME="$H"
  fi
fi
VNCPASS="$(command -v vncpasswd || command -v tigervncpasswd || true)"
if [ -z "$VNCPASS" ]; then
  echo "vncpasswd not found; run desktop-repair first." >&2
  exit 1
fi
sudo mkdir -p "$TARGET_HOME/.vnc"
sudo chmod 0700 "$TARGET_HOME/.vnc"
sudo chown "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.vnc"
printf '%s\n' "$SESSION_PASS" | sudo -u "$TARGET_USER" "$VNCPASS" -f > /tmp/.macsl-pw.$$
sudo mv -f /tmp/.macsl-pw.$$ "$TARGET_HOME/.vnc/macsl.passwd"
sudo chown "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.vnc/macsl.passwd"
sudo chmod 0600 "$TARGET_HOME/.vnc/macsl.passwd"
"#;
                let apply_pass = |pw: &str| -> Result<()> {
                    let mut c = guest_sh_command(&root, &bin, &home, name);
                    c.current_dir(&root)
                        .stdin(Stdio::piped())
                        .stdout(Stdio::null())
                        .stderr(Stdio::piped());
                    let mut child = c.spawn().map_err(|e| format!("Session auth error: {e}"))?;
                    if let Some(mut stdin) = child.stdin.take() {
                        let header = format!("SESSION_PASS={}\n", sh_quote(pw));
                        let _ = stdin.write_all(header.as_bytes());
                        let _ = stdin.write_all(rotate_script.as_bytes());
                    }
                    let out = child
                        .wait_with_output()
                        .map_err(|e| format!("Session auth failed: {e}"))?;
                    if !out.status.success() {
                        let msg =
                            daemon::sanitize_diagnostic(&String::from_utf8_lossy(&out.stderr));
                        return Err(if msg.is_empty() {
                            "Could not rotate desktop session credential.".into()
                        } else {
                            msg
                        });
                    }
                    Ok(())
                };
                apply_pass(&pass)?;

                if use_vsock {
                    let listener = TcpListener::bind("127.0.0.1:0")
                        .map_err(|e| format!("Cannot allocate local tunnel port: {e}"))?;
                    let local_port = listener.local_addr().map_err(|e| e.to_string())?.port();
                    let stop = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
                    let stop_t = stop.clone();
                    let agent_sock = vm_dir.join("agent.sock");
                    let relay = std::thread::spawn(move || {
                        guest_client::run_vsock_desktop_tunnel(&agent_sock, listener, stop_t);
                    });
                    println!("SESSION\t{local_port}\t{pass}");
                    let _ = io::stdout().flush();

                    let mut buf = [0u8; 1];
                    let _ = io::stdin().read(&mut buf);
                    stop.store(true, std::sync::atomic::Ordering::Relaxed);
                    let _ = relay.join();
                    if let Ok(discard) = random_session_password() {
                        let _ = apply_pass(&discard);
                    }
                    return Ok(());
                }

                let local_port = {
                    let listener = TcpListener::bind("127.0.0.1:0")
                        .map_err(|e| format!("Cannot allocate local tunnel port: {e}"))?;
                    listener.local_addr().map_err(|e| e.to_string())?.port()
                };
                let alias = ssh_alias_from_config(&vm_dir, name);
                let mut tunnel = Command::new("/usr/bin/ssh")
                    .args([
                        "-F",
                        vm_dir.join("ssh.config").to_str().unwrap_or(""),
                        "-N",
                        "-o",
                        "ControlMaster=no",
                        "-o",
                        "ControlPath=none",
                        "-o",
                        "ControlPersist=no",
                        "-o",
                        "ExitOnForwardFailure=yes",
                        "-o",
                        "ServerAliveInterval=15",
                        "-o",
                        "ServerAliveCountMax=3",
                        "-o",
                        "StrictHostKeyChecking=yes",
                        "-o",
                        "ForwardAgent=no",
                        "-L",
                        &format!("127.0.0.1:{local_port}:127.0.0.1:6080"),
                        &alias,
                    ])
                    .stdin(Stdio::null())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .spawn()
                    .map_err(|e| format!("Failed to launch SSH desktop tunnel: {e}"))?;

                let mut ready = false;
                for _ in 0..20 {
                    if let Ok(Some(_)) = tunnel.try_wait() {
                        break;
                    }
                    if std::net::TcpStream::connect(("127.0.0.1", local_port)).is_ok() {
                        ready = true;
                        break;
                    }
                    std::thread::sleep(std::time::Duration::from_millis(150));
                }
                if !ready {
                    let _ = tunnel.kill();
                    let _ = tunnel.wait();
                    if let Ok(discard) = random_session_password() {
                        let _ = apply_pass(&discard);
                    }
                    return Err("Private SSH desktop tunnel failed to connect.".into());
                }

                println!("SESSION\t{local_port}\t{pass}");
                let _ = io::stdout().flush();

                // Block until parent closes stdin (view closed / re-attached / app quitting)
                let mut buf = [0u8; 1];
                let _ = io::stdin().read(&mut buf);

                let _ = tunnel.kill();
                let _ = tunnel.wait();
                if let Ok(discard) = random_session_password() {
                    let _ = apply_pass(&discard);
                }
                return Ok(());
            }
            "desktop-setup" if (2..=4).contains(&a.len()) => {
                use io::Write;
                use std::process::Stdio;
                let backend = ctx.for_machine(name);
                if !backend.exists(&ctx, name) {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                if backend.status(&ctx, name) != Some("Running")
                    && verify_stopped(&bin, &home, name)?
                {
                    return Err("Start the machine before launching the Linux desktop.".into());
                }
                let default_de = fs::read_to_string(&spec)
                    .ok()
                    .and_then(|s| s.trim().split('\t').nth(12).map(String::from))
                    .filter(|d| DESKTOPS.contains(&d.as_str()))
                    .unwrap_or_else(|| "xfce".into());
                let desktop_env = match a.get(2) {
                    Some(d) => parse_desktop(d)?,
                    None => parse_desktop(&default_de)?,
                };
                let gui_user = match a.get(3) {
                    Some(u) if !u.is_empty() => {
                        if !valid_linux_user(u) {
                            return Err("Invalid Linux username. Use 1–32 lowercase letters, digits, underscores or hyphens.".into());
                        }
                        u.as_str()
                    }
                    _ => "",
                };
                let gui_pass = env::var("MACSL_GUI_PASS").unwrap_or_default();
                let init_vnc_pass = random_session_password()?;
                let header = format!(
                    "GUI_DE={}\nGUI_USER={}\nGUI_PASS={}\nINIT_VNC_PASS={}\n",
                    sh_quote(desktop_env),
                    sh_quote(gui_user),
                    sh_quote(&gui_pass),
                    sh_quote(&init_vnc_pass)
                );
                let setup_script = r#"set -e
# 1. Optional Linux account & password (keeps desktop screen visible with auto-start)
TARGET_USER="$(id -un)"
if [ -n "$GUI_USER" ]; then
  if ! id "$GUI_USER" >/dev/null 2>&1; then
    sudo useradd -m -s /bin/bash "$GUI_USER"
    if getent group sudo >/dev/null 2>&1; then
      sudo usermod -aG sudo "$GUI_USER"
    elif getent group wheel >/dev/null 2>&1; then
      sudo usermod -aG wheel "$GUI_USER"
    fi
  fi
  TARGET_USER="$GUI_USER"
fi
if [ -n "$GUI_PASS" ]; then
  printf '%s:%s\n' "$TARGET_USER" "$GUI_PASS" | sudo chpasswd
fi
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
[ -n "$TARGET_HOME" ] || TARGET_HOME="$HOME"

# 2. Install selected desktop environment + Xvnc + noVNC only if missing
case "$GUI_DE" in
  gnome) DE_CHECK="gnome-session" ;;
  kde)   DE_CHECK="startplasma-x11" ;;
  *)     DE_CHECK="startxfce4" ;;
esac

if ! command -v "$DE_CHECK" >/dev/null 2>&1 || ! command -v Xvnc >/dev/null 2>&1 || ! command -v websockify >/dev/null 2>&1; then
  echo "[1/4] Preparing package manager…"
  if command -v apt-get >/dev/null 2>&1; then
    for _ in $(seq 1 90); do
      if ! sudo fuser /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock /var/cache/apt/archives/lock >/dev/null 2>&1 \
         && ! pgrep -x apt-get >/dev/null 2>&1 && ! pgrep -x dpkg >/dev/null 2>&1; then
        break
      fi
      echo "Waiting for background OS updates (apt/dpkg) to finish…"
      sleep 2
    done
    sudo DEBIAN_FRONTEND=noninteractive dpkg --configure -a >/dev/null 2>&1 || true
    sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -f -y >/dev/null 2>&1 || true
    echo "[2/4] Updating package index and installing $GUI_DE desktop…"
    sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 update -qq
    case "$GUI_DE" in
      gnome)
        sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y ubuntu-desktop-minimal gnome-terminal dbus-x11 x11-xserver-utils tigervnc-standalone-server novnc python3-websockify \
          || sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y gnome-core gnome-terminal dbus-x11 x11-xserver-utils tigervnc-standalone-server novnc python3-websockify \
          || sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y xfce4 xfce4-terminal dbus-x11 x11-xserver-utils tigervnc-standalone-server novnc python3-websockify
        ;;
      kde)
        sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y kde-plasma-desktop konsole dbus-x11 x11-xserver-utils tigervnc-standalone-server novnc python3-websockify \
          || sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y xfce4 xfce4-terminal dbus-x11 x11-xserver-utils tigervnc-standalone-server novnc python3-websockify
        ;;
      *)
        sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y xfce4 xfce4-terminal dbus-x11 x11-xserver-utils tigervnc-standalone-server novnc python3-websockify
        ;;
    esac
  elif command -v dnf >/dev/null 2>&1; then
    echo "[2/4] Installing $GUI_DE desktop via dnf…"
    case "$GUI_DE" in
      gnome) sudo dnf install -y @gnome-desktop tigervnc-server novnc python3-websockify xorg-x11-server-utils || sudo dnf install -y xfce4-session xfce4-terminal tigervnc-server novnc python3-websockify xorg-x11-server-utils ;;
      kde)   sudo dnf install -y @kde-desktop-environment tigervnc-server novnc python3-websockify xorg-x11-server-utils || sudo dnf install -y xfce4-session xfce4-terminal tigervnc-server novnc python3-websockify xorg-x11-server-utils ;;
      *)     sudo dnf install -y @xfce-desktop-environment tigervnc-server novnc python3-websockify xorg-x11-server-utils || sudo dnf install -y xfce4-session xfce4-terminal tigervnc-server novnc python3-websockify xorg-x11-server-utils ;;
    esac
  elif command -v pacman >/dev/null 2>&1; then
    echo "[2/4] Installing $GUI_DE desktop via pacman…"
    case "$GUI_DE" in
      gnome) sudo pacman -Sy --noconfirm gnome gnome-terminal tigervnc novnc python-websockify xorg-xset ;;
      kde)   sudo pacman -Sy --noconfirm plasma-desktop konsole tigervnc novnc python-websockify xorg-xset ;;
      *)     sudo pacman -Sy --noconfirm xfce4 xfce4-terminal tigervnc novnc python-websockify xorg-xset ;;
    esac
  elif command -v zypper >/dev/null 2>&1; then
    echo "[2/4] Installing $GUI_DE desktop via zypper…"
    case "$GUI_DE" in
      gnome) sudo zypper -n install -t pattern gnome && sudo zypper -n install tigervnc novnc python3-websockify ;;
      kde)   sudo zypper -n install -t pattern kde_plasma && sudo zypper -n install tigervnc novnc python3-websockify ;;
      *)     sudo zypper -n install -t pattern xfce && sudo zypper -n install tigervnc novnc python3-websockify ;;
    esac
  elif command -v apk >/dev/null 2>&1; then
    echo "[2/4] Installing XFCE4 desktop via apk…"
    sudo apk add xfce4 xfce4-terminal dbus-x11 tigervnc novnc py3-websockify xset
  elif command -v emerge >/dev/null 2>&1; then
    echo "Gentoo requires compiling desktop packages. Click 'Run in Terminal' to complete setup interactively." >&2; exit 1
  else
    echo "Unsupported package manager. Click 'Run in Terminal' to install a desktop interactively." >&2; exit 1
  fi
fi
echo "[3/4] Configuring private display bridge…"

NOVNC_DIR=""
for d in /usr/share/novnc /usr/share/webapps/novnc /usr/share/noVNC; do
  if [ -d "$d" ]; then NOVNC_DIR="$d"; break; fi
done
if [ -z "$NOVNC_DIR" ]; then
  echo "noVNC web directory not found." >&2; exit 1
fi

XVNC_BIN="$(command -v Xvnc)"
WS_BIN="$(command -v websockify)"
VNCPASS_BIN="$(command -v vncpasswd || command -v tigervncpasswd || true)"
if [ -z "$VNCPASS_BIN" ]; then
  echo "vncpasswd not found." >&2; exit 1
fi

# Configure private VNC auth file (0600, never exposed in args or URLs)
VNC_PASS_FILE="$TARGET_HOME/.vnc/macsl.passwd"
sudo mkdir -p "$TARGET_HOME/.vnc"
sudo chmod 0700 "$TARGET_HOME/.vnc"
sudo chown "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.vnc"
printf '%s\n' "$INIT_VNC_PASS" | sudo -u "$TARGET_USER" "$VNCPASS_BIN" -f > /tmp/.macsl-initpw.$$
sudo mv -f /tmp/.macsl-initpw.$$ "$VNC_PASS_FILE"
sudo chown "$TARGET_USER:$TARGET_USER" "$VNC_PASS_FILE"
sudo chmod 0600 "$VNC_PASS_FILE"

# 3. Write session launcher (disables idle blanking so the screen stays visible)
if [ "$GUI_DE" = "gnome" ]; then
  sudo mkdir -p "$TARGET_HOME/.config"
  printf 'yes\n' | sudo tee "$TARGET_HOME/.config/gnome-initial-setup-done" >/dev/null
  sudo chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.config" >/dev/null 2>&1 || true
fi

SESSION_CMD="exec dbus-launch --exit-with-session startxfce4"
case "$GUI_DE" in
  gnome)
    if [ -f /usr/share/gnome-session/sessions/ubuntu.session ]; then
      SESSION_CMD="export XDG_SESSION_TYPE=x11 GDK_BACKEND=x11 QT_QPA_PLATFORM=xcb XDG_CURRENT_DESKTOP=ubuntu:GNOME GNOME_SHELL_SESSION_MODE=ubuntu; [ -e /dev/dri/renderD128 ] || export LIBGL_ALWAYS_SOFTWARE=1; if command -v gsettings >/dev/null 2>&1; then gsettings set org.gnome.desktop.session idle-delay 0 >/dev/null 2>&1 || true; gsettings set org.gnome.desktop.screensaver lock-enabled false >/dev/null 2>&1 || true; gsettings set org.gnome.desktop.interface enable-animations false >/dev/null 2>&1 || true; fi; exec dbus-launch --exit-with-session gnome-session --session=ubuntu"
    else
      SESSION_CMD="export XDG_SESSION_TYPE=x11 GDK_BACKEND=x11 QT_QPA_PLATFORM=xcb XDG_CURRENT_DESKTOP=GNOME; [ -e /dev/dri/renderD128 ] || export LIBGL_ALWAYS_SOFTWARE=1; if command -v gsettings >/dev/null 2>&1; then gsettings set org.gnome.desktop.session idle-delay 0 >/dev/null 2>&1 || true; gsettings set org.gnome.desktop.screensaver lock-enabled false >/dev/null 2>&1 || true; gsettings set org.gnome.desktop.interface enable-animations false >/dev/null 2>&1 || true; fi; exec dbus-launch --exit-with-session gnome-session"
    fi
    ;;
  kde)
    SESSION_CMD="export XDG_SESSION_TYPE=x11 QT_QPA_PLATFORM=xcb; exec dbus-launch --exit-with-session startplasma-x11"
    ;;
esac

sudo tee /usr/local/bin/macsl-session.sh >/dev/null <<EOF
#!/bin/sh
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
export DISPLAY=:1
command -v xset >/dev/null 2>&1 && xset s off -dpms >/dev/null 2>&1 || true
$SESSION_CMD
EOF
sudo chmod 0755 /usr/local/bin/macsl-session.sh

# 4. Run as auto-healing systemd services (Restart=always) with 60fps Xvnc
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  if [ -f /tmp/macsl-xvnc.pid ]; then kill "$(cat /tmp/macsl-xvnc.pid)" >/dev/null 2>&1 || true; rm -f /tmp/macsl-xvnc.pid; fi
  if [ -f /tmp/macsl-novnc.pid ]; then kill "$(cat /tmp/macsl-novnc.pid)" >/dev/null 2>&1 || true; rm -f /tmp/macsl-novnc.pid; fi
  sudo pkill -x Xvnc >/dev/null 2>&1 || true
  sudo rm -f /tmp/.X1-lock /tmp/.X11-unix/X1

  sudo tee /etc/systemd/system/macsl-xvnc.service >/dev/null <<EOF
[Unit]
Description=MAC-SL Xvnc Display Server
After=network.target

[Service]
Type=simple
User=$TARGET_USER
Environment=HOME=$TARGET_HOME
Environment=USER=$TARGET_USER
WorkingDirectory=$TARGET_HOME
ExecStartPre=-/bin/rm -f /tmp/.X1-lock /tmp/.X11-unix/X1
ExecStart=$XVNC_BIN :1 -geometry 1440x900 -depth 24 -rfbport 5901 -localhost -SecurityTypes VncAuth -rfbauth $VNC_PASS_FILE -FrameRate 60 -CompareFB 1 -AlwaysShared -AcceptSetDesktopSize=1
Restart=always
RestartSec=1

[Install]
WantedBy=multi-user.target
EOF

  sudo tee /etc/systemd/system/macsl-desktop.service >/dev/null <<EOF
[Unit]
Description=MAC-SL Linux Desktop Session
After=macsl-xvnc.service
Requires=macsl-xvnc.service

[Service]
Type=simple
User=$TARGET_USER
Environment=HOME=$TARGET_HOME
Environment=USER=$TARGET_USER
Environment=DISPLAY=:1
WorkingDirectory=$TARGET_HOME
ExecStartPre=/bin/sleep 1
ExecStart=/usr/local/bin/macsl-session.sh
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF

  sudo tee /etc/systemd/system/macsl-novnc.service >/dev/null <<EOF
[Unit]
Description=MAC-SL WebSocket Display Bridge
After=macsl-xvnc.service
Requires=macsl-xvnc.service

[Service]
Type=simple
ExecStart=$WS_BIN --web=$NOVNC_DIR 127.0.0.1:6080 127.0.0.1:5901
Restart=always
RestartSec=1

[Install]
WantedBy=multi-user.target
EOF

  sudo systemctl daemon-reload
  sudo systemctl enable macsl-xvnc macsl-desktop macsl-novnc >/dev/null 2>&1 || true
  sudo systemctl restart macsl-xvnc macsl-novnc macsl-desktop
else
  if [ -f /tmp/macsl-xvnc.pid ]; then kill "$(cat /tmp/macsl-xvnc.pid)" >/dev/null 2>&1 || true; rm -f /tmp/macsl-xvnc.pid; fi
  if [ -f /tmp/macsl-novnc.pid ]; then kill "$(cat /tmp/macsl-novnc.pid)" >/dev/null 2>&1 || true; rm -f /tmp/macsl-novnc.pid; fi
  pkill -x Xvnc >/dev/null 2>&1 || true
  rm -f /tmp/.X1-lock /tmp/.X11-unix/X1
  nohup "$XVNC_BIN" :1 -geometry 1440x900 -depth 24 -rfbport 5901 -localhost -SecurityTypes VncAuth -rfbauth "$VNC_PASS_FILE" -FrameRate 60 -CompareFB 1 -AlwaysShared -AcceptSetDesktopSize=1 </dev/null >/tmp/macsl-xvnc.log 2>&1 &
  XVNC_PID=$!
  echo "$XVNC_PID" > /tmp/macsl-xvnc.pid
  sleep 1
  if ! kill -0 "$XVNC_PID" >/dev/null 2>&1; then
    echo "Xvnc failed to start:" >&2
    cat /tmp/macsl-xvnc.log >&2 || true
    exit 1
  fi
  DISPLAY=:1 nohup /usr/local/bin/macsl-session.sh </dev/null >/tmp/macsl-xfce.log 2>&1 &
  nohup "$WS_BIN" --web="$NOVNC_DIR" 127.0.0.1:6080 127.0.0.1:5901 </dev/null >/tmp/macsl-novnc.log 2>&1 &
  NOVNC_PID=$!
  echo "$NOVNC_PID" > /tmp/macsl-novnc.pid
fi

# 5. Wait up to 5 seconds for TCP port 6080 to accept connections
READY=0
if command -v python3 >/dev/null 2>&1; then
  for _ in $(seq 1 20); do
    if python3 -c "import socket; s=socket.create_connection(('127.0.0.1', 6080), 0.25); s.close()" >/dev/null 2>&1; then
      READY=1
      break
    fi
    sleep 0.25
  done
else
  sleep 2
  READY=1
fi
if [ "$READY" != "1" ]; then
  echo "Display bridge failed to listen on port 6080." >&2
  exit 1
fi
echo DESKTOP_READY
"#;
                let mut child = guest_sh_command(&root, &bin, &home, name)
                    .stdin(Stdio::piped())
                    .spawn()
                    .map_err(|e| format!("Desktop setup failed: {e}"))?;
                if let Some(mut stdin) = child.stdin.take() {
                    let _ = stdin.write_all(header.as_bytes());
                    let _ = stdin.write_all(setup_script.as_bytes());
                }
                let status = child
                    .wait()
                    .map_err(|e| format!("Desktop setup failed: {e}"))?;
                if !status.success() {
                    return Err("Desktop setup failed inside the Linux guest.".into());
                }
                return Ok(());
            }
            "llm-setup" if (3..=4).contains(&a.len()) => {
                use io::Write;
                use std::process::Stdio;
                let backend = ctx.for_machine(name);
                if !backend.exists(&ctx, name) {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                if backend.status(&ctx, name) != Some("Running")
                    && verify_stopped(&bin, &home, name)?
                {
                    return Err("Start the AI/LLM machine before installing a provider.".into());
                }
                let provider = parse_llm_provider(&a[2])?;
                let model = match a.get(3) {
                    Some(m) if !m.trim().is_empty() => parse_llm_model(m.trim())?,
                    _ => "",
                };
                let header = format!(
                    "LLM_PROVIDER={}\nLLM_MODEL={}\n",
                    sh_quote(provider),
                    sh_quote(model)
                );
                let script = r#"set -e
export DEBIAN_FRONTEND=noninteractive
wait_apt() {
  for _ in $(seq 1 90); do
    if ! sudo fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 \
       && ! sudo fuser /var/lib/apt/lists/lock >/dev/null 2>&1 \
       && ! sudo fuser /var/lib/dpkg/lock >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
}
if command -v apt-get >/dev/null 2>&1; then
  wait_apt
  sudo dpkg --configure -a >/dev/null 2>&1 || true
  if ! command -v curl >/dev/null 2>&1 || ! command -v zstd >/dev/null 2>&1 || ! command -v tar >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
    sudo apt-get -o DPkg::Lock::Timeout=300 update -y
    sudo apt-get -o DPkg::Lock::Timeout=300 install -y curl ca-certificates zstd tar python3 python3-venv python3-pip
  fi
elif command -v dnf >/dev/null 2>&1; then
  sudo dnf install -y curl ca-certificates zstd tar python3 python3-pip >/dev/null 2>&1 || true
elif command -v pacman >/dev/null 2>&1; then
  sudo pacman -Sy --noconfirm curl ca-certificates zstd tar python python-pip >/dev/null 2>&1 || true
elif command -v apk >/dev/null 2>&1; then
  sudo apk add --no-cache curl ca-certificates zstd tar python3 py3-pip >/dev/null 2>&1 || true
fi

if [ "$LLM_PROVIDER" = "ollama" ]; then
  if ! command -v ollama >/dev/null 2>&1; then
    echo "Installing Ollama (resumable verified archive download)..."
    TMP_ZST="/var/tmp/macsl-ollama-arm64.tar.zst"
    TMP_TGZ="/var/tmp/macsl-ollama-arm64.tgz"
    DOWNLOADED=""
    ARCH="$(uname -m)"
    case "$ARCH" in
      aarch64|arm64) OLLAMA_ARCH="arm64" ;;
      x86_64|amd64) OLLAMA_ARCH="amd64" ;;
      *) OLLAMA_ARCH="arm64" ;;
    esac

    download_resumable() {
      URL="$1"
      DEST="$2"
      TOTAL="$(curl -sIL --ipv4 --connect-timeout 12 "$URL" 2>/dev/null | awk 'tolower($1)=="content-length:"{v=$2} END{gsub(/\r/,"",v); print v+0}')"
      [ -z "$TOTAL" ] && TOTAL=0
      (
        while [ ! -f "${DEST}.done" ]; do
          if [ -f "$DEST" ]; then
            CUR="$(wc -c < "$DEST" 2>/dev/null || echo 0)"
            CUR="$(echo "$CUR" | tr -d '[:space:]')"
            if [ "$TOTAL" -gt 0 ] 2>/dev/null; then
              PCT=$(( CUR * 100 / TOTAL ))
              [ "$PCT" -gt 100 ] && PCT=100
              CUR_MB=$(( CUR / 1048576 ))
              TOT_MB=$(( TOTAL / 1048576 ))
              echo "PROGRESS:${PCT}:${CUR_MB} MB / ${TOT_MB} MB"
            else
              CUR_MB=$(( CUR / 1048576 ))
              echo "PROGRESS:-1:${CUR_MB} MB downloaded"
            fi
          fi
          sleep 2
        done
      ) &
      MON_PID=$!
      rm -f "${DEST}.done"
      OK=0
      for TRY in 1 2 3 4 5; do
        if curl -sSL --fail --ipv4 -C - --connect-timeout 20 --speed-limit 8192 --speed-time 45 -o "$DEST" "$URL"; then
          OK=1
          break
        fi
        RC=$?
        # HTTP 416 = already completely downloaded
        if [ "$RC" -eq 33 ] || [ "$RC" -eq 22 ]; then
          if [ -f "$DEST" ] && [ "$TOTAL" -gt 0 ] && [ "$(wc -c < "$DEST" | tr -d '[:space:]')" -ge "$TOTAL" ]; then
            OK=1
            break
          fi
        fi
        echo "Network hiccup (attempt $TRY/5), resuming download in 3s..."
        sleep 3
      done
      touch "${DEST}.done"
      wait "$MON_PID" 2>/dev/null || true
      rm -f "${DEST}.done"
      [ "$OK" = "1" ]
    }

    for URL in \
      "https://ollama.com/download/ollama-linux-${OLLAMA_ARCH}.tar.zst" \
      "https://github.com/ollama/ollama/releases/latest/download/ollama-linux-${OLLAMA_ARCH}.tar.zst"; do
      echo "Fetching $URL"
      if download_resumable "$URL" "$TMP_ZST"; then
        echo "Verifying archive integrity..."
        if zstd -t "$TMP_ZST" >/dev/null 2>&1; then
          DOWNLOADED="zst"
          break
        fi
        echo "Downloaded archive failed integrity check, clearing and retrying..." >&2
        rm -f "$TMP_ZST"
      fi
    done
    if [ "$DOWNLOADED" = "zst" ]; then
      echo "PROGRESS:100:Extracting Ollama..."
      sudo mkdir -p /usr/local
      sudo tar --zstd -xf "$TMP_ZST" -C /usr/local
      if [ ! -x /usr/local/bin/ollama ] && [ -x /usr/local/ollama ]; then
        sudo mv /usr/local/ollama /usr/local/bin/ollama
      fi
      rm -f "$TMP_ZST" "$TMP_TGZ"
    else
      for URL in \
        "https://ollama.com/download/ollama-linux-${OLLAMA_ARCH}.tgz" \
        "https://github.com/ollama/ollama/releases/latest/download/ollama-linux-${OLLAMA_ARCH}.tgz"; do
        echo "Fallback: fetching $URL"
        if download_resumable "$URL" "$TMP_TGZ"; then
          echo "Verifying archive integrity..."
          if gzip -t "$TMP_TGZ" >/dev/null 2>&1; then
            echo "PROGRESS:100:Extracting Ollama..."
            sudo mkdir -p /usr/local
            sudo tar -xzf "$TMP_TGZ" -C /usr/local
            DOWNLOADED="tgz"
            rm -f "$TMP_ZST" "$TMP_TGZ"
            break
          fi
          rm -f "$TMP_TGZ"
        fi
      done
    fi
    if ! command -v ollama >/dev/null 2>&1; then
      echo "Could not finish Ollama download. Partial file kept at /var/tmp so retrying resumes where it stopped." >&2
      exit 1
    fi
  else
    echo "Ollama already installed."
  fi
  if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    if ! id ollama >/dev/null 2>&1; then
      sudo useradd -r -s /bin/false -U -m -d /usr/share/ollama ollama >/dev/null 2>&1 || true
    fi
    OLLAMA_BIN="$(command -v ollama)"
    if [ ! -f /etc/systemd/system/ollama.service ]; then
      sudo tee /etc/systemd/system/ollama.service >/dev/null <<EOF
[Unit]
Description=Ollama Service
After=network-online.target

[Service]
ExecStart=${OLLAMA_BIN} serve
User=ollama
Group=ollama
Restart=always
RestartSec=3
Environment="OLLAMA_HOST=127.0.0.1:11434"

[Install]
WantedBy=default.target
EOF
    fi
    sudo mkdir -p /etc/systemd/system/ollama.service.d
    sudo tee /etc/systemd/system/ollama.service.d/macsl.conf >/dev/null <<'EOF'
[Service]
Environment="OLLAMA_HOST=127.0.0.1:11434"
EOF
    sudo systemctl daemon-reload
    sudo systemctl enable --now ollama >/dev/null 2>&1 || true
    sudo systemctl restart ollama
  else
    pkill -x ollama >/dev/null 2>&1 || true
    OLLAMA_HOST=127.0.0.1:11434 nohup ollama serve >/tmp/macsl-ollama.log 2>&1 </dev/null &
  fi
  READY=0
  for _ in $(seq 1 30); do
    if curl -fsS http://127.0.0.1:11434/api/tags >/dev/null 2>&1; then
      READY=1
      break
    fi
    sleep 0.5
  done
  if [ "$READY" != "1" ]; then
    echo "Ollama did not respond on 127.0.0.1:11434." >&2
    exit 1
  fi
  if [ -n "$LLM_MODEL" ]; then
    echo "Pulling starter model: $LLM_MODEL"
    ollama pull "$LLM_MODEL"
  fi
  echo LLM_READY_OLLAMA
elif [ "$LLM_PROVIDER" = "vllm" ]; then
  if command -v apt-get >/dev/null 2>&1 && ! python3 -m venv --help >/dev/null 2>&1; then
    wait_apt
    sudo apt-get -o DPkg::Lock::Timeout=300 install -y python3-venv python3-pip
  fi
  if [ ! -d /opt/macsl-vllm ]; then
    echo "Creating isolated vLLM environment..."
    sudo python3 -m venv /opt/macsl-vllm
    sudo chown -R "$(id -un):$(id -gn)" /opt/macsl-vllm
  fi
  if ! /opt/macsl-vllm/bin/python -c "import vllm" >/dev/null 2>&1; then
    echo "Installing vLLM (CPU/ARM64 — this may take several minutes)..."
    /opt/macsl-vllm/bin/pip install --upgrade pip >/dev/null 2>&1 || true
    VLLM_TARGET_DEVICE=cpu /opt/macsl-vllm/bin/pip install vllm || {
      echo "vLLM install failed on this guest architecture/OS. Ollama works natively on ARM64 Linux." >&2
      exit 1
    }
  fi
  sudo tee /usr/local/bin/macsl-vllm-serve.sh >/dev/null <<'EOF'
#!/bin/sh
MODEL="${1:-Qwen/Qwen2.5-0.5B-Instruct}"
pkill -f "vllm.entrypoints.openai.api_server" >/dev/null 2>&1 || true
nohup /opt/macsl-vllm/bin/python -m vllm.entrypoints.openai.api_server \
  --model "$MODEL" --host 127.0.0.1 --port 8000 --device cpu \
  >/tmp/macsl-vllm.log 2>&1 </dev/null &
EOF
  sudo chmod 0755 /usr/local/bin/macsl-vllm-serve.sh
  if [ -n "$LLM_MODEL" ]; then
    echo "Starting vLLM server with model: $LLM_MODEL"
    /usr/local/bin/macsl-vllm-serve.sh "$LLM_MODEL"
  fi
  echo LLM_READY_VLLM
fi
"#;
                let mut child = guest_sh_command(&root, &bin, &home, name)
                    .stdin(Stdio::piped())
                    .spawn()
                    .map_err(|e| format!("LLM setup failed: {e}"))?;
                if let Some(mut stdin) = child.stdin.take() {
                    let _ = stdin.write_all(header.as_bytes());
                    let _ = stdin.write_all(script.as_bytes());
                }
                let status = child.wait().map_err(|e| format!("LLM setup failed: {e}"))?;
                if !status.success() {
                    return Err(format!("{provider} setup failed inside the Linux guest."));
                }
                return Ok(());
            }
            "llm-status" if a.len() == 3 => {
                use io::Write;
                use std::process::Stdio;
                if !ctx.for_machine(name).exists(&ctx, name) {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                let provider = parse_llm_provider(&a[2])?;
                if verify_stopped(&bin, &home, name)? {
                    let port = if provider == "ollama" { 11434 } else { 8000 };
                    println!("UNKNOWN\tSTOPPED\t{port}\thttp://127.0.0.1:{port}");
                    return Ok(());
                }
                let header = format!("LLM_PROVIDER={}\n", sh_quote(provider));
                let script = r#"if [ "$LLM_PROVIDER" = "ollama" ]; then
  INST="MISSING"; command -v ollama >/dev/null 2>&1 && INST="INSTALLED"
  RUN="STOPPED"
  if command -v curl >/dev/null 2>&1 && curl -fsS --max-time 1.5 http://127.0.0.1:11434/api/tags >/dev/null 2>&1; then
    RUN="RUNNING"
  fi
  printf '%s\t%s\t11434\thttp://127.0.0.1:11434\n' "$INST" "$RUN"
else
  INST="MISSING"; [ -x /opt/macsl-vllm/bin/python ] && /opt/macsl-vllm/bin/python -c "import vllm" >/dev/null 2>&1 && INST="INSTALLED"
  RUN="STOPPED"
  if command -v curl >/dev/null 2>&1 && curl -fsS --max-time 1.5 http://127.0.0.1:8000/v1/models >/dev/null 2>&1; then
    RUN="RUNNING"
  fi
  printf '%s\t%s\t8000\thttp://127.0.0.1:8000/v1\n' "$INST" "$RUN"
fi
"#;
                let mut child = guest_sh_command(&root, &bin, &home, name)
                    .stdin(Stdio::piped())
                    .spawn()
                    .map_err(|e| format!("LLM status check failed: {e}"))?;
                if let Some(mut stdin) = child.stdin.take() {
                    let _ = stdin.write_all(header.as_bytes());
                    let _ = stdin.write_all(script.as_bytes());
                }
                let status = child
                    .wait()
                    .map_err(|e| format!("LLM status check failed: {e}"))?;
                if !status.success() {
                    return Err("Could not query LLM status inside guest.".into());
                }
                return Ok(());
            }
            "llm-models" if a.len() == 3 => {
                use io::Write;
                use std::process::Stdio;
                if !ctx.for_machine(name).exists(&ctx, name) {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                let provider = parse_llm_provider(&a[2])?;
                if verify_stopped(&bin, &home, name)? {
                    return Err("Start the AI/LLM machine first.".into());
                }
                let header = format!("LLM_PROVIDER={}\n", sh_quote(provider));
                let script = r#"python3 - <<'PY'
import json, os, urllib.request
provider = os.environ.get("LLM_PROVIDER", "ollama")
try:
    if provider == "ollama":
        with urllib.request.urlopen("http://127.0.0.1:11434/api/tags", timeout=3) as r:
            data = json.loads(r.read().decode("utf-8"))
        for m in data.get("models", []):
            name = m.get("name", "")
            size = int(m.get("size", 0))
            mb = f"{size / (1024**3):.1f} GB" if size >= 1024**3 else f"{size / (1024**2):.0f} MB"
            if name:
                print(f"{name}\t{mb}")
    else:
        with urllib.request.urlopen("http://127.0.0.1:8000/v1/models", timeout=3) as r:
            data = json.loads(r.read().decode("utf-8"))
        for m in data.get("data", []):
            mid = m.get("id", "")
            if mid:
                print(f"{mid}\tvLLM")
except Exception:
    pass
PY
"#;
                let mut child = guest_sh_command(&root, &bin, &home, name)
                    .stdin(Stdio::piped())
                    .spawn()
                    .map_err(|e| format!("Could not list LLM models: {e}"))?;
                if let Some(mut stdin) = child.stdin.take() {
                    let _ = stdin.write_all(header.as_bytes());
                    let _ = stdin.write_all(script.as_bytes());
                }
                let status = child
                    .wait()
                    .map_err(|e| format!("Could not list LLM models: {e}"))?;
                if !status.success() {
                    return Err("Could not list models inside guest.".into());
                }
                return Ok(());
            }
            "llm-pull" if a.len() == 4 => {
                use io::Write;
                use std::process::Stdio;
                if !ctx.for_machine(name).exists(&ctx, name) {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                if verify_stopped(&bin, &home, name)? {
                    return Err("Start the AI/LLM machine first.".into());
                }
                let provider = parse_llm_provider(&a[2])?;
                let model = parse_llm_model(&a[3])?;
                let header = format!(
                    "LLM_PROVIDER={}\nLLM_MODEL={}\n",
                    sh_quote(provider),
                    sh_quote(model)
                );
                let script = r#"set -e
if [ "$LLM_PROVIDER" = "ollama" ]; then
  ollama pull "$LLM_MODEL"
else
  if [ -x /usr/local/bin/macsl-vllm-serve.sh ]; then
    /usr/local/bin/macsl-vllm-serve.sh "$LLM_MODEL"
    echo "Launching vLLM with $LLM_MODEL"
  else
    echo "vLLM is not installed yet." >&2
    exit 1
  fi
fi
"#;
                let mut child = guest_sh_command(&root, &bin, &home, name)
                    .stdin(Stdio::piped())
                    .spawn()
                    .map_err(|e| format!("Model pull failed: {e}"))?;
                if let Some(mut stdin) = child.stdin.take() {
                    let _ = stdin.write_all(header.as_bytes());
                    let _ = stdin.write_all(script.as_bytes());
                }
                let status = child
                    .wait()
                    .map_err(|e| format!("Model pull failed: {e}"))?;
                if !status.success() {
                    return Err(format!("Failed to pull {model}."));
                }
                return Ok(());
            }
            "llm-rm" if a.len() == 4 => {
                use io::Write;
                use std::process::Stdio;
                if !ctx.for_machine(name).exists(&ctx, name) {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                if verify_stopped(&bin, &home, name)? {
                    return Err("Start the AI/LLM machine first.".into());
                }
                let provider = parse_llm_provider(&a[2])?;
                let model = parse_llm_model(&a[3])?;
                if provider != "ollama" {
                    return Err("Model removal is supported for Ollama.".into());
                }
                let header = format!("LLM_MODEL={}\n", sh_quote(model));
                let script = "set -e\nollama rm \"$LLM_MODEL\"\n";
                let mut child = guest_sh_command(&root, &bin, &home, name)
                    .stdin(Stdio::piped())
                    .spawn()
                    .map_err(|e| format!("Model remove failed: {e}"))?;
                if let Some(mut stdin) = child.stdin.take() {
                    let _ = stdin.write_all(header.as_bytes());
                    let _ = stdin.write_all(script.as_bytes());
                }
                let status = child
                    .wait()
                    .map_err(|e| format!("Model remove failed: {e}"))?;
                if !status.success() {
                    return Err(format!("Failed to remove {model}."));
                }
                return Ok(());
            }
            "llm-prompt" if a.len() == 4 => {
                use io::{Read, Write};
                use std::process::Stdio;
                if !ctx.for_machine(name).exists(&ctx, name) {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                if verify_stopped(&bin, &home, name)? {
                    return Err("Start the AI/LLM machine first.".into());
                }
                let provider = parse_llm_provider(&a[2])?;
                let model = parse_llm_model(&a[3])?;
                let mut prompt_buf = String::new();
                io::stdin()
                    .take(65_536)
                    .read_to_string(&mut prompt_buf)
                    .map_err(|e| format!("Could not read prompt: {e}"))?;
                if prompt_buf.trim().is_empty() {
                    return Err("Prompt cannot be empty.".into());
                }
                let prompt_b64 = base64_encode(prompt_buf.as_bytes());
                let header = format!(
                    "LLM_PROVIDER={}\nLLM_MODEL={}\nLLM_PROMPT_B64={}\n",
                    sh_quote(provider),
                    sh_quote(model),
                    sh_quote(&prompt_b64)
                );
                let script = r#"python3 - <<'PY'
import base64, json, os, time, urllib.request
provider = os.environ["LLM_PROVIDER"]
model = os.environ["LLM_MODEL"]
prompt = base64.b64decode(os.environ["LLM_PROMPT_B64"]).decode("utf-8", errors="replace")
t0 = time.monotonic()
try:
    if provider == "ollama":
        body = json.dumps({"model": model, "prompt": prompt, "stream": False}).encode("utf-8")
        req = urllib.request.Request(
            "http://127.0.0.1:11434/api/generate",
            data=body,
            headers={"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=180) as r:
            data = json.loads(r.read().decode("utf-8"))
        ms = int((time.monotonic() - t0) * 1000)
        tokens = int(data.get("eval_count") or 0)
        eval_ns = int(data.get("eval_duration") or 0)
        tps = round(tokens / (eval_ns / 1e9), 1) if eval_ns > 0 else (round(tokens / max(0.05, ms / 1000.0), 1) if tokens > 0 else 0.0)
        print(json.dumps({"ok": True, "response": data.get("response", ""), "latency_ms": ms, "tokens": tokens, "tok_per_sec": tps}))
    else:
        body = json.dumps({"model": model, "messages": [{"role": "user", "content": prompt}], "max_tokens": 512}).encode("utf-8")
        req = urllib.request.Request(
            "http://127.0.0.1:8000/v1/chat/completions",
            data=body,
            headers={"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=180) as r:
            data = json.loads(r.read().decode("utf-8"))
        ms = int((time.monotonic() - t0) * 1000)
        text = data.get("choices", [{}])[0].get("message", {}).get("content", "")
        tokens = int(data.get("usage", {}).get("completion_tokens") or 0)
        tps = round(tokens / max(0.05, ms / 1000.0), 1) if tokens > 0 else 0.0
        print(json.dumps({"ok": True, "response": text, "latency_ms": ms, "tokens": tokens, "tok_per_sec": tps}))
except Exception as e:
    print(json.dumps({"ok": False, "error": str(e)}))
    raise SystemExit(1)
PY
"#;
                let mut child = guest_sh_command(&root, &bin, &home, name)
                    .stdin(Stdio::piped())
                    .spawn()
                    .map_err(|e| format!("Prompt execution failed: {e}"))?;
                if let Some(mut stdin) = child.stdin.take() {
                    let _ = stdin.write_all(header.as_bytes());
                    let _ = stdin.write_all(script.as_bytes());
                }
                let status = child
                    .wait()
                    .map_err(|e| format!("Prompt execution failed: {e}"))?;
                if !status.success() {
                    return Err("LLM prompt request failed.".into());
                }
                return Ok(());
            }
            "stats" if a.len() == 2 => {
                let backend = ctx.for_machine(name);
                if let Some((pid, rss, cpu_ns, threads)) = backend.stats(&ctx, name) {
                    println!("{pid}\t{rss}\t{cpu_ns}\t{threads}");
                } else {
                    println!("stopped");
                }
                return Ok(());
            }
            "prefetch" if a.len() == 2 => {
                let backend = ctx.for_machine(name);
                if backend.kind() == backend::BackendKind::Vz {
                    let spec_text = fs::read_to_string(&spec).unwrap_or_default();
                    let template = spec_text.trim().split('\t').next().unwrap_or("debian-13");
                    let entry = catalog::lookup(template).ok_or_else(|| {
                        format!("Template '{template}' is not yet in the native VZ catalog.")
                    })?;
                    let image_path = fastpath::fetch_native_image(&root, entry)?;
                    let base_raw = image_path.with_file_name("base.raw");
                    vz::ensure_golden_base_raw(&image_path, &base_raw)?;
                    let vz_dir = root.join("vz").join(name);
                    let disk_raw = vz_dir.join("disk.raw");
                    if disk_raw.exists() {
                        let _ = fs::remove_file(&disk_raw);
                    }
                    vz::clone_or_copy(&base_raw, &disk_raw)?;
                    if let Ok(cfg_text) = fs::read_to_string(vz_dir.join("config.json")) {
                        if let Some(gib) = vz::parse_config_field_str(&cfg_text, "diskGiB")
                            .and_then(|s| s.parse::<u64>().ok())
                        {
                            let _ = vz::ensure_sparse_raw_disk(&disk_raw, gib);
                        }
                    }
                    return Ok(());
                }
                if !ctx.for_machine(name).exists(&ctx, name) {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                return fastpath::prefetch_image(&yaml, &cache_dir);
            }
            "shell" | "tty" => {
                let backend = ctx.for_machine(name);
                return backend.shell(&ctx, name, &a[2..], op == "tty");
            }
            _ => return Err(USAGE.into()),
        }
    }
    if op == "list" {
        use io::Write;
        // Fast native Rust path: check ha.pid / vz.pid / ssh.config in <1ms without spawning Go limactl.
        let mut fast_rows: Option<Vec<(String, &'static str, String)>> = Some(Vec::new());
        if let Ok(entries) = fs::read_dir(&root) {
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
                let backend = ctx.for_machine(stem);
                if !backend.exists(&ctx, stem) {
                    continue;
                }
                if backend.status(&ctx, stem).is_some() {
                    let (status, _) = daemon::reconcile_status(&root, &home, stem);
                    if let Ok(spec_text) = fs::read_to_string(&path) {
                        if let Some(ref mut rows) = fast_rows {
                            rows.push((
                                stem.to_string(),
                                status.as_str(),
                                spec_text.trim().to_string(),
                            ));
                        }
                    }
                } else {
                    fast_rows = None;
                    break;
                }
            }
        } else {
            fast_rows = None;
        }
        if let Some(mut rows) = fast_rows {
            rows.sort_by(|a, b| a.0.cmp(&b.0));
            let mut stdout = io::BufWriter::new(io::stdout().lock());
            for (name, status, spec) in rows {
                let _ = writeln!(stdout, "{name}\t{status}\t{spec}");
            }
            let _ = stdout.flush();
            return Ok(());
        }
        let out = cmd.output().map_err(|e| e.to_string())?;
        if !out.status.success() {
            return Err(String::from_utf8_lossy(&out.stderr).into_owned());
        }
        let mut stdout = io::BufWriter::new(io::stdout().lock());
        for line in String::from_utf8_lossy(&out.stdout).lines() {
            if let Some((name, status)) = line.split_once('\t') {
                if !valid(name) {
                    continue;
                }
                if let Ok(spec) = fs::read_to_string(root.join(format!("{name}.spec"))) {
                    let _ = writeln!(stdout, "{name}\t{status}\t{}", spec.trim());
                }
            }
        }
        let _ = stdout.flush();
        return Ok(());
    }
    Err(cmd.exec().to_string())
}
#[cfg(target_os = "macos")]
extern "C" {
    fn setsid() -> i32;
    fn ioctl(fd: i32, request: u64, ...) -> i32;
    fn flock(fd: i32, operation: i32) -> i32;
}
fn main() -> ExitCode {
    if env::args_os().nth(1).is_some_and(|a| a == "catalog") && env::args_os().len() == 2 {
        use io::Write;
        let _ = io::stdout().lock().write_all(CATALOG_OUTPUT);
        return ExitCode::SUCCESS;
    }
    match run(&env::args().skip(1).collect::<Vec<_>>()) {
        Ok(()) => ExitCode::SUCCESS,
        Err(msg) => {
            eprintln!("{msg}");
            ExitCode::FAILURE
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn names() {
        for bad in ["", "/tmp", "-f", "../x", "a;cmd", "1x", "a b", "x\ny"] {
            assert!(!valid(bad))
        }
        assert!(valid("lab-3"))
    }
    #[test]
    fn ssh_destinations() {
        for host in ["example.org", "127.0.0.1", "2001:db8::1", "lab_vm"] {
            let command = ssh_command(host, "dev", "2222").unwrap();
            let args = command
                .get_args()
                .map(|s| s.to_str().unwrap())
                .collect::<Vec<_>>();
            assert!(args.ends_with(&["-p", "2222", "-l", "dev", "--", host]));
        }
        assert!(ssh_command("localhost", "", "22").is_ok());
        for host in [
            "-oProxyCommand=bad",
            "host x",
            "x;cmd",
            "a@b",
            "999.1.2.3",
            "a/b",
            "",
        ] {
            assert!(ssh_command(host, "", "22").is_err());
        }
        for user in ["-F", "hi there", "bad\nuser", "a@b"] {
            assert!(ssh_command("localhost", user, "22").is_err());
        }
        for port in ["-1", "0", "65536", "22 -v"] {
            assert!(ssh_command("localhost", "dev", port).is_err());
        }
    }
    #[test]
    fn openssh_parses_destination_offline() {
        let cmd = ssh_command("192.0.2.1", "demo", "2222").unwrap();
        let output = Command::new(cmd.get_program())
            .args(["-G", "-F", "/dev/null"])
            .args(cmd.get_args())
            .output()
            .unwrap();
        assert!(output.status.success());
        let settings = String::from_utf8(output.stdout).unwrap();
        for expected in [
            "user demo",
            "hostname 192.0.2.1",
            "port 2222",
            "stricthostkeychecking ask",
            "forwardagent no",
        ] {
            assert!(
                settings.lines().any(|s| s == expected),
                "Missing {expected}"
            );
        }
    }
    #[test]
    fn profiles() {
        let mut a = ["linux", "debian-13", "2", "2", "32"].map(String::from);
        let (args, _) = config(&a, "/Users/demo").unwrap();
        for flag in [
            "--vm-type=vz",
            "--mount-none",
            "--arch=aarch64",
            "template:debian-13",
        ] {
            assert!(args.contains(&flag.to_string()))
        }
        a[2] = "0".into();
        assert!(config(&a, "/Users/demo").is_err());
        a[2] = "4".into();
        a[1] = "https://example.org".into();
        assert!(config(&a, "/Users/demo").is_err());
    }
    #[test]
    fn private_network_flag_and_validation() {
        let priv_args = [
            "secbox",
            "debian-13",
            "2",
            "2",
            "24",
            "0",
            "0",
            "none",
            "default",
            "0",
            "auto",
            "0",
            "xfce",
            "private",
        ]
        .map(String::from);
        let (args, extra) = config(&priv_args, "/Users/demo").unwrap();
        assert_eq!(extra.network, "private");
        assert!(args.contains(&"--set=.hostResolver.enabled=false".to_string()));
        let mut bad = priv_args.clone();
        bad[13] = "lan-only".into();
        assert!(config(&bad, "/Users/demo").is_err());
    }
    #[test]
    fn edit_validation() {
        let a = [
            "linux", "4", "8", "64", "1", "0", "ro", "/bin/zsh", "2222", "1.1.1.1",
        ]
        .map(String::from);
        let (args, disk, _) = edit_args(&a, "/Users/demo").unwrap();
        assert_eq!(disk, 64);
        for flag in [
            "--cpus=4",
            "--memory=8",
            "--disk=64",
            "--rosetta=true",
            "--nested-virt=false",
            "--mount-type=virtiofs",
            "--mount-only=/Users/demo",
            "--shell=/bin/zsh",
            "--ssh-port=2222",
            "--dns=1.1.1.1",
        ] {
            assert!(args.contains(&flag.to_string()), "Missing {flag}");
        }
        let none = ["linux", "2", "4", "24", "0", "1", "none"].map(String::from);
        let (args_none, _, _) = edit_args(&none, "/Users/demo").unwrap();
        assert!(args_none.contains(&"--mount-none".to_string()));
        assert!(args_none.contains(&"--nested-virt=true".to_string()));
        let bad_mount = ["linux", "2", "4", "24", "0", "0", "invalid"].map(String::from);
        assert!(edit_args(&bad_mount, "/Users/demo").is_err());
        let bad_rosetta = ["linux", "2", "4", "24", "2", "0", "none"].map(String::from);
        assert!(edit_args(&bad_rosetta, "/Users/demo").is_err());
        let bad_dns = [
            "linux",
            "2",
            "4",
            "24",
            "0",
            "0",
            "none",
            "default",
            "0",
            "not-an-ip",
        ]
        .map(String::from);
        assert!(edit_args(&bad_dns, "/Users/demo").is_err());
    }
    #[test]
    fn catalog_output_matches_distros() {
        let expected = format!("{}\n", DISTROS.join("\n"));
        assert_eq!(CATALOG_OUTPUT, expected.as_bytes());
    }
    #[test]
    fn gui_mode_keeps_display_private_without_video_or_port_forward() {
        let a = [
            "desktop-vm",
            "ubuntu-24.04",
            "4",
            "4",
            "48",
            "0",
            "0",
            "none",
            "default",
            "0",
            "auto",
            "1",
        ]
        .map(String::from);
        let (args, extra) = config(&a, "/Users/demo").unwrap();
        assert_eq!(extra.gui, "1");
        let port = gui_port_for("desktop-vm");
        assert!((6080..6180).contains(&port));
        assert!(!args.contains(&"--video=true".to_string()));
        assert!(!args.iter().any(|x| x.starts_with("--port-forward=")));

        // Invalid GUI flag is rejected
        let mut bad = a.clone();
        bad[11] = "2".into();
        assert!(config(&bad, "/Users/demo").is_err());
    }
    #[test]
    fn random_password_and_legacy_port_strip() {
        let p1 = random_session_password().unwrap();
        let p2 = random_session_password().unwrap();
        assert_eq!(p1.len(), 12);
        assert_eq!(p2.len(), 12);
        assert_ne!(p1, p2);

        let tmp = std::env::temp_dir().join(format!("macsl-yaml-{}", std::process::id()));
        fs::write(
            &tmp,
            "cpus: 2\nportForwards:\n- guestPort: \"6080\"\n  hostPort: \"6118\"\ndisk: 24GiB\n",
        )
        .unwrap();
        assert!(strip_legacy_gui_port_forward(&tmp).unwrap());
        let after = fs::read_to_string(&tmp).unwrap();
        assert!(!after.contains("6080"));
        assert!(!after.contains("6118"));
        assert!(!after.contains("portForwards:"));
        assert!(after.contains("disk: 24GiB"));
        let _ = fs::remove_file(&tmp);
    }
    #[test]
    fn desktop_env_and_linux_user_validation() {
        for de in ["xfce", "gnome", "kde"] {
            let a = [
                "desk-vm",
                "ubuntu-24.04",
                "4",
                "6",
                "48",
                "0",
                "0",
                "none",
                "default",
                "0",
                "auto",
                "1",
                de,
            ]
            .map(String::from);
            let (_, extra) = config(&a, "/Users/demo").unwrap();
            assert_eq!(extra.desktop, de);
        }
        let bad_de = [
            "desk-vm",
            "ubuntu-24.04",
            "4",
            "6",
            "48",
            "0",
            "0",
            "none",
            "default",
            "0",
            "auto",
            "1",
            "invalid",
        ]
        .map(String::from);
        assert!(config(&bad_de, "/Users/demo").is_err());

        for ok in ["dev", "alice_1", "_svc", "user-2"] {
            assert!(valid_linux_user(ok), "expected valid: {ok}");
        }
        for bad in ["", "1abc", "Bad", "a;id", "a b", "../x"] {
            assert!(!valid_linux_user(bad), "expected invalid: {bad}");
        }
    }

    #[test]
    fn llm_provider_and_model_validation() {
        assert_eq!(parse_llm_provider("ollama").unwrap(), "ollama");
        assert_eq!(parse_llm_provider("vllm").unwrap(), "vllm");
        for bad in ["", "llamacpp", "localai", "openai", "ollama;id"] {
            assert!(parse_llm_provider(bad).is_err(), "expected invalid: {bad}");
        }
        for ok in [
            "qwen2.5:0.5b",
            "llama3.2:1b",
            "deepseek-r1:1.5b",
            "Qwen/Qwen2.5-0.5B-Instruct",
        ] {
            assert!(parse_llm_model(ok).is_ok(), "expected valid: {ok}");
        }
        for bad in ["", "-rm", "model name", "a;ls", "a$(id)", "a'b"] {
            assert!(parse_llm_model(bad).is_err(), "expected invalid: {bad}");
        }
        assert_eq!(base64_encode(b"hello"), "aGVsbG8=");
        assert_eq!(base64_encode(b"MAC-SL"), "TUFDLVNM");
        assert!(which_in_path("sh").is_some());
        assert!(which_in_path("macsl-definitely-missing-binary").is_none());
    }
}
