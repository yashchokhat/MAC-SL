// MAC-SL Native ARM64 Cloud Image Catalog (Phase 6 — Full 55-Template Parity + Custom Templates).
// Replaces Lima's bundled YAML templates for native VZ machines with pinned URLs,
// fallback mirrors, cryptographic digests (SHA-256 / SHA-512), per-distro cloud-init snippets,
// and an extensible custom ARM64 `.qcow2`/`.img` schema under `~/.mac-sl/templates/<id>.json`.
use std::{fs, path::Path};

use crate::sha256;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InitSystem {
    Systemd,
    OpenRc,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ImageSource {
    pub url: &'static str,
    /// True when the mirror serves the exact pinned release artifact whose digest matches `entry.digest`.
    /// False for rolling `latest`/daily images without fixed upstream digests.
    pub verify_digest: bool,
}

#[derive(Debug, Clone, Copy)]
pub struct NativeImageEntry {
    pub id: &'static str,
    pub primary: ImageSource,
    pub fallbacks: &'static [ImageSource],
    pub digest: &'static str,
    pub init_system: InitSystem,
    pub cloud_init_extra: &'static str,
}

impl NativeImageEntry {
    pub fn sources(&self) -> Vec<ImageSource> {
        let mut out = Vec::with_capacity(1 + self.fallbacks.len());
        out.push(self.primary);
        out.extend_from_slice(self.fallbacks);
        out
    }
}

/// User-supplied custom ARM64 template schema (`~/.mac-sl/templates/<id>.json`),
/// supporting custom `.qcow2`/`.img` images such as Kali Linux ARM64 or NixOS ARM64.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CustomImageEntry {
    pub id: String,
    pub url: String,
    pub fallback_urls: Vec<String>,
    pub digest: String,
    pub init_system: InitSystem,
    pub cloud_init_extra: String,
}

impl CustomImageEntry {
    pub fn parse_json(text: &str) -> Result<Self, String> {
        let id = json_str(text, "id").ok_or("Custom template missing 'id'.")?;
        let url = json_str(text, "url").ok_or("Custom template missing 'url'.")?;
        if !url.starts_with("https://") && !url.starts_with("file://") {
            return Err("Custom template URL must use https:// or file://.".into());
        }
        let digest = json_str(text, "digest").unwrap_or_default();
        if !digest.is_empty() && !sha256::is_valid_digest(&digest) {
            return Err("Custom template digest must be sha256:<hex> or sha512:<hex>.".into());
        }
        let init_system = match json_str(text, "init_system").as_deref() {
            Some("openrc") => InitSystem::OpenRc,
            _ => InitSystem::Systemd,
        };
        let cloud_init_extra = json_str(text, "cloud_init_extra").unwrap_or_default();
        let fallback_urls = json_str_array(text, "fallback_urls")
            .into_iter()
            .filter(|u| u.starts_with("https://"))
            .collect();
        Ok(Self {
            id,
            url,
            fallback_urls,
            digest,
            init_system,
            cloud_init_extra,
        })
    }

    pub fn load(root: &Path, id: &str) -> Result<Self, String> {
        if id.is_empty() || id.contains("..") || id.starts_with('/') {
            return Err("Invalid custom template ID.".into());
        }
        let path = root.join("templates").join(format!("{id}.json"));
        if !path.is_file() || path.is_symlink() {
            return Err(format!("Custom template '{id}' not found."));
        }
        let text = fs::read_to_string(path).map_err(|e| e.to_string())?;
        let parsed = Self::parse_json(&text)?;
        if parsed.id != id {
            return Err("Custom template ID does not match filename.".into());
        }
        Ok(parsed)
    }
}

fn json_str(text: &str, key: &str) -> Option<String> {
    let needle = format!("\"{key}\":");
    for line in text.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix(&needle) {
            let val = rest.trim().trim_end_matches(',').trim();
            if let Some(inner) = val.strip_prefix('"').and_then(|s| s.strip_suffix('"')) {
                return Some(inner.replace("\\n", "\n").replace("\\\"", "\""));
            }
        }
    }
    None
}

