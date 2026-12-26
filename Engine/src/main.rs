// MAC-SL's process boundary. Only known templates and validated arguments reach Lima.
mod daemon;
mod fastpath;
mod qcow2;
mod sha256;
mod vz;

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
experimental/almalinux-kitten-10\n";
const DESKTOPS: &[&str] = &["xfce", "gnome", "kde"];
const SHELLS: &[&str] = &["default", "/bin/bash", "/bin/zsh", "/bin/sh"];
const USAGE: &str = "msl list | create NAME TEMPLATE CPUS RAM_GIB DISK_GIB [ROSETTA NESTED MOUNT [SHELL SSH_PORT DNS [GUI [DESKTOP]]]] | edit NAME CPUS RAM_GIB DISK_GIB ROSETTA NESTED MOUNT [SHELL SSH_PORT DNS [GUI [DESKTOP]]] | clone OLD NEW | reset NAME --confirm NAME | start NAME | stop NAME | delete NAME --confirm NAME | desktop-setup NAME [DESKTOP] [USERNAME] | shell NAME [COMMAND ...] | ssh HOST USER PORT | stats [NAME] | prefetch NAME | vz-check | vz-init NAME TEMPLATE CPUS RAM_GIB DISK_GIB [ROSETTA NESTED] | vz-run NAME | vz-console NAME | vz-snapshot OLD NEW | vz-unpack QCOW2 RAW [SIZE_GIB] | vz-prepare NAME QCOW2 | vz-pause NAME | vz-reclaim NAME | vz-stop NAME | daemon | query CMD | info | prune | catalog";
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
struct ExtraOpts {
    rosetta: &'static str,
    nested: &'static str,
    mount: String,
    shell: String,
    ssh_port: u16,
    dns: String,
    gui: &'static str,
    desktop: &'static str,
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
        });
    }
    if a.len() != 3 && a.len() != 6 && a.len() != 7 && a.len() != 8 {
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
    Ok(ExtraOpts {
        rosetta,
        nested,
        mount,
        shell,
        ssh_port,
        dns,
        gui,
        desktop,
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
    if opts.gui == "1" {
        let port = gui_port_for(name);
        args.push(format!("--port-forward={port}:6080,static=true"));
    }
}
fn config(a: &[String], home_dir: &str) -> Result<(Vec<String>, ExtraOpts)> {
    if !(a.len() == 5 || a.len() == 8 || a.len() == 11 || a.len() == 12 || a.len() == 13)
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
    if !(a.len() == 7 || a.len() == 10 || a.len() == 11 || a.len() == 12) || !valid(&a[0]) {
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
                    "{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}",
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
                    extra.desktop
                )
                .map_err(|e| e.to_string())?;
                let status = cmd.status();
                if !yaml.exists() {
                    let _ = fs::remove_file(spec);
                }
                if !status.map_err(|e| e.to_string())?.success() {
                    return Err("Linux setup failed.".into());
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
                let updated = format!(
                    "{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\n",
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
                    desktop_val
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
            "start" | "stop" if a.len() == 2 => {
                cmd.args([op, "-y", name]);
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
                let header = format!(
                    "GUI_DE={}\nGUI_USER={}\nGUI_PASS={}\n",
                    sh_quote(desktop_env),
                    sh_quote(gui_user),
                    sh_quote(&gui_pass)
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
  if command -v apt-get >/dev/null 2>&1; then
    sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
    case "$GUI_DE" in
      gnome)
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y ubuntu-desktop-minimal gnome-terminal dbus-x11 x11-xserver-utils tigervnc-standalone-server novnc python3-websockify \
          || sudo DEBIAN_FRONTEND=noninteractive apt-get install -y gnome-core gnome-terminal dbus-x11 x11-xserver-utils tigervnc-standalone-server novnc python3-websockify
        ;;
      kde)
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y kde-plasma-desktop konsole dbus-x11 x11-xserver-utils tigervnc-standalone-server novnc python3-websockify
        ;;
      *)
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y xfce4 xfce4-terminal dbus-x11 x11-xserver-utils tigervnc-standalone-server novnc python3-websockify
        ;;
    esac
  elif command -v dnf >/dev/null 2>&1; then
    case "$GUI_DE" in
      gnome) sudo dnf install -y @gnome-desktop tigervnc-server novnc python3-websockify xorg-x11-server-utils ;;
      kde)   sudo dnf install -y @kde-desktop-environment tigervnc-server novnc python3-websockify xorg-x11-server-utils ;;
      *)     sudo dnf install -y @xfce-desktop-environment tigervnc-server novnc python3-websockify xorg-x11-server-utils || sudo dnf install -y xfce4-session xfce4-terminal tigervnc-server novnc python3-websockify ;;
    esac
  elif command -v pacman >/dev/null 2>&1; then
    case "$GUI_DE" in
      gnome) sudo pacman -Sy --noconfirm gnome gnome-terminal tigervnc novnc python-websockify xorg-xset ;;
      kde)   sudo pacman -Sy --noconfirm plasma-desktop konsole tigervnc novnc python-websockify xorg-xset ;;
      *)     sudo pacman -Sy --noconfirm xfce4 xfce4-terminal tigervnc novnc python-websockify xorg-xset ;;
    esac
  elif command -v zypper >/dev/null 2>&1; then
    case "$GUI_DE" in
      gnome) sudo zypper -n install -t pattern gnome && sudo zypper -n install tigervnc novnc python3-websockify ;;
      kde)   sudo zypper -n install -t pattern kde_plasma && sudo zypper -n install tigervnc novnc python3-websockify ;;
      *)     sudo zypper -n install -t pattern xfce && sudo zypper -n install tigervnc novnc python3-websockify ;;
    esac
  elif command -v apk >/dev/null 2>&1; then
    sudo apk add xfce4 xfce4-terminal dbus-x11 tigervnc novnc py3-websockify xset
  else
    echo "Unsupported package manager for automatic desktop setup." >&2; exit 1
  fi
