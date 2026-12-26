// MAC-SL Native Hypervisor Support (Option 3 — Apple Virtualization.framework Engine)
// Zero-dependency Rust implementation of:
//   1. ISO 9660 (ECMA-119) NoCloud `cidata` seed ISO builder (cloud-init without mkisofs/hdiutil)
//   2. QCOW2 header inspection & sparse RAW disk creation/expansion
//   3. Native VZ VM workspace layout (~/.mac-sl/vz/<name>/) & Unix-socket console bridge
use std::{
    fs::{self, File, OpenOptions},
    io::{self, Read, Write},
    os::unix::{fs::DirBuilderExt, net::UnixStream},
    path::Path,
    process::Command,
};

const SECTOR_SIZE: usize = 2048;

fn write_both_u16(buf: &mut [u8], off: usize, val: u16) {
    buf[off..off + 2].copy_from_slice(&val.to_le_bytes());
    buf[off + 2..off + 4].copy_from_slice(&val.to_be_bytes());
}

fn write_both_u32(buf: &mut [u8], off: usize, val: u32) {
    buf[off..off + 4].copy_from_slice(&val.to_le_bytes());
    buf[off + 4..off + 8].copy_from_slice(&val.to_be_bytes());
}

fn dir_record(name: &[u8], lba: u32, size: u32, is_dir: bool) -> Vec<u8> {
    let mut len = 33 + name.len();
    if len % 2 == 1 {
        len += 1;
    }
    let mut rec = vec![0u8; len];
    rec[0] = len as u8;
    write_both_u32(&mut rec, 2, lba);
    write_both_u32(&mut rec, 10, size);
    // Recording timestamp: 2026-01-01 00:00:00 UTC
    rec[18] = 126; // years since 1900
    rec[19] = 1;
    rec[20] = 1;
    rec[25] = if is_dir { 0x02 } else { 0x00 };
    write_both_u16(&mut rec, 28, 1); // volume sequence number
    rec[32] = name.len() as u8;
    rec[33..33 + name.len()].copy_from_slice(name);
    rec
}

