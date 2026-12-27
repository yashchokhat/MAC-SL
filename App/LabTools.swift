import AppKit
import SwiftUI

private let hostDockerTarget = "__host_docker__"

private enum HostDocker {
  static let searchPaths = [
    "/opt/homebrew/bin/docker",
    "/usr/local/bin/docker",
    "/Applications/Docker.app/Contents/Resources/bin/docker",
    "/usr/local/bin/podman",
    "/opt/homebrew/bin/podman",
  ]

  static func binaryPath() -> String? {
    searchPaths.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  static func run(command: String, onStart: @escaping (Process) -> Void) async -> (
    ok: Bool, output: String
  ) {
    guard binaryPath() != nil else {
      return (
        false,
        "Docker CLI not found on this Mac. Install Docker Desktop (or Podman) to run tools without a VM, or select a running MAC-SL Linux VM."
      )
    }
    return await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", command]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] =
          "/opt/homebrew/bin:/usr/local/bin:/Applications/Docker.app/Contents/Resources/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        proc.environment = env
        proc.standardOutput = pipe
        proc.standardError = pipe
        onStart(proc)
        do {
          try proc.run()
          let data = pipe.fileHandleForReading.readDataToEndOfFile()
          proc.waitUntilExit()
          let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
          continuation.resume(
            returning: (
              proc.terminationStatus == 0,
              text.isEmpty
                ? (proc.terminationStatus == 0 ? "(Completed with no output)" : "(Exited with code \(proc.terminationStatus))")
                : text
            ))
        } catch {
          continuation.resume(returning: (false, error.localizedDescription))
        }
      }
    }
  }
}

enum ToolRuntime: String, CaseIterable, Identifiable {
  case docker = "Docker Container"
  case native = "Native Linux"
  var id: String { rawValue }
}

struct LabTool: Identifiable, Hashable {
  let id: String
  let name: String
  let category: String
  let summary: String
  let binary: String
  let aptPkg: String
  let dockerImage: String?
  let defaultArgs: String
  let isCyberSec: Bool

  private static let apkFallback: [String: String] = [
    "lynis": "lynis", "chkrootkit": "chkrootkit", "rkhunter": "rkhunter",
    "auditctl": "audit", "apparmor": "apparmor-utils", "ufw": "ufw",
    "nftables": "nftables", "fail2ban": "fail2ban", "strings": "binutils",
    "gdb": "gdb", "strace": "strace", "ltrace": "ltrace",
    "foremost": "foremost", "gpg": "gnupg", "hashcat": "hashcat",
    "age": "age", "podman": "podman", "kubectx": "kubectx",
    "vagrant": "vagrant", "make": "make", "just": "just",
    "gh": "github-cli", "act": "act", "pre-commit": "py3-pre-commit",
    "htop": "htop", "btop": "btop", "iotop": "iotop",
    "iftop": "iftop", "ncdu": "ncdu",
  ]

  func command(runtime: ToolRuntime, args: String, isHostDocker: Bool = false) -> String {
    let trimmed = args.trimmingCharacters(in: .whitespacesAndNewlines)
    let suffix = trimmed.isEmpty ? "" : " \(trimmed)"
    if isHostDocker {
      if id == "docker" { return "docker\(suffix)" }
      if id == "docker-compose" { return "docker compose\(suffix)" }
      if let image = dockerImage {
        return "docker run --rm \(image)\(suffix)"
      }
      let pkg = Self.apkFallback[id] ?? aptPkg
      let cleanBin = binary.replacingOccurrences(of: "sudo -n ", with: "")
      let escapedInner = "apk add --no-cache \(pkg) >/dev/null 2>&1 && \(cleanBin)\(suffix)"
        .replacingOccurrences(of: "'", with: "'\\''")
      return "docker run --rm alpine:3.21 sh -c '\(escapedInner)'"
    }
    if runtime == .docker, let image = dockerImage {
      return "docker run --rm \(image)\(suffix)"
    }
    return "\(binary)\(suffix)"
  }

  func installCommand() -> String {
    let pkg = aptPkg
    return
      "(command -v apt-get >/dev/null 2>&1 && sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \(pkg)) || "
      + "(command -v dnf >/dev/null 2>&1 && sudo dnf install -y \(pkg)) || "
      + "(command -v pacman >/dev/null 2>&1 && sudo pacman -Sy --noconfirm \(pkg)) || "
      + "(command -v apk >/dev/null 2>&1 && sudo apk add \(pkg))"
  }

  static func catalog(for mode: LabMode) -> [LabTool] {
    mode == .cybersec ? cybersec : devops
  }

