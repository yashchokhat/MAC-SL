// Step 3 & Step 4 workflows:
//   - Default VM selection (~/.mac-sl/default)
//   - POSIX-safe remote command quoting (preserves spaces, quotes & exit codes)
//   - Managed VS Code Remote SSH config blocks (~/.ssh/config)
//   - Optional `macsl` CLI symlink installer (~/.local/bin/macsl)
//   - Per-VM shared project folder validation (~/.mac-sl/<name>.project)
//   - Per-VM loopback service port mapping & conflict remapping (~/.mac-sl/<name>.ports)
use crate::valid;
use std::{
    collections::HashSet,
    fs,
    net::TcpListener,
    os::unix::fs::{symlink, DirBuilderExt, PermissionsExt},
    path::{Path, PathBuf},
};

pub const RESERVED_PORTS: &[u16] = &[22, 5901, 6080];
const BLOCKED_ROOTS: &[&str] = &[
    "/",
    "/System",
    "/Library",
    "/usr",
    "/bin",
    "/sbin",
    "/etc",
    "/var",
    "/private/etc",
    "/private/var",
    "/dev",
    "/proc",
];

fn sh_quote(s: &str) -> String {
    format!("'{}'", s.replace('\'', "'\\''"))
}

/// Quotes each argument individually with POSIX single quotes so paths with spaces survive intact.
pub fn build_remote_argv(args: &[String]) -> String {
    args.iter()
        .map(|a| sh_quote(a))
        .collect::<Vec<_>>()
        .join(" ")
}

pub fn set_default(root: &Path, home: &Path, name: &str) -> Result<(), String> {
    if !valid(name) {
        return Err("Invalid machine name.".into());
    }
    let spec = root.join(format!("{name}.spec"));
    let exists = home.join(name).join("lima.yaml").is_file()
        || root.join("vz").join(name).join("config.json").is_file();
    if !spec.is_file() || !exists || spec.is_symlink() {
        return Err(format!("Machine '{name}' does not exist."));
    }
    let path = root.join("default");
    if path.is_symlink() {
        return Err("Refusing to write symlink default profile.".into());
    }
    fs::write(&path, format!("{name}\n")).map_err(|e| e.to_string())
}

pub fn get_default_optional(root: &Path, home: &Path) -> Option<String> {
    let path = root.join("default");
    if path.is_symlink() || !path.is_file() {
        return None;
    }
    let name = fs::read_to_string(path).ok()?.trim().to_string();
    if !valid(&name) {
        return None;
    }
    if root.join(format!("{name}.spec")).is_file()
        && (home.join(&name).join("lima.yaml").is_file()
            || root.join("vz").join(&name).join("config.json").is_file())
    {
        Some(name)
    } else {
        None
    }
}

pub fn get_default(root: &Path, home: &Path) -> Result<String, String> {
    get_default_optional(root, home).ok_or_else(|| {
        "No default machine set (or previous default was removed). Run 'macsl default <name>'."
            .into()
    })
}

pub fn clear_default_if(root: &Path, name: &str) {
    let path = root.join("default");
    if path.is_file() && !path.is_symlink() {
        if let Ok(cur) = fs::read_to_string(&path) {
            if cur.trim() == name {
                let _ = fs::remove_file(&path);
            }
        }
    }
}

/// Generates a clean per-machine SSH Host block suitable for VS Code Remote SSH.
/// Keeps private keys strictly in place inside MAC-SL's Lima or Native VZ directory.
pub fn format_ssh_config(home: &Path, name: &str) -> Result<String, String> {
    if !valid(name) {
        return Err("Invalid machine name.".into());
    }
    let lima_cfg = home.join(name).join("ssh.config");
    let vz_cfg = home
        .parent()
        .map(|p| p.join("vz").join(name).join("ssh.config"));
    let cfg_path = if lima_cfg.is_file() && !lima_cfg.is_symlink() {
        lima_cfg
    } else if let Some(ref p) = vz_cfg {
        if p.is_file() && !p.is_symlink() {
            p.clone()
        } else {
            return Err(format!(
                "No SSH config found for '{name}'. Start the machine at least once first."
            ));
        }
    } else {
        return Err(format!(
            "No SSH config found for '{name}'. Start the machine at least once first."
        ));
    };
    let raw = fs::read_to_string(&cfg_path).map_err(|e| e.to_string())?;
    let mut host_name = "127.0.0.1".to_string();
    let mut port = String::new();
    let mut user = String::new();
    let mut identity = String::new();
    let mut known_hosts = String::new();

    for line in raw.lines() {
        let trimmed = line.trim();
        let mut parts = trimmed.splitn(2, char::is_whitespace);
        let key = parts.next().unwrap_or("");
        let val = parts.next().unwrap_or("").trim();
        match key {
            "Hostname" | "HostName" if host_name == "127.0.0.1" => host_name = val.to_string(),
            "Port" if port.is_empty() => port = val.to_string(),
            "User" if user.is_empty() => user = val.to_string(),
            "IdentityFile" if identity.is_empty() => identity = val.to_string(),
            "UserKnownHostsFile" if known_hosts.is_empty() => known_hosts = val.to_string(),
            _ => {}
        }
    }

    if port.is_empty() || user.is_empty() {
        return Err(format!(
            "SSH config for '{name}' is incomplete. Start '{name}' and try again."
        ));
    }

    let mut out = format!(
        "# BEGIN MAC-SL {name}\n\
         Host macsl-{name}\n\
         \x20 HostName {host_name}\n\
         \x20 Port {port}\n\
         \x20 User {user}\n"
    );
    if !identity.is_empty() {
        out.push_str(&format!("  IdentityFile {identity}\n"));
    }
    if !known_hosts.is_empty() {
        out.push_str(&format!("  UserKnownHostsFile {known_hosts}\n"));
    }
    out.push_str(
        "  StrictHostKeyChecking yes\n\
         \x20 IdentitiesOnly yes\n\
         \x20 ForwardAgent no\n\
         # END MAC-SL ",
    );
    out.push_str(name);
    out.push('\n');
    Ok(out)
}

