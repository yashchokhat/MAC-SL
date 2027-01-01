// MAC-SL Non-Destructive Lima -> Native VZ Migrator (Phase 6 — Risk #5 Mitigation).
// Converts a stopped Lima VM (`~/.mac-sl/vms/<name>/diffdisk`) into a native VZ VM
// (`~/.mac-sl/vz/<name>/disk.raw`), verifies the migrated VM boots cleanly, and preserves
// the original Lima VM directory untouched until the user explicitly confirms deletion.
use std::{
    fs,
    io::Read,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
    process::Command,
    thread,
    time::{Duration, Instant},
};

use crate::{
    backend::{BackendContext, BackendKind},
    fastpath, guest_client, qcow2, vz,
};

const QCOW2_MAGIC: &[u8; 4] = b"QFI\xfb";

fn is_qcow2_file(path: &Path) -> Result<bool, String> {
    let mut f = fs::File::open(path).map_err(|e| format!("Cannot open disk image: {e}"))?;
    let mut magic = [0u8; 4];
    let n = f.read(&mut magic).map_err(|e| e.to_string())?;
    Ok(n == 4 && &magic == QCOW2_MAGIC)
}

fn free_bytes_at(path: &Path) -> Result<u64, String> {
    let out = Command::new("/bin/df")
        .args(["-Pk"])
        .arg(path)
        .output()
        .map_err(|e| format!("Cannot inspect free disk space: {e}"))?;
    if !out.status.success() {
        return Err("Cannot inspect free disk space.".into());
    }
    let text = String::from_utf8_lossy(&out.stdout);
    let line = text.lines().nth(1).ok_or("Unexpected df output.")?;
    let avail_kib: u64 = line
        .split_whitespace()
        .nth(3)
        .ok_or("Unexpected df column count.")?
        .parse()
        .map_err(|_| "Cannot parse available disk space.".to_string())?;
    Ok(avail_kib.saturating_mul(1024))
}

fn format_spec_with_vz(spec_text: &str) -> String {
    let trimmed = spec_text.trim();
    let mut fields: Vec<&str> = trimmed.split('\t').collect();
    // Ensure 14-field base layout before appending optional 15th backend field ("vz")
    const DEFAULTS: [&str; 14] = [
        "ubuntu-24.04",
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
        "0",
        "xfce",
        "internet",
    ];
    while fields.len() < 14 {
        fields.push(DEFAULTS[fields.len()]);
    }
    if fields.len() >= 15 {
        fields[14] = "vz";
        fields.truncate(15);
    } else {
        fields.push("vz");
    }
    format!("{}\n", fields.join("\t"))
}

fn read_pid_file(path: &Path) -> Option<i32> {
    if !path.is_file() || path.is_symlink() {
        return None;
    }
    fs::read_to_string(path).ok()?.trim().parse::<i32>().ok()
}

fn verify_migrated_vm_boots(ctx: &BackendContext, name: &str) -> Result<(), String> {
    let vz_backend = ctx.backend(BackendKind::Vz);
    let vm_dir = vz_backend.vm_dir(ctx, name);
    let agent_sock = vm_dir.join("agent.sock");
    vz_backend.start(ctx, name)?;

    let boot_res = (|| -> Result<(), String> {
        let deadline = Instant::now() + Duration::from_secs(75);
        let mut ready_via_agent = false;
        while Instant::now() < deadline {
            if guest_client::ping(&agent_sock, Duration::from_secs(2)).is_ok() {
                ready_via_agent = true;
                break;
            }
            if let Some(pid) = read_pid_file(&vm_dir.join("vz.pid")) {
                if !fastpath::pid_alive(pid) {
                    return Err(
                        "Migrated VZ runner exited unexpectedly during verification.".into(),
                    );
                }
            }
            thread::sleep(Duration::from_millis(600));
        }
        if ready_via_agent {
            let probe = vz_backend.exec(
                ctx,
                name,
                &["sh".into(), "-c".into(), "test -d /etc && uname -m".into()],
            )?;
            if !probe.success() {
                return Err("Migrated guest probe failed.".into());
            }
            return Ok(());
        }
        // Fallback: try SSH probe if guest agent did not start (e.g., unusual custom image).
        if let Some(mut ssh) = guest_client::direct_vz_ssh_command(
            &vm_dir,
            name,
            &["sh".into(), "-c".into(), "test -d /etc && uname -m".into()],
            false,
        ) {
            let out = ssh.output().map_err(|e| e.to_string())?;
            if out.status.success() && String::from_utf8_lossy(&out.stdout).contains("aarch64") {
                return Ok(());
            }
        }
        Err("Timed out waiting for migrated VM guest readiness.".into())
    })();

    let _ = vz_backend.stop(ctx, name);
    // Ensure process is gone even if ACPI stop timed out
    if let Some(pid) = read_pid_file(&vm_dir.join("vz.pid")) {
        if fastpath::pid_alive(pid) {
            let _ = vz::signal_native_vm(&ctx.vz_root, name, 9);
            thread::sleep(Duration::from_millis(200));
        }
    }
    boot_res
}