  // MARK: - 54 CyberSec Tools (6 categories)
  static let cybersec: [LabTool] = [
    // Network & Recon (10)
    LabTool(
      id: "nmap", name: "Nmap", category: "Network & Recon",
      summary: "Port scanning & service discovery", binary: "nmap", aptPkg: "nmap",
      dockerImage: "instrumentisto/nmap", defaultArgs: "-sV 127.0.0.1", isCyberSec: true),
    LabTool(
      id: "masscan", name: "Masscan", category: "Network & Recon",
      summary: "High-speed async TCP port scanner", binary: "masscan", aptPkg: "masscan",
      dockerImage: "adarnimrod/masscan", defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "rustscan", name: "RustScan", category: "Network & Recon",
      summary: "Fast modern port scanner written in Rust", binary: "rustscan", aptPkg: "rustscan",
      dockerImage: "rustscan/rustscan:2.1.1", defaultArgs: "-a 127.0.0.1 --ulimit 5000",
      isCyberSec: true),
    LabTool(
      id: "netcat", name: "Netcat", category: "Network & Recon",
      summary: "TCP/UDP socket debugging & banner check", binary: "nc", aptPkg: "netcat-openbsd",
      dockerImage: "alpine/socat", defaultArgs: "-h", isCyberSec: true),
    LabTool(
      id: "socat", name: "Socat", category: "Network & Recon",
      summary: "Bidirectional socket relay & tunneling", binary: "socat", aptPkg: "socat",
      dockerImage: "alpine/socat", defaultArgs: "-V", isCyberSec: true),
    LabTool(
      id: "tcpdump", name: "tcpdump", category: "Network & Recon",
      summary: "CLI packet capture & filter analyzer", binary: "tcpdump", aptPkg: "tcpdump",
      dockerImage: "nicolaka/netshoot", defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "tshark", name: "TShark", category: "Network & Recon",
      summary: "Terminal Wireshark protocol analyzer", binary: "tshark", aptPkg: "tshark",
      dockerImage: "linuxserver/wireshark", defaultArgs: "-v", isCyberSec: true),
    LabTool(
      id: "mtr", name: "MTR", category: "Network & Recon",
      summary: "Combined traceroute & latency monitor", binary: "mtr", aptPkg: "mtr-tiny",
      dockerImage: "nicolaka/netshoot", defaultArgs: "--report -c 3 127.0.0.1", isCyberSec: true),
    LabTool(
      id: "dig", name: "Dig", category: "Network & Recon",
      summary: "DNS query & record verification tool", binary: "dig", aptPkg: "dnsutils",
      dockerImage: "nicolaka/netshoot", defaultArgs: "example.com +short", isCyberSec: true),
    LabTool(
      id: "whois", name: "Whois", category: "Network & Recon",
      summary: "Domain & ASN ownership lookup", binary: "whois", aptPkg: "whois",
      dockerImage: "nicolaka/netshoot", defaultArgs: "example.com", isCyberSec: true),

    // Web & TLS Audit (10)
    LabTool(
      id: "nikto", name: "Nikto", category: "Web & TLS Audit",
      summary: "Web server misconfiguration scanner", binary: "nikto", aptPkg: "nikto",
      dockerImage: "ghcr.io/sullo/nikto", defaultArgs: "-Version", isCyberSec: true),
    LabTool(
      id: "gobuster", name: "Gobuster", category: "Web & TLS Audit",
      summary: "Fast URI, DNS & vhost brute-forcer", binary: "gobuster", aptPkg: "gobuster",
      dockerImage: "ghcr.io/oj/gobuster", defaultArgs: "version", isCyberSec: true),
    LabTool(
      id: "ffuf", name: "ffuf", category: "Web & TLS Audit",
      summary: "Fast web fuzzer written in Go", binary: "ffuf", aptPkg: "ffuf",
      dockerImage: "secsi/ffuf", defaultArgs: "-V", isCyberSec: true),
    LabTool(
      id: "feroxbuster", name: "Feroxbuster", category: "Web & TLS Audit",
      summary: "Recursive content discovery in Rust", binary: "feroxbuster",
      aptPkg: "feroxbuster", dockerImage: "epi052/feroxbuster", defaultArgs: "--version",
      isCyberSec: true),
    LabTool(
      id: "nuclei", name: "Nuclei", category: "Web & TLS Audit",
      summary: "Template-based vulnerability scanner", binary: "nuclei", aptPkg: "nuclei",
      dockerImage: "projectdiscovery/nuclei", defaultArgs: "-version", isCyberSec: true),
    LabTool(
      id: "httpx", name: "httpx", category: "Web & TLS Audit",
      summary: "Fast HTTP probing & tech fingerprinting", binary: "httpx", aptPkg: "httpx-toolkit",
      dockerImage: "projectdiscovery/httpx", defaultArgs: "-version", isCyberSec: true),
    LabTool(
      id: "subfinder", name: "Subfinder", category: "Web & TLS Audit",
      summary: "Passive subdomain discovery utility", binary: "subfinder", aptPkg: "subfinder",
      dockerImage: "projectdiscovery/subfinder", defaultArgs: "-version", isCyberSec: true),
    LabTool(
      id: "testssl", name: "testssl.sh", category: "Web & TLS Audit",
      summary: "Deep TLS/SSL cipher & cert auditor", binary: "testssl.sh", aptPkg: "testssl.sh",
      dockerImage: "drwetter/testssl.sh", defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "sslyze", name: "SSLyze", category: "Web & TLS Audit",
      summary: "Fast SSL/TLS configuration analyzer", binary: "sslyze", aptPkg: "sslyze",
      dockerImage: "nablac0d3/sslyze", defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "curl-headers", name: "HTTP Headers", category: "Web & TLS Audit",
      summary: "Inspect security headers via curl", binary: "curl", aptPkg: "curl",
      dockerImage: "curlimages/curl", defaultArgs: "-sI http://127.0.0.1:8080", isCyberSec: true),

    // Container & Cloud (9)
    LabTool(
      id: "trivy", name: "Trivy", category: "Container & Cloud",
      summary: "Container, FS & IaC CVE scanner", binary: "trivy", aptPkg: "trivy",
      dockerImage: "aquasec/trivy", defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "grype", name: "Grype", category: "Container & Cloud",
      summary: "Anchore image & SBOM vuln scanner", binary: "grype", aptPkg: "grype",
      dockerImage: "anchore/grype", defaultArgs: "version", isCyberSec: true),
    LabTool(
      id: "syft", name: "Syft", category: "Container & Cloud",
      summary: "Generate SPDX / CycloneDX SBOMs", binary: "syft", aptPkg: "syft",
      dockerImage: "anchore/syft", defaultArgs: "version", isCyberSec: true),
    LabTool(
      id: "hadolint", name: "Hadolint", category: "Container & Cloud",
      summary: "Dockerfile best-practice linter", binary: "hadolint", aptPkg: "hadolint",
      dockerImage: "hadolint/hadolint", defaultArgs: "hadolint --version", isCyberSec: true),
    LabTool(
      id: "dockle", name: "Dockle", category: "Container & Cloud",
      summary: "CIS container image security linter", binary: "dockle", aptPkg: "dockle",
      dockerImage: "goodwithtech/dockle", defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "kube-bench", name: "kube-bench", category: "Container & Cloud",
      summary: "CIS Kubernetes benchmark checker", binary: "kube-bench", aptPkg: "kube-bench",
      dockerImage: "aquasec/kube-bench", defaultArgs: "version", isCyberSec: true),
    LabTool(
      id: "kube-linter", name: "kube-linter", category: "Container & Cloud",
      summary: "K8s YAML & Helm security analyzer", binary: "kube-linter", aptPkg: "kube-linter",
      dockerImage: "stackrox/kube-linter", defaultArgs: "version", isCyberSec: true),
    LabTool(
      id: "checkov", name: "Checkov", category: "Container & Cloud",
      summary: "Terraform, K8s & IaC policy scanner", binary: "checkov", aptPkg: "checkov",
      dockerImage: "bridgecrew/checkov", defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "gitleaks", name: "Gitleaks", category: "Container & Cloud",
      summary: "Detect leaked secrets in Git repos", binary: "gitleaks", aptPkg: "gitleaks",
      dockerImage: "zricethezav/gitleaks", defaultArgs: "version", isCyberSec: true),

    // Linux Hardening (9)
    LabTool(
      id: "lynis", name: "Lynis", category: "Linux Hardening",
      summary: "Unix/Linux security & compliance audit", binary: "lynis", aptPkg: "lynis",
      dockerImage: nil, defaultArgs: "show version", isCyberSec: true),
    LabTool(
      id: "chkrootkit", name: "chkrootkit", category: "Linux Hardening",
      summary: "Local rootkit signature scanner", binary: "chkrootkit", aptPkg: "chkrootkit",
      dockerImage: nil, defaultArgs: "-V", isCyberSec: true),
    LabTool(
      id: "rkhunter", name: "rkhunter", category: "Linux Hardening",
      summary: "Rootkit & backdoor integrity hunter", binary: "rkhunter", aptPkg: "rkhunter",
      dockerImage: nil, defaultArgs: "--versioncheck", isCyberSec: true),
    LabTool(
      id: "clamav", name: "ClamAV", category: "Linux Hardening",
      summary: "Open-source malware & signature scan", binary: "clamscan", aptPkg: "clamav",
      dockerImage: "clamav/clamav", defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "auditctl", name: "auditd", category: "Linux Hardening",
      summary: "Linux kernel audit rule status", binary: "sudo -n auditctl", aptPkg: "auditd",
      dockerImage: nil, defaultArgs: "-s", isCyberSec: true),
    LabTool(
      id: "apparmor", name: "AppArmor", category: "Linux Hardening",
      summary: "Mandatory access control profile status", binary: "sudo -n aa-status",
      aptPkg: "apparmor-utils", dockerImage: nil, defaultArgs: "", isCyberSec: true),
    LabTool(
      id: "ufw", name: "UFW", category: "Linux Hardening",
      summary: "Uncomplicated Firewall status & rules", binary: "sudo -n ufw", aptPkg: "ufw",
      dockerImage: nil, defaultArgs: "status verbose", isCyberSec: true),
    LabTool(
      id: "nftables", name: "nftables", category: "Linux Hardening",
      summary: "Kernel packet filtering ruleset", binary: "sudo -n nft", aptPkg: "nftables",
      dockerImage: nil, defaultArgs: "list ruleset", isCyberSec: true),
    LabTool(
      id: "fail2ban", name: "Fail2ban", category: "Linux Hardening",
      summary: "Brute-force intrusion prevention status", binary: "sudo -n fail2ban-client",
      aptPkg: "fail2ban", dockerImage: nil, defaultArgs: "status", isCyberSec: true),

    // Forensics & Binary (9)
    LabTool(
      id: "binwalk", name: "Binwalk", category: "Forensics & Binary",
      summary: "Firmware & embedded file extractor", binary: "binwalk", aptPkg: "binwalk",
      dockerImage: "cincan/binwalk", defaultArgs: "--help", isCyberSec: true),
    LabTool(
      id: "strings", name: "strings", category: "Forensics & Binary",
      summary: "Extract printable text from binaries", binary: "strings", aptPkg: "binutils",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "exiftool", name: "ExifTool", category: "Forensics & Binary",
      summary: "Inspect media & document metadata", binary: "exiftool",
      aptPkg: "libimage-exiftool-perl", dockerImage: "cincan/exiftool", defaultArgs: "-ver",
      isCyberSec: true),
    LabTool(
      id: "radare2", name: "Radare2", category: "Forensics & Binary",
      summary: "Reverse engineering & binary framework", binary: "r2", aptPkg: "radare2",
      dockerImage: "radare/radare2", defaultArgs: "-v", isCyberSec: true),
    LabTool(
      id: "gdb", name: "GDB", category: "Forensics & Binary",
      summary: "GNU debugger for Linux binaries", binary: "gdb", aptPkg: "gdb",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "strace", name: "strace", category: "Forensics & Binary",
      summary: "Trace Linux system calls & signals", binary: "strace", aptPkg: "strace",
      dockerImage: nil, defaultArgs: "-V", isCyberSec: true),
    LabTool(
      id: "ltrace", name: "ltrace", category: "Forensics & Binary",
      summary: "Trace dynamic library calls", binary: "ltrace", aptPkg: "ltrace",
      dockerImage: nil, defaultArgs: "-V", isCyberSec: true),
    LabTool(
      id: "foremost", name: "Foremost", category: "Forensics & Binary",
      summary: "File carving & recovery forensics", binary: "foremost", aptPkg: "foremost",
      dockerImage: nil, defaultArgs: "-V", isCyberSec: true),
    LabTool(
      id: "yara", name: "YARA", category: "Forensics & Binary",
      summary: "Malware rule pattern matching engine", binary: "yara", aptPkg: "yara",
      dockerImage: "blacktop/yara", defaultArgs: "--version", isCyberSec: true),

    // Crypto & Auth (7)
    LabTool(
      id: "openssl", name: "OpenSSL", category: "Crypto & Auth",
      summary: "TLS, certs, hashes & key utilities", binary: "openssl", aptPkg: "openssl",
      dockerImage: "alpine/openssl", defaultArgs: "version", isCyberSec: true),
    LabTool(
      id: "gpg", name: "GnuPG", category: "Crypto & Auth",
      summary: "PGP encryption & artifact signing", binary: "gpg", aptPkg: "gnupg",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "john", name: "John the Ripper", category: "Crypto & Auth",
      summary: "Offline password strength auditor", binary: "john", aptPkg: "john",
      dockerImage: "secsi/john", defaultArgs: "--list=formats", isCyberSec: true),
    LabTool(
      id: "hashcat", name: "Hashcat", category: "Crypto & Auth",
      summary: "Hash audit & recovery benchmark", binary: "hashcat", aptPkg: "hashcat",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "age", name: "age", category: "Crypto & Auth",
      summary: "Simple modern file encryption tool", binary: "age", aptPkg: "age",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "ssh-audit", name: "ssh-audit", category: "Crypto & Auth",
      summary: "SSH cipher, KEX & policy auditor", binary: "ssh-audit", aptPkg: "ssh-audit",
      dockerImage: "positronsecurity/ssh-audit", defaultArgs: "--version", isCyberSec: true),
    LabTool(
      id: "certbot", name: "Certbot", category: "Crypto & Auth",
      summary: "Automated ACME / TLS certificates", binary: "certbot", aptPkg: "certbot",
      dockerImage: "certbot/certbot", defaultArgs: "--version", isCyberSec: true),
  ]