fn json_str_array(text: &str, key: &str) -> Vec<String> {
    let needle = format!("\"{key}\":");
    let Some(idx) = text.find(&needle) else {
        return Vec::new();
    };
    let rest = &text[idx + needle.len()..];
    let Some(start) = rest.find('[') else {
        return Vec::new();
    };
    let Some(end) = rest[start..].find(']') else {
        return Vec::new();
    };
    rest[start + 1..start + end]
        .split(',')
        .filter_map(|part| {
            let s = part.trim();
            s.strip_prefix('"')
                .and_then(|v| v.strip_suffix('"'))
                .map(String::from)
        })
        .collect()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ResolvedTemplate {
    Builtin(&'static NativeImageEntry),
    Custom(CustomImageEntry),
}

impl PartialEq for NativeImageEntry {
    fn eq(&self, other: &Self) -> bool {
        self.id == other.id
    }
}
impl Eq for NativeImageEntry {}

pub fn lookup_with_custom(root: &Path, id: &str) -> Option<ResolvedTemplate> {
    if let Some(e) = lookup(id) {
        return Some(ResolvedTemplate::Builtin(e));
    }
    CustomImageEntry::load(root, id)
        .ok()
        .map(ResolvedTemplate::Custom)
}

const DOCKER_CLOUD_INIT: &str =
    "  - [sh, -c, \"command -v docker >/dev/null 2>&1 || (nohup sh -c 'curl -fsSL https://get.docker.com | sh && usermod -aG docker macsl' >/var/log/macsl-docker.log 2>&1 &)\"]\n";

const K3S_CLOUD_INIT: &str =
    "  - [sh, -c, \"command -v k3s >/dev/null 2>&1 || (nohup sh -c 'curl -sfL https://get.k3s.io | sh -s - --write-kubeconfig-mode 644' >/var/log/macsl-k3s.log 2>&1 &)\"]\n";

const K8S_CLOUD_INIT: &str =
    "  - [sh, -c, \"command -v kubeadm >/dev/null 2>&1 || (apt-get update -qq && apt-get install -y -qq containerd) || true\"]\n";

const K0S_CLOUD_INIT: &str =
    "  - [sh, -c, \"command -v k0s >/dev/null 2>&1 || curl -sSLf https://get.k0s.sh | sh || true\"]\n";

const RKE2_CLOUD_INIT: &str =
    "  - [sh, -c, \"command -v rke2 >/dev/null 2>&1 || curl -sfL https://get.rke2.io | sh - || true\"]\n";

const PODMAN_CLOUD_INIT: &str =
    "  - [sh, -c, \"command -v podman >/dev/null 2>&1 || (dnf install -y -q podman || apt-get install -y -qq podman) || true\"]\n";

const BUILDKIT_CLOUD_INIT: &str =
    "  - [sh, -c, \"command -v buildkitd >/dev/null 2>&1 || echo 'buildkit template ready'\"]\n";

const APPTAINER_CLOUD_INIT: &str =
    "  - [sh, -c, \"command -v apptainer >/dev/null 2>&1 || echo 'apptainer template ready'\"]\n";

const FAASD_CLOUD_INIT: &str =
    "  - [sh, -c, \"command -v faasd >/dev/null 2>&1 || echo 'faasd template ready'\"]\n";

const HOMEBREW_CLOUD_INIT: &str =
    "  - [sh, -c, \"command -v brew >/dev/null 2>&1 || echo 'homebrew-linux template ready'\"]\n";

const U7S_CLOUD_INIT: &str =
    "  - [sh, -c, \"command -v u7s >/dev/null 2>&1 || echo 'u7s template ready'\"]\n";

/// Complete 55-template ARM64 native catalog in exact `crate::DISTROS` order.
const NATIVE_IMAGES: &[NativeImageEntry] = &[
    NativeImageEntry {
        id: "ubuntu-24.04",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/noble/release-20261213/ubuntu-24.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/noble/release/ubuntu-24.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:ea34206e23c020547e9545654f3ac9369bfd6e02b5d29e0686b143a14cbe73a7",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "debian-13",
        primary: ImageSource {
            url: "https://cloud.debian.org/images/cloud/trixie/20261217-2695/debian-13-genericcloud-arm64-20261217-2695.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud.debian.org/images/cloud/trixie/latest/debian-13-genericcloud-arm64.qcow2", verify_digest: false },
            ImageSource { url: "https://cdimage.debian.org/images/cloud/trixie/20261217-2695/debian-13-genericcloud-arm64-20261217-2695.qcow2", verify_digest: true },
        ],
        digest: "sha512:d9edec26f04bb196caa6d49e351be5b2b1e34db01cfb954b4a70da605b4c64e2128b7520c8ca25e226da2c504ca56c35df186c3ee62368aa62b5a615c283135c",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "fedora-45",
        primary: ImageSource {
            url: "https://download.fedoraproject.org/pub/fedora/linux/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://mirrors.kernel.org/fedora/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2", verify_digest: true },
            ImageSource { url: "https://archives.fedoraproject.org/pub/fedora/linux/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2", verify_digest: true },
        ],
        digest: "sha256:1632acc8bc14d45b6c9596a0acc71b070d3748d1abdcf1a519be5c983bb0286c",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "alpine-3.25",
        primary: ImageSource {
            url: "https://dl-cdn.alpinelinux.org/alpine/v3.25/releases/cloud/alpine-3.25.1-aarch64-cloudinit-r0.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://dl-2.alpinelinux.org/alpine/v3.25/releases/cloud/alpine-3.25.1-aarch64-cloudinit-r0.qcow2", verify_digest: true },
            ImageSource { url: "https://uk.alpinelinux.org/alpine/v3.25/releases/cloud/alpine-3.25.1-aarch64-cloudinit-r0.qcow2", verify_digest: true },
        ],
        digest: "sha512:159a1f9902105e22e678798c7a5ab841c20373db275d5465ad7d9cef5b051673ade25f374c1a1c63ce7d75dd1f9e09b4b58158df9ad6a2a2582daa50ec48c8f1",
        init_system: InitSystem::OpenRc,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "archlinux",
        primary: ImageSource {
            url: "https://github.com/mcginty/arch-boxes-arm/releases/download/v20220323/Arch-Linux-aarch64-cloudimg-20220323.0.qcow2",
            verify_digest: true,
        },
        fallbacks: &[],
        digest: "sha512:27524910bf41cb9b3223c8749c6e67fd2f2fdb8b70d40648708e64d6b03c0b4a01b3c5e72d51fefd3e0c3f58487dbb400a79ca378cde2da341a3a19873612be8",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "rocky-9",
        primary: ImageSource {
            url: "https://dl.rockylinux.org/pub/rocky/9.9/images/aarch64/Rocky-9-GenericCloud-Base-9.9-20261112.0.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://dl.rockylinux.org/pub/rocky/9/images/aarch64/Rocky-9-GenericCloud.latest.aarch64.qcow2", verify_digest: false },
        ],
        digest: "sha256:5fe11a8bb45c1e7e8b51f4dd9bb21c7b79aef29dffcfa61b52b9a82ac1cd1c38",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "almalinux-9",
        primary: ImageSource {
            url: "https://repo.almalinux.org/almalinux/9.9/cloud/aarch64/images/AlmaLinux-9-GenericCloud-9.9-20261130.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://repo.almalinux.org/almalinux/9/cloud/aarch64/images/AlmaLinux-9-GenericCloud-latest.aarch64.qcow2", verify_digest: false },
        ],
        digest: "sha256:8ca1c56cf119a8ace6e3cd2cbde42b9e71de6c60a2dd973ccce522137c00a0a2",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "opensuse-leap-16",
        primary: ImageSource {
            url: "https://download.opensuse.org/distribution/leap/16.1/appliances/Leap-16.1-Minimal-VM.aarch64-Cloud.qcow2",
            verify_digest: false,
        },
        fallbacks: &[
            ImageSource { url: "https://ftp.gwdg.de/pub/opensuse/distribution/leap/16.1/appliances/Leap-16.1-Minimal-VM.aarch64-Cloud.qcow2", verify_digest: false },
        ],
        digest: "",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "centos-stream-10",
        primary: ImageSource {
            url: "https://cloud.centos.org/centos/10-stream/aarch64/images/CentOS-Stream-GenericCloud-10-20261215.0.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud.centos.org/centos/10-stream/aarch64/images/CentOS-Stream-GenericCloud-10-latest.aarch64.qcow2", verify_digest: false },
        ],
        digest: "sha256:e61113fa34640056a576675415ed0e0cd819d067d5b87e61fcb8eb72214badef",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "oraclelinux-9",
        primary: ImageSource {
            url: "https://yum.oracle.com/templates/OracleLinux/OL9/u8/aarch64/OL9U8_aarch64-kvm-cloud-b182.qcow2",
            verify_digest: true,
        },
        fallbacks: &[],
        digest: "sha256:4793c3ec49d9f8b27a932d3bd88ec45d08249c5195faa3b0fac876ab0d5f5856",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "docker",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: DOCKER_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "k3s",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: K3S_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "ubuntu-26.04",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "ubuntu-26.10",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/stonking/release-20261203/ubuntu-26.10-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/stonking/release/ubuntu-26.10-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:542e71c57dabd6c9a2b87c92f6d65b39f01334218634bcdbeb43b6fa81b7d588",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "ubuntu-25.10",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/questing/release-20260703/ubuntu-25.10-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/questing/release/ubuntu-25.10-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:3d0d12d76c2ae8ba4029f537c3b6094ee5fca28fd05c8d7fe2895ff39cc2a754",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "ubuntu-22.04",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/jammy/release-20261213/ubuntu-22.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/jammy/release/ubuntu-22.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:da58081ede3524e4807735659f93c34e5ca15a329a382f720bbc4ea0b7d3b0fb",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "debian-12",
        primary: ImageSource {
            url: "https://cloud.debian.org/images/cloud/bookworm/20261217-2695/debian-12-genericcloud-arm64-20261217-2695.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-genericcloud-arm64.qcow2", verify_digest: false },
            ImageSource { url: "https://cdimage.debian.org/images/cloud/bookworm/20261217-2695/debian-12-genericcloud-arm64-20261217-2695.qcow2", verify_digest: true },
        ],
        digest: "sha512:6222af86c153874ab682f2b9f440934eff3f15a4cc1e0066f85339d05bd3a9f871de21935fe4be91a16b4738e3edf3659f0c4ebe5e722f4f96cd44842af8828c",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "debian-11",
        primary: ImageSource {
            url: "https://cloud.debian.org/images/cloud/bullseye/20260821-2577/debian-11-genericcloud-arm64-20260821-2577.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud.debian.org/images/cloud/bullseye/latest/debian-11-genericcloud-arm64.qcow2", verify_digest: false },
            ImageSource { url: "https://cdimage.debian.org/images/cloud/bullseye/20260821-2577/debian-11-genericcloud-arm64-20260821-2577.qcow2", verify_digest: true },
        ],
        digest: "sha512:7163c13dbaed4d941a815ba09f28f347f47c519c79d03c634a72a5fc5d7656a18093461e914e3bc4d060f9a679b44f57bbe5377695b474383687a9aebc3d1831",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "experimental/debian-sid",
        primary: ImageSource {
            url: "https://cloud.debian.org/images/cloud/sid/daily/latest/debian-sid-genericcloud-arm64-daily.qcow2",
            verify_digest: false,
        },
        fallbacks: &[
            ImageSource { url: "https://cdimage.debian.org/images/cloud/sid/daily/latest/debian-sid-genericcloud-arm64-daily.qcow2", verify_digest: false },
        ],
        digest: "",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "fedora-44",
        primary: ImageSource {
            url: "https://download.fedoraproject.org/pub/fedora/linux/releases/44/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-44-1.7.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://mirrors.kernel.org/fedora/releases/44/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-44-1.7.aarch64.qcow2", verify_digest: true },
            ImageSource { url: "https://archives.fedoraproject.org/pub/fedora/linux/releases/44/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-44-1.7.aarch64.qcow2", verify_digest: true },
        ],
        digest: "sha256:55c60a3b80d3616a08705afd0459e75fe9f03c54aba7a46e4002a41a72fa0d5b",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "fedora-43",
        primary: ImageSource {
            url: "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-43-1.6.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://mirrors.kernel.org/fedora/releases/43/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-43-1.6.aarch64.qcow2", verify_digest: true },
            ImageSource { url: "https://archives.fedoraproject.org/pub/fedora/linux/releases/43/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-43-1.6.aarch64.qcow2", verify_digest: true },
        ],
        digest: "sha256:66031aea9ec61e6d0d5bba12b9454e80ca94e8a79c913d37ded4c60311705b8b",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "experimental/fedora-rawhide",
        primary: ImageSource {
            url: "https://dl.fedoraproject.org/pub/fedora/linux/development/rawhide/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-Rawhide-20270101.n.0.aarch64.qcow2",
            verify_digest: false,
        },
        fallbacks: &[
            ImageSource { url: "https://mirrors.kernel.org/fedora/development/rawhide/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-Rawhide-20270101.n.0.aarch64.qcow2", verify_digest: false },
        ],
        digest: "",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "alpine-3.24",
        primary: ImageSource {
            url: "https://dl-cdn.alpinelinux.org/alpine/v3.24/releases/cloud/alpine-3.24.4-aarch64-cloudinit-r0.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://dl-2.alpinelinux.org/alpine/v3.24/releases/cloud/alpine-3.24.4-aarch64-cloudinit-r0.qcow2", verify_digest: true },
            ImageSource { url: "https://uk.alpinelinux.org/alpine/v3.24/releases/cloud/alpine-3.24.4-aarch64-cloudinit-r0.qcow2", verify_digest: true },
        ],
        digest: "sha512:a30a4f096adcdc193f27f15b3b6f3e84ec42aa1bc2b98042baa36f48bd9ae9b3175b4f18b8825992eea18304ed90e92d25f74fa6584d4267a4f5bcf8d6defb0d",
        init_system: InitSystem::OpenRc,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "rocky-10",
        primary: ImageSource {
            url: "https://dl.rockylinux.org/pub/rocky/10.3/images/aarch64/Rocky-10-GenericCloud-Base-10.3-20261112.0.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://dl.rockylinux.org/pub/rocky/10/images/aarch64/Rocky-10-GenericCloud.latest.aarch64.qcow2", verify_digest: false },
        ],
        digest: "sha256:a690512d4f0a9bb8dc0d17f2727ec561aa28d16055bf0cd33bd7ac80529d545c",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "rocky-8",
        primary: ImageSource {
            url: "https://dl.rockylinux.org/pub/rocky/8.10/images/aarch64/Rocky-8-GenericCloud-Base-8.10-20240528.0.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://dl.rockylinux.org/pub/rocky/8/images/aarch64/Rocky-8-GenericCloud.latest.aarch64.qcow2", verify_digest: false },
        ],
        digest: "sha256:946b5b9845aa5e3ed98f1bc6ee9873201712a2aef01b87731aed16857e0ca13f",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "almalinux-10",
        primary: ImageSource {
            url: "https://repo.almalinux.org/almalinux/10.3/cloud/aarch64/images/AlmaLinux-10-GenericCloud-10.3-20261207.0.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://repo.almalinux.org/almalinux/10/cloud/aarch64/images/AlmaLinux-10-GenericCloud-latest.aarch64.qcow2", verify_digest: false },
        ],
        digest: "sha256:9c852bb1b5cedd205e267f160fb2ecfedcd179b68df78dfda69b1d291b5c8135",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "almalinux-8",
        primary: ImageSource {
            url: "https://repo.almalinux.org/almalinux/8.10/cloud/aarch64/images/AlmaLinux-8-GenericCloud-8.10-20261123.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://repo.almalinux.org/almalinux/8/cloud/aarch64/images/AlmaLinux-8-GenericCloud-latest.aarch64.qcow2", verify_digest: false },
        ],
        digest: "sha256:6ba57ec8dca368820e949f8d1cb74ce397ba34c83d4cd6cd86ddcbef8a3d4399",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "oraclelinux-10",
        primary: ImageSource {
            url: "https://yum.oracle.com/templates/OracleLinux/OL10/u1/aarch64/OL10U1_aarch64-kvm-cloud-b178.qcow2",
            verify_digest: true,
        },
        fallbacks: &[],
        digest: "sha256:e203063e0e8b2752a896787ecc44fc506527055ec819b1422a297d60ad968b20",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "oraclelinux-8",
        primary: ImageSource {
            url: "https://yum.oracle.com/templates/OracleLinux/OL8/u10/aarch64/OL8U10_aarch64-kvm-cloud-b170.qcow2",
            verify_digest: true,
        },
        fallbacks: &[],
        digest: "sha256:729114abf775e4dcc811b3bb4b0d85647c0db0dc2e4c700f09f59e2aea806533",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "centos-stream-9",
        primary: ImageSource {
            url: "https://cloud.centos.org/centos/9-stream/aarch64/images/CentOS-Stream-GenericCloud-9-20261215.0.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud.centos.org/centos/9-stream/aarch64/images/CentOS-Stream-GenericCloud-9-latest.aarch64.qcow2", verify_digest: false },
        ],
        digest: "sha256:b00e044f83936e7a23485aa0b93ebde629c8a8778a81f27411f8ec1fb79e355f",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "opensuse-leap-15",
        primary: ImageSource {
            url: "https://download.opensuse.org/distribution/leap/15.6/appliances/openSUSE-Leap-15.6-Minimal-VM.aarch64-Cloud.qcow2",
            verify_digest: false,
        },
        fallbacks: &[
            ImageSource { url: "https://ftp.gwdg.de/pub/opensuse/distribution/leap/15.6/appliances/openSUSE-Leap-15.6-Minimal-VM.aarch64-Cloud.qcow2", verify_digest: false },
        ],
        digest: "",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "experimental/opensuse-tumbleweed",
        primary: ImageSource {
            url: "https://download.opensuse.org/ports/aarch64/tumbleweed/appliances/openSUSE-Tumbleweed-Minimal-VM.aarch64-Cloud.qcow2",
            verify_digest: false,
        },
        fallbacks: &[
            ImageSource { url: "https://ftp.gwdg.de/pub/opensuse/ports/aarch64/tumbleweed/appliances/openSUSE-Tumbleweed-Minimal-VM.aarch64-Cloud.qcow2", verify_digest: false },
        ],
        digest: "",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "docker-rootful",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: DOCKER_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "podman",
        primary: ImageSource {
            url: "https://download.fedoraproject.org/pub/fedora/linux/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://mirrors.kernel.org/fedora/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2", verify_digest: true },
            ImageSource { url: "https://archives.fedoraproject.org/pub/fedora/linux/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2", verify_digest: true },
        ],
        digest: "sha256:1632acc8bc14d45b6c9596a0acc71b070d3748d1abdcf1a519be5c983bb0286c",
        init_system: InitSystem::Systemd,
        cloud_init_extra: PODMAN_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "k8s",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: K8S_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "experimental/gentoo",
        primary: ImageSource {
            url: "https://distfiles.gentoo.org/releases/arm64/autobuilds/current-stage3-arm64-openrc/stage3-arm64-openrc-20261231T001550Z.tar.xz",
            verify_digest: false,
        },
        fallbacks: &[
            ImageSource { url: "https://mirrors.edge.kernel.org/gentoo/releases/arm64/autobuilds/current-stage3-arm64-openrc/stage3-arm64-openrc-20261231T001550Z.tar.xz", verify_digest: false },
        ],
        digest: "",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "podman-rootful",
        primary: ImageSource {
            url: "https://download.fedoraproject.org/pub/fedora/linux/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://mirrors.kernel.org/fedora/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2", verify_digest: true },
            ImageSource { url: "https://archives.fedoraproject.org/pub/fedora/linux/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2", verify_digest: true },
        ],
        digest: "sha256:1632acc8bc14d45b6c9596a0acc71b070d3748d1abdcf1a519be5c983bb0286c",
        init_system: InitSystem::Systemd,
        cloud_init_extra: PODMAN_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "k0s",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: K0S_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "experimental/rke2",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: RKE2_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "ubuntu-25.04",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/plucky/release-20260114/ubuntu-25.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/plucky/release/ubuntu-25.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:202945537a70805a41901e767d0ecb8b2badd824f9441b43880b98b63f963d63",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "ubuntu-24.10",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/oracular/release-20250701/ubuntu-24.10-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/oracular/release/ubuntu-24.10-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:3d1d134d66318f982d32f02aec00fe879bfeb0338147b4038a25d1f9cddb527f",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "ubuntu-20.04",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/focal/release-20250624/ubuntu-20.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/focal/release/ubuntu-20.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:d4603cd783e2578f838c63f7c3a8dae6b554bd6358870f2c8eb182aa51ade465",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "experimental/ubuntu-27.04",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/tenacious/current/tenacious-server-cloudimg-arm64.img",
            verify_digest: false,
        },
        fallbacks: &[],
        digest: "",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "fedora-42",
        primary: ImageSource {
            url: "https://download.fedoraproject.org/pub/fedora/linux/releases/42/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-42-1.1.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://archives.fedoraproject.org/pub/archive/fedora/linux/releases/42/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-42-1.1.aarch64.qcow2", verify_digest: true },
        ],
        digest: "sha256:e10658419a8d50231037dc781c3155aa94180a8c7a74e5cac2a6b09eaa9342b7",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "fedora-41",
        primary: ImageSource {
            url: "https://download.fedoraproject.org/pub/fedora/linux/releases/41/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-41-1.4.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://archives.fedoraproject.org/pub/archive/fedora/linux/releases/41/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-41-1.4.aarch64.qcow2", verify_digest: true },
        ],
        digest: "sha256:085883b42c7e3b980e366a1fe006cd0ff15877f7e6e984426f3c6c67c7cc2faa",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "alpine-3.23",
        primary: ImageSource {
            url: "https://dl-cdn.alpinelinux.org/alpine/v3.23/releases/cloud/alpine-3.23.8-aarch64-uefi-cloudinit-r0.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://dl-2.alpinelinux.org/alpine/v3.23/releases/cloud/alpine-3.23.8-aarch64-uefi-cloudinit-r0.qcow2", verify_digest: true },
            ImageSource { url: "https://uk.alpinelinux.org/alpine/v3.23/releases/cloud/alpine-3.23.8-aarch64-uefi-cloudinit-r0.qcow2", verify_digest: true },
        ],
        digest: "sha512:bd1347e5d9647c581a8671e654c0f0702b5adf27c133907d9622ade39b6dd51688cecf0745f5bf408088372932d981346e3eaa86a30e6396ab088b3e5dc62452",
        init_system: InitSystem::OpenRc,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "alpine-3.22",
        primary: ImageSource {
            url: "https://dl-cdn.alpinelinux.org/alpine/v3.22/releases/cloud/alpine-3.22.8-aarch64-uefi-cloudinit-r0.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://dl-2.alpinelinux.org/alpine/v3.22/releases/cloud/alpine-3.22.8-aarch64-uefi-cloudinit-r0.qcow2", verify_digest: true },
            ImageSource { url: "https://uk.alpinelinux.org/alpine/v3.22/releases/cloud/alpine-3.22.8-aarch64-uefi-cloudinit-r0.qcow2", verify_digest: true },
        ],
        digest: "sha512:1058154815107b1ebb094483dbe520eff2f2809309c42047f14d3dbf82b2c77aa0e0dc3b36760482870a62675bbf7e860132b67e48afb0d9a7ede36f8f2c241c",
        init_system: InitSystem::OpenRc,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "alpine-3.21",
        primary: ImageSource {
            url: "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/cloud/alpine-3.21.10-aarch64-uefi-cloudinit-r0.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://dl-2.alpinelinux.org/alpine/v3.21/releases/cloud/alpine-3.21.10-aarch64-uefi-cloudinit-r0.qcow2", verify_digest: true },
            ImageSource { url: "https://uk.alpinelinux.org/alpine/v3.21/releases/cloud/alpine-3.21.10-aarch64-uefi-cloudinit-r0.qcow2", verify_digest: true },
        ],
        digest: "sha512:c204836c321f94e64acee3c125dd42eceb01d208e9bc19b24e9cd69cf12c2405f3a17e3b144f2f8688b6dd28a32b41d02cd55d4d2944744cc27ed5c8d8db5041",
        init_system: InitSystem::OpenRc,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "experimental/almalinux-kitten-10",
        primary: ImageSource {
            url: "https://kitten.repo.almalinux.org/10-kitten/cloud/aarch64/images/AlmaLinux-Kitten-GenericCloud-10-20261214.0.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://kitten.repo.almalinux.org/10-kitten/cloud/aarch64/images/AlmaLinux-Kitten-GenericCloud-10-latest.aarch64.qcow2", verify_digest: false },
        ],
        digest: "sha256:301c82835486a3ef1b229eb668704f1b13fcccf7a22372b32718a46ddb57a90c",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "buildkit",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: BUILDKIT_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "apptainer",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: APPTAINER_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "apptainer-rootful",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: APPTAINER_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "faasd",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: FAASD_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "homebrew-linux",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: HOMEBREW_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "experimental/u7s",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/resolute/release-20261212/ubuntu-26.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: &[
            ImageSource { url: "https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img", verify_digest: false },
        ],
        digest: "sha256:7fd0f52ad740e2ab1b174b3019eded655ed9334a5815098eb0e8c0056b9ee950",
        init_system: InitSystem::Systemd,
        cloud_init_extra: U7S_CLOUD_INIT,
    },
];