/// Generates a spec-compliant ISO 9660 (ECMA-119) NoCloud `cidata` image in pure Rust.
/// Volume label is `CIDATA` (and lowercase-compatible filenames via Joliet-free Rock-free ISO9660
/// standard `META-DATA;1` / `USER-DATA;1`, recognized natively by Linux `cloud-init` NoCloud).
pub fn build_cidata_iso(hostname: &str, rosetta: bool, out_path: &Path) -> Result<(), String> {
    let meta_data = format!("instance-id: macsl-{hostname}\nlocal-hostname: {hostname}\n");
    let mut user_data = format!(
        "#cloud-config\n\
         hostname: {hostname}\n\
         manage_etc_hosts: true\n\
         users:\n\
           - name: macsl\n\
             sudo: ALL=(ALL) NOPASSWD:ALL\n\
             groups: [sudo, wheel]\n\
             shell: /bin/bash\n\
             lock_passwd: false\n\
             plain_text_passwd: macsl\n\
         runcmd:\n\
           - [mkdir, -p, /etc/systemd/system/serial-getty@hvc0.service.d]\n\
           - [sh, -c, \"printf '[Service]\\nExecStart=\\nExecStart=-/sbin/agetty --autologin macsl --noclear %%I $TERM\\n' > /etc/systemd/system/serial-getty@hvc0.service.d/autologin.conf\"]\n\
           - [systemctl, daemon-reload]\n\
           - [systemctl, restart, serial-getty@hvc0.service]\n"
    );
    if rosetta {
        user_data.push_str(
            "  - [mkdir, -p, /mnt/rosetta]\n\
             - [mount, -t, virtiofs, rosetta, /mnt/rosetta]\n",
        );
    }

    let meta_bytes = meta_data.as_bytes();
    let user_bytes = user_data.as_bytes();

    // Sector layout:
    //  0..16 : System Area (zeros)
    //  16    : Primary Volume Descriptor (PVD)
    //  17    : Volume Descriptor Set Terminator
    //  18    : Root Directory Sector
    //  19    : L-Path Table
    //  20    : M-Path Table
    //  21..  : META-DATA file
    //  21+M..: USER-DATA file
    let meta_sectors = meta_bytes.len().div_ceil(SECTOR_SIZE).max(1) as u32;
    let user_sectors = user_bytes.len().div_ceil(SECTOR_SIZE).max(1) as u32;
    let root_lba: u32 = 18;
    let l_path_lba: u32 = 19;
    let m_path_lba: u32 = 20;
    let meta_lba: u32 = 21;
    let user_lba: u32 = meta_lba + meta_sectors;
    let total_sectors: u32 = user_lba + user_sectors;

    let mut iso = vec![0u8; (total_sectors as usize) * SECTOR_SIZE];

    // Build Root Directory
    let mut root_dir = Vec::new();
    root_dir.extend_from_slice(&dir_record(&[0x00], root_lba, SECTOR_SIZE as u32, true));
    root_dir.extend_from_slice(&dir_record(&[0x01], root_lba, SECTOR_SIZE as u32, true));
    root_dir.extend_from_slice(&dir_record(
        b"META-DATA;1",
        meta_lba,
        meta_bytes.len() as u32,
        false,
    ));
    root_dir.extend_from_slice(&dir_record(
        b"USER-DATA;1",
        user_lba,
        user_bytes.len() as u32,
        false,
    ));
    let root_off = (root_lba as usize) * SECTOR_SIZE;
    iso[root_off..root_off + root_dir.len()].copy_from_slice(&root_dir);

    // Build Primary Volume Descriptor (Sector 16)
    let pvd = &mut iso[16 * SECTOR_SIZE..17 * SECTOR_SIZE];
    pvd[0] = 0x01; // Primary Volume Descriptor
    pvd[1..6].copy_from_slice(b"CD001");
    pvd[6] = 0x01; // Version
    pvd[8..40].fill(b' ');
    pvd[8..13].copy_from_slice(b"MACSL");
    pvd[40..72].fill(b' ');
    pvd[40..46].copy_from_slice(b"CIDATA");
    write_both_u32(pvd, 80, total_sectors);
    write_both_u16(pvd, 120, 1); // Volume Set Size
    write_both_u16(pvd, 124, 1); // Volume Sequence Number
    write_both_u16(pvd, 128, SECTOR_SIZE as u16); // Logical Block Size
    write_both_u32(pvd, 132, 10); // Path Table Size
    pvd[140..144].copy_from_slice(&l_path_lba.to_le_bytes());
    pvd[148..152].copy_from_slice(&m_path_lba.to_be_bytes());
    // Root Directory Record (34 bytes at offset 156)
    let root_rec = dir_record(&[0x00], root_lba, SECTOR_SIZE as u32, true);
    pvd[156..156 + root_rec.len()].copy_from_slice(&root_rec);
    pvd[881] = 0x01; // File Structure Version

    // Volume Descriptor Set Terminator (Sector 17)
    let term = &mut iso[17 * SECTOR_SIZE..18 * SECTOR_SIZE];
    term[0] = 0xFF;
    term[1..6].copy_from_slice(b"CD001");
    term[6] = 0x01;

    // L-Path Table (Sector 19, little-endian)
    let lp =
        &mut iso[(l_path_lba as usize) * SECTOR_SIZE..((l_path_lba + 1) as usize) * SECTOR_SIZE];
    lp[0] = 1;
    lp[2..6].copy_from_slice(&root_lba.to_le_bytes());
    lp[6..8].copy_from_slice(&1u16.to_le_bytes());
    lp[8] = 0;

    // M-Path Table (Sector 20, big-endian)
    let mp =
        &mut iso[(m_path_lba as usize) * SECTOR_SIZE..((m_path_lba + 1) as usize) * SECTOR_SIZE];
    mp[0] = 1;
    mp[2..6].copy_from_slice(&root_lba.to_be_bytes());
    mp[6..8].copy_from_slice(&1u16.to_be_bytes());
    mp[8] = 0;

    // Write file payloads
    let m_off = (meta_lba as usize) * SECTOR_SIZE;
    iso[m_off..m_off + meta_bytes.len()].copy_from_slice(meta_bytes);
    let u_off = (user_lba as usize) * SECTOR_SIZE;
    iso[u_off..u_off + user_bytes.len()].copy_from_slice(user_bytes);

    fs::write(out_path, iso).map_err(|e| format!("Cannot write cidata seed ISO: {e}"))
}

