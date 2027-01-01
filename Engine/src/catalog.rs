// MAC-SL Native ARM64 Cloud Image Catalog (Phase 2).
// Replaces Lima's bundled YAML templates for native VZ machines with pinned URLs,
// fallback mirrors, cryptographic digests (SHA-256 / SHA-512), and per-distro cloud-init snippets.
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
    /// False for rolling `latest` fallback URLs when the pinned release archive rotates.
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

const DEBIAN_13_PRIMARY: ImageSource = ImageSource {
    url: "https://cloud.debian.org/images/cloud/trixie/20261217-2695/debian-13-genericcloud-arm64-20261217-2695.qcow2",
    verify_digest: true,
};
const DEBIAN_13_FALLBACKS: &[ImageSource] = &[ImageSource {
    url: "https://cloud.debian.org/images/cloud/trixie/latest/debian-13-genericcloud-arm64.qcow2",
    verify_digest: false,
}];
const DEBIAN_13_DIGEST: &str = "sha512:d9edec26f04bb196caa6d49e351be5b2b1e34db01cfb954b4a70da605b4c64e2128b7520c8ca25e226da2c504ca56c35df186c3ee62368aa62b5a615c283135c";

const UBUNTU_2404_FALLBACKS: &[ImageSource] = &[ImageSource {
    url: "https://cloud-images.ubuntu.com/releases/noble/release/ubuntu-24.04-server-cloudimg-arm64.img",
    verify_digest: false,
}];

const UBUNTU_2204_FALLBACKS: &[ImageSource] = &[ImageSource {
    url: "https://cloud-images.ubuntu.com/releases/jammy/release/ubuntu-22.04-server-cloudimg-arm64.img",
    verify_digest: false,
}];

const FEDORA_45_FALLBACKS: &[ImageSource] = &[
    ImageSource {
        url: "https://mirrors.kernel.org/fedora/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2",
        verify_digest: true,
    },
    ImageSource {
        url: "https://archives.fedoraproject.org/pub/fedora/linux/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2",
        verify_digest: true,
    },
];

const ALPINE_325_FALLBACKS: &[ImageSource] = &[
    ImageSource {
        url: "https://dl-2.alpinelinux.org/alpine/v3.25/releases/cloud/alpine-3.25.1-aarch64-cloudinit-r0.qcow2",
        verify_digest: true,
    },
    ImageSource {
        url: "https://uk.alpinelinux.org/alpine/v3.25/releases/cloud/alpine-3.25.1-aarch64-cloudinit-r0.qcow2",
        verify_digest: true,
    },
];

const ROCKY_9_FALLBACKS: &[ImageSource] = &[ImageSource {
    url: "https://dl.rockylinux.org/pub/rocky/9/images/aarch64/Rocky-9-GenericCloud.latest.aarch64.qcow2",
    verify_digest: false,
}];

const DOCKER_CLOUD_INIT: &str = "\
  - [sh, -c, \"command -v docker >/dev/null 2>&1 || (curl -fsSL https://get.docker.com | sh && usermod -aG docker macsl)\"]\n";

const K3S_CLOUD_INIT: &str = "\
  - [sh, -c, \"command -v k3s >/dev/null 2>&1 || curl -sfL https://get.k3s.io | sh -s - --write-kubeconfig-mode 644\"]\n";

