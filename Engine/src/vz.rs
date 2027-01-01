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

const FORBIDDEN_MOUNT_ROOTS: &[&str] = &[
    "/", "/System", "/usr", "/bin", "/sbin", "/etc", "/var", "/private",
];

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VzMount {
    pub tag: String,
    pub host_path: String,
    pub guest_path: String,
    pub read_only: bool,
}

#[derive(Debug, Clone)]
pub struct VzCreateExtras {
    pub custom_mac: Option<String>,
    pub balloon: bool,
    pub audio: bool,
    pub display_res: (u32, u32),
    pub host_aliases: bool,
    pub install_guest_agent: bool,
    pub user_shell: Option<String>,
    pub extra_ssh_pubkey: Option<String>,
    pub packages: Vec<String>,
}

impl Default for VzCreateExtras {
    fn default() -> Self {
        Self {
            custom_mac: None,
            balloon: true,
            audio: true,
            display_res: (1920, 1200),
            host_aliases: true,
            install_guest_agent: true,
            user_shell: None,
            extra_ssh_pubkey: None,
            packages: Vec::new(),
        }
    }
}

#[derive(Debug, Clone)]
pub struct CidataOptions {
    pub rosetta: bool,
    pub network: String,
    pub dns_servers: Vec<String>,
    pub mounts: Vec<VzMount>,
    pub ssh_public_key: Option<String>,
    pub install_guest_agent: bool,
    pub host_aliases: bool,
    pub user_shell: Option<String>,
    pub extra_ssh_pubkey: Option<String>,
    pub packages: Vec<String>,
}

impl Default for CidataOptions {
    fn default() -> Self {
        Self {
            rosetta: false,
            network: "internet".into(),
            dns_servers: Vec::new(),
            mounts: Vec::new(),
            ssh_public_key: None,
            install_guest_agent: true,
            host_aliases: true,
            user_shell: None,
            extra_ssh_pubkey: None,
            packages: Vec::new(),
        }
    }
}

pub fn validate_mac_address(raw: &str) -> Result<String, String> {
    let s = raw.trim().to_ascii_lowercase();
    let parts: Vec<&str> = s.split(':').collect();
    if parts.len() != 6 || parts.iter().any(|p| p.len() != 2) {
        return Err("MAC address must use format xx:xx:xx:xx:xx:xx.".into());
    }
    let mut bytes = [0u8; 6];
    for (i, part) in parts.iter().enumerate() {
        bytes[i] = u8::from_str_radix(part, 16)
            .map_err(|_| "MAC address contains invalid hex digits.".to_string())?;
    }
    if bytes == [0; 6] || bytes == [0xFF; 6] {
        return Err("MAC address cannot be all-zero or broadcast.".into());
    }
    if bytes[0] & 1 == 1 {
        return Err("MAC address must be unicast (first byte must be even).".into());
    }
    Ok(s)
}

pub fn parse_display_res(raw: &str) -> Result<(u32, u32), String> {
    match raw.trim() {
        "1920x1080" => Ok((1920, 1080)),
        "1920x1200" => Ok((1920, 1200)),
        "2560x1440" => Ok((2560, 1440)),
        "3024x1964" => Ok((3024, 1964)),
        "3840x2160" => Ok((3840, 2160)),
        _ => Err(
            "Display resolution must be 1920x1080, 1920x1200, 2560x1440, 3024x1964, or 3840x2160."
                .into(),
        ),
    }
}

pub fn validate_ssh_pubkey(raw: &str) -> Result<String, String> {
    let s = raw.trim();
    if s.is_empty() {
        return Err("SSH public key cannot be empty.".into());
    }
    if s.len() > 1024
        || s.contains('\n')
        || s.contains('\r')
        || s.contains('"')
        || s.bytes().any(|b| b < 0x20 || b == 0x7F)
    {
        return Err(
            "SSH public key must be a single clean line without quotes or control chars.".into(),
        );
    }
    if !(s.starts_with("ssh-ed25519 ")
        || s.starts_with("ssh-rsa ")
        || s.starts_with("ecdsa-sha2-nistp256 "))
    {
        return Err(
            "SSH public key must start with ssh-ed25519, ssh-rsa, or ecdsa-sha2-nistp256.".into(),
        );
    }
    Ok(s.to_string())
}

pub fn validate_package_name(raw: &str) -> Result<String, String> {
    let s = raw.trim().to_ascii_lowercase();
    let bytes = s.as_bytes();
    if bytes.is_empty() || bytes.len() > 48 {
        return Err(format!("Invalid package name '{raw}'."));
    }
    if !bytes[0].is_ascii_alphanumeric()
        || !bytes.iter().all(|b| {
            b.is_ascii_lowercase() || b.is_ascii_digit() || matches!(b, b'+' | b'.' | b'-')
        })
    {
        return Err(format!("Invalid package name '{raw}'."));
    }
    Ok(s)
}

pub fn parse_package_list(raw: &str) -> Result<Vec<String>, String> {
    let mut out = Vec::new();
    for part in raw.split(',') {
        let trimmed = part.trim();
        if trimmed.is_empty() {
            continue;
        }
        let pkg = validate_package_name(trimmed)?;
        if !out.contains(&pkg) {
            out.push(pkg);
        }
        if out.len() > 12 {
            return Err("At most 12 first-boot packages are allowed.".into());
        }
    }
    Ok(out)
}

/// Generates a per-machine Ed25519 SSH keypair inside `vm_dir` (`id_ed25519` mode `0600`)
/// and returns the public key string for cloud-init injection.
pub fn ensure_vz_ssh_key(vm_dir: &Path, name: &str) -> Result<String, String> {
    use std::os::unix::fs::PermissionsExt;
    let priv_key = vm_dir.join("id_ed25519");
    let pub_key = vm_dir.join("id_ed25519.pub");
    if !priv_key.is_file() || !pub_key.is_file() {
        let _ = fs::remove_file(&priv_key);
        let _ = fs::remove_file(&pub_key);
        let comment = format!("macsl-{name}");
        let status = Command::new("/usr/bin/ssh-keygen")
            .args(["-q", "-t", "ed25519", "-N", "", "-C", &comment, "-f"])
            .arg(&priv_key)
            .status()
            .map_err(|e| format!("Failed to invoke ssh-keygen: {e}"))?;
        if !status.success() {
            return Err("ssh-keygen failed to create VM keypair.".into());
        }
        let _ = fs::set_permissions(&priv_key, fs::Permissions::from_mode(0o600));
    }
    let text =
        fs::read_to_string(&pub_key).map_err(|e| format!("Cannot read VM SSH public key: {e}"))?;
    Ok(text.trim().to_string())
}

