// Step 5: Zero-dependency reusable DevOps lab profiles (`macsl.json`), strict validation,
// built-in `docker-dev` / `k3s-dev` presets, lab-scoped env generation, and host resource probes.
use crate::{valid, workflow, DISTROS};
use std::{collections::BTreeMap, fs, os::unix::fs::DirBuilderExt, path::Path, process::Command};

const FORBIDDEN_KEYS: &[&str] = &[
    "password",
    "secret",
    "token",
    "apikey",
    "api_key",
    "privatekey",
    "script",
    "command",
    "runcmd",
    "setup",
];

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum JsonVal {
    Null,
    Bool(bool),
    Int(i64),
    Str(String),
    Arr(Vec<JsonVal>),
    Obj(BTreeMap<String, JsonVal>),
}

struct Parser<'a> {
    bytes: &'a [u8],
    pos: usize,
}

impl<'a> Parser<'a> {
    fn skip_ws(&mut self) {
        while self.pos < self.bytes.len() && self.bytes[self.pos].is_ascii_whitespace() {
            self.pos += 1;
        }
    }

    fn peek(&mut self) -> Option<u8> {
        self.skip_ws();
        self.bytes.get(self.pos).copied()
    }

    fn expect(&mut self, b: u8) -> Result<(), String> {
        self.skip_ws();
        if self.bytes.get(self.pos) == Some(&b) {
            self.pos += 1;
            Ok(())
        } else {
            Err(format!("Invalid JSON near byte {}.", self.pos))
        }
    }

    fn parse_str(&mut self) -> Result<String, String> {
        self.expect(b'"')?;
        let mut out = String::new();
        while self.pos < self.bytes.len() {
            let b = self.bytes[self.pos];
            self.pos += 1;
            match b {
                b'"' => return Ok(out),
                b'\\' => {
                    let esc = *self
                        .bytes
                        .get(self.pos)
                        .ok_or("Unterminated escape in JSON string.")?;
                    self.pos += 1;
                    match esc {
                        b'"' => out.push('"'),
                        b'\\' => out.push('\\'),
                        b'/' => out.push('/'),
                        b'n' => out.push('\n'),
                        b'r' => out.push('\r'),
                        b't' => out.push('\t'),
                        _ => return Err("Unsupported escape sequence in JSON.".into()),
                    }
                }
                c if c < 0x80 => out.push(c as char),
                _ => {
                    let start = self.pos - 1;
                    while self.pos < self.bytes.len() && (self.bytes[self.pos] & 0xC0) == 0x80 {
                        self.pos += 1;
                    }
                    let s = std::str::from_utf8(&self.bytes[start..self.pos])
                        .map_err(|_| "Invalid UTF-8 in JSON string.")?;
                    out.push_str(s);
                }
            }
        }
        Err("Unterminated JSON string.".into())
    }

    fn parse_int(&mut self) -> Result<i64, String> {
        self.skip_ws();
        let start = self.pos;
        if self.bytes.get(self.pos) == Some(&b'-') {
            self.pos += 1;
        }
        while self.pos < self.bytes.len() && self.bytes[self.pos].is_ascii_digit() {
            self.pos += 1;
        }
        let s = std::str::from_utf8(&self.bytes[start..self.pos])
            .map_err(|_| "Invalid number in JSON.")?;
        s.parse::<i64>()
            .map_err(|_| format!("Invalid integer '{s}' in JSON."))
    }

