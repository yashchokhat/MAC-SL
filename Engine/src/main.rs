// MAC-SL's process boundary. Only known templates and validated arguments reach Lima.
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
    "rocky-9",
    "almalinux-9",
    "opensuse-leap-16",
    "centos-stream-10",
    "ubuntu-26.04",
];
const USAGE: &str = "msl list | create NAME TEMPLATE CPUS RAM_GIB DISK_GIB | start NAME | stop NAME | delete NAME --confirm NAME | shell NAME [COMMAND ...] | catalog";
type Result<T> = std::result::Result<T, String>;

fn valid(name: &str) -> bool {
    (1..=24).contains(&name.len())
        && name.as_bytes()[0].is_ascii_lowercase()
        && name
            .bytes()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-')
}
fn config(a: &[String]) -> Result<Vec<String>> {
    if a.len() != 5 || !valid(&a[0]) || !DISTROS.contains(&a[1].as_str()) {
        return Err("Invalid instance name or Linux distribution.".into());
    }
    for (s, range) in a[2..].iter().zip([1..=32, 1..=64, 8..=512]) {
        if !s.parse::<u32>().is_ok_and(|x| range.contains(&x)) {
            return Err("Resource allocation out of range.".into());
        }
    }
    Ok(vec![
        "create".into(),
        "-y".into(),
        format!("--name={}", a[0]),
        "--vm-type=vz".into(),
        "--arch=aarch64".into(),
        "--mount-none".into(),
        "--containerd=none".into(),
        format!("--cpus={}", a[2]),
        format!("--memory={}", a[3]),
        format!("--disk={}", a[4]),
        format!("template:{}", a[1]),
    ])
}
fn run(a: &[String]) -> Result<()> {
    let op = a.first().map(String::as_str).unwrap_or("help");
    if op == "catalog" {
        println!("{}", DISTROS.join("\n"));
        return Ok(());
    }
    if matches!(op, "--help" | "help" | "-h") {
        println!("{USAGE}");
        return Ok(());
    }
    let root = PathBuf::from(env::var_os("HOME").ok_or("No home folder")?).join(".mac-sl");
    let home = root.join("vms");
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
                cmd.args(config(&a[1..])?);
                if yaml.exists() {
                    return Err("An environment already uses this name.".into());
                }
                use io::Write;
                let mut file = fs::OpenOptions::new()
                    .create_new(true)
                    .write(true)
                    .open(&spec)
                    .map_err(|e| format!("Cannot reserve {name}: {e}"))?;
                writeln!(file, "{}", a[2..].join("\t")).map_err(|e| e.to_string())?;
                let status = cmd.status();
                if !yaml.exists() {
                    let _ = fs::remove_file(spec);
                }
                if !status.map_err(|e| e.to_string())?.success() {
                    return Err("Linux setup failed.".into());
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
                let state = Command::new(&bin)
                    .env("LIMA_HOME", &home)
                    .args(["list", "--format", "{{.Name}}\t{{.Status}}", name])
                    .output()
                    .map_err(|e| e.to_string())?;
                if !state.status.success()
                    || String::from_utf8_lossy(&state.stdout).trim() != format!("{name}\tStopped")
                {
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
            "shell" | "tty" => {
                cmd.args(["shell", name]).args(&a[2..]);
                if op == "tty" {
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
                return Err(cmd.exec().to_string());
            }
            _ => return Err(USAGE.into()),
        }
    }
    if op == "list" {
        let out = cmd.output().map_err(|e| e.to_string())?;
        if !out.status.success() {
            return Err(String::from_utf8_lossy(&out.stderr).into_owned());
        }
        for line in String::from_utf8_lossy(&out.stdout).lines() {
            if let Some((name, status)) = line.split_once('\t') {
                if !valid(name) {
                    continue;
                }
                if let Ok(spec) = fs::read_to_string(root.join(format!("{name}.spec"))) {
                    println!("{}\t{}\t{}", name, status, spec.trim());
                }
            }
        }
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
    fn profiles() {
        let mut a = ["linux", "debian-13", "2", "2", "32"].map(String::from);
        let args = config(&a).unwrap();
        for flag in [
            "--vm-type=vz",
            "--mount-none",
            "--arch=aarch64",
            "template:debian-13",
        ] {
            assert!(args.contains(&flag.to_string()))
        }
        a[2] = "0".into();
        assert!(config(&a).is_err());
        a[2] = "4".into();
        a[1] = "https://example.org".into();
        assert!(config(&a).is_err());
    }
}