/// Copies the bundled static ARM64 `msl-guest` binary into `vm_dir/runtime/msl-guest`
/// so `msl-vz` can share only that directory read-only over VirtioFS (`macsl-runtime`).
pub fn stage_guest_agent(vm_dir: &Path, guest_bin: &Path) -> Result<bool, String> {
    use std::os::unix::fs::PermissionsExt;
    if !guest_bin.is_file() || guest_bin.is_symlink() {
        return Ok(false);
    }
    let rt_dir = vm_dir.join("runtime");
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&rt_dir)
        .map_err(|e| e.to_string())?;
    let dest = rt_dir.join("msl-guest");
    fs::copy(guest_bin, &dest).map_err(|e| format!("Cannot stage msl-guest binary: {e}"))?;
    fs::set_permissions(&dest, fs::Permissions::from_mode(0o755)).map_err(|e| e.to_string())?;
    Ok(true)
}

pub fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c => out.push(c),
        }
    }
    out
}

pub fn parse_dns_list(dns: &str) -> Vec<String> {
    let trimmed = dns.trim();
    if trimmed.is_empty() || trimmed == "auto" {
        return Vec::new();
    }
    trimmed
        .split(',')
        .map(str::trim)
        .filter(|s| s.parse::<std::net::Ipv4Addr>().is_ok())
        .map(String::from)
        .collect()
}

pub fn generate_persistent_mac(seed: &str) -> String {
    let hash = crate::sha256::hash_bytes(seed.as_bytes());
    let b3 = u8::from_str_radix(&hash[0..2], 16).unwrap_or(0x10);
    let b4 = u8::from_str_radix(&hash[2..4], 16).unwrap_or(0x20);
    let b5 = u8::from_str_radix(&hash[4..6], 16).unwrap_or(0x30);
    format!("52:54:00:{b3:02x}:{b4:02x}:{b5:02x}")
}

pub fn validate_vz_mount(m: &VzMount) -> Result<(), String> {
    if m.tag.is_empty()
        || m.tag.len() > 36
        || !m
            .tag
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
    {
        return Err("Mount tag must be 1–36 alphanumeric, '_' or '-' characters.".into());
    }
    if !m.host_path.starts_with('/')
        || m.host_path.contains('\0')
        || m.host_path.split('/').any(|p| p == "..")
    {
        return Err("Shared folder host path must be a safe absolute path.".into());
    }
    let normalized = m.host_path.trim_end_matches('/');
    let cmp_path = if normalized.is_empty() {
        "/"
    } else {
        normalized
    };
    if FORBIDDEN_MOUNT_ROOTS.contains(&cmp_path) {
        return Err("System root directories cannot be shared with a VM.".into());
    }
    let host = Path::new(&m.host_path);
    if host.is_symlink() || !host.is_dir() {
        return Err("Shared folder must be an existing non-symlink directory.".into());
    }
    if !m.guest_path.starts_with('/')
        || m.guest_path.contains('\0')
        || m.guest_path.contains('\'')
        || m.guest_path.split('/').any(|p| p == "..")
    {
        return Err("Guest mount path must be a safe absolute path.".into());
    }
    Ok(())
}