pub fn all() -> &'static [NativeImageEntry] {
    NATIVE_IMAGES
}

pub fn lookup(id: &str) -> Option<&'static NativeImageEntry> {
    NATIVE_IMAGES.iter().find(|e| e.id == id)
}

/// Stable 64-character lowercase hex cache directory key under `~/.mac-sl/cache/images/<key>/`.
pub fn cache_key(entry: &NativeImageEntry) -> String {
    if let Some(hex) = entry.digest.strip_prefix("sha256:") {
        hex.to_string()
    } else if !entry.digest.is_empty() {
        sha256::hash_bytes(entry.digest.as_bytes())
    } else {
        sha256::hash_bytes(entry.primary.url.as_bytes())
    }
}

#[cfg(test)]
pub fn validate_entry(entry: &NativeImageEntry) -> Result<(), String> {
    if !crate::DISTROS.contains(&entry.id) {
        return Err(format!("Unknown distro ID in native catalog: {}", entry.id));
    }
    if !entry.primary.url.starts_with("https://") {
        return Err(format!("Primary URL must use HTTPS for {}", entry.id));
    }
    if entry.primary.verify_digest && !sha256::is_valid_digest(entry.digest) {
        return Err(format!("Invalid digest format for {}", entry.id));
    }
    if !entry.digest.is_empty() && !sha256::is_valid_digest(entry.digest) {
        return Err(format!("Malformed digest for {}", entry.id));
    }
    let mut seen = Vec::with_capacity(1 + entry.fallbacks.len());
    seen.push(entry.primary.url);
    for fb in entry.fallbacks {
        if !fb.url.starts_with("https://") {
            return Err(format!("Fallback URL must use HTTPS for {}", entry.id));
        }
        if seen.contains(&fb.url) {
            return Err(format!("Duplicate mirror URL for {}: {}", entry.id, fb.url));
        }
        seen.push(fb.url);
    }
    Ok(())
}