#[allow(dead_code)]
#[derive(Debug, PartialEq, Eq)]
pub struct Qcow2Header {
    pub version: u32,
    pub cluster_bits: u32,
    pub virtual_size: u64,
}

/// Inspects a QCOW2 v2/v3 header in pure Rust (magic `QFI\xfb`).
#[allow(dead_code)]
pub fn inspect_qcow2(path: &Path) -> Result<Option<Qcow2Header>, String> {
    let mut f = File::open(path).map_err(|e| e.to_string())?;
    let mut hdr = [0u8; 72];
    let n = f.read(&mut hdr).map_err(|e| e.to_string())?;
    if n < 32 || &hdr[0..4] != b"QFI\xfb" {
        return Ok(None);
    }
    let version = u32::from_be_bytes(hdr[4..8].try_into().unwrap());
    let cluster_bits = u32::from_be_bytes(hdr[20..24].try_into().unwrap());
    let virtual_size = u64::from_be_bytes(hdr[24..32].try_into().unwrap());
    Ok(Some(Qcow2Header {
        version,
        cluster_bits,
        virtual_size,
    }))
}

/// Creates or expands a sparse APFS raw disk image without zero-filling unused blocks.
pub fn ensure_sparse_raw_disk(path: &Path, size_gib: u64) -> Result<(), String> {
    let target_bytes = size_gib
        .checked_mul(1024 * 1024 * 1024)
        .ok_or("Disk size overflow.")?;
    let file = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(false)
        .open(path)
        .map_err(|e| format!("Cannot open raw disk: {e}"))?;
    let current = file.metadata().map_err(|e| e.to_string())?.len();
    if current > target_bytes {
        return Err(format!(
            "Raw disk cannot shrink below current size ({} GiB).",
            current / (1024 * 1024 * 1024)
        ));
    }
    if current < target_bytes {
        file.set_len(target_bytes)
            .map_err(|e| format!("Cannot expand sparse disk: {e}"))?;
    }
    Ok(())
}

pub struct NativeVmSpec<'a> {
    pub name: &'a str,
    pub template: &'a str,
    pub cpus: u32,
    pub ram_gib: u32,
    pub disk_gib: u32,
    pub rosetta: bool,
    pub nested: bool,
}

/// Prepares a native VZ VM directory (`~/.mac-sl/vz/<name>/`) with `config.json`, `seed.iso`,
/// and a sparse `disk.raw` image.
pub fn init_native_vm(vz_root: &Path, spec: &NativeVmSpec<'_>) -> Result<(), String> {
    let vm_dir = vz_root.join(spec.name);
    if vm_dir.exists() {
        return Err("A native VZ machine already uses this name.".into());
    }
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&vm_dir)
        .map_err(|e| e.to_string())?;

    let seed_iso = vm_dir.join("seed.iso");
    build_cidata_iso(spec.name, spec.rosetta, &seed_iso)?;

    let disk_raw = vm_dir.join("disk.raw");
    ensure_sparse_raw_disk(&disk_raw, u64::from(spec.disk_gib))?;

    let cfg = format!(
        "{{\n\
         \x20 \"name\": \"{}\",\n\
         \x20 \"template\": \"{}\",\n\
         \x20 \"cpus\": {},\n\
         \x20 \"ramGiB\": {},\n\
         \x20 \"diskGiB\": {},\n\
         \x20 \"rosetta\": {},\n\
         \x20 \"nested\": {}\n\
         }}\n",
        spec.name, spec.template, spec.cpus, spec.ram_gib, spec.disk_gib, spec.rosetta, spec.nested
    );
    fs::write(vm_dir.join("config.json"), cfg).map_err(|e| e.to_string())?;
    Ok(())
}