fi

NOVNC_DIR=""
for d in /usr/share/novnc /usr/share/webapps/novnc /usr/share/noVNC; do
  if [ -d "$d" ]; then NOVNC_DIR="$d"; break; fi
done
if [ -z "$NOVNC_DIR" ]; then
  echo "noVNC web directory not found." >&2; exit 1
fi

XVNC_BIN="$(command -v Xvnc)"
WS_BIN="$(command -v websockify)"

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
ExecStart=$XVNC_BIN :1 -geometry 1440x900 -depth 24 -rfbport 5901 -localhost -SecurityTypes None -FrameRate 60 -CompareFB 1 -AlwaysShared -AcceptSetDesktopSize=1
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
ExecStart=$WS_BIN --web=$NOVNC_DIR 0.0.0.0:6080 127.0.0.1:5901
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
  nohup "$XVNC_BIN" :1 -geometry 1440x900 -depth 24 -rfbport 5901 -localhost -SecurityTypes None -FrameRate 60 -CompareFB 1 -AlwaysShared -AcceptSetDesktopSize=1 </dev/null >/tmp/macsl-xvnc.log 2>&1 &
  XVNC_PID=$!
  echo "$XVNC_PID" > /tmp/macsl-xvnc.pid
  sleep 1
  if ! kill -0 "$XVNC_PID" >/dev/null 2>&1; then
    echo "Xvnc failed to start:" >&2
    cat /tmp/macsl-xvnc.log >&2 || true
    exit 1
  fi
  DISPLAY=:1 nohup /usr/local/bin/macsl-session.sh </dev/null >/tmp/macsl-xfce.log 2>&1 &
  nohup "$WS_BIN" --web="$NOVNC_DIR" 0.0.0.0:6080 127.0.0.1:5901 </dev/null >/tmp/macsl-novnc.log 2>&1 &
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
                if let Some(mut ssh_cmd) =
                    fastpath::direct_ssh_command(&home.join(name), name, &a[2..])
                {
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
                match fastpath::fast_vm_status(&vm_dir) {
                    Some(status) => {
                        if let Ok(spec_text) = fs::read_to_string(&path) {
                            if let Some(ref mut rows) = fast_rows {
                                rows.push((stem.to_string(), status, spec_text.trim().to_string()));
                            }
                        }
                    }
                    None => {
                        fast_rows = None;
                        break;
                    }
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
    fn gui_mode_adds_static_port_forward_without_video_window() {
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
        assert!(args.contains(&format!("--port-forward={port}:6080,static=true")));

        // Invalid GUI flag is rejected
        let mut bad = a.clone();
        bad[11] = "2".into();
        assert!(config(&bad, "/Users/demo").is_err());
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