fn find_lima_disk(lima_dir: &Path) -> Result<PathBuf, String> {
    for candidate in ["diffdisk", "disk"] {
        let p = lima_dir.join(candidate);
        if p.is_symlink() {
            return Err("Refusing to migrate symlinked virtual disk.".into());
        }
        if p.is_file() {
            return Ok(p);
        }
    }
    Err("Could not locate Lima virtual disk (diffdisk/disk).".into())
}

pub fn migrate_lima_to_vz(
    ctx: &BackendContext,
    name: &str,
    user_home: &Path,
) -> Result<(), String> {
    let skip_stop = std::env::var("MACSL_MIGRATE_SKIP_STOP_CHECK").as_deref() == Ok("1");
    let skip_boot = std::env::var("MACSL_MIGRATE_SKIP_BOOT").as_deref() == Ok("1");
    migrate_lima_to_vz_inner(ctx, name, user_home, skip_stop, skip_boot)
}

fn migrate_lima_to_vz_inner(
    ctx: &BackendContext,
    name: &str,
    user_home: &Path,
    skip_stop_check: bool,
    skip_boot: bool,
) -> Result<(), String> {
    if !crate::valid(name) {
        return Err("Invalid machine name.".into());
    }
    let spec_path = ctx.root.join(format!("{name}.spec"));
    let lima_dir = ctx.lima_home.join(name);
    let vz_dir = ctx.vz_root.join(name);
    let stage_dir = ctx.vz_root.join(format!("{name}.migrating"));

    if spec_path.is_symlink() || !spec_path.is_file() {
        return Err(format!("Machine profile '{name}.spec' not found."));
    }
    if lima_dir.is_symlink() || !lima_dir.join("lima.yaml").is_file() {
        return Err(format!("Lima machine '{name}' not found."));
    }
    if vz_dir.exists() {
        return Err(format!(
            "A native VZ machine named '{name}' already exists."
        ));
    }
    if BackendKind::from_spec_file(&ctx.root, name) == BackendKind::Vz {
        return Err(format!(
            "Machine '{name}' already uses the Native VZ engine."
        ));
    }

    // Verify Lima VM is stopped before reading diffdisk
    if let Some(status) = fastpath::fast_vm_status(&lima_dir) {
        if status != "Stopped" {
            return Err(format!("Stop '{name}' before migrating it to Native VZ."));
        }
    } else if !skip_stop_check {
        let stopped = crate::verify_stopped(&ctx.limactl_bin, &ctx.lima_home, name)?;
        if !stopped {
            return Err(format!("Stop '{name}' before migrating it to Native VZ."));
        }
    }

    let source_disk = find_lima_disk(&lima_dir)?;
    let source_len = fs::metadata(&source_disk).map_err(|e| e.to_string())?.len();
    let free = free_bytes_at(&ctx.root)?;
    let required = source_len.saturating_add(512 * 1024 * 1024);
    if free < required {
        return Err(format!(
            "Insufficient free disk space to migrate '{name}' (need ~{} MiB free, have {} MiB).",
            required / (1024 * 1024),
            free / (1024 * 1024)
        ));
    }

    let spec_text = fs::read_to_string(&spec_path).map_err(|e| e.to_string())?;
    let p: Vec<&str> = spec_text.trim().split('\t').collect();
    if p.len() < 4 || !crate::DISTROS.contains(&p[0]) {
        return Err("Machine profile is corrupted.".into());
    }
    let template = p[0];
    let cpus: u32 = p[1].parse().unwrap_or(2).clamp(1, 32);
    let ram_gib: u32 = p[2].parse().unwrap_or(2).clamp(1, 64);
    let disk_gib: u32 = p[3].parse().unwrap_or(24).clamp(8, 512);
    let rosetta = p.get(4).copied() == Some("1");
    let nested = p.get(5).copied() == Some("1");
    let mount_mode = p.get(6).copied().unwrap_or("none");
    let dns = p.get(9).copied().unwrap_or("auto");
    let gui = p.get(10).copied() == Some("1");
    let network = p.get(13).copied().unwrap_or("internet");
    let network = if network == "private" {
        "private"
    } else {
        "internet"
    };

    let mut mounts = Vec::new();
    if mount_mode == "ro" || mount_mode == "rw" {
        mounts.push(vz::VzMount {
            tag: "home".into(),
            host_path: user_home.to_string_lossy().into_owned(),
            guest_path: user_home.to_string_lossy().into_owned(),
            read_only: mount_mode == "ro",
        });
    }

    fs::create_dir_all(&ctx.vz_root).map_err(|e| e.to_string())?;
    let _ = fs::remove_dir_all(&stage_dir);
    fs::create_dir_all(&stage_dir).map_err(|e| e.to_string())?;
    let _ = fs::set_permissions(&stage_dir, fs::Permissions::from_mode(0o700));

    let stage_res = (|| -> Result<(), String> {
        let raw_dst = stage_dir.join("disk.raw");
        if is_qcow2_file(&source_disk)? {
            println!("PROGRESS\tmigrate\tConverting QCOW2 disk to native RAW…");
            qcow2::unpack_qcow2_to_raw(&source_disk, &raw_dst, None)?;
        } else {
            println!("PROGRESS\tmigrate\tCloning disk via APFS CoW…");
            vz::clone_or_copy(&source_disk, &raw_dst)?;
        }
        let target_bytes = u64::from(disk_gib) * 1024 * 1024 * 1024;
        let cur_len = fs::metadata(&raw_dst).map_err(|e| e.to_string())?.len();
        if cur_len < target_bytes {
            vz::ensure_sparse_raw_disk(&raw_dst, u64::from(disk_gib))?;
        }

        let mac = vz::generate_persistent_mac(name);
        fs::write(stage_dir.join("mac-address"), format!("{mac}\n")).map_err(|e| e.to_string())?;
        let ssh_pub = vz::ensure_vz_ssh_key(&stage_dir, name).ok();
        let opts = vz::CidataOptions {
            rosetta,
            network: network.to_string(),
            dns_servers: vz::parse_dns_list(dns),
            mounts: mounts.clone(),
            ssh_public_key: ssh_pub,
            install_guest_agent: true,
            ..vz::CidataOptions::default()
        };
        vz::build_cidata_iso_with_options(name, template, &opts, &stage_dir.join("seed.iso"))?;
        let vm_spec = vz::NativeVmSpec {
            name,
            template,
            cpus,
            ram_gib,
            disk_gib,
            rosetta,
            nested,
            gui,
            network,
            dns,
            mounts: &mounts,
        };
        vz::write_vz_config(&stage_dir, &vm_spec, &mac)?;
        let guest_bin = ctx.vz_bin.with_file_name("msl-guest");
        let _ = vz::stage_guest_agent(&stage_dir, &guest_bin);
        Ok(())
    })();

    if let Err(err) = stage_res {
        let _ = fs::remove_dir_all(&stage_dir);
        return Err(err);
    }

    fs::rename(&stage_dir, &vz_dir).map_err(|e| {
        let _ = fs::remove_dir_all(&stage_dir);
        format!("Failed to finalize migrated VM directory: {e}")
    })?;

    if !skip_boot {
        println!("PROGRESS\tmigrate\tBooting migrated VM to verify readiness…");
        if let Err(err) = verify_migrated_vm_boots(ctx, name) {
            let _ = fs::remove_dir_all(&vz_dir);
            return Err(format!(
                "Migration rolled back (original Lima VM untouched): {err}"
            ));
        }
    }

    // Backup original Lima spec & atomically flip active spec to Native VZ
    let backup_path = lima_dir.join("lima.spec.bak");
    if !backup_path.exists() {
        let _ = fs::write(&backup_path, &spec_text);
    }
    let tmp_spec = ctx.root.join(format!("{name}.spec.tmp"));
    let updated = format_spec_with_vz(&spec_text);
    fs::write(&tmp_spec, updated.as_bytes()).map_err(|e| e.to_string())?;
    fs::rename(&tmp_spec, &spec_path).map_err(|e| e.to_string())?;

    println!(
        "MIGRATED\t{name}\tvz\tOriginal Lima VM preserved at {}",
        lima_dir.display()
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn synthetic_qcow2(marker: &[u8]) -> Vec<u8> {
        let cluster_bits: u32 = 12;
        let cs = 1usize << cluster_bits;
        let mut img = vec![0u8; cs * 4];
        img[0..4].copy_from_slice(QCOW2_MAGIC);
        img[4..8].copy_from_slice(&3u32.to_be_bytes());
        img[20..24].copy_from_slice(&cluster_bits.to_be_bytes());
        img[24..32].copy_from_slice(&(cs as u64).to_be_bytes());
        img[36..40].copy_from_slice(&1u32.to_be_bytes());
        img[40..48].copy_from_slice(&(cs as u64).to_be_bytes());
        img[cs..cs + 8].copy_from_slice(&((cs * 2) as u64).to_be_bytes());
        img[cs * 2..cs * 2 + 8].copy_from_slice(&((cs * 3) as u64).to_be_bytes());
        img[cs * 3..cs * 3 + marker.len()].copy_from_slice(marker);
        img
    }

    #[test]
    fn migrates_stopped_lima_qcow2_preserving_original_and_spec() {
        let tmp = std::env::temp_dir().join(format!("macsl-migrate-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let root = tmp.join("root");
        let lima_home = root.join("vms");
        let lima_dir = lima_home.join("dev");
        fs::create_dir_all(&lima_dir).unwrap();
        let orig_spec = "debian-13\t2\t4\t16\t1\t0\tnone\tdefault\t0\tauto\t0\t0\txfce\tinternet\n";
        fs::write(root.join("dev.spec"), orig_spec).unwrap();
        fs::write(lima_dir.join("lima.yaml"), "arch: aarch64\n").unwrap();
        let marker = b"LIMA-DISK-MARKER-OK";
        fs::write(lima_dir.join("diffdisk"), synthetic_qcow2(marker)).unwrap();

        let ctx = BackendContext::new(
            &root,
            &lima_home,
            Path::new("/bin/true"),
            Path::new("/bin/false"),
        );
        migrate_lima_to_vz_inner(&ctx, "dev", &tmp, true, true).unwrap();

        // Original Lima VM preserved untouched
        assert!(lima_dir.join("diffdisk").is_file());
        assert!(lima_dir.join("lima.yaml").is_file());
        assert_eq!(
            fs::read_to_string(lima_dir.join("lima.spec.bak")).unwrap(),
            orig_spec
        );
        // Active spec switched to VZ while preserving all 14 fields
        let new_spec = fs::read_to_string(root.join("dev.spec")).unwrap();
        assert_eq!(BackendKind::from_spec(&new_spec), BackendKind::Vz);
        assert!(new_spec.starts_with(
            "debian-13\t2\t4\t16\t1\t0\tnone\tdefault\t0\tauto\t0\t0\txfce\tinternet\tvz"
        ));
        // Converted disk.raw holds marker bytes
        let mut head = [0u8; 19];
        fs::File::open(root.join("vz/dev/disk.raw"))
            .unwrap()
            .read_exact(&mut head)
            .unwrap();
        assert_eq!(&head, marker);
        assert!(root.join("vz/dev/config.json").is_file());
        assert!(root.join("vz/dev/seed.iso").is_file());
        // Second migration attempt must be rejected
        assert!(migrate_lima_to_vz_inner(&ctx, "dev", &tmp, true, true).is_err());

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn rolls_back_and_preserves_lima_when_verification_boot_fails() {
        let tmp = std::env::temp_dir().join(format!("macsl-migrate-rb-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let root = tmp.join("root");
        let lima_home = root.join("vms");
        let lima_dir = lima_home.join("rbvm");
        fs::create_dir_all(&lima_dir).unwrap();
        let orig_spec = "debian-13\t2\t2\t8\t0\t0\tnone\tdefault\t0\tauto\t0\t0\txfce\tinternet\n";
        fs::write(root.join("rbvm.spec"), orig_spec).unwrap();
        fs::write(lima_dir.join("lima.yaml"), "arch: aarch64\n").unwrap();
        fs::write(lima_dir.join("diffdisk"), synthetic_qcow2(b"SAFE")).unwrap();

        let ctx = BackendContext::new(
            &root,
            &lima_home,
            Path::new("/bin/true"),
            Path::new("/nonexistent/msl-vz"),
        );
        let res = migrate_lima_to_vz_inner(&ctx, "rbvm", &tmp, true, false);
        assert!(res.is_err());
        assert!(!root.join("vz/rbvm").exists());
        assert!(lima_dir.join("diffdisk").is_file());
        assert_eq!(
            fs::read_to_string(root.join("rbvm.spec")).unwrap(),
            orig_spec
        );
        let _ = fs::remove_dir_all(&tmp);
    }
}