#[cfg(target_os = "macos")]
extern "C" {
    fn clonefile(src: *const std::ffi::c_char, dst: *const std::ffi::c_char, flags: u32) -> i32;
    fn kill(pid: i32, sig: i32) -> i32;
}

/// Sends a control signal (`SIGTERM=15` ACPI stop, `SIGUSR1=30` pause+save, `SIGUSR2=31` balloon
/// reclaim) to a running native `msl-vz` process tracked by `vz.pid`.
pub fn signal_native_vm(vz_root: &Path, name: &str, sig: i32) -> Result<(), String> {
    let pid_file = vz_root.join(name).join("vz.pid");
    if !pid_file.is_file() || pid_file.is_symlink() {
        return Err("Native VZ machine is not running.".into());
    }
    let pid = fs::read_to_string(&pid_file)
        .map_err(|e| e.to_string())?
        .trim()
        .parse::<i32>()
        .map_err(|_| "Corrupted vz.pid file.".to_string())?;
    if !crate::fastpath::pid_alive(pid) {
        return Err("Native VZ machine is not running.".into());
    }
    #[cfg(target_os = "macos")]
    {
        if unsafe { kill(pid, sig) } != 0 {
            return Err(format!(
                "Failed to signal native VZ process {pid}: {}",
                io::Error::last_os_error()
            ));
        }
        Ok(())
    }
    #[cfg(not(target_os = "macos"))]
    {
        let _ = (pid, sig);
        Err("Native VZ signaling is only supported on macOS.".into())
    }
}

fn parse_config_disk_gib(cfg_json: &str) -> Option<u64> {
    for line in cfg_json.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix("\"diskGiB\":") {
            return rest.trim().trim_end_matches(',').trim().parse::<u64>().ok();
        }
    }
    None
}

/// Pools an unpacked golden base `.raw` image in `cache_root/vz-base/<sha256>.raw` and clones it
/// instantly into `vz_root/<name>/disk.raw` using APFS Copy-on-Write (`clonefile(2)`).
pub fn prepare_vm_disk_from_qcow2(
    vz_root: &Path,
    cache_root: &Path,
    name: &str,
    qcow2_path: &Path,
) -> Result<u64, String> {
    let vm_dir = vz_root.join(name);
    let cfg_path = vm_dir.join("config.json");
    if !vm_dir.is_dir() || vm_dir.is_symlink() || !cfg_path.is_file() {
        return Err("Native VZ machine not found. Run `msl vz-init` first.".into());
    }
    if !qcow2_path.is_file() {
        return Err("QCOW2 source image not found.".into());
    }
    let pid_file = vm_dir.join("vz.pid");
    if let Ok(pid_text) = fs::read_to_string(&pid_file) {
        if let Ok(pid) = pid_text.trim().parse::<i32>() {
            if crate::fastpath::pid_alive(pid) {
                return Err("Stop the native VZ machine before replacing its disk.".into());
            }
        }
    }
    let hash = crate::sha256::hash_file(qcow2_path)
        .map_err(|e| format!("Failed to hash QCOW2 image: {e}"))?;
    let base_dir = cache_root.join("vz-base");
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&base_dir)
        .map_err(|e| e.to_string())?;
    let base_raw = base_dir.join(format!("{hash}.raw"));
    if !base_raw.is_file() {
        let part = base_dir.join(format!("{hash}.raw.part"));
        if let Err(e) = crate::qcow2::unpack_qcow2_to_raw(qcow2_path, &part, None) {
            let _ = fs::remove_file(&part);
            return Err(e);
        }
        fs::rename(&part, &base_raw).map_err(|e| format!("Cannot commit base image: {e}"))?;
    }

    let disk_raw = vm_dir.join("disk.raw");
    if disk_raw.exists() {
        fs::remove_file(&disk_raw).map_err(|e| e.to_string())?;
    }
    clone_or_copy(&base_raw, &disk_raw)?;

    let cfg_text = fs::read_to_string(&cfg_path).map_err(|e| e.to_string())?;
    if let Some(gib) = parse_config_disk_gib(&cfg_text) {
        ensure_sparse_raw_disk(&disk_raw, gib)?;
    }
    fs::metadata(&disk_raw)
        .map(|m| m.len())
        .map_err(|e| e.to_string())
}