  // MARK: - 40 DevOps Tools (5 categories)
  static let devops: [LabTool] = [
    // Containers (8)
    LabTool(
      id: "docker", name: "Docker", category: "Containers",
      summary: "Container runtime info & status", binary: "docker", aptPkg: "docker.io",
      dockerImage: nil, defaultArgs: "info --format '{{.ServerVersion}} · {{.ContainersRunning}} running'",
      isCyberSec: false),
    LabTool(
      id: "docker-compose", name: "Compose", category: "Containers",
      summary: "Multi-container stack orchestrator", binary: "docker compose",
      aptPkg: "docker-compose-plugin", dockerImage: nil, defaultArgs: "version", isCyberSec: false),
    LabTool(
      id: "podman", name: "Podman", category: "Containers",
      summary: "Daemonless rootless container engine", binary: "podman", aptPkg: "podman",
      dockerImage: nil, defaultArgs: "version", isCyberSec: false),
    LabTool(
      id: "buildah", name: "Buildah", category: "Containers",
      summary: "OCI container image builder", binary: "buildah", aptPkg: "buildah",
      dockerImage: "quay.io/buildah/stable", defaultArgs: "buildah version", isCyberSec: false),
    LabTool(
      id: "skopeo", name: "Skopeo", category: "Containers",
      summary: "Inspect & copy remote container images", binary: "skopeo", aptPkg: "skopeo",
      dockerImage: "quay.io/skopeo/stable", defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "dive", name: "Dive", category: "Containers",
      summary: "Explore container image layer sizes", binary: "dive", aptPkg: "dive",
      dockerImage: "wagoodman/dive", defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "ctop", name: "ctop", category: "Containers",
      summary: "Top-like container metrics monitor", binary: "ctop", aptPkg: "ctop",
      dockerImage: "quay.io/vektorlab/ctop", defaultArgs: "-v", isCyberSec: false),
    LabTool(
      id: "lazydocker", name: "LazyDocker", category: "Containers",
      summary: "Terminal UI for Docker & Compose", binary: "lazydocker", aptPkg: "lazydocker",
      dockerImage: "lazyteam/lazydocker", defaultArgs: "--version", isCyberSec: false),

    // Kubernetes (8)
    LabTool(
      id: "kubectl", name: "kubectl", category: "Kubernetes",
      summary: "Kubernetes cluster control CLI", binary: "kubectl", aptPkg: "kubectl",
      dockerImage: "bitnami/kubectl", defaultArgs: "version --client", isCyberSec: false),
    LabTool(
      id: "helm", name: "Helm", category: "Kubernetes",
      summary: "Kubernetes chart package manager", binary: "helm", aptPkg: "helm",
      dockerImage: "alpine/helm", defaultArgs: "version", isCyberSec: false),
    LabTool(
      id: "k9s", name: "k9s", category: "Kubernetes",
      summary: "Interactive Kubernetes cluster TUI", binary: "k9s", aptPkg: "k9s",
      dockerImage: "derailed/k9s", defaultArgs: "version", isCyberSec: false),
    LabTool(
      id: "kustomize", name: "Kustomize", category: "Kubernetes",
      summary: "Template-free K8s YAML overlays", binary: "kustomize", aptPkg: "kustomize",
      dockerImage: "registry.k8s.io/kustomize/kustomize", defaultArgs: "version", isCyberSec: false),
    LabTool(
      id: "stern", name: "Stern", category: "Kubernetes",
      summary: "Multi-pod Kubernetes log tailing", binary: "stern", aptPkg: "stern",
      dockerImage: "ghcr.io/stern/stern", defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "kubectx", name: "kubectx", category: "Kubernetes",
      summary: "Fast K8s context & namespace switcher", binary: "kubectx", aptPkg: "kubectx",
      dockerImage: nil, defaultArgs: "-h", isCyberSec: false),
    LabTool(
      id: "argocd", name: "Argo CD", category: "Kubernetes",
      summary: "GitOps continuous delivery CLI", binary: "argocd", aptPkg: "argocd",
      dockerImage: "quay.io/argoproj/argocd", defaultArgs: "argocd version --client",
      isCyberSec: false),
    LabTool(
      id: "flux", name: "Flux", category: "Kubernetes",
      summary: "CNCF GitOps controller CLI", binary: "flux", aptPkg: "flux",
      dockerImage: "ghcr.io/fluxcd/flux-cli", defaultArgs: "--version", isCyberSec: false),

    // IaC & Automation (8)
    LabTool(
      id: "terraform", name: "Terraform", category: "IaC & Automation",
      summary: "Infrastructure as Code provisioning", binary: "terraform", aptPkg: "terraform",
      dockerImage: "hashicorp/terraform", defaultArgs: "version", isCyberSec: false),
    LabTool(
      id: "opentofu", name: "OpenTofu", category: "IaC & Automation",
      summary: "Open-source Terraform-compatible IaC", binary: "tofu", aptPkg: "opentofu",
      dockerImage: "ghcr.io/opentofu/opentofu", defaultArgs: "version", isCyberSec: false),
    LabTool(
      id: "ansible", name: "Ansible", category: "IaC & Automation",
      summary: "Agentless Linux config automation", binary: "ansible", aptPkg: "ansible",
      dockerImage: "cytopia/ansible", defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "packer", name: "Packer", category: "IaC & Automation",
      summary: "Automated VM & cloud image builder", binary: "packer", aptPkg: "packer",
      dockerImage: "hashicorp/packer", defaultArgs: "version", isCyberSec: false),
    LabTool(
      id: "pulumi", name: "Pulumi", category: "IaC & Automation",
      summary: "Multi-language cloud IaC engine", binary: "pulumi", aptPkg: "pulumi",
      dockerImage: "pulumi/pulumi", defaultArgs: "version", isCyberSec: false),
    LabTool(
      id: "vagrant", name: "Vagrant", category: "IaC & Automation",
      summary: "Dev environment workflow automation", binary: "vagrant", aptPkg: "vagrant",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "make", name: "GNU Make", category: "IaC & Automation",
      summary: "Classic build & task runner", binary: "make", aptPkg: "make",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "just", name: "just", category: "IaC & Automation",
      summary: "Modern Rust command runner", binary: "just", aptPkg: "just",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false),

    // CI/CD & Data (8)
    LabTool(
      id: "gh", name: "GitHub CLI", category: "CI/CD & Data",
      summary: "PRs, Actions & repo CLI workflows", binary: "gh", aptPkg: "gh",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "act", name: "act", category: "CI/CD & Data",
      summary: "Run GitHub Actions locally in Docker", binary: "act", aptPkg: "act",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "shellcheck", name: "ShellCheck", category: "CI/CD & Data",
      summary: "Static analysis for shell scripts", binary: "shellcheck", aptPkg: "shellcheck",
      dockerImage: "koalaman/shellcheck", defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "yamllint", name: "yamllint", category: "CI/CD & Data",
      summary: "YAML syntax & style linter", binary: "yamllint", aptPkg: "yamllint",
      dockerImage: "pipelinecomponents/yamllint", defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "jq", name: "jq", category: "CI/CD & Data",
      summary: "Slice & transform JSON streams", binary: "jq", aptPkg: "jq",
      dockerImage: "ghcr.io/jqlang/jq", defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "yq", name: "yq", category: "CI/CD & Data",
      summary: "Query & edit YAML/JSON/TOML files", binary: "yq", aptPkg: "yq",
      dockerImage: "mikefarah/yq", defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "pre-commit", name: "pre-commit", category: "CI/CD & Data",
      summary: "Multi-language Git hook manager", binary: "pre-commit", aptPkg: "pre-commit",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "git", name: "Git", category: "CI/CD & Data",
      summary: "Distributed version control system", binary: "git", aptPkg: "git",
      dockerImage: "alpine/git", defaultArgs: "--version", isCyberSec: false),

    // Observability & Perf (8)
    LabTool(
      id: "htop", name: "htop", category: "Observability & Perf",
      summary: "Interactive process & CPU viewer", binary: "htop", aptPkg: "htop",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "btop", name: "btop", category: "Observability & Perf",
      summary: "Rich system resource monitor", binary: "btop", aptPkg: "btop",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "iotop", name: "iotop", category: "Observability & Perf",
      summary: "Monitor per-process disk I/O", binary: "sudo -n iotop", aptPkg: "iotop",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "iftop", name: "iftop", category: "Observability & Perf",
      summary: "Display live interface bandwidth", binary: "sudo -n iftop", aptPkg: "iftop",
      dockerImage: nil, defaultArgs: "-h", isCyberSec: false),
    LabTool(
      id: "ncdu", name: "ncdu", category: "Observability & Perf",
      summary: "Fast disk usage analyzer", binary: "ncdu", aptPkg: "ncdu",
      dockerImage: nil, defaultArgs: "-v", isCyberSec: false),
    LabTool(
      id: "wrk", name: "wrk", category: "Observability & Perf",
      summary: "Modern HTTP load benchmarking tool", binary: "wrk", aptPkg: "wrk",
      dockerImage: "williamyeh/wrk", defaultArgs: "--version", isCyberSec: false),
    LabTool(
      id: "hey", name: "hey", category: "Observability & Perf",
      summary: "HTTP load generator & latency report", binary: "hey", aptPkg: "hey",
      dockerImage: "williamyeh/hey", defaultArgs: "-h", isCyberSec: false),
    LabTool(
      id: "promtool", name: "promtool", category: "Observability & Perf",
      summary: "Validate Prometheus configs & rules", binary: "promtool",
      aptPkg: "prometheus", dockerImage: "prom/prometheus", defaultArgs: "--version",
      isCyberSec: false),
  ]
}

