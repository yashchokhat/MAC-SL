// Step 6: Local checkpoints & atomic restore to a separate VM.
// Uses stopped-machine cloning with free-space guards, distinct identity & remapped ports,
// and automatic cleanup of incomplete staging copies on failure or cancellation.
use crate::{dir_size, labs, valid, workflow};
use std::{
    fs,
    os::unix::fs::DirBuilderExt,
    path::Path,
    process::Command,
    time::{SystemTime, UNIX_EPOCH},
};

const SAFETY_MARGIN_BYTES: u64 = 1024 * 1024 * 1024; // 1 GiB

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CheckpointMeta {
    pub id: String,
    pub source: String,
    pub backend: String,
    pub template: String,
    pub cpus: String,
    pub ram: String,
    pub disk: String,
    pub created_at: u64,
    pub size_bytes: u64,
}

impl CheckpointMeta {
    pub fn to_tsv(&self) -> String {
        format!(
            "{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\n",
            self.id,
            self.source,
            self.backend,
            self.template,
            self.cpus,
            self.ram,
            self.disk,
            self.created_at,
            self.size_bytes
        )
    }

    pub fn from_tsv(s: &str) -> Option<Self> {
        let p: Vec<&str> = s.trim().split('\t').collect();
        if p.len() < 9 {
            return None;
        }
        Some(Self {
            id: p[0].to_string(),
            source: p[1].to_string(),
            backend: p[2].to_string(),
            template: p[3].to_string(),
            cpus: p[4].to_string(),
            ram: p[5].to_string(),
            disk: p[6].to_string(),
            created_at: p[7].parse().ok()?,
            size_bytes: p[8].parse().ok()?,
        })
    }
}

fn valid_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 48
        && id
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-' || b == b'_')
}

fn copy_dir_recursive(src: &Path, dst: &Path) -> Result<(), String> {
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(dst)
        .map_err(|e| format!("Cannot create directory {}: {e}", dst.display()))?;
    for entry in fs::read_dir(src).map_err(|e| e.to_string())? {
        let entry = entry.map_err(|e| e.to_string())?;
        let sp = entry.path();
        let dp = dst.join(entry.file_name());
        let meta = fs::symlink_metadata(&sp).map_err(|e| e.to_string())?;
        if meta.file_type().is_symlink() {
            continue;
        }
        if meta.is_dir() {
            copy_dir_recursive(&sp, &dp)?;
        } else if meta.is_file() {
            fs::copy(&sp, &dp).map_err(|e| format!("Copy failed: {e}"))?;
        }
    }
    Ok(())
}

pub fn check_free_space(target_dir: &Path, needed_bytes: u64) -> Result<(), String> {
    let probe = if target_dir.exists() {
        target_dir
    } else {
        target_dir.parent().unwrap_or(Path::new("/tmp"))
    };
    let free = labs::free_disk_bytes(probe);
    let required = needed_bytes.saturating_add(SAFETY_MARGIN_BYTES);
    if free > 0 && free < required {
        return Err(format!(
            "Not enough free disk space (need ~{} MiB free including 1 GiB safety margin, have {} MiB).",
            required / (1024 * 1024),
            free / (1024 * 1024)
        ));
    }
    Ok(())
}

fn sanitize_label(raw: &str) -> String {
    let s: String = raw
        .to_ascii_lowercase()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' {
                c
            } else {
                '-'
            }
        })
        .take(20)
        .collect();
    s.trim_matches('-').to_string()
}

fn clone_vz_dir(src: &Path, dst: &Path) -> Result<(), String> {
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(dst)
        .map_err(|e| e.to_string())?;
    for file in [
        "disk.raw",
        "efi-vars.fd",
        "config.json",
        "seed.iso",
        "id_ed25519",
        "id_ed25519.pub",
        "mac-address",
    ] {
        let s = src.join(file);
        if s.is_file() && !s.is_symlink() {
            crate::vz::clone_or_copy(&s, &dst.join(file))?;
        }
    }
    let rt_src = src.join("runtime").join("msl-guest");
    if rt_src.is_file() && !rt_src.is_symlink() {
        let _ = crate::vz::stage_guest_agent(dst, &rt_src);
    }
    Ok(())
}