/// Performs an instant 0-byte APFS Copy-on-Write clone on macOS, falling back to `fs::copy`
/// only when the underlying filesystem does not support `clonefile(2)` (`ENOTSUP`).
fn clone_or_copy(src: &Path, dst: &Path) -> Result<(), String> {
    #[cfg(target_os = "macos")]
    {
        use std::{ffi::CString, os::unix::ffi::OsStrExt};
        if let (Ok(c_src), Ok(c_dst)) = (
            CString::new(src.as_os_str().as_bytes()),
            CString::new(dst.as_os_str().as_bytes()),
        ) {
            if unsafe { clonefile(c_src.as_ptr(), c_dst.as_ptr(), 0) } == 0 {
                return Ok(());
            }
            let err = io::Error::last_os_error();
            if err.raw_os_error() != Some(45 /* ENOTSUP */) {
                return Err(format!("APFS clone failed: {err}"));
            }
        }
    }
    fs::copy(src, dst)
        .map(|_| ())
        .map_err(|e| format!("Copy failed: {e}"))
}

/// Creates an instant APFS CoW snapshot of a stopped native VZ machine (`disk.raw`, `efi-vars.fd`,
/// updated `config.json`, and freshly generated `seed.iso`).
pub fn snapshot_native_vm(vz_root: &Path, src: &str, dst: &str) -> Result<(), String> {
    let src_dir = vz_root.join(src);
    let dst_dir = vz_root.join(dst);
    if !src_dir.is_dir() || src_dir.is_symlink() || !src_dir.join("config.json").is_file() {
        return Err("Cannot verify the source native VZ machine.".into());
    }
    if dst_dir.exists() {
        return Err("A native VZ machine or snapshot already uses this name.".into());
    }
    let pid_file = src_dir.join("vz.pid");
    if let Ok(pid_text) = fs::read_to_string(&pid_file) {
        if let Ok(pid) = pid_text.trim().parse::<i32>() {
            if crate::fastpath::pid_alive(pid) {
                return Err("Stop the native VZ machine before taking a snapshot.".into());
            }
        }
    }
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&dst_dir)
        .map_err(|e| e.to_string())?;

    let cleanup = |dir: &Path| {
        let _ = fs::remove_dir_all(dir);
    };
    let disk_src = src_dir.join("disk.raw");
    if disk_src.is_file() {
        if let Err(e) = clone_or_copy(&disk_src, &dst_dir.join("disk.raw")) {
            cleanup(&dst_dir);
            return Err(e);
        }
    }
    let efi_src = src_dir.join("efi-vars.fd");
    if efi_src.is_file() {
        if let Err(e) = clone_or_copy(&efi_src, &dst_dir.join("efi-vars.fd")) {
            cleanup(&dst_dir);
            return Err(e);
        }
    }
    let cfg_text = match fs::read_to_string(src_dir.join("config.json")) {
        Ok(t) => t,
        Err(e) => {
            cleanup(&dst_dir);
            return Err(e.to_string());
        }
    };
    let updated_cfg = cfg_text.replace(
        &format!("\"name\": \"{src}\""),
        &format!("\"name\": \"{dst}\""),
    );
    let rosetta = cfg_text.contains("\"rosetta\": true");
    if let Err(e) = fs::write(dst_dir.join("config.json"), updated_cfg) {
        cleanup(&dst_dir);
        return Err(e.to_string());
    }
    if let Err(e) = build_cidata_iso(dst, rosetta, &dst_dir.join("seed.iso")) {
        cleanup(&dst_dir);
        return Err(e);
    }
    Ok(())
}