/// Generates a spec-compliant ISO 9660 (ECMA-119) NoCloud `cidata` image in pure Rust
/// with automatic rootfs expansion (`growpart` + `resize_rootfs`), per-distro init setup
/// (systemd or OpenRC), `host.docker.internal`/`host.macsl.internal` aliases, custom DNS,
/// VirtioFS mounts (RO/RW), and optional template `runcmd` provisioning (Docker, K3s).
pub fn build_cidata_iso_with_options(
    hostname: &str,
    template: &str,
    opts: &CidataOptions,
    out_path: &Path,
) -> Result<(), String> {
    for m in &opts.mounts {
        validate_vz_mount(m)?;
    }
    let meta_data = format!("instance-id: macsl-{hostname}\nlocal-hostname: {hostname}\n");
    let entry = crate::catalog::lookup(template);
    let init_sys = entry
        .map(|e| e.init_system)
        .unwrap_or(crate::catalog::InitSystem::Systemd);
    let user_shell = match opts.user_shell.as_deref() {
        Some("/bin/bash") => "/bin/bash",
        Some("/bin/zsh") => "/bin/zsh",
        Some("/bin/sh") => "/bin/sh",
        _ => {
            if init_sys == crate::catalog::InitSystem::OpenRc {
                "/bin/sh"
            } else {
                "/bin/bash"
            }
        }
    };
    let mut user_data = format!(
        concat!(
            "#cloud-config\n",
            "hostname: {host}\n",
            "manage_etc_hosts: true\n",
            "growpart:\n",
            "  mode: auto\n",
            "  devices: ['/']\n",
            "  ignore_growroot_disabled: false\n",
            "resize_rootfs: true\n",
            "users:\n",
            "  - name: macsl\n",
            "    sudo: ALL=(ALL) NOPASSWD:ALL\n",
            "    groups: [sudo, wheel]\n",
            "    shell: {shell}\n",
            "    lock_passwd: false\n",
            "    plain_text_passwd: macsl\n",
        ),
        host = hostname,
        shell = user_shell,
    );
    let mut auth_keys = Vec::new();
    if let Some(ref pubkey) = opts.ssh_public_key {
        let clean = pubkey.trim();
        if !clean.is_empty() && !clean.contains('\n') && !clean.contains('"') {
            auth_keys.push(clean.to_string());
        }
    }
    if let Some(ref extra_key) = opts.extra_ssh_pubkey {
        let clean = validate_ssh_pubkey(extra_key)?;
        if !auth_keys.contains(&clean) {
            auth_keys.push(clean);
        }
    }
    if !auth_keys.is_empty() {
        user_data.push_str("    ssh_authorized_keys:\n");
        for k in auth_keys {
            user_data.push_str(&format!("      - \"{k}\"\n"));
        }
    }
    if opts.network != "private" && !opts.packages.is_empty() {
        user_data.push_str("packages:\n");
        for pkg in &opts.packages {
            let valid_pkg = validate_package_name(pkg)?;
            user_data.push_str(&format!("  - {valid_pkg}\n"));
        }
    }
    let mut has_write_files = false;
    if opts.network != "private" && opts.host_aliases {
        has_write_files = true;
        user_data.push_str(concat!(
            "write_files:\n",
            "  - path: /usr/local/bin/macsl-sync-hosts\n",
            "    permissions: '0755'\n",
            "    content: |\n",
            "      #!/bin/sh\n",
            "      GW=$(ip route show default 2>/dev/null | awk '{print $3; exit}')\n",
            "      [ -n \"$GW\" ] || GW=192.168.64.1\n",
            "      sed -i '/host\\.docker\\.internal/d;/host\\.macsl\\.internal/d' /etc/hosts\n",
            "      echo \"$GW host.docker.internal host.macsl.internal\" >> /etc/hosts\n",
        ));
    }
    if opts.install_guest_agent {
        if !has_write_files {
            user_data.push_str("write_files:\n");
            has_write_files = true;
        }
        user_data.push_str(concat!(
            "  - path: /usr/local/bin/macsl-install-guest\n",
            "    permissions: '0755'\n",
            "    content: |\n",
            "      #!/bin/sh\n",
            "      set -e\n",
            "      mkdir -p /run/macsl-runtime\n",
            "      if mount -t virtiofs -o ro macsl-runtime /run/macsl-runtime 2>/dev/null; then\n",
            "        if [ -f /run/macsl-runtime/msl-guest ]; then\n",
            "          cp /run/macsl-runtime/msl-guest /usr/local/bin/msl-guest\n",
            "          chmod 755 /usr/local/bin/msl-guest\n",
            "          restorecon /usr/local/bin/msl-guest 2>/dev/null || chcon -t bin_t /usr/local/bin/msl-guest 2>/dev/null || true\n",
            "        fi\n",
            "        umount /run/macsl-runtime 2>/dev/null || true\n",
            "      fi\n",
            "      [ -x /usr/local/bin/msl-guest ] || exit 0\n",
            "      modprobe vmw_vsock_virtio_transport 2>/dev/null || modprobe virtio_vsock 2>/dev/null || true\n",
            "      if command -v systemctl >/dev/null 2>&1; then\n",
            "        cat > /etc/systemd/system/macsl-guest.service <<'UNIT'\n",
            "      [Unit]\n",
            "      Description=MAC-SL Native Guest Agent\n",
            "      After=local-fs.target\n",
            "      [Service]\n",
            "      ExecStart=/usr/local/bin/msl-guest\n",
            "      Restart=always\n",
            "      RestartSec=1\n",
            "      [Install]\n",
            "      WantedBy=multi-user.target\n",
            "      UNIT\n",
            "        systemctl daemon-reload\n",
            "        systemctl enable --now macsl-guest.service || true\n",
            "      elif command -v rc-service >/dev/null 2>&1; then\n",
            "        cat > /etc/init.d/macsl-guest <<'INIT'\n",
            "      #!/sbin/openrc-run\n",
            "      command=\"/usr/local/bin/msl-guest\"\n",
            "      command_background=true\n",
            "      pidfile=\"/run/macsl-guest.pid\"\n",
            "      INIT\n",
            "        chmod 755 /etc/init.d/macsl-guest\n",
            "        rc-update add macsl-guest default 2>/dev/null || true\n",
            "        rc-service macsl-guest restart 2>/dev/null || rc-service macsl-guest start 2>/dev/null || (nohup /usr/local/bin/msl-guest >/var/log/macsl-guest.log 2>&1 &)\n",
            "      fi\n",
        ));
    }
    if init_sys == crate::catalog::InitSystem::Systemd {
        if !has_write_files {
            user_data.push_str("write_files:\n");
        }
        user_data.push_str(concat!(
            "  - path: /etc/systemd/system/serial-getty@hvc0.service.d/autologin.conf\n",
            "    permissions: '0644'\n",
            "    content: |\n",
            "      [Service]\n",
            "      ExecStart=\n",
            "      ExecStart=-/sbin/agetty --autologin macsl --noclear 115200 %I xterm-256color\n",
        ));
    }
    user_data.push_str("runcmd:\n");
    if opts.install_guest_agent {
        user_data.push_str("  - [/usr/local/bin/macsl-install-guest]\n");
    }
    match init_sys {
        crate::catalog::InitSystem::OpenRc => {
            user_data.push_str(concat!(
                "  - [sh, -c, \"sed -i '/^hvc0::/d' /etc/inittab; echo 'hvc0::respawn:/sbin/agetty --autologin macsl --noclear 115200 hvc0 linux' >> /etc/inittab; kill -HUP 1 || true\"]\n",
                "  - [sh, -c, \"rc-service sshd start 2>/dev/null || true\"]\n",
            ));
        }
        crate::catalog::InitSystem::Systemd => {
            user_data.push_str(concat!(
                "  - [systemctl, daemon-reload]\n",
                "  - [systemctl, restart, serial-getty@hvc0.service]\n",
                "  - [sh, -c, \"systemctl enable --now ssh 2>/dev/null || systemctl enable --now sshd 2>/dev/null || true\"]\n",
            ));
        }
    }
    if opts.network != "private" {
        if opts.host_aliases {
            user_data.push_str("  - [/usr/local/bin/macsl-sync-hosts]\n");
        }
        if !opts.dns_servers.is_empty() {
            let dns_joined = opts.dns_servers.join(" ");
            if init_sys == crate::catalog::InitSystem::Systemd {
                user_data.push_str(&format!(
                    "  - [mkdir, -p, /etc/systemd/resolved.conf.d]\n\
                     \x20 - [sh, -c, \"printf '[Resolve]\\nDNS={dns_joined}\\n' > /etc/systemd/resolved.conf.d/99-macsl-dns.conf && (systemctl restart systemd-resolved 2>/dev/null || true)\"]\n"
                ));
            }
            let resolv_lines = opts
                .dns_servers
                .iter()
                .map(|ip| format!("nameserver {ip}"))
                .collect::<Vec<_>>()
                .join("\\n");
            user_data.push_str(&format!(
                "  - [sh, -c, \"printf '{resolv_lines}\\n' > /etc/resolv.conf\"]\n"
            ));
        }
    }
    if opts.rosetta {
        user_data.push_str(concat!(
            "  - [mkdir, -p, /mnt/rosetta]\n",
            "  - [mount, -t, virtiofs, rosetta, /mnt/rosetta]\n",
        ));
    }
    for m in &opts.mounts {
        let mode = if m.read_only { "ro" } else { "rw" };
        let tag = &m.tag;
        let gp = &m.guest_path;
        user_data.push_str(&format!(
            "  - [mkdir, -p, '{gp}']\n\
             \x20 - [sh, -c, \"grep -q '^{tag} ' /etc/fstab || echo '{tag} {gp} virtiofs {mode},nofail 0 0' >> /etc/fstab\"]\n\
             \x20 - [mount, -t, virtiofs, -o, '{mode}', '{tag}', '{gp}']\n"
        ));
    }
    if let Some(e) = entry {
        if !e.cloud_init_extra.is_empty() {
            user_data.push_str(e.cloud_init_extra);
        }
    }

    let meta_bytes = meta_data.as_bytes();
    let user_bytes = user_data.as_bytes();
    let net_cfg_bytes: &[u8] = if opts.network == "private" {
        concat!(
            "version: 2\n",
            "ethernets:\n",
            "  airgap0:\n",
            "    match:\n",
            "      name: \"e*\"\n",
            "    dhcp4: false\n",
            "    dhcp6: false\n",
            "    optional: true\n",
            "    addresses:\n",
            "      - 169.254.254.2/30\n",
        )
        .as_bytes()
    } else {
        b""
    };

    // Sector layout:
    //  0..16 : System Area (zeros)
    //  16    : Primary Volume Descriptor (PVD)
    //  17    : Volume Descriptor Set Terminator
    //  18    : Root Directory Sector
    //  19    : L-Path Table
    //  20    : M-Path Table
    //  21..  : META-DATA file
    //  21+M..: USER-DATA file
    //  ...   : optional NETWORK-CONFIG file (private air-gapped mode)
    let meta_sectors = meta_bytes.len().div_ceil(SECTOR_SIZE).max(1) as u32;
    let user_sectors = user_bytes.len().div_ceil(SECTOR_SIZE).max(1) as u32;
    let net_sectors = if net_cfg_bytes.is_empty() {
        0
    } else {
        net_cfg_bytes.len().div_ceil(SECTOR_SIZE).max(1) as u32
    };
    let root_lba: u32 = 18;
    let l_path_lba: u32 = 19;
    let m_path_lba: u32 = 20;
    let meta_lba: u32 = 21;
    let user_lba: u32 = meta_lba + meta_sectors;
    let net_lba: u32 = user_lba + user_sectors;
    let total_sectors: u32 = net_lba + net_sectors;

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
    if !net_cfg_bytes.is_empty() {
        root_dir.extend_from_slice(&dir_record(
            b"NETWORK-CONFIG;1",
            net_lba,
            net_cfg_bytes.len() as u32,
            false,
        ));
    }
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
    if !net_cfg_bytes.is_empty() {
        let n_off = (net_lba as usize) * SECTOR_SIZE;
        iso[n_off..n_off + net_cfg_bytes.len()].copy_from_slice(net_cfg_bytes);
    }

    fs::write(out_path, iso).map_err(|e| format!("Cannot write cidata seed ISO: {e}"))
}