    fn parse_val(&mut self) -> Result<JsonVal, String> {
        match self.peek() {
            Some(b'{') => {
                self.pos += 1;
                let mut map = BTreeMap::new();
                if self.peek() == Some(b'}') {
                    self.pos += 1;
                    return Ok(JsonVal::Obj(map));
                }
                loop {
                    let k = self.parse_str()?;
                    let kl = k.to_ascii_lowercase();
                    if FORBIDDEN_KEYS.contains(&kl.as_str()) {
                        return Err(format!(
                            "Forbidden field '{k}' in lab profile (secrets and scripts are not allowed)."
                        ));
                    }
                    self.expect(b':')?;
                    let v = self.parse_val()?;
                    map.insert(k, v);
                    match self.peek() {
                        Some(b',') => self.pos += 1,
                        Some(b'}') => {
                            self.pos += 1;
                            break;
                        }
                        _ => return Err("Expected ',' or '}' in JSON object.".into()),
                    }
                }
                Ok(JsonVal::Obj(map))
            }
            Some(b'[') => {
                self.pos += 1;
                let mut arr = Vec::new();
                if self.peek() == Some(b']') {
                    self.pos += 1;
                    return Ok(JsonVal::Arr(arr));
                }
                loop {
                    arr.push(self.parse_val()?);
                    match self.peek() {
                        Some(b',') => self.pos += 1,
                        Some(b']') => {
                            self.pos += 1;
                            break;
                        }
                        _ => return Err("Expected ',' or ']' in JSON array.".into()),
                    }
                }
                Ok(JsonVal::Arr(arr))
            }
            Some(b'"') => Ok(JsonVal::Str(self.parse_str()?)),
            Some(b't') if self.bytes[self.pos..].starts_with(b"true") => {
                self.pos += 4;
                Ok(JsonVal::Bool(true))
            }
            Some(b'f') if self.bytes[self.pos..].starts_with(b"false") => {
                self.pos += 5;
                Ok(JsonVal::Bool(false))
            }
            Some(b'n') if self.bytes[self.pos..].starts_with(b"null") => {
                self.pos += 4;
                Ok(JsonVal::Null)
            }
            Some(b'-' | b'0'..=b'9') => Ok(JsonVal::Int(self.parse_int()?)),
            _ => Err(format!("Unexpected token in JSON at byte {}.", self.pos)),
        }
    }
}