pub fn create_checkpoint(
    root: &Path,
    home: &Path,
    bin: &Path,
    vm: &str,
    label: Option<&str>,
) -> Result<CheckpointMeta, String> {
    if !valid(vm) {
        return Err("Invalid machine name.".into());
    }
    let spec_path = root.join(format!("{vm}.spec"));
    let is_vz = crate::backend::BackendKind::from_spec_file(root, vm)
        == crate::backend::BackendKind::Vz
        || root.join("vz").join(vm).join("config.json").is_file();
    let vm_dir = if is_vz {
        root.join("vz").join(vm)
    } else {
        home.join(vm)
    };
    if !spec_path.is_file() || spec_path.is_symlink() {
        return Err("Cannot verify the source machine.".into());
    }
    if is_vz {
        if !vm_dir.join("config.json").is_file() {
            return Err("Cannot verify the source native VZ machine.".into());
        }
        if let Ok(pid_text) = fs::read_to_string(vm_dir.join("vz.pid")) {
            if let Ok(pid) = pid_text.trim().parse::<i32>() {
                if crate::fastpath::pid_alive(pid) {
                    return Err("Stop the machine before creating a checkpoint.".into());
                }
            }
        }
    } else if !vm_dir.join("lima.yaml").is_file() {
        return Err("Cannot verify the source machine.".into());
    }
    let size_bytes = dir_size(&vm_dir);
    check_free_space(root, size_bytes)?;

    let spec_text = fs::read_to_string(&spec_path).map_err(|e| e.to_string())?;
    let p: Vec<&str> = spec_text.trim().split('\t').collect();
    if p.len() < 4 {
        return Err("Machine profile is corrupted.".into());
    }

    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let id = match label.map(sanitize_label).filter(|s| !s.is_empty()) {
        Some(l) => format!("cp-{now}-{l}"),
        None => format!("cp-{now}"),
    };

    let cp_dir = root.join("checkpoints").join(vm).join(&id);
    if cp_dir.exists() {
        return Err("Checkpoint ID already exists. Try again.".into());
    }
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&cp_dir)
        .map_err(|e| e.to_string())?;

    let copy_ok = if is_vz {
        clone_vz_dir(&vm_dir, &cp_dir.join("vm"))
    } else {
        let tmp_name = format!("cptmp-{}", now % 1_000_000);
        let tmp_vm = home.join(&tmp_name);
        let clone_res = Command::new(bin)
            .env("LIMA_HOME", home)
            .env("PATH", "/usr/bin:/bin:/usr/sbin:/sbin")
            .env_remove("LIMA_TEMPLATES_PATH")
            .env_remove("SSH")
            .current_dir(root)
            .args(["clone", "-y", vm, &tmp_name])
            .output();
        match clone_res {
            Ok(out) if out.status.success() && tmp_vm.is_dir() => {
                let r = fs::rename(&tmp_vm, cp_dir.join("vm"))
                    .or_else(|_| copy_dir_recursive(&tmp_vm, &cp_dir.join("vm")).map(|_| ()));
                let _ = fs::remove_dir_all(&tmp_vm);
                r.map_err(|e| format!("Failed to store checkpoint: {e}"))
            }
            _ => {
                let _ = fs::remove_dir_all(&tmp_vm);
                Err("Could not clone stopped machine for checkpoint.".into())
            }
        }
    };
    if let Err(err) = copy_ok {
        let _ = fs::remove_dir_all(&cp_dir);
        return Err(err);
    }

    let _ = fs::write(cp_dir.join("spec"), &spec_text);
    let ports_path = root.join(format!("{vm}.ports"));
    if ports_path.is_file() && !ports_path.is_symlink() {
        let _ = fs::copy(&ports_path, cp_dir.join("ports"));
    }

    let meta = CheckpointMeta {
        id,
        source: vm.to_string(),
        backend: if is_vz {
            "native-vz".into()
        } else {
            "lima-vz".into()
        },
        template: p[0].to_string(),
        cpus: p[1].to_string(),
        ram: p[2].to_string(),
        disk: p[3].to_string(),
        created_at: now,
        size_bytes: dir_size(&cp_dir.join("vm")),
    };
    fs::write(cp_dir.join("meta.tsv"), meta.to_tsv()).map_err(|e| e.to_string())?;
    Ok(meta)
}

pub fn list_checkpoints(root: &Path, vm: &str) -> Vec<CheckpointMeta> {
    if !valid(vm) {
        return Vec::new();
    }
    let dir = root.join("checkpoints").join(vm);
    let Ok(entries) = fs::read_dir(dir) else {
        return Vec::new();
    };
    let mut items = Vec::new();
    for entry in entries.flatten() {
        let p = entry.path();
        if !p.is_dir() || p.is_symlink() {
            continue;
        }
        if let Ok(text) = fs::read_to_string(p.join("meta.tsv")) {
            if let Some(meta) = CheckpointMeta::from_tsv(&text) {
                items.push(meta);
            }
        }
    }
    items.sort_by_key(|a| std::cmp::Reverse(a.created_at));
    items
}