/// Inserts or replaces ONLY the managed `# BEGIN MAC-SL <name>` .. `# END MAC-SL <name>` block,
/// leaving all other SSH aliases untouched.
pub fn install_ssh_config_block(
    ssh_config_path: &Path,
    name: &str,
    block: &str,
) -> Result<(), String> {
    if !valid(name) {
        return Err("Invalid machine name.".into());
    }
    if ssh_config_path.is_symlink() {
        return Err("Refusing to modify symlink SSH config.".into());
    }
    if let Some(parent) = ssh_config_path.parent() {
        fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(parent)
            .map_err(|e| e.to_string())?;
    }
    let existing = fs::read_to_string(ssh_config_path).unwrap_or_default();
    let begin_marker = format!("# BEGIN MAC-SL {name}");
    let end_marker = format!("# END MAC-SL {name}");

    let mut kept = Vec::new();
    let mut skipping = false;
    for line in existing.lines() {
        let t = line.trim();
        if t == begin_marker {
            skipping = true;
            continue;
        }
        if t == end_marker {
            skipping = false;
            continue;
        }
        if !skipping {
            kept.push(line);
        }
    }

    let mut result = kept.join("\n");
    if !result.is_empty() && !result.ends_with('\n') {
        result.push('\n');
    }
    if !result.is_empty() {
        result.push('\n');
    }
    result.push_str(block);

    fs::write(ssh_config_path, result).map_err(|e| e.to_string())?;
    let _ = fs::set_permissions(ssh_config_path, fs::Permissions::from_mode(0o600));
    Ok(())
}

/// Symlinks `~/.local/bin/macsl` -> `<exe_path>` without touching any existing `msl` binary.
pub fn install_cli_symlink(exe_path: &Path, bin_dir: &Path) -> Result<PathBuf, String> {
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o755)
        .create(bin_dir)
        .map_err(|e| e.to_string())?;
    let dest = bin_dir.join("macsl");
    if dest.symlink_metadata().is_ok() {
        let meta = dest.symlink_metadata().map_err(|e| e.to_string())?;
        if !meta.file_type().is_symlink() {
            return Err(format!(
                "Refusing to overwrite non-symlink file at {}",
                dest.display()
            ));
        }
        fs::remove_file(&dest).map_err(|e| e.to_string())?;
    }
    symlink(exe_path, &dest).map_err(|e| format!("Failed to link macsl CLI: {e}"))?;
    Ok(dest)
}

pub fn validate_project_path(raw: &str) -> Result<PathBuf, String> {
    if raw.trim().is_empty() {
        return Err("Choose a valid project folder.".into());
    }
    let path = Path::new(raw);
    let meta = fs::symlink_metadata(path).map_err(|_| "Selected folder does not exist.")?;
    if meta.file_type().is_symlink() {
        return Err("Symlink project folders are not allowed.".into());
    }
    if !meta.is_dir() {
        return Err("Selected path is not a folder.".into());
    }
    let canon = fs::canonicalize(path).map_err(|e| e.to_string())?;
    let s = canon.to_string_lossy();
    if BLOCKED_ROOTS.iter().any(|r| s == *r) {
        return Err("Sharing system root folders is not allowed.".into());
    }
    Ok(canon)
}