struct LabToolsView: View {
  @ObservedObject var store: Workspace
  let mode: LabMode

  @ViewState private var targetVM = hostDockerTarget
  @ViewState private var runtime: ToolRuntime = .docker
  @ViewState private var category = "All"
  @ViewState private var search = ""
  @ViewState private var selectedTool: LabTool?
  @ViewState private var argsText = ""
  @ViewState private var output = ""
  @ViewState private var lastLabel = ""
  @ViewState private var running = false
  @ViewState private var failed = false
  @ViewState private var activeProcess: Process?

  private var isHostDocker: Bool { targetVM == hostDockerTarget }
  private var hostDockerAvailable: Bool { HostDocker.binaryPath() != nil }
  private var allTools: [LabTool] { LabTool.catalog(for: mode) }
  private var categories: [String] {
    var seen = Set<String>()
    return allTools.compactMap { seen.insert($0.category).inserted ? $0.category : nil }
  }
  private var filteredTools: [LabTool] {
    let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
    return allTools.filter { tool in
      let catOK = category == "All" || tool.category == category
      let qOK =
        q.isEmpty || tool.name.localizedCaseInsensitiveContains(q)
        || tool.summary.localizedCaseInsensitiveContains(q)
        || tool.category.localizedCaseInsensitiveContains(q)
      return catOK && qOK
    }
  }
  private var runningMachines: [Machine] { store.machines.filter(\.running) }
  private var activeTool: LabTool { selectedTool ?? allTools[0] }
  private var effectiveRuntime: ToolRuntime {
    if isHostDocker { return .docker }
    return (runtime == .docker && activeTool.dockerImage != nil) ? .docker : .native
  }
  private var resolvedCommand: String {
    activeTool.command(runtime: effectiveRuntime, args: argsText, isHostDocker: isHostDocker)
  }

