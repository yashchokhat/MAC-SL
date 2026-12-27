// MAC-SL's process boundary. Only known templates and validated arguments reach Lima.
mod checkpoint;
mod daemon;
mod fastpath;
mod labs;
mod qcow2;
mod sha256;
mod vz;
mod workflow;

use std::{
    env, fs, io,
    os::unix::{fs::DirBuilderExt, process::CommandExt},
    path::PathBuf,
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
const USAGE: &str = "msl list | status NAME | default [NAME] | run [NAME] -- CMD... | ssh-config NAME [--apply] | install-cli | cli-status | host-resources | lab presets|preview|apply|export ... | checkpoint create|list|restore|delete ... | project-get NAME | project-set NAME none|ro|rw [PATH] | ports NAME | port-add NAME GUEST_PORT [HOST_PORT] | port-remove NAME GUEST_PORT | create NAME TEMPLATE CPUS RAM_GIB DISK_GIB [ROSETTA NESTED MOUNT [SHELL SSH_PORT DNS [GUI [DESKTOP [NETWORK]]]]] | edit NAME CPUS RAM_GIB DISK_GIB ROSETTA NESTED MOUNT [SHELL SSH_PORT DNS [GUI [DESKTOP [NETWORK]]]] | clone OLD NEW | reset NAME --confirm NAME | start NAME | stop NAME | restart NAME | delete NAME --confirm NAME | desktop-setup NAME [DESKTOP] [USERNAME] | desktop-session NAME | desktop-repair NAME | shell [NAME] [COMMAND ...] | ssh HOST USER PORT | stats [NAME] | prefetch NAME | vz-check | vz-init NAME TEMPLATE CPUS RAM_GIB DISK_GIB [ROSETTA NESTED] | vz-run NAME | vz-console NAME | vz-snapshot OLD NEW | vz-unpack QCOW2 RAW [SIZE_GIB] | vz-prepare NAME QCOW2 | vz-pause NAME | vz-reclaim NAME | vz-stop NAME | daemon | query CMD | info | prune | catalog";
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
                if !verify_stopped(&bin, &home, &a[2])? {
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
        let vm_dir = home.join(&name);
        if !vm_dir.join("lima.yaml").is_file() {
            return Err(format!("Machine '{name}' does not exist."));
        }
        // Auto-start stopped VM through the same readiness check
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
        let remote_cmdline = workflow::build_remote_argv(cmd_args);
        if let Some(mut ssh_cmd) = fastpath::direct_ssh_command(&vm_dir, &name, cmd_args, false) {
            let status = ssh_cmd.status().map_err(|e| e.to_string())?;
            std::process::exit(status.code().unwrap_or(1));
        }
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let bin = exe.parent().unwrap().join("limactl");
        let status = Command::new(bin)
            .env("LIMA_HOME", &home)
            .env("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")
            .env_remove("LIMA_TEMPLATES_PATH")
            .env_remove("SSH")
            .args(["shell", &name, "--", "sh", "-c", &remote_cmdline])
            .status()
            .map_err(|e| e.to_string())?;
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
        if !(a.len() == 6 || a.len() == 8) || !valid(&a[1]) || !DISTROS.contains(&a[2].as_str()) {
            return Err(USAGE.into());
        }
        let (cpus, ram, disk) = check_resources(&a[3], &a[4], &a[5])?;
        let rosetta = a.get(6).map(String::as_str) == Some("1");
        let nested = a.get(7).map(String::as_str) == Some("1");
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
            },
        );
    }
    if op == "vz-run" {
        let name = a.get(1).filter(|v| valid(v)).ok_or(USAGE)?;
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let runner = exe.parent().unwrap().join("msl-vz");
        let vm_dir = root.join("vz").join(name);
        if !vm_dir.join("config.json").is_file() {
            return Err("Native VZ machine not found. Run `msl vz-init` first.".into());
        }
        return vz::spawn_vz_runner(&runner, &vm_dir);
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
    let bin = exe.parent().unwrap().join("limactl");
    if !bin.is_file() {
        return Err("The bundled Linux runtime is missing. Rebuild MAC-SL.".into());
    }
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
                cmd.args(args);
                if yaml.exists() {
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
                let status = cmd.status();
                if !yaml.exists() {
                    let _ = fs::remove_file(spec);
                }
                if !status.map_err(|e| e.to_string())?.success() {
                    return Err("Linux setup failed.".into());
                }
                if extra.network == "private" && yaml.is_file() && !yaml.is_symlink() {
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
                let status = cmd.args(args).status().map_err(|e| e.to_string())?;
                if !status.success() {
                    return Err("Could not update machine settings.".into());
                }
                let gui_flag = if a.len() >= 12 {
                    extra.gui
                } else if parts.get(10) == Some(&"1") {
                    "1"
                } else {
                    "0"
                };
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
                let updated = format!(
                    "{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\n",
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
                    net_val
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
                let status = cmd
                    .args(["clone", "-y", name, target_name])
                    .status()
                    .map_err(|e| e.to_string())?;
                if !status.success() {
                    return Err("Could not clone the machine.".into());
                }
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
                let status = cmd
                    .args(["factory-reset", "-y", name])
                    .status()
                    .map_err(|e| e.to_string())?;
                if !status.success() {
                    return Err("Factory reset failed.".into());
                }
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
                let vm_dir = home.join(name);
                if !yaml.is_file() || yaml.is_symlink() {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                return with_vm_lock(&root, name, || {
                    let run_sub = |sub: &str| -> Result<()> {
                        let out = Command::new(&bin)
                            .env("LIMA_HOME", &home)
                            .env("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")
                            .env_remove("LIMA_TEMPLATES_PATH")
                            .env_remove("SSH")
                            .current_dir(&root)
                            .args([sub, "-y", name])
                            .output()
                            .map_err(|e| e.to_string())?;
                        if !out.status.success() {
                            let err =
                                daemon::sanitize_diagnostic(&String::from_utf8_lossy(&out.stderr));
                            return Err(if err.is_empty() {
                                format!("Failed to {sub} machine.")
                            } else {
                                err
                            });
                        }
                        Ok(())
                    };
                    if op == "stop" {
                        daemon::save_state(&root, name, daemon::LifecycleState::Stopping, "");
                        let res = run_sub("stop");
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
                        let (st, _) = daemon::reconcile_status(&root, &home, name);
                        if st != daemon::LifecycleState::Stopped
                            && st != daemon::LifecycleState::Failed
                        {
                            daemon::save_state(&root, name, daemon::LifecycleState::Stopping, "");
                            run_sub("stop")?;
                        }
                    }
                    daemon::save_state(&root, name, daemon::LifecycleState::Starting, "");
                    let res = run_sub("start").and_then(|()| {
                        daemon::wait_for_guest_ready(
                            &vm_dir,
                            name,
                            std::time::Duration::from_secs(60),
                        )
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
                let result = cmd
                    .args(["delete", "-y", name])
                    .status()
                    .map_err(|e| e.to_string())?;
                if !result.success() || home.join(name).exists() {
                    return Err(
                        "Lima could not remove the machine. Its profile was retained.".into(),
                    );
                }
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
                if !yaml.is_file() || yaml.is_symlink() {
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
                let vm_dir = home.join(name);
                if !yaml.is_file() || yaml.is_symlink() {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                if !vm_dir.join("ssh.config").is_file() {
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
                    let mut c = Command::new(&bin);
                    c.env("LIMA_HOME", &home)
                        .env("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")
                        .env_remove("LIMA_TEMPLATES_PATH")
                        .env_remove("SSH")
                        .current_dir(&root)
                        .args(["shell", name, "--", "sh", "-s"])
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
                if !yaml.is_file() || yaml.is_symlink() {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                if verify_stopped(&bin, &home, name)? {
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
                let mut child = cmd
                    .args(["shell", name, "--", "sh", "-s"])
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
            "stats" if a.len() == 2 => {
                if let Some((pid, rss, cpu_ns, threads)) = fastpath::vm_stats(&home.join(name)) {
                    println!("{pid}\t{rss}\t{cpu_ns}\t{threads}");
                } else {
                    println!("stopped");
                }
                return Ok(());
            }
            "prefetch" if a.len() == 2 => {
                if !yaml.is_file() || yaml.is_symlink() {
                    return Err("Cannot verify the MAC-SL machine.".into());
                }
                return fastpath::prefetch_image(&yaml, &cache_dir);
            }
            "shell" | "tty" => {
                if let Some(mut ssh_cmd) = fastpath::direct_ssh_command(
                    &home.join(name),
                    name,
                    &a[2..],
                    op == "tty" && a.len() > 2,
                ) {
                    if op == "tty" {
                        return terminal(ssh_cmd);
                    }
                    return Err(ssh_cmd.exec().to_string());
                }
                cmd.args(["shell", name]).args(&a[2..]);
                if op == "tty" {
                    return terminal(cmd);
                }
                return Err(cmd.exec().to_string());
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
                let vm_dir = home.join(stem);
                if !vm_dir.join("lima.yaml").is_file() {
                    continue;
                }
                if fastpath::fast_vm_status(&vm_dir).is_some() {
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
}