pub fn parse_json(text: &str) -> Result<JsonVal, String> {
    let mut p = Parser {
        bytes: text.as_bytes(),
        pos: 0,
    };
    let v = p.parse_val()?;
    p.skip_ws();
    if p.pos != p.bytes.len() {
        return Err("Trailing characters after JSON document.".into());
    }
    Ok(v)
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LabMachine {
    pub name: String,
    pub template: String,
    pub image_digest: Option<String>,
    pub cpus: u32,
    pub ram: u32,
    pub disk: u32,
    pub ports: Vec<u16>,
    pub project_dir: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LabProfile {
    pub schema_version: u32,
    pub name: String,
    pub description: String,
    pub machines: Vec<LabMachine>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum LabAction {
    Create(LabMachine),
    Reuse(LabMachine),
    Update(LabMachine, String),
}

impl LabAction {
    pub fn label(&self) -> &'static str {
        match self {
            Self::Create(_) => "CREATE",
            Self::Reuse(_) => "REUSE",
            Self::Update(_, _) => "UPDATE",
        }
    }

    pub fn machine(&self) -> &LabMachine {
        match self {
            Self::Create(m) | Self::Reuse(m) | Self::Update(m, _) => m,
        }
    }
}

pub const BUILTIN_PRESETS: &[&str] = &[
    "docker-dev",
    "k3s-dev",
    "podman-dev",
    "linux-sysadmin",
    "devops-ci",
    "web-stack",
    "linux-sec",
    "sec-net",
    "sec-forensics",
    "sec-redblue",
];

pub fn preset_category(id: &str) -> &'static str {
    match id {
        "linux-sec" | "sec-net" | "sec-forensics" | "sec-redblue" => "cybersec",
        _ => "devops",
    }
}

pub fn builtin_preset(id: &str) -> Option<LabProfile> {
    match id {
        "docker-dev" => Some(LabProfile {
            schema_version: 1,
            name: "docker-dev".into(),
            description: "Docker Engine · ports 8080, 3000".into(),
            machines: vec![LabMachine {
                name: "docker-dev".into(),
                template: "docker".into(),
                image_digest: None,
                cpus: 2,
                ram: 2,
                disk: 24,
                ports: vec![8080, 3000],
                project_dir: None,
            }],
        }),
        "k3s-dev" => Some(LabProfile {
            schema_version: 1,
            name: "k3s-dev".into(),
            description: "Kubernetes K3s · ports 8080, 6443".into(),
            machines: vec![LabMachine {
                name: "k3s-dev".into(),
                template: "k3s".into(),
                image_digest: None,
                cpus: 2,
                ram: 4,
                disk: 32,
                ports: vec![8080, 6443],
                project_dir: None,
            }],
        }),
        "podman-dev" => Some(LabProfile {
            schema_version: 1,
            name: "podman-dev".into(),
            description: "Rootless Podman & OCI · port 8080".into(),
            machines: vec![LabMachine {
                name: "podman-dev".into(),
                template: "podman".into(),
                image_digest: None,
                cpus: 2,
                ram: 2,
                disk: 24,
                ports: vec![8080],
                project_dir: None,
            }],
        }),
        "linux-sysadmin" => Some(LabProfile {
            schema_version: 1,
            name: "linux-sysadmin".into(),
            description: "Systemd, networking & monitoring".into(),
            machines: vec![LabMachine {
                name: "linux-sysadmin".into(),
                template: "ubuntu-24.04".into(),
                image_digest: None,
                cpus: 2,
                ram: 2,
                disk: 24,
                ports: vec![8080, 9090],
                project_dir: None,
            }],
        }),
        "devops-ci" => Some(LabProfile {
            schema_version: 1,
            name: "devops-ci".into(),
            description: "CI/CD app + Docker runner VMs".into(),
            machines: vec![
                LabMachine {
                    name: "ci-app".into(),
                    template: "ubuntu-24.04".into(),
                    image_digest: None,
                    cpus: 2,
                    ram: 2,
                    disk: 24,
                    ports: vec![3000],
                    project_dir: None,
                },
                LabMachine {
                    name: "ci-runner".into(),
                    template: "docker".into(),
                    image_digest: None,
                    cpus: 2,
                    ram: 2,
                    disk: 24,
                    ports: vec![8080],
                    project_dir: None,
                },
            ],
        }),
        "web-stack" => Some(LabProfile {
            schema_version: 1,
            name: "web-stack".into(),
            description: "Web, API & PostgreSQL Linux stack".into(),
            machines: vec![LabMachine {
                name: "web-stack".into(),
                template: "ubuntu-24.04".into(),
                image_digest: None,
                cpus: 2,
                ram: 2,
                disk: 24,
                ports: vec![8080, 5432],
                project_dir: None,
            }],
        }),
        "linux-sec" => Some(LabProfile {
            schema_version: 1,
            name: "linux-sec".into(),
            description: "Hardening, AppArmor & firewall".into(),
            machines: vec![LabMachine {
                name: "linux-sec".into(),
                template: "debian-13".into(),
                image_digest: None,
                cpus: 2,
                ram: 2,
                disk: 24,
                ports: vec![8443],
                project_dir: None,
            }],
        }),
        "sec-net" => Some(LabProfile {
            schema_version: 1,
            name: "sec-net".into(),
            description: "Network defense & packet analysis".into(),
            machines: vec![LabMachine {
                name: "sec-net".into(),
                template: "ubuntu-24.04".into(),
                image_digest: None,
                cpus: 2,
                ram: 2,
                disk: 24,
                ports: vec![8080, 8443],
                project_dir: None,
            }],
        }),
        "sec-forensics" => Some(LabProfile {
            schema_version: 1,
            name: "sec-forensics".into(),
            description: "DFIR, logs & incident forensics".into(),
            machines: vec![LabMachine {
                name: "sec-forensics".into(),
                template: "debian-13".into(),
                image_digest: None,
                cpus: 2,
                ram: 4,
                disk: 32,
                ports: vec![8080],
                project_dir: None,
            }],
        }),
        "sec-redblue" => Some(LabProfile {
            schema_version: 1,
            name: "sec-redblue".into(),
            description: "Sensor + target defensive range".into(),
            machines: vec![
                LabMachine {
                    name: "sec-sensor".into(),
                    template: "ubuntu-24.04".into(),
                    image_digest: None,
                    cpus: 2,
                    ram: 2,
                    disk: 24,
                    ports: vec![8080],
                    project_dir: None,
                },
                LabMachine {
                    name: "sec-target".into(),
                    template: "alpine-3.25".into(),
                    image_digest: None,
                    cpus: 1,
                    ram: 1,
                    disk: 16,
                    ports: vec![8443],
                    project_dir: None,
                },
            ],
        }),
        _ => None,
    }
}

pub fn load_profile(spec: &str) -> Result<LabProfile, String> {
    if let Some(preset) = builtin_preset(spec) {
        return Ok(preset);
    }
    let path = Path::new(spec);
    if !path.is_file() || path.is_symlink() {
        return Err(format!("Lab profile not found: {spec}"));
    }
    let raw = fs::read_to_string(path).map_err(|e| format!("Cannot read lab profile: {e}"))?;
    parse_profile_json(&raw)
}

pub fn parse_profile_json(raw: &str) -> Result<LabProfile, String> {
    let val = parse_json(raw)?;
    let JsonVal::Obj(obj) = val else {
        return Err("Lab profile root must be a JSON object.".into());
    };
    let schema = match obj.get("schemaVersion") {
        Some(JsonVal::Int(n)) if *n == 1 => 1u32,
        _ => return Err("Lab profile schemaVersion must be 1.".into()),
    };
    let name = match obj.get("name") {
        Some(JsonVal::Str(s)) if valid(s) => s.clone(),
        _ => return Err("Lab profile name must be a valid machine-style identifier.".into()),
    };
    let description = match obj.get("description") {
        Some(JsonVal::Str(s)) => s.chars().take(120).collect(),
        _ => String::new(),
    };
    let Some(JsonVal::Arr(items)) = obj.get("machines") else {
        return Err("Lab profile must contain a 'machines' array.".into());
    };
    if items.is_empty() || items.len() > 8 {
        return Err("Lab profile must declare between 1 and 8 machines.".into());
    }

    let mut machines = Vec::with_capacity(items.len());
    for item in items {
        let JsonVal::Obj(m) = item else {
            return Err("Each machine entry must be a JSON object.".into());
        };
        let m_name = match m.get("name") {
            Some(JsonVal::Str(s)) if valid(s) => s.clone(),
            _ => return Err("Invalid machine name in lab profile.".into()),
        };
        let template = match m.get("template") {
            Some(JsonVal::Str(s)) if DISTROS.contains(&s.as_str()) => s.clone(),
            _ => return Err(format!("Unsupported template for '{m_name}'.")),
        };
        let image_digest = match m.get("imageDigest") {
            None | Some(JsonVal::Null) => None,
            Some(JsonVal::Str(d)) => {
                let valid_hex = d
                    .strip_prefix("sha256:")
                    .is_some_and(|h| h.len() == 64 && h.bytes().all(|b| b.is_ascii_hexdigit()));
                if !valid_hex {
                    return Err(format!("Invalid sha256 imageDigest for '{m_name}'."));
                }
                Some(d.clone())
            }
            _ => return Err(format!("Invalid imageDigest for '{m_name}'.")),
        };
        let cpus = match m.get("cpus") {
            Some(JsonVal::Int(n)) if (1..=32).contains(n) => *n as u32,
            _ => return Err(format!("cpus for '{m_name}' must be 1–32.")),
        };
        let ram = match m.get("ram") {
            Some(JsonVal::Int(n)) if (1..=64).contains(n) => *n as u32,
            _ => return Err(format!("ram for '{m_name}' must be 1–64 GiB.")),
        };
        let disk = match m.get("disk") {
            Some(JsonVal::Int(n)) if (8..=512).contains(n) => *n as u32,
            _ => return Err(format!("disk for '{m_name}' must be 8–512 GiB.")),
        };
        let mut ports = Vec::new();
        if let Some(JsonVal::Arr(arr)) = m.get("ports") {
            for p in arr {
                let JsonVal::Int(pn) = p else {
                    return Err(format!("Ports for '{m_name}' must be integers."));
                };
                if !(1..=65535).contains(pn) {
                    return Err(format!("Port out of range for '{m_name}'."));
                }
                let port = workflow::validate_service_port(*pn as u16)?;
                ports.push(port);
            }
        }
        let project_dir = match m.get("projectDir") {
            None | Some(JsonVal::Null) => None,
            Some(JsonVal::Str(p)) => {
                if p.starts_with('/') || p.starts_with('~') || p.contains("..") {
                    return Err(format!(
                        "projectDir for '{m_name}' must be a safe relative path (no leading '/' or '..')."
                    ));
                }
                if p.is_empty() {
                    None
                } else {
                    Some(p.clone())
                }
            }
            _ => return Err(format!("Invalid projectDir for '{m_name}'.")),
        };
        machines.push(LabMachine {
            name: m_name,
            template,
            image_digest,
            cpus,
            ram,
            disk,
            ports,
            project_dir,
        });
    }

    Ok(LabProfile {
        schema_version: schema,
        name,
        description,
        machines,
    })
}

pub fn preview_lab(root: &Path, home: &Path, profile: &LabProfile) -> Vec<LabAction> {
    let mut actions = Vec::with_capacity(profile.machines.len());
    for m in &profile.machines {
        let spec_path = root.join(format!("{}.spec", m.name));
        let yaml_path = home.join(&m.name).join("lima.yaml");
        if !spec_path.is_file() || !yaml_path.is_file() {
            actions.push(LabAction::Create(m.clone()));
            continue;
        }
        let existing = fs::read_to_string(&spec_path).unwrap_or_default();
        let parts: Vec<&str> = existing.trim().split('\t').collect();
        if parts.len() >= 4
            && parts[0] == m.template
            && parts[1].parse::<u32>().ok() == Some(m.cpus)
            && parts[2].parse::<u32>().ok() == Some(m.ram)
            && parts[3].parse::<u32>().ok() == Some(m.disk)
        {
            actions.push(LabAction::Reuse(m.clone()));
        } else {
            let reason = format!(
                "Existing spec ({} · {}c/{}G/{}G) differs from profile",
                parts.first().copied().unwrap_or("?"),
                parts.get(1).copied().unwrap_or("?"),
                parts.get(2).copied().unwrap_or("?"),
                parts.get(3).copied().unwrap_or("?"),
            );
            actions.push(LabAction::Update(m.clone(), reason));
        }
    }
    actions
}

pub fn export_vm_profile(root: &Path, name: &str) -> Result<String, String> {
    let spec_path = root.join(format!("{name}.spec"));
    if !spec_path.is_file() || spec_path.is_symlink() {
        return Err(format!("Machine '{name}' does not exist."));
    }
    let text = fs::read_to_string(spec_path).map_err(|e| e.to_string())?;
    let p: Vec<&str> = text.trim().split('\t').collect();
    if p.len() < 4 {
        return Err("Machine profile is corrupted.".into());
    }
    let ports: Vec<String> = workflow::load_ports(root, name)
        .into_iter()
        .map(|(g, _)| g.to_string())
        .collect();
    Ok(format!(
        "{{\n\
         \x20 \"schemaVersion\": 1,\n\
         \x20 \"name\": \"{name}\",\n\
         \x20 \"description\": \"Exported MAC-SL lab profile\",\n\
         \x20 \"machines\": [\n\
         \x20   {{\n\
         \x20     \"name\": \"{name}\",\n\
         \x20     \"template\": \"{}\",\n\
         \x20     \"cpus\": {},\n\
         \x20     \"ram\": {},\n\
         \x20     \"disk\": {},\n\
         \x20     \"ports\": [{}]\n\
         \x20   }}\n\
         \x20 ]\n\
         }}\n",
        p[0],
        p[1],
        p[2],
        p[3],
        ports.join(", ")
    ))
}

/// Writes lab-scoped environment hints without modifying host `~/.docker` or `~/.kube`.
pub fn write_lab_env(
    root: &Path,
    lab_name: &str,
    vm_name: &str,
    template: &str,
    mapped_ports: &[(u16, u16)],
) -> Result<(), String> {
    let dir = root.join("labs").join(lab_name);
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&dir)
        .map_err(|e| e.to_string())?;
    let mut text = format!(
        "# Scoped MAC-SL lab environment for '{lab_name}' ({vm_name})\n\
         # Source this file in a terminal without altering your global Docker or Kubernetes config.\n\
         export MACSL_LAB=\"{lab_name}\"\n\
         export MACSL_LAB_VM=\"{vm_name}\"\n"
    );
    if matches!(
        template,
        "docker" | "docker-rootful" | "podman" | "podman-rootful"
    ) {
        text.push_str(&format!("export DOCKER_CONTEXT=\"macsl-{vm_name}\"\n"));
    }
    if matches!(template, "k3s" | "k8s" | "k0s" | "experimental/rke2") {
        text.push_str(&format!(
            "export KUBECONFIG=\"$HOME/.mac-sl/labs/{lab_name}/kubeconfig\"\n"
        ));
    }
    for (g, h) in mapped_ports {
        text.push_str(&format!("export MACSL_PORT_{g}=\"http://127.0.0.1:{h}\"\n"));
    }
    fs::write(dir.join("env.sh"), text).map_err(|e| e.to_string())
}