#[cfg(test)]
pub fn build_cidata_iso_for_template(
    hostname: &str,
    template: &str,
    rosetta: bool,
    out_path: &Path,
) -> Result<(), String> {
    let opts = CidataOptions {
        rosetta,
        ..CidataOptions::default()
    };
    build_cidata_iso_with_options(hostname, template, &opts, out_path)
}

#[cfg(test)]
pub fn build_cidata_iso(hostname: &str, rosetta: bool, out_path: &Path) -> Result<(), String> {
    build_cidata_iso_for_template(hostname, "debian-13", rosetta, out_path)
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
/// Enforces MAC-SL's 8–512 GiB bounds and strictly prevents shrinking.
pub fn ensure_sparse_raw_disk(path: &Path, size_gib: u64) -> Result<(), String> {
    if !(8..=512).contains(&size_gib) {
        return Err("Disk size must be 8–512 GiB.".into());
    }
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
    pub gui: bool,
    pub network: &'a str,
    pub dns: &'a str,
    pub mounts: &'a [VzMount],
}

pub fn write_vz_config(
    vm_dir: &Path,
    spec: &NativeVmSpec<'_>,
    mac_address: &str,
) -> Result<(), String> {
    write_vz_config_with_extras(vm_dir, spec, mac_address, &VzCreateExtras::default())
}

pub fn write_vz_config_with_extras(
    vm_dir: &Path,
    spec: &NativeVmSpec<'_>,
    mac_address: &str,
    extras: &VzCreateExtras,
) -> Result<(), String> {
    let dns_list = parse_dns_list(spec.dns);
    let dns_json = dns_list
        .iter()
        .map(|s| format!("\"{}\"", json_escape(s)))
        .collect::<Vec<_>>()
        .join(", ");
    let mounts_json = spec
        .mounts
        .iter()
        .map(|m| {
            format!(
                "{{\"tag\": \"{}\", \"hostPath\": \"{}\", \"guestPath\": \"{}\", \"readOnly\": {}}}",
                json_escape(&m.tag),
                json_escape(&m.host_path),
                json_escape(&m.guest_path),
                m.read_only
            )
        })
        .collect::<Vec<_>>()
        .join(", ");
    let (dw, dh) = extras.display_res;
    let cfg = format!(
        "{{\n\
         \x20 \"name\": \"{}\",\n\
         \x20 \"template\": \"{}\",\n\
         \x20 \"cpus\": {},\n\
         \x20 \"ramGiB\": {},\n\
         \x20 \"diskGiB\": {},\n\
         \x20 \"rosetta\": {},\n\
         \x20 \"nested\": {},\n\
         \x20 \"gui\": {},\n\
         \x20 \"network\": \"{}\",\n\
         \x20 \"macAddress\": \"{}\",\n\
         \x20 \"balloon\": {},\n\
         \x20 \"audio\": {},\n\
         \x20 \"displayWidth\": {},\n\
         \x20 \"displayHeight\": {},\n\
         \x20 \"hostAliases\": {},\n\
         \x20 \"dns\": [{dns_json}],\n\
         \x20 \"mounts\": [{mounts_json}]\n\
         }}\n",
        json_escape(spec.name),
        json_escape(spec.template),
        spec.cpus,
        spec.ram_gib,
        spec.disk_gib,
        spec.rosetta,
        spec.nested,
        spec.gui,
        json_escape(spec.network),
        json_escape(mac_address),
        extras.balloon,
        extras.audio,
        dw,
        dh,
        extras.host_aliases,
    );
    fs::write(vm_dir.join("config.json"), cfg).map_err(|e| e.to_string())
}

/// Prepares a native VZ VM directory (`~/.mac-sl/vz/<name>/`) with `config.json`, `mac-address`,
/// `seed.iso`, and a sparse `disk.raw` image.
pub fn init_native_vm(vz_root: &Path, spec: &NativeVmSpec<'_>) -> Result<(), String> {
    init_native_vm_with_extras(vz_root, spec, &VzCreateExtras::default())
}

pub fn init_native_vm_with_extras(
    vz_root: &Path,
    spec: &NativeVmSpec<'_>,
    extras: &VzCreateExtras,
) -> Result<(), String> {
    if spec.network != "internet" && spec.network != "private" {
        return Err("Network mode must be 'internet' or 'private'.".into());
    }
    for m in spec.mounts {
        validate_vz_mount(m)?;
    }
    let mac = match extras.custom_mac {
        Some(ref custom) => validate_mac_address(custom)?,
        None => generate_persistent_mac(spec.name),
    };
    if let Some(ref extra_key) = extras.extra_ssh_pubkey {
        let _ = validate_ssh_pubkey(extra_key)?;
    }
    for pkg in &extras.packages {
        let _ = validate_package_name(pkg)?;
    }
    let vm_dir = vz_root.join(spec.name);
    if vm_dir.exists() {
        return Err("A native VZ machine already uses this name.".into());
    }
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&vm_dir)
        .map_err(|e| e.to_string())?;

    let ssh_pub = ensure_vz_ssh_key(&vm_dir, spec.name).ok();
    if extras.install_guest_agent {
        if let Ok(exe) = std::env::current_exe() {
            if let Some(dir) = exe.parent() {
                let _ = stage_guest_agent(&vm_dir, &dir.join("msl-guest"));
            }
        }
    }
    let opts = CidataOptions {
        rosetta: spec.rosetta,
        network: spec.network.to_string(),
        dns_servers: parse_dns_list(spec.dns),
        mounts: spec.mounts.to_vec(),
        ssh_public_key: ssh_pub,
        install_guest_agent: extras.install_guest_agent,
        host_aliases: extras.host_aliases,
        user_shell: extras.user_shell.clone(),
        extra_ssh_pubkey: extras.extra_ssh_pubkey.clone(),
        packages: extras.packages.clone(),
    };
    let seed_iso = vm_dir.join("seed.iso");
    if let Err(e) = build_cidata_iso_with_options(spec.name, spec.template, &opts, &seed_iso) {
        let _ = fs::remove_dir_all(&vm_dir);
        return Err(e);
    }

    let disk_raw = vm_dir.join("disk.raw");
    if let Err(e) = ensure_sparse_raw_disk(&disk_raw, u64::from(spec.disk_gib)) {
        let _ = fs::remove_dir_all(&vm_dir);
        return Err(e);
    }

    let _ = fs::write(vm_dir.join("mac-address"), format!("{mac}\n"));
    write_vz_config_with_extras(&vm_dir, spec, &mac, extras)?;
    Ok(())
}