pub fn save_project(
    root: &Path,
    name: &str,
    mode: &str,
    path: Option<&Path>,
) -> Result<(), String> {
    if !matches!(mode, "none" | "ro" | "rw") {
        return Err("Invalid project share mode.".into());
    }
    let file = root.join(format!("{name}.project"));
    if file.is_symlink() {
        return Err("Refusing to write symlink project profile.".into());
    }
    let content = match (mode, path) {
        ("none", _) => "none\n".to_string(),
        (m, Some(p)) => format!("{m}\t{}\n", p.to_string_lossy()),
        _ => return Err("A folder path is required when sharing is enabled.".into()),
    };
    fs::write(file, content).map_err(|e| e.to_string())
}

pub fn load_project(root: &Path, name: &str) -> (String, String) {
    let file = root.join(format!("{name}.project"));
    if file.is_symlink() || !file.is_file() {
        return ("none".into(), String::new());
    }
    let Ok(text) = fs::read_to_string(file) else {
        return ("none".into(), String::new());
    };
    let line = text.lines().next().unwrap_or("none");
    if let Some((mode, path)) = line.split_once('\t') {
        if matches!(mode, "ro" | "rw") && !path.is_empty() {
            return (mode.to_string(), path.to_string());
        }
    }
    ("none".into(), String::new())
}

pub fn validate_service_port(port: u16) -> Result<u16, String> {
    if port == 0 {
        return Err("Port must be between 1 and 65535.".into());
    }
    if RESERVED_PORTS.contains(&port) {
        return Err(format!("Port {port} is reserved for internal VM access."));
    }
    Ok(port)
}

pub fn load_ports(root: &Path, name: &str) -> Vec<(u16, u16)> {
    let file = root.join(format!("{name}.ports"));
    if file.is_symlink() || !file.is_file() {
        return Vec::new();
    }
    let Ok(text) = fs::read_to_string(file) else {
        return Vec::new();
    };
    let mut rows = Vec::new();
    for line in text.lines() {
        if let Some((g, h)) = line.split_once('\t') {
            if let (Ok(gp), Ok(hp)) = (g.trim().parse::<u16>(), h.trim().parse::<u16>()) {
                if gp > 0 && hp > 0 && !RESERVED_PORTS.contains(&gp) {
                    rows.push((gp, hp));
                }
            }
        }
    }
    rows.sort_by_key(|r| r.0);
    rows
}

fn save_ports(root: &Path, name: &str, ports: &[(u16, u16)]) -> Result<(), String> {
    let file = root.join(format!("{name}.ports"));
    if file.is_symlink() {
        return Err("Refusing to write symlink ports profile.".into());
    }
    if ports.is_empty() {
        let _ = fs::remove_file(&file);
        return Ok(());
    }
    let mut content = String::new();
    for (g, h) in ports {
        content.push_str(&format!("{g}\t{h}\n"));
    }
    fs::write(file, content).map_err(|e| e.to_string())
}

fn claimed_host_ports_other_vms(root: &Path, exclude: &str) -> HashSet<u16> {
    let mut set = HashSet::new();
    if let Ok(entries) = fs::read_dir(root) {
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|s| s.to_str()) != Some("ports") || path.is_symlink() {
                continue;
            }
            let stem = path.file_stem().and_then(|s| s.to_str()).unwrap_or("");
            if stem == exclude || !valid(stem) {
                continue;
            }
            for (_, h) in load_ports(root, stem) {
                set.insert(h);
            }
        }
    }
    set
}

fn find_available_host_port(start: u16, claimed: &HashSet<u16>) -> Result<u16, String> {
    let begin = if start < 1024 { 1024 } else { start };
    for offset in 0..2000u16 {
        let candidate = begin.saturating_add(offset);
        if candidate == 65535 || RESERVED_PORTS.contains(&candidate) || claimed.contains(&candidate)
        {
            continue;
        }
        if TcpListener::bind(("127.0.0.1", candidate)).is_ok() {
            return Ok(candidate);
        }
    }
    Err("No available loopback port found.".into())
}

pub fn sync_port_forwards_yaml(yaml_path: &Path, ports: &[(u16, u16)]) -> Result<(), String> {
    if !yaml_path.is_file() || yaml_path.is_symlink() {
        return Ok(());
    }
    let original = fs::read_to_string(yaml_path).map_err(|e| e.to_string())?;
    let mut out: Vec<String> = Vec::new();
    let mut skipping_pf = false;
    for line in original.lines() {
        let trimmed = line.trim();
        if trimmed == "portForwards:" {
            skipping_pf = true;
            continue;
        }
        if skipping_pf {
            if line.starts_with(' ') || line.starts_with('\t') || trimmed.starts_with('-') {
                continue;
            }
            skipping_pf = false;
        }
        out.push(line.to_string());
    }
    if !ports.is_empty() {
        out.push("portForwards:".to_string());
        for (g, h) in ports {
            out.push(format!("- guestPort: {g}"));
            out.push(format!("  hostPort: {h}"));
            out.push("  hostIP: \"127.0.0.1\"".to_string());
        }
    }
    let mut final_text = out.join("\n");
    final_text.push('\n');
    fs::write(yaml_path, final_text).map_err(|e| e.to_string())
}