  private var quickChecks: [(label: String, icon: String, cmd: String)] {
    if isHostDocker {
      return [
        ("Docker Info", "shippingbox.fill", "docker version --format 'Client {{.Client.Version}} · Server {{.Server.Version}}'"),
        ("Containers", "square.stack.3d.up", "docker ps --format 'table {{.Names}}\\t{{.Image}}\\t{{.Status}}'"),
        ("Images", "internaldrive", "docker images --format 'table {{.Repository}}:{{.Tag}}\\t{{.Size}}' | head -n 15"),
        ("Netshoot", "network", "docker run --rm alpine:3.21 uname -a"),
      ]
    }
    if mode == .cybersec {
      return [
        ("Sockets", "dot.radiowaves.left.and.right", "ss -tulpn 2>/dev/null || netstat -tulpn 2>/dev/null"),
        ("Firewall", "flame.fill", "sudo -n ufw status 2>/dev/null || sudo -n nft list ruleset 2>/dev/null | head -n 25 || echo 'No firewall output'"),
        ("SSH Config", "key.fill", "grep -E '^(PermitRootLogin|PasswordAuthentication|PubkeyAuthentication|Port)' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null || echo 'Default sshd_config'"),
        ("SUID", "exclamationmark.shield.fill", "find /usr/bin /usr/sbin /bin -perm /6000 -type f 2>/dev/null | sort | head -n 25"),
      ]
    }
    return [
      ("System", "cpu", "uname -a && free -h"),
      ("Ports", "network", "ss -tulpn 2>/dev/null || netstat -tulpn 2>/dev/null"),
      ("Services", "gearshape.2", "systemctl list-units --type=service --state=running --no-pager 2>/dev/null | head -n 20 || rc-status 2>/dev/null"),
      ("Containers", "shippingbox", "docker ps 2>/dev/null || podman ps 2>/dev/null || kubectl get nodes 2>/dev/null || echo 'No container runtime running'"),
    ]
  }