/// Core 8 ARM64 native templates introduced in Phase 2 (expands to all 55 in Phase 6).
const CORE_NATIVE_IMAGES: &[NativeImageEntry] = &[
    NativeImageEntry {
        id: "debian-13",
        primary: DEBIAN_13_PRIMARY,
        fallbacks: DEBIAN_13_FALLBACKS,
        digest: DEBIAN_13_DIGEST,
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "ubuntu-24.04",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/noble/release-20261213/ubuntu-24.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: UBUNTU_2404_FALLBACKS,
        digest: "sha256:ea34206e23c020547e9545654f3ac9369bfd6e02b5d29e0686b143a14cbe73a7",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "ubuntu-22.04",
        primary: ImageSource {
            url: "https://cloud-images.ubuntu.com/releases/jammy/release-20261213/ubuntu-22.04-server-cloudimg-arm64.img",
            verify_digest: true,
        },
        fallbacks: UBUNTU_2204_FALLBACKS,
        digest: "sha256:da58081ede3524e4807735659f93c34e5ca15a329a382f720bbc4ea0b7d3b0fb",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "fedora-45",
        primary: ImageSource {
            url: "https://download.fedoraproject.org/pub/fedora/linux/releases/45/Cloud/aarch64/images/Fedora-Cloud-Base-Generic-45-1.4.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: FEDORA_45_FALLBACKS,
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
        fallbacks: ALPINE_325_FALLBACKS,
        digest: "sha512:159a1f9902105e22e678798c7a5ab841c20373db275d5465ad7d9cef5b051673ade25f374c1a1c63ce7d75dd1f9e09b4b58158df9ad6a2a2582daa50ec48c8f1",
        init_system: InitSystem::OpenRc,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "rocky-9",
        primary: ImageSource {
            url: "https://dl.rockylinux.org/pub/rocky/9.9/images/aarch64/Rocky-9-GenericCloud-Base-9.9-20261112.0.aarch64.qcow2",
            verify_digest: true,
        },
        fallbacks: ROCKY_9_FALLBACKS,
        digest: "sha256:5fe11a8bb45c1e7e8b51f4dd9bb21c7b79aef29dffcfa61b52b9a82ac1cd1c38",
        init_system: InitSystem::Systemd,
        cloud_init_extra: "",
    },
    NativeImageEntry {
        id: "docker",
        primary: DEBIAN_13_PRIMARY,
        fallbacks: DEBIAN_13_FALLBACKS,
        digest: DEBIAN_13_DIGEST,
        init_system: InitSystem::Systemd,
        cloud_init_extra: DOCKER_CLOUD_INIT,
    },
    NativeImageEntry {
        id: "k3s",
        primary: DEBIAN_13_PRIMARY,
        fallbacks: DEBIAN_13_FALLBACKS,
        digest: DEBIAN_13_DIGEST,
        init_system: InitSystem::Systemd,
        cloud_init_extra: K3S_CLOUD_INIT,
    },
];

pub fn all() -> &'static [NativeImageEntry] {
    CORE_NATIVE_IMAGES
}

pub fn lookup(id: &str) -> Option<&'static NativeImageEntry> {
    CORE_NATIVE_IMAGES.iter().find(|e| e.id == id)
}

/// Stable 64-character lowercase hex cache directory key under `~/.mac-sl/cache/images/<key>/`.
pub fn cache_key(entry: &NativeImageEntry) -> String {
    if let Some(hex) = entry.digest.strip_prefix("sha256:") {
        hex.to_string()
    } else {
        sha256::hash_bytes(entry.digest.as_bytes())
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
    if !entry.primary.verify_digest {
        return Err(format!(
            "Primary URL must enforce digest verification for {}",
            entry.id
        ));
    }
    if entry.fallbacks.is_empty() {
        return Err(format!(
            "At least one fallback mirror required for {}",
            entry.id
        ));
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
    if !sha256::is_valid_digest(entry.digest) {
        return Err(format!("Invalid digest format for {}", entry.id));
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
    fn all_core_manifest_entries_are_valid_and_unique() {
        let entries = all();
        assert_eq!(entries.len(), 8);
        let mut ids = HashSet::new();
        for entry in entries {
            validate_entry(entry).unwrap();
            assert!(ids.insert(entry.id), "duplicate id {}", entry.id);
            let key = cache_key(entry);
            assert_eq!(key.len(), 64);
            assert!(key.bytes().all(|b| b.is_ascii_hexdigit()));
        }
        assert!(lookup("debian-13").is_some());
        assert!(lookup("alpine-3.25").unwrap().init_system == InitSystem::OpenRc);
        assert!(lookup("docker")
            .unwrap()
            .cloud_init_extra
            .contains("docker"));
        assert!(lookup("k3s").unwrap().cloud_init_extra.contains("k3s"));
        assert!(lookup("nonexistent").is_none());

        let tsv = dump_manifest_tsv();
        assert!(tsv.lines().count() >= 16);
        for line in tsv.lines() {
            assert_eq!(line.split('\t').count(), 5);
        }
    }

    #[test]
    fn rejects_invalid_manifest_entries() {
        let bad_http = NativeImageEntry {
            id: "debian-13",
            primary: ImageSource {
                url: "http://example.com/debian.qcow2",
                verify_digest: true,
            },
            fallbacks: DEBIAN_13_FALLBACKS,
            digest: DEBIAN_13_DIGEST,
            init_system: InitSystem::Systemd,
            cloud_init_extra: "",
        };
        assert!(validate_entry(&bad_http).is_err());

        let no_fallback = NativeImageEntry {
            id: "debian-13",
            primary: DEBIAN_13_PRIMARY,
            fallbacks: &[],
            digest: DEBIAN_13_DIGEST,
            init_system: InitSystem::Systemd,
            cloud_init_extra: "",
        };
        assert!(validate_entry(&no_fallback).is_err());

        let bad_digest = NativeImageEntry {
            id: "debian-13",
            primary: DEBIAN_13_PRIMARY,
            fallbacks: DEBIAN_13_FALLBACKS,
            digest: "sha256:not-a-hash",
            init_system: InitSystem::Systemd,
            cloud_init_extra: "",
        };
        assert!(validate_entry(&bad_digest).is_err());
    }
}