pub fn parse_config_field_str(cfg_json: &str, key: &str) -> Option<String> {
    let needle = format!("\"{key}\":");
    for line in cfg_json.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix(&needle) {
            let val = rest.trim().trim_end_matches(',').trim();
            if let Some(inner) = val.strip_prefix('"').and_then(|s| s.strip_suffix('"')) {
                return Some(inner.to_string());
            }
        }
    }
    None
}

#[cfg(test)]
pub fn has_saved_state(vz_root: &Path, name: &str) -> bool {
    let p = vz_root.join(name).join("state.vzm");
    p.is_file() && !p.is_symlink()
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

/// Unpacks a cached QCOW2 image into a reusable golden `base.raw` once (atomic commit).
pub fn ensure_golden_base_raw(image_path: &Path, base_raw_path: &Path) -> Result<u64, String> {
    if base_raw_path.is_file() {
        return fs::metadata(base_raw_path)
            .map(|m| m.len())
            .map_err(|e| e.to_string());
    }
    if !image_path.is_file() {
        return Err("Source cloud image not found.".into());
    }
    if let Some(parent) = base_raw_path.parent() {
        fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(parent)
            .map_err(|e| e.to_string())?;
    }
    let part = base_raw_path.with_extension("raw.part");
    if let Err(e) = crate::qcow2::unpack_qcow2_to_raw(image_path, &part, None) {
        let _ = fs::remove_file(&part);
        return Err(e);
    }
    fs::rename(&part, base_raw_path).map_err(|e| format!("Cannot commit base image: {e}"))?;
    fs::metadata(base_raw_path)
        .map(|m| m.len())
        .map_err(|e| e.to_string())
}

/// Clones a pre-unpacked golden `base.raw` into `vz_root/<name>/disk.raw` via APFS CoW
/// (`clonefile(2)`) and grows it sparsely to the VM's configured `diskGiB`.
pub fn provision_vm_from_golden(
    vz_root: &Path,
    name: &str,
    base_raw_path: &Path,
) -> Result<u64, String> {
    let vm_dir = vz_root.join(name);
    let cfg_path = vm_dir.join("config.json");
    if !vm_dir.is_dir() || vm_dir.is_symlink() || !cfg_path.is_file() {
        return Err("Native VZ machine not found. Run `msl vz-init` first.".into());
    }
    if !base_raw_path.is_file() {
        return Err("Golden base raw image not found.".into());
    }
    let disk_raw = vm_dir.join("disk.raw");
    if disk_raw.exists() {
        fs::remove_file(&disk_raw).map_err(|e| e.to_string())?;
    }
    clone_or_copy(base_raw_path, &disk_raw)?;
    let cfg_text = fs::read_to_string(&cfg_path).map_err(|e| e.to_string())?;
    if let Some(gib) = parse_config_disk_gib(&cfg_text) {
        ensure_sparse_raw_disk(&disk_raw, gib)?;
    }
    fs::metadata(&disk_raw)
        .map(|m| m.len())
        .map_err(|e| e.to_string())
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
    let base_raw = cache_root.join("vz-base").join(format!("{hash}.raw"));
    ensure_golden_base_raw(qcow2_path, &base_raw)?;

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
pub(crate) fn clone_or_copy(src: &Path, dst: &Path) -> Result<(), String> {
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
    let mut updated_cfg = cfg_text.replace(
        &format!("\"name\": \"{src}\""),
        &format!("\"name\": \"{dst}\""),
    );
    let fresh_mac = generate_persistent_mac(&format!(
        "{dst}-{}-{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0)
    ));
    if let Some(old_mac) = parse_config_field_str(&cfg_text, "macAddress") {
        updated_cfg = updated_cfg.replace(
            &format!("\"macAddress\": \"{old_mac}\""),
            &format!("\"macAddress\": \"{fresh_mac}\""),
        );
    }
    let _ = fs::write(dst_dir.join("mac-address"), format!("{fresh_mac}\n"));
    let _ = fs::remove_file(dst_dir.join("machine-id"));
    let rosetta = cfg_text.contains("\"rosetta\": true");
    let template =
        parse_config_field_str(&cfg_text, "template").unwrap_or_else(|| "debian-13".into());
    let network = parse_config_field_str(&cfg_text, "network").unwrap_or_else(|| "internet".into());
    if let Err(e) = fs::write(dst_dir.join("config.json"), updated_cfg) {
        cleanup(&dst_dir);
        return Err(e.to_string());
    }
    let ssh_pub = ensure_vz_ssh_key(&dst_dir, dst).ok();
    let rt_src = src_dir.join("runtime").join("msl-guest");
    if rt_src.is_file() {
        let _ = stage_guest_agent(&dst_dir, &rt_src);
    }
    let opts = CidataOptions {
        rosetta,
        network,
        ssh_public_key: ssh_pub,
        install_guest_agent: true,
        ..CidataOptions::default()
    };
    if let Err(e) = build_cidata_iso_with_options(dst, &template, &opts, &dst_dir.join("seed.iso"))
    {
        cleanup(&dst_dir);
        return Err(e);
    }
    Ok(())
}

/// Assigns a fresh MAC address, clears `machine-id`, updates `config.json`, and regenerates
/// `seed.iso` for a restored or cloned native VZ VM directory.
pub fn update_vz_config_identity(
    vm_dir: &Path,
    old_name: &str,
    new_name: &str,
) -> Result<String, String> {
    let cfg_path = vm_dir.join("config.json");
    let cfg_text = fs::read_to_string(&cfg_path).map_err(|e| e.to_string())?;
    let mut updated_cfg = cfg_text.replace(
        &format!("\"name\": \"{old_name}\""),
        &format!("\"name\": \"{new_name}\""),
    );
    let fresh_mac = generate_persistent_mac(&format!(
        "{new_name}-{}-{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0)
    ));
    if let Some(old_mac) = parse_config_field_str(&cfg_text, "macAddress") {
        updated_cfg = updated_cfg.replace(
            &format!("\"macAddress\": \"{old_mac}\""),
            &format!("\"macAddress\": \"{fresh_mac}\""),
        );
    }
    let _ = fs::write(vm_dir.join("mac-address"), format!("{fresh_mac}\n"));
    let _ = fs::remove_file(vm_dir.join("machine-id"));
    let rosetta = cfg_text.contains("\"rosetta\": true");
    let template =
        parse_config_field_str(&cfg_text, "template").unwrap_or_else(|| "debian-13".into());
    let network = parse_config_field_str(&cfg_text, "network").unwrap_or_else(|| "internet".into());
    fs::write(&cfg_path, updated_cfg).map_err(|e| e.to_string())?;
    let ssh_pub = ensure_vz_ssh_key(vm_dir, new_name).ok();
    let opts = CidataOptions {
        rosetta,
        network,
        ssh_public_key: ssh_pub,
        install_guest_agent: true,
        ..CidataOptions::default()
    };
    build_cidata_iso_with_options(new_name, &template, &opts, &vm_dir.join("seed.iso"))?;
    Ok(fresh_mac)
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
/// Runs `msl-vz run <vm-dir>` in the foreground (used by `msl vz-run`).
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

/// Spawns `msl-vz run <vm-dir>` detached in its own session with logs redirected to `vz.log`,
/// returning once `vz.pid` is recorded (or failing fast if the hypervisor exits on startup).
pub fn spawn_vz_detached(runner_bin: &Path, vm_dir: &Path) -> Result<(), String> {
    use std::os::unix::process::CommandExt;
    use std::process::Stdio;
    use std::time::{Duration, Instant};

    if !runner_bin.is_file() {
        return Err("Native VZ hypervisor binary (msl-vz) is missing. Rebuild MAC-SL.".into());
    }
    let pid_file = vm_dir.join("vz.pid");
    if let Ok(pid_text) = fs::read_to_string(&pid_file) {
        if let Ok(pid) = pid_text.trim().parse::<i32>() {
            if crate::fastpath::pid_alive(pid) {
                return Ok(());
            }
        }
    }
    let log_path = vm_dir.join("vz.log");
    let log_out = fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(&log_path)
        .map_err(|e| format!("Cannot open {}: {e}", log_path.display()))?;
    let log_err = log_out.try_clone().map_err(|e| e.to_string())?;

    let mut child = Command::new(runner_bin)
        .arg("run")
        .arg(vm_dir)
        .stdin(Stdio::null())
        .stdout(Stdio::from(log_out))
        .stderr(Stdio::from(log_err))
        .process_group(0)
        .spawn()
        .map_err(|e| format!("Failed to spawn msl-vz: {e}"))?;

    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline {
        if let Some(status) = child.try_wait().map_err(|e| e.to_string())? {
            let tail = fs::read_to_string(&log_path).unwrap_or_default();
            let msg = tail.lines().last().unwrap_or("unknown error");
            return Err(format!(
                "Native VZ hypervisor exited during startup ({status}): {msg}"
            ));
        }
        if let Ok(pid_text) = fs::read_to_string(&pid_file) {
            if let Ok(pid) = pid_text.trim().parse::<i32>() {
                if crate::fastpath::pid_alive(pid) {
                    return Ok(());
                }
            }
        }
        std::thread::sleep(Duration::from_millis(80));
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
        assert!(text.contains("growpart:"));
        assert!(text.contains("resize_rootfs: true"));
        assert!(text.contains("serial-getty@hvc0"));
        assert!(text.contains("mount, -t, virtiofs, rosetta"));
        let _ = fs::remove_file(&tmp);

        // Verify OpenRC (Alpine) and Docker snippets
        let alp = std::env::temp_dir().join(format!("macsl-iso-alp-{}.iso", std::process::id()));
        build_cidata_iso_for_template("alp-vz", "alpine-3.25", false, &alp).unwrap();
        let alp_text = String::from_utf8_lossy(&fs::read(&alp).unwrap()).into_owned();
        assert!(alp_text.contains("/etc/inittab"));
        assert!(alp_text.contains("hvc0::respawn:"));
        let _ = fs::remove_file(&alp);

        let dck = std::env::temp_dir().join(format!("macsl-iso-dck-{}.iso", std::process::id()));
        build_cidata_iso_for_template("dck-vz", "docker", false, &dck).unwrap();
        let dck_text = String::from_utf8_lossy(&fs::read(&dck).unwrap()).into_owned();
        assert!(dck_text.contains("  - [sh, -c, \"command -v docker"));
        let _ = fs::remove_file(&dck);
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

        // Sparse raw disk creation + expansion + bounds/shrink guard
        let raw = tmp_dir.join("disk.raw");
        assert!(ensure_sparse_raw_disk(&raw, 4).is_err());
        assert!(ensure_sparse_raw_disk(&raw, 513).is_err());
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
            gui: false,
            network: "internet",
            dns: "auto",
            mounts: &[],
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
            gui: false,
            network: "internet",
            dns: "auto",
            mounts: &[],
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

        // Also verify direct golden base.raw provisioning helper
        let direct_base = cache_root.join("images").join("direct-base.raw");
        ensure_golden_base_raw(&qcow_path, &direct_base).unwrap();
        let spec2 = NativeVmSpec {
            name: "pooled-vm-2",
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
        init_native_vm(&vz_root, &spec2).unwrap();
        let len2 = provision_vm_from_golden(&vz_root, "pooled-vm-2", &direct_base).unwrap();
        assert_eq!(len2, 8 * 1024 * 1024 * 1024);
        let mut head2 = [0u8; 16];
        File::open(vz_root.join("pooled-vm-2/disk.raw"))
            .unwrap()
            .read_exact(&mut head2)
            .unwrap();
        assert_eq!(&head2, marker);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn cidata_includes_virtiofs_ro_rw_dns_and_host_aliases() {
        let tmp = std::env::temp_dir().join(format!("macsl-vz-p3-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let ro_dir = tmp.join("ro");
        let rw_dir = tmp.join("rw");
        fs::create_dir_all(&ro_dir).unwrap();
        fs::create_dir_all(&rw_dir).unwrap();

        let opts = CidataOptions {
            rosetta: false,
            network: "internet".into(),
            dns_servers: parse_dns_list("1.1.1.1,8.8.8.8"),
            ssh_public_key: Some("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestKey macsl-dev".into()),
            install_guest_agent: true,
            mounts: vec![
                VzMount {
                    tag: "docs".into(),
                    host_path: ro_dir.to_string_lossy().into_owned(),
                    guest_path: "/mnt/docs".into(),
                    read_only: true,
                },
                VzMount {
                    tag: "project".into(),
                    host_path: rw_dir.to_string_lossy().into_owned(),
                    guest_path: "/mnt/project".into(),
                    read_only: false,
                },
            ],
            ..CidataOptions::default()
        };
        let iso = tmp.join("seed.iso");
        build_cidata_iso_with_options("dev-vz", "debian-13", &opts, &iso).unwrap();
        let text = String::from_utf8_lossy(&fs::read(&iso).unwrap()).into_owned();
        assert!(text.contains("host.docker.internal"));
        assert!(text.contains("host.macsl.internal"));
        assert!(text.contains("ssh_authorized_keys:"));
        assert!(text.contains("macsl-install-guest"));
        assert!(text.contains("msl-guest"));
        assert!(text.contains("DNS=1.1.1.1 8.8.8.8"));
        assert!(text.contains("docs /mnt/docs virtiofs ro,nofail 0 0"));
        assert!(text.contains("project /mnt/project virtiofs rw,nofail 0 0"));
        assert!(text.contains("mount, -t, virtiofs, -o, 'ro', 'docs', '/mnt/docs'"));
        assert!(text.contains("mount, -t, virtiofs, -o, 'rw', 'project', '/mnt/project'"));

        // Reject forbidden system roots
        assert!(validate_vz_mount(&VzMount {
            tag: "bad".into(),
            host_path: "/".into(),
            guest_path: "/mnt/bad".into(),
            read_only: true,
        })
        .is_err());

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn private_network_and_persistent_mac_in_config_and_clone() {
        let vz_root = std::env::temp_dir().join(format!("macsl-vz-priv-{}", std::process::id()));
        let _ = fs::remove_dir_all(&vz_root);
        let spec = NativeVmSpec {
            name: "airgap",
            template: "debian-13",
            cpus: 2,
            ram_gib: 2,
            disk_gib: 16,
            rosetta: false,
            nested: false,
            gui: false,
            network: "private",
            dns: "auto",
            mounts: &[],
        };
        init_native_vm(&vz_root, &spec).unwrap();
        let cfg = fs::read_to_string(vz_root.join("airgap/config.json")).unwrap();
        assert!(cfg.contains("\"network\": \"private\""));
        let mac1 = parse_config_field_str(&cfg, "macAddress").unwrap();
        assert!(mac1.starts_with("52:54:00:"));
        assert!(!has_saved_state(&vz_root, "airgap"));
        fs::write(vz_root.join("airgap/state.vzm"), b"state").unwrap();
        assert!(has_saved_state(&vz_root, "airgap"));

        snapshot_native_vm(&vz_root, "airgap", "airgap-clone").unwrap();
        let cfg2 = fs::read_to_string(vz_root.join("airgap-clone/config.json")).unwrap();
        let mac2 = parse_config_field_str(&cfg2, "macAddress").unwrap();
        assert_ne!(mac1, mac2);
        assert!(cfg2.contains("\"network\": \"private\""));

        let _ = fs::remove_dir_all(&vz_root);
    }

    #[test]
    fn vz_customization_validators_and_emission() {
        assert_eq!(
            validate_mac_address("52:54:00:AB:CD:EF").unwrap(),
            "52:54:00:ab:cd:ef"
        );
        assert!(validate_mac_address("51:54:00:aa:bb:cc").is_err()); // multicast
        assert!(validate_mac_address("00:00:00:00:00:00").is_err());
        assert!(validate_mac_address("ff:ff:ff:ff:ff:ff").is_err());
        assert!(validate_mac_address("not-a-mac").is_err());

        assert_eq!(parse_display_res("2560x1440").unwrap(), (2560, 1440));
        assert_eq!(parse_display_res("3840x2160").unwrap(), (3840, 2160));
        assert!(parse_display_res("640x480").is_err());

        assert!(validate_ssh_pubkey("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITest user@mac").is_ok());
        assert!(validate_ssh_pubkey("ssh-ed25519 AAAA\nrm -rf /").is_err());
        assert!(validate_ssh_pubkey("ssh-ed25519 \"quoted\"").is_err());
        assert!(validate_ssh_pubkey("telnet-key AAAA").is_err());

        assert_eq!(
            parse_package_list("git, jq, git, htop").unwrap(),
            vec!["git", "jq", "htop"]
        );
        assert!(parse_package_list("git;rm -rf /").is_err());
        assert!(parse_package_list("a,b,c,d,e,f,g,h,i,j,k,l,m").is_err());

        let vz_root = std::env::temp_dir().join(format!("macsl-vz-custom-{}", std::process::id()));
        let _ = fs::remove_dir_all(&vz_root);
        let share = vz_root.join("proj");
        fs::create_dir_all(&share).unwrap();
        let mounts = [VzMount {
            tag: "project".into(),
            host_path: share.to_string_lossy().into_owned(),
            guest_path: "/mnt/project".into(),
            read_only: false,
        }];
        let spec = NativeVmSpec {
            name: "custom-vm",
            template: "debian-13",
            cpus: 4,
            ram_gib: 8,
            disk_gib: 32,
            rosetta: true,
            nested: false,
            gui: true,
            network: "internet",
            dns: "1.1.1.1,9.9.9.9",
            mounts: &mounts,
        };
        let extras = VzCreateExtras {
            custom_mac: Some("52:54:00:11:22:33".into()),
            balloon: false,
            audio: false,
            display_res: (2560, 1440),
            host_aliases: false,
            install_guest_agent: false,
            user_shell: Some("/bin/zsh".into()),
            extra_ssh_pubkey: Some("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExtra me@mac".into()),
            packages: vec!["git".into(), "jq".into()],
        };
        init_native_vm_with_extras(&vz_root, &spec, &extras).unwrap();
        let cfg = fs::read_to_string(vz_root.join("custom-vm/config.json")).unwrap();
        assert!(cfg.contains("\"macAddress\": \"52:54:00:11:22:33\""));
        assert!(cfg.contains("\"balloon\": false"));
        assert!(cfg.contains("\"audio\": false"));
        assert!(cfg.contains("\"displayWidth\": 2560"));
        assert!(cfg.contains("\"displayHeight\": 1440"));
        assert!(cfg.contains("\"hostAliases\": false"));

        let iso = fs::read(vz_root.join("custom-vm/seed.iso")).unwrap();
        let text = String::from_utf8_lossy(&iso);
        assert!(text.contains("shell: /bin/zsh"));
        assert!(text.contains("AAAAC3NzaC1lZDI1NTE5AAAAIExtra me@mac"));
        assert!(text.contains("packages:\n  - git\n  - jq\n"));
        assert!(!text.contains("macsl-sync-hosts"));
        assert!(!text.contains("macsl-install-guest"));

        // Private mode suppresses packages and host aliases even if requested.
        let priv_iso = vz_root.join("priv-seed.iso");
        let priv_opts = CidataOptions {
            network: "private".into(),
            host_aliases: true,
            packages: vec!["curl".into()],
            ..CidataOptions::default()
        };
        build_cidata_iso_with_options("priv-vm", "debian-13", &priv_opts, &priv_iso).unwrap();
        let priv_text = String::from_utf8_lossy(&fs::read(&priv_iso).unwrap()).into_owned();
        assert!(!priv_text.contains("packages:"));
        assert!(!priv_text.contains("macsl-sync-hosts"));

        let _ = fs::remove_dir_all(&vz_root);
    }
}