/// Bridges stdin/stdout directly to a running native `msl-vz` VirtioConsole Unix socket (zero SSH!).
pub fn attach_console(socket_path: &Path) -> Result<(), String> {
    let stream = UnixStream::connect(socket_path)
        .map_err(|e| format!("Cannot connect to VirtioConsole socket: {e}"))?;
    let mut reader = stream.try_clone().map_err(|e| e.to_string())?;
    let mut writer = stream;

    let rx = std::thread::spawn(move || {
        let mut out = io::stdout();
        let mut buf = [0u8; 4096];
        while let Ok(n) = reader.read(&mut buf) {
            if n == 0 {
                break;
            }
            if out.write_all(&buf[..n]).is_err() {
                break;
            }
            let _ = out.flush();
        }
    });

    let mut stdin = io::stdin();
    let mut buf = [0u8; 1024];
    while let Ok(n) = stdin.read(&mut buf) {
        if n == 0 {
            break;
        }
        if writer.write_all(&buf[..n]).is_err() {
            break;
        }
        let _ = writer.flush();
    }
    let _ = rx.join();
    Ok(())
}

/// Launches the bundled `msl-vz` Apple Virtualization.framework runner binary.
pub fn spawn_vz_runner(runner_bin: &Path, vm_dir: &Path) -> Result<(), String> {
    if !runner_bin.is_file() {
        return Err("Native VZ hypervisor binary (msl-vz) is missing. Rebuild MAC-SL.".into());
    }
    let status = Command::new(runner_bin)
        .arg("run")
        .arg(vm_dir)
        .status()
        .map_err(|e| format!("Failed to start msl-vz: {e}"))?;
    if !status.success() {
        return Err("Native VZ hypervisor exited with an error.".into());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_valid_iso9660_cidata_seed() {
        let tmp = std::env::temp_dir().join(format!("macsl-iso-{}.iso", std::process::id()));
        build_cidata_iso("lab-vz", true, &tmp).unwrap();
        let data = fs::read(&tmp).unwrap();
        assert!(data.len() >= 23 * SECTOR_SIZE);
        // Verify ISO 9660 Primary Volume Descriptor magic & CIDATA volume label
        assert_eq!(&data[16 * SECTOR_SIZE + 1..16 * SECTOR_SIZE + 6], b"CD001");
        assert_eq!(
            &data[16 * SECTOR_SIZE + 40..16 * SECTOR_SIZE + 46],
            b"CIDATA"
        );
        // Verify Terminator Descriptor
        assert_eq!(data[17 * SECTOR_SIZE], 0xFF);
        assert_eq!(&data[17 * SECTOR_SIZE + 1..17 * SECTOR_SIZE + 6], b"CD001");
        // Verify cloud-init payloads present
        let text = String::from_utf8_lossy(&data);
        assert!(text.contains("local-hostname: lab-vz"));
        assert!(text.contains("serial-getty@hvc0"));
        assert!(text.contains("mount, -t, virtiofs, rosetta"));
        let _ = fs::remove_file(&tmp);
    }

    #[test]
    fn inspects_qcow2_header_and_sparse_raw_disk() {
        let tmp_dir = std::env::temp_dir().join(format!("macsl-vz-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp_dir);
        fs::create_dir_all(&tmp_dir).unwrap();

        // Synthetic QCOW2 v3 header (16 GiB virtual size, 64 KiB clusters)
        let mut qcow = [0u8; 72];
        qcow[0..4].copy_from_slice(b"QFI\xfb");
        qcow[4..8].copy_from_slice(&3u32.to_be_bytes());
        qcow[20..24].copy_from_slice(&16u32.to_be_bytes());
        qcow[24..32].copy_from_slice(&(16u64 * 1024 * 1024 * 1024).to_be_bytes());
        let qpath = tmp_dir.join("test.qcow2");
        fs::write(&qpath, qcow).unwrap();
        let info = inspect_qcow2(&qpath).unwrap().unwrap();
        assert_eq!(info.version, 3);
        assert_eq!(info.cluster_bits, 16);
        assert_eq!(info.virtual_size, 16 * 1024 * 1024 * 1024);

        // Sparse raw disk creation + expansion + shrink guard
        let raw = tmp_dir.join("disk.raw");
        ensure_sparse_raw_disk(&raw, 16).unwrap();
        assert_eq!(fs::metadata(&raw).unwrap().len(), 16 * 1024 * 1024 * 1024);
        ensure_sparse_raw_disk(&raw, 24).unwrap();
        assert_eq!(fs::metadata(&raw).unwrap().len(), 24 * 1024 * 1024 * 1024);
        assert!(ensure_sparse_raw_disk(&raw, 16).is_err());

        let _ = fs::remove_dir_all(&tmp_dir);
    }

    #[test]
    fn snapshots_native_vm_with_apfs_clonefile() {
        let vz_root = std::env::temp_dir().join(format!("macsl-snap-{}", std::process::id()));
        let _ = fs::remove_dir_all(&vz_root);
        let spec = NativeVmSpec {
            name: "base",
            template: "ubuntu-24.04",
            cpus: 2,
            ram_gib: 2,
            disk_gib: 16,
            rosetta: true,
            nested: false,
        };
        init_native_vm(&vz_root, &spec).unwrap();
        snapshot_native_vm(&vz_root, "base", "snap-1").unwrap();
        assert!(vz_root.join("snap-1/disk.raw").is_file());
        assert!(vz_root.join("snap-1/seed.iso").is_file());
        let cfg = fs::read_to_string(vz_root.join("snap-1/config.json")).unwrap();
        assert!(cfg.contains("\"name\": \"snap-1\""));
        assert!(snapshot_native_vm(&vz_root, "base", "snap-1").is_err());
        let _ = fs::remove_dir_all(&vz_root);
    }

    #[test]
    fn pools_golden_base_image_with_clonefile() {
        let tmp = std::env::temp_dir().join(format!("macsl-pool-{}", std::process::id()));
        let vz_root = tmp.join("vz");
        let cache_root = tmp.join("cache");
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();

        // Build minimal synthetic QCOW2 v3 image (2 clusters of 4096 bytes)
        let cluster_bits: u32 = 12;
        let cluster_size = 1usize << cluster_bits;
        let virtual_size = cluster_size as u64;
        let mut img = vec![0u8; cluster_size * 4];
        img[0..4].copy_from_slice(b"QFI\xfb");
        img[4..8].copy_from_slice(&3u32.to_be_bytes());
        img[20..24].copy_from_slice(&cluster_bits.to_be_bytes());
        img[24..32].copy_from_slice(&virtual_size.to_be_bytes());
        img[36..40].copy_from_slice(&1u32.to_be_bytes());
        img[40..48].copy_from_slice(&(cluster_size as u64).to_be_bytes());
        img[cluster_size..cluster_size + 8]
            .copy_from_slice(&((cluster_size * 2) as u64).to_be_bytes());
        img[cluster_size * 2..cluster_size * 2 + 8]
            .copy_from_slice(&((cluster_size * 3) as u64).to_be_bytes());
        let marker = b"GOLDEN-BASE-POOL";
        img[cluster_size * 3..cluster_size * 3 + marker.len()].copy_from_slice(marker);

        let qcow_path = tmp.join("golden.qcow2");
        fs::write(&qcow_path, &img).unwrap();

        let spec = NativeVmSpec {
            name: "pooled-vm",
            template: "ubuntu-24.04",
            cpus: 2,
            ram_gib: 2,
            disk_gib: 8,
            rosetta: false,
            nested: false,
        };
        init_native_vm(&vz_root, &spec).unwrap();
        let final_len =
            prepare_vm_disk_from_qcow2(&vz_root, &cache_root, "pooled-vm", &qcow_path).unwrap();
        assert_eq!(final_len, 8 * 1024 * 1024 * 1024);

        // Verify base image was cached under cache/vz-base/
        let base_entries: Vec<_> = fs::read_dir(cache_root.join("vz-base"))
            .unwrap()
            .flatten()
            .collect();
        assert_eq!(base_entries.len(), 1);

        // Verify marker bytes were cloned into disk.raw
        let mut head = [0u8; 16];
        File::open(vz_root.join("pooled-vm/disk.raw"))
            .unwrap()
            .read_exact(&mut head)
            .unwrap();
        assert_eq!(&head, marker);

        let _ = fs::remove_dir_all(&tmp);
    }
}