  private func stopActive() {
    if let proc = activeProcess, proc.isRunning {
      proc.terminate()
    }
    activeProcess = nil
    running = false
    failed = true
    output += (output.isEmpty ? "" : "\n") + "Stopped by user."
  }

  private func runShell(label: String, command: String) {
    guard !running else { return }
    running = true
    failed = false
    lastLabel = label
    output = ""
    Task {
      defer {
        activeProcess = nil
        running = false
      }
      if isHostDocker {
        let res = await HostDocker.run(command: command) { proc in
          Task { @MainActor in self.activeProcess = proc }
        }
        failed = !res.ok
        output = res.output
      } else {
        do {
          let out = try await Engine.run(["run", targetVM, "--", "sh", "-c", command])
          output = out.trimmingCharacters(in: .newlines)
          if output.isEmpty { output = "(No output)" }
        } catch {
          failed = true
          output = error.localizedDescription
        }
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      // Target Picker (Host Docker default — NO VM required!) + Runtime Switcher + Tool Count
      HStack(spacing: 10) {
        Picker("Target", selection: $targetVM) {
          Text(hostDockerAvailable ? "Host Docker (No VM)" : "Host Docker (Not found)")
            .tag(hostDockerTarget)
          if !runningMachines.isEmpty {
            Divider()
            ForEach(runningMachines) { m in Text("VM: \(m.id) · \(m.distro.name)").tag(m.id) }
          }
        }
        .labelsHidden()
        .frame(width: 225)
        .glass(9, 0.04)

        if !isHostDocker {
          HStack(spacing: 2) {
            ForEach(ToolRuntime.allCases) { r in
              let active = runtime == r
              Button {
                runtime = r
              } label: {
                Text(r == .docker ? "Docker" : "Native")
                  .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                  .foregroundStyle(active ? Color.neon : Color.muted)
                  .padding(.horizontal, 10)
                  .frame(height: 26)
                  .background(
                    active ? Color.neon.opacity(0.15) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
              }
            }
          }
          .padding(3)
          .glass(9, 0.04)
        } else {
          HStack(spacing: 5) {
            Circle()
              .fill(hostDockerAvailable ? Color.neon : Color.orange)
              .frame(width: 6.5, height: 6.5)
            Text(hostDockerAvailable ? "Runs via Docker · No VM needed" : "Docker CLI not found")
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(hostDockerAvailable ? Color.muted : Color.orange)
          }
        }

        Spacer()

        Text("\(filteredTools.count) / \(allTools.count) tools")
          .font(.system(size: 11, weight: .semibold, design: .monospaced))
          .foregroundStyle(Color.neon)
          .padding(.horizontal, 9).padding(.vertical, 4)
          .background(Color.neon.opacity(0.12), in: Capsule())
      }

      // Quick 1-click checks
      HStack(spacing: 8) {
        ForEach(quickChecks, id: \.label) { item in
          Button {
            runShell(label: item.label, command: item.cmd)
          } label: {
            HStack(spacing: 6) {
              Image(systemName: item.icon).font(.system(size: 11.5)).foregroundStyle(Color.neon)
              Text(item.label).font(.system(size: 11.5, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .glass(8, 0.035)
          }
          .disabled(running)
        }
      }

      // Category pills + Search
      HStack(spacing: 8) {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 5) {
            ForEach(["All"] + categories, id: \.self) { cat in
              let active = category == cat
              Button {
                category = cat
              } label: {
                Text(cat)
                  .font(.system(size: 11, weight: active ? .semibold : .medium))
                  .foregroundStyle(active ? Color.neon : Color.muted)
                  .padding(.horizontal, 9).frame(height: 26)
                  .background(
                    active ? Color.neon.opacity(0.15) : Color.white.opacity(0.035),
                    in: Capsule())
              }
            }
          }
        }
        HStack(spacing: 5) {
          Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Color.muted)
          TextField("Search tools…", text: $search)
            .textFieldStyle(.plain)
            .font(.system(size: 12))
          if !search.isEmpty {
            Button {
              search = ""
            } label: {
              Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(Color.muted)
            }
          }
        }
        .padding(.horizontal, 9)
        .frame(width: 165, height: 30)
        .glass(9, 0.045)
      }

      // Tool Catalog Grid
      ScrollView {
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8
        ) {
          ForEach(filteredTools) { tool in
            let isSel = activeTool.id == tool.id
            Button {
              selectedTool = tool
              argsText = tool.defaultArgs
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                  Text(tool.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                  Spacer(minLength: 0)
                  Text(tool.dockerImage != nil ? "DOCKER" : "ALPINE")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(isSel ? Color.neon : Color.muted)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(
                      (isSel ? Color.neon : Color.white).opacity(0.10), in: Capsule())
                }
                Text(tool.summary)
                  .font(.caption2)
                  .foregroundStyle(Color.muted)
                  .lineLimit(1)
              }
              .padding(.horizontal, 10)
              .padding(.vertical, 8)
              .frame(maxWidth: .infinity, alignment: .leading)
              .modifier(Highlight(active: isSel))
            }
          }
        }
        .padding(1)
      }
      .frame(height: 196)

      // Runner Panel
      VStack(alignment: .leading, spacing: 9) {
        HStack(spacing: 8) {
          Text(activeTool.name).font(.system(size: 13.5, weight: .bold))
          Text(activeTool.category)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(Color.muted)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Color.white.opacity(0.06), in: Capsule())
          if !isHostDocker && runtime == .docker && activeTool.dockerImage == nil {
            Text("Runs natively on VM")
              .font(.system(size: 10, design: .monospaced))
              .foregroundStyle(Color.orange)
          }
          Spacer()
          if !isHostDocker && effectiveRuntime == .native {
            Button("Install") {
              runShell(label: "Install \(activeTool.name)", command: activeTool.installCommand())
            }
            .buttonStyle(QuietButton())
            .disabled(running)
          }
          if running && isHostDocker {
            Button {
              stopActive()
            } label: {
              Label("Stop", systemImage: "stop.fill").foregroundStyle(Color.red)
            }
            .buttonStyle(QuietButton())
          }
          Button {
            runShell(label: activeTool.name, command: resolvedCommand)
          } label: {
            if running {
              ProgressView().controlSize(.small)
            } else {
              Label("Run in Docker", systemImage: "play.fill")
            }
          }
          .buttonStyle(MainButton())
          .disabled(running)
        }

        TextField("Arguments", text: $argsText)
          .textFieldStyle(.plain)
          .font(.system(size: 12, design: .monospaced))
          .padding(.horizontal, 10).frame(height: 32).glass(8, 0.05)
          .onSubmit { runShell(label: activeTool.name, command: resolvedCommand) }

        Text("$ \(resolvedCommand)")
          .font(.system(size: 11, design: .monospaced))
          .foregroundStyle(Color.neon.opacity(0.9))
          .lineLimit(1)
          .truncationMode(.middle)

        // Output Console
        HStack {
          Text(lastLabel.isEmpty ? "Output" : lastLabel)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(Color.muted)
          if !lastLabel.isEmpty && !running {
            Text(failed ? "ERROR" : "OK")
              .font(.system(size: 9, weight: .bold, design: .monospaced))
              .foregroundStyle(failed ? Color.red : Color.neon)
              .padding(.horizontal, 6).padding(.vertical, 2)
              .background((failed ? Color.red : Color.neon).opacity(0.14), in: Capsule())
          }
          Spacer()
          if !output.isEmpty {
            Button("Copy Output") {
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(output, forType: .string)
            }
            .font(.caption.weight(.medium)).foregroundStyle(Color.neon)
            Button("Clear") {
              output = ""
              lastLabel = ""
            }
            .font(.caption).foregroundStyle(Color.muted)
          }
        }
        ScrollView {
          Text(
            output.isEmpty
              ? "Click Run in Docker to execute \(activeTool.name) in an isolated container\(isHostDocker ? " (no VM needed)" : " on \(targetVM)")."
              : output
          )
          .font(.system(size: 11, design: .monospaced))
          .foregroundStyle(failed ? Color.red : .white.opacity(0.9))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 120)
      }
      .padding(13)
      .glass(12, 0.04)
    }
    .onAppear {
      if targetVM.isEmpty { targetVM = hostDockerTarget }
      if selectedTool == nil || selectedTool?.isCyberSec != (mode == .cybersec) {
        selectedTool = allTools.first
        argsText = allTools.first?.defaultArgs ?? ""
        category = "All"
        search = ""
        output = ""
        lastLabel = ""
      }
    }
    .onChange(of: mode) { _, _ in
      selectedTool = allTools.first
      argsText = allTools.first?.defaultArgs ?? ""
      category = "All"
      search = ""
      output = ""
      lastLabel = ""
    }
  }
}