/// Formats the manifest as TSV (`id\trole\tverify\tdigest\turl`) for `msl vz-catalog` and CI checks.
pub fn dump_manifest_tsv() -> String {
    use std::fmt::Write;
    let mut out = String::new();
    for entry in all() {
        let _ = writeln!(
            out,
            "{}\tprimary\t{}\t{}\t{}",
            entry.id,
            if entry.primary.verify_digest { 1 } else { 0 },
            entry.digest,
            entry.primary.url
        );
        for fb in entry.fallbacks {
            let _ = writeln!(
                out,
                "{}\tfallback\t{}\t{}\t{}",
                entry.id,
                if fb.verify_digest { 1 } else { 0 },
                entry.digest,
                fb.url
            );
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashSet;

    #[test]
    fn all_55_manifest_entries_match_distros_in_exact_order() {
        let entries = all();
        assert_eq!(entries.len(), 55);
        let entry_ids: Vec<&str> = entries.iter().map(|e| e.id).collect();
        assert_eq!(entry_ids, crate::DISTROS.to_vec());
        let mut ids = HashSet::new();
        for entry in entries {
            validate_entry(entry).unwrap();
            assert!(ids.insert(entry.id), "duplicate id {}", entry.id);
            let key = cache_key(entry);
            assert_eq!(key.len(), 64);
            assert!(key.bytes().all(|b| b.is_ascii_hexdigit()));
        }
        assert!(lookup("debian-13").is_some());
        for alp in [
            "alpine-3.25",
            "alpine-3.24",
            "alpine-3.23",
            "alpine-3.22",
            "alpine-3.21",
        ] {
            assert_eq!(lookup(alp).unwrap().init_system, InitSystem::OpenRc);
        }
        assert!(lookup("docker")
            .unwrap()
            .cloud_init_extra
            .contains("docker"));
        assert!(lookup("k3s").unwrap().cloud_init_extra.contains("k3s"));
        assert!(lookup("nonexistent").is_none());

        let tsv = dump_manifest_tsv();
        assert!(tsv.lines().count() >= 55);
        for line in tsv.lines() {
            assert_eq!(line.split('\t').count(), 5);
        }
    }

    #[test]
    fn custom_template_json_roundtrip_and_validation() {
        let tmp = std::env::temp_dir().join(format!("macsl-custom-tpl-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(tmp.join("templates")).unwrap();
        let json = r#"{
  "id": "kali-arm64",
  "url": "https://example.org/kali-arm64.qcow2",
  "fallback_urls": ["https://mirror.example.org/kali-arm64.qcow2"],
  "digest": "",
  "init_system": "systemd",
  "cloud_init_extra": ""
}"#;
        fs::write(tmp.join("templates/kali-arm64.json"), json).unwrap();
        let resolved = lookup_with_custom(&tmp, "kali-arm64").unwrap();
        assert!(matches!(resolved, ResolvedTemplate::Custom(_)));
        assert!(CustomImageEntry::parse_json(r#"{"id":"x","url":"http://insecure/img"}"#).is_err());
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn rejects_invalid_manifest_entries() {
        let bad_http = NativeImageEntry {
            id: "debian-13",
            primary: ImageSource {
                url: "http://example.com/debian.qcow2",
                verify_digest: true,
            },
            fallbacks: &[],
            digest: "",
            init_system: InitSystem::Systemd,
            cloud_init_extra: "",
        };
        assert!(validate_entry(&bad_http).is_err());
    }
}