pub fn host_ram_bytes() -> u64 {
    Command::new("/usr/sbin/sysctl")
        .args(["-n", "hw.memsize"])
        .output()
        .ok()
        .and_then(|o| {
            String::from_utf8_lossy(&o.stdout)
                .trim()
                .parse::<u64>()
                .ok()
        })
        .unwrap_or(0)
}

pub fn free_disk_bytes(path: &Path) -> u64 {
    Command::new("/bin/df")
        .args(["-Pk"])
        .arg(path)
        .output()
        .ok()
        .and_then(|o| {
            let text = String::from_utf8_lossy(&o.stdout);
            let line = text.lines().nth(1)?;
            let kb = line.split_whitespace().nth(3)?.parse::<u64>().ok()?;
            Some(kb.saturating_mul(1024))
        })
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_builtins_and_rejects_secrets_or_absolute_paths() {
        let docker = builtin_preset("docker-dev").unwrap();
        assert_eq!(docker.machines[0].cpus, 2);
        assert_eq!(docker.machines[0].ram, 2);
        let k3s = builtin_preset("k3s-dev").unwrap();
        assert_eq!(k3s.machines[0].ram, 4);

        let bad_secret = r#"{"schemaVersion":1,"name":"x","machines":[{"name":"a","template":"ubuntu-24.04","cpus":2,"ram":2,"disk":16,"password":"no"}]}"#;
        assert!(parse_profile_json(bad_secret).is_err());

        let bad_script = r#"{"schemaVersion":1,"name":"x","machines":[{"name":"a","template":"ubuntu-24.04","cpus":2,"ram":2,"disk":16,"script":"rm -rf"}]}"#;
        assert!(parse_profile_json(bad_script).is_err());

        let bad_path = r#"{"schemaVersion":1,"name":"x","machines":[{"name":"a","template":"ubuntu-24.04","cpus":2,"ram":2,"disk":16,"projectDir":"/etc"}]}"#;
        assert!(parse_profile_json(bad_path).is_err());

        let good_rel = r#"{"schemaVersion":1,"name":"x","machines":[{"name":"a","template":"ubuntu-24.04","cpus":2,"ram":2,"disk":16,"ports":[3000],"projectDir":"web"}]}"#;
        assert!(parse_profile_json(good_rel).is_ok());
    }

    #[test]
    fn preview_is_idempotent_create_reuse_update() {
        let root = std::env::temp_dir().join(format!("macsl-lab-{}", std::process::id()));
        let home = root.join("vms");
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&home).unwrap();

        let prof = builtin_preset("docker-dev").unwrap();
        let a1 = preview_lab(&root, &home, &prof);
        assert_eq!(a1[0].label(), "CREATE");

        fs::create_dir_all(home.join("docker-dev")).unwrap();
        fs::write(home.join("docker-dev/lima.yaml"), "cpus: 2\n").unwrap();
        fs::write(root.join("docker-dev.spec"), "docker\t2\t2\t24\n").unwrap();
        let a2 = preview_lab(&root, &home, &prof);
        assert_eq!(a2[0].label(), "REUSE");

        fs::write(root.join("docker-dev.spec"), "docker\t4\t4\t24\n").unwrap();
        let a3 = preview_lab(&root, &home, &prof);
        assert_eq!(a3[0].label(), "UPDATE");

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn all_builtin_presets_are_valid_and_unique() {
        assert_eq!(BUILTIN_PRESETS.len(), 10);
        let mut devops_count = 0;
        let mut cyber_count = 0;
        for id in BUILTIN_PRESETS {
            let prof = builtin_preset(id).unwrap_or_else(|| panic!("Missing preset {id}"));
            assert!(valid(&prof.name), "Invalid preset name: {}", prof.name);
            assert!(!prof.machines.is_empty());
            match preset_category(id) {
                "devops" => devops_count += 1,
                "cybersec" => cyber_count += 1,
                other => panic!("Unexpected category {other} for {id}"),
            }
            for m in &prof.machines {
                assert!(valid(&m.name), "Invalid VM name in {id}: {}", m.name);
                assert!(
                    DISTROS.contains(&m.template.as_str()),
                    "Unknown template {} in {id}",
                    m.template
                );
            }
        }
        assert_eq!(devops_count, 6);
        assert_eq!(cyber_count, 4);
        let ci = builtin_preset("devops-ci").unwrap();
        assert_eq!(ci.machines.len(), 2);
        assert_ne!(ci.machines[0].name, ci.machines[1].name);
        let rb = builtin_preset("sec-redblue").unwrap();
        assert_eq!(rb.machines.len(), 2);
        assert_ne!(rb.machines[0].name, rb.machines[1].name);
    }

    #[test]
    fn host_probes_return_nonzero_values() {
        assert!(host_ram_bytes() > 0);
        assert!(free_disk_bytes(Path::new("/tmp")) > 0);
    }
}