pub fn restore_checkpoint(
    root: &Path,
    home: &Path,
    vm: &str,
    id: &str,
    new_name: &str,
) -> Result<Vec<(u16, u16)>, String> {
    if !valid(vm) || !valid_id(id) || !valid(new_name) {
        return Err("Invalid machine or checkpoint name.".into());
    }
    if new_name == vm {
        return Err("Restore must target a new machine name so the original stays intact.".into());
    }
    let cp_dir = root.join("checkpoints").join(vm).join(id);
    if !cp_dir.is_dir() || cp_dir.is_symlink() || !cp_dir.join("vm").is_dir() {
        return Err("Checkpoint not found.".into());
    }
    let is_vz = fs::read_to_string(cp_dir.join("meta.tsv"))
        .ok()
        .and_then(|t| CheckpointMeta::from_tsv(&t))
        .is_some_and(|m| m.backend == "native-vz")
        || cp_dir.join("vm").join("config.json").is_file();

    let dest_spec = root.join(format!("{new_name}.spec"));
    let target_parent = if is_vz {
        root.join("vz")
    } else {
        home.to_path_buf()
    };
    let dest_vm = target_parent.join(new_name);
    if dest_spec.exists() || dest_vm.exists() {
        return Err(format!("Machine '{new_name}' already exists."));
    }
    fs::create_dir_all(&target_parent).map_err(|e| e.to_string())?;

    let size_bytes = dir_size(&cp_dir.join("vm"));
    check_free_space(&target_parent, size_bytes)?;

    // Stage copy under a temporary path so cancellation or failure never pollutes live VMs.
    let stage = target_parent.join(format!(".restore-{new_name}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&stage);
    let copy_res = if is_vz {
        clone_vz_dir(&cp_dir.join("vm"), &stage)
    } else {
        copy_dir_recursive(&cp_dir.join("vm"), &stage).map(|_| ())
    };
    if let Err(err) = copy_res {
        let _ = fs::remove_dir_all(&stage);
        return Err(err);
    }

    // Clear copied runtime PIDs/locks so the restored VM gets a fresh identity on boot.
    for stale in [
        "ha.pid",
        "vz.pid",
        "ha.sock",
        "ssh.sock",
        "ssh.config",
        "console.sock",
        "agent.sock",
        "host-dns.json",
        "state.vzm",
    ] {
        let _ = fs::remove_file(stage.join(stale));
    }

    if is_vz {
        if let Err(err) = crate::vz::update_vz_config_identity(&stage, vm, new_name) {
            let _ = fs::remove_dir_all(&stage);
            return Err(err);
        }
    } else {
        // Remove legacy host port forwards before remapping cleanly.
        let _ = workflow::sync_port_forwards_yaml(&stage.join("lima.yaml"), &[]);
    }

    if let Err(err) = fs::rename(&stage, &dest_vm) {
        let _ = fs::remove_dir_all(&stage);
        return Err(format!("Could not finalize restored VM: {err}"));
    }
    let spec_text = fs::read_to_string(cp_dir.join("spec")).map_err(|e| {
        let _ = fs::remove_dir_all(&dest_vm);
        e.to_string()
    })?;
    if let Err(err) = fs::write(&dest_spec, spec_text) {
        let _ = fs::remove_dir_all(&dest_vm);
        return Err(err.to_string());
    }

    // Remap any saved service ports to avoid collisions with the original VM.
    let mut remapped = Vec::new();
    let cp_ports = cp_dir.join("ports");
    if cp_ports.is_file() && !cp_ports.is_symlink() {
        if let Ok(text) = fs::read_to_string(cp_ports) {
            for line in text.lines() {
                if let Some((g_str, _)) = line.split_once('\t') {
                    if let Ok(gp) = g_str.trim().parse::<u16>() {
                        if let Ok(pair) = workflow::add_port_mapping(root, home, new_name, gp, None)
                        {
                            remapped.push(pair);
                        }
                    }
                }
            }
        }
    }
    Ok(remapped)
}

pub fn delete_checkpoint(root: &Path, vm: &str, id: &str) -> Result<(), String> {
    if !valid(vm) || !valid_id(id) {
        return Err("Invalid machine or checkpoint ID.".into());
    }
    let cp_dir = root.join("checkpoints").join(vm).join(id);
    if !cp_dir.is_dir() || cp_dir.is_symlink() {
        return Err("Checkpoint not found.".into());
    }
    fs::remove_dir_all(cp_dir).map_err(|e| format!("Failed to delete checkpoint: {e}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn metadata_roundtrip() {
        let meta = CheckpointMeta {
            id: "cp-123-clean".into(),
            source: "dev".into(),
            backend: "lima-vz".into(),
            template: "ubuntu-24.04".into(),
            cpus: "2".into(),
            ram: "4".into(),
            disk: "24".into(),
            created_at: 123,
            size_bytes: 4096,
        };
        assert_eq!(CheckpointMeta::from_tsv(&meta.to_tsv()), Some(meta));
    }

    #[test]
    fn restore_preserves_original_and_remaps_ports() {
        let root = std::env::temp_dir().join(format!("macsl-cp-{}", std::process::id()));
        let home = root.join("vms");
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(home.join("orig")).unwrap();
        fs::write(home.join("orig/lima.yaml"), "cpus: 2\n").unwrap();
        fs::write(root.join("orig.spec"), "ubuntu-24.04\t2\t2\t16\n").unwrap();
        workflow::add_port_mapping(&root, &home, "orig", 3000, None).unwrap();

        let cp_dir = root.join("checkpoints/orig/cp-1");
        fs::create_dir_all(cp_dir.join("vm")).unwrap();
        fs::write(cp_dir.join("vm/lima.yaml"), "cpus: 2\n").unwrap();
        fs::write(cp_dir.join("vm/marker"), "old-state").unwrap();
        fs::write(cp_dir.join("spec"), "ubuntu-24.04\t2\t2\t16\n").unwrap();
        fs::copy(root.join("orig.ports"), cp_dir.join("ports")).unwrap();

        // Update original marker to verify isolation
        fs::write(home.join("orig/marker"), "new-state").unwrap();

        // Cannot restore onto original name
        assert!(restore_checkpoint(&root, &home, "orig", "cp-1", "orig").is_err());

        let remapped = restore_checkpoint(&root, &home, "orig", "cp-1", "restored").unwrap();
        assert_eq!(
            fs::read_to_string(home.join("orig/marker")).unwrap(),
            "new-state"
        );
        assert_eq!(
            fs::read_to_string(home.join("restored/marker")).unwrap(),
            "old-state"
        );
        assert_eq!(remapped.len(), 1);
        assert_eq!(remapped[0].0, 3000);
        let orig_ports = workflow::load_ports(&root, "orig");
        assert_ne!(remapped[0].1, orig_ports[0].1);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn vz_apfs_checkpoint_create_and_restore_preserves_original_and_remaps_identity() {
        let root = std::env::temp_dir().join(format!("macsl-vz-cp-{}", std::process::id()));
        let home = root.join("vms");
        let vz_root = root.join("vz");
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&home).unwrap();

        let spec = crate::vz::NativeVmSpec {
            name: "vzorig",
            template: "debian-13",
            cpus: 2,
            ram_gib: 2,
            disk_gib: 8,
            rosetta: false,
            nested: false,
            gui: false,
            network: "internet",
            dns: "auto",
            mounts: &[],
        };
        crate::vz::init_native_vm(&vz_root, &spec).unwrap();
        let spec_text =
            "debian-13\t2\t2\t8\t0\t0\tnone\tdefault\t0\tauto\t0\t0\txfce\tinternet\tvz\n";
        fs::write(root.join("vzorig.spec"), spec_text).unwrap();
        // Write OLD marker at start of disk.raw (truncate to small test file to stay fast)
        fs::write(vz_root.join("vzorig/disk.raw"), b"OLD-STATE").unwrap();
        fs::write(vz_root.join("vzorig/machine-id"), b"orig-id").unwrap();
        workflow::add_port_mapping(&root, &home, "vzorig", 3000, None).unwrap();

        let meta = create_checkpoint(
            &root,
            &home,
            Path::new("/bin/false"),
            "vzorig",
            Some("clean"),
        )
        .unwrap();
        assert_eq!(meta.backend, "native-vz");

        // Mutate original disk to NEW state
        fs::write(vz_root.join("vzorig/disk.raw"), b"NEW-STATE").unwrap();
        let orig_cfg = fs::read_to_string(vz_root.join("vzorig/config.json")).unwrap();
        let orig_mac = crate::vz::parse_config_field_str(&orig_cfg, "macAddress").unwrap();

        let remapped = restore_checkpoint(&root, &home, "vzorig", &meta.id, "vzrestored").unwrap();
        assert_eq!(
            fs::read_to_string(vz_root.join("vzorig/disk.raw")).unwrap(),
            "NEW-STATE"
        );
        assert_eq!(
            fs::read_to_string(vz_root.join("vzrestored/disk.raw")).unwrap(),
            "OLD-STATE"
        );
        assert!(!vz_root.join("vzrestored/machine-id").exists());
        let restored_cfg = fs::read_to_string(vz_root.join("vzrestored/config.json")).unwrap();
        let restored_mac = crate::vz::parse_config_field_str(&restored_cfg, "macAddress").unwrap();
        assert_ne!(orig_mac, restored_mac);
        assert_eq!(remapped.len(), 1);
        assert_ne!(remapped[0].1, workflow::load_ports(&root, "vzorig")[0].1);

        let _ = fs::remove_dir_all(&root);
    }
}