pub fn add_port_mapping(
    root: &Path,
    home: &Path,
    name: &str,
    guest_port: u16,
    requested_host_port: Option<u16>,
) -> Result<(u16, u16), String> {
    validate_service_port(guest_port)?;
    let claimed = claimed_host_ports_other_vms(root, name);
    let mut ports = load_ports(root, name);
    ports.retain(|(g, _)| *g != guest_port);
    let want = match requested_host_port {
        Some(p) => validate_service_port(p)?,
        None => guest_port,
    };
    let host_port = find_available_host_port(want, &claimed)?;
    ports.push((guest_port, host_port));
    ports.sort_by_key(|r| r.0);
    save_ports(root, name, &ports)?;
    let _ = sync_port_forwards_yaml(&home.join(name).join("lima.yaml"), &ports);
    Ok((guest_port, host_port))
}

pub fn remove_port_mapping(
    root: &Path,
    home: &Path,
    name: &str,
    guest_port: u16,
) -> Result<(), String> {
    let mut ports = load_ports(root, name);
    ports.retain(|(g, _)| *g != guest_port);
    save_ports(root, name, &ports)?;
    let _ = sync_port_forwards_yaml(&home.join(name).join("lima.yaml"), &ports);
    Ok(())
}

pub fn cleanup_vm_metadata(root: &Path, name: &str) {
    clear_default_if(root, name);
    let _ = fs::remove_file(root.join(format!("{name}.project")));
    let _ = fs::remove_file(root.join(format!("{name}.ports")));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn remote_argv_preserves_spaces_and_quotes() {
        let args = vec![
            "cat".to_string(),
            "/tmp/my folder/it's a file.txt".to_string(),
        ];
        assert_eq!(
            build_remote_argv(&args),
            "'cat' '/tmp/my folder/it'\\''s a file.txt'"
        );
    }

    #[test]
    fn ssh_config_block_preserves_existing_aliases() {
        let dir = std::env::temp_dir().join(format!("macsl-sshcfg-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let cfg = dir.join("config");
        fs::write(&cfg, "Host personal\n  HostName example.com\n  User me\n").unwrap();

        let block1 = "# BEGIN MAC-SL dev\nHost macsl-dev\n  HostName 127.0.0.1\n  Port 50001\n# END MAC-SL dev\n";
        install_ssh_config_block(&cfg, "dev", block1).unwrap();
        let first = fs::read_to_string(&cfg).unwrap();
        assert!(first.contains("Host personal"));
        assert!(first.contains("Port 50001"));

        let block2 = "# BEGIN MAC-SL dev\nHost macsl-dev\n  HostName 127.0.0.1\n  Port 50002\n# END MAC-SL dev\n";
        install_ssh_config_block(&cfg, "dev", block2).unwrap();
        let second = fs::read_to_string(&cfg).unwrap();
        assert!(second.contains("Host personal"));
        assert!(!second.contains("Port 50001"));
        assert!(second.contains("Port 50002"));

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn port_validation_blocks_reserved_and_remaps_conflicts() {
        assert!(validate_service_port(22).is_err());
        assert!(validate_service_port(5901).is_err());
        assert!(validate_service_port(6080).is_err());
        assert!(validate_service_port(0).is_err());
        assert_eq!(validate_service_port(3000).unwrap(), 3000);

        let root = std::env::temp_dir().join(format!("macsl-ports-{}", std::process::id()));
        let home = root.join("vms");
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(home.join("vm-a")).unwrap();
        fs::create_dir_all(home.join("vm-b")).unwrap();
        fs::write(home.join("vm-a/lima.yaml"), "cpus: 2\n").unwrap();
        fs::write(home.join("vm-b/lima.yaml"), "cpus: 2\n").unwrap();

        let (g1, h1) = add_port_mapping(&root, &home, "vm-a", 3000, None).unwrap();
        let (g2, h2) = add_port_mapping(&root, &home, "vm-b", 3000, None).unwrap();
        assert_eq!(g1, 3000);
        assert_eq!(g2, 3000);
        assert_ne!(h1, h2);

        let yaml_a = fs::read_to_string(home.join("vm-a/lima.yaml")).unwrap();
        assert!(yaml_a.contains("guestPort: 3000"));
        assert!(yaml_a.contains("hostIP: \"127.0.0.1\""));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn project_path_validation_rejects_system_roots() {
        assert!(validate_project_path("/").is_err());
        assert!(validate_project_path("/System").is_err());
        assert!(validate_project_path("/usr").is_err());
        let tmp = std::env::temp_dir();
        assert!(validate_project_path(tmp.to_str().unwrap()).is_ok());
    }
}
