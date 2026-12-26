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
}
