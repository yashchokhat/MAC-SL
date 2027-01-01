import AppKit
import SwiftUI

struct ToolLogo: View {
  let tool: LabTool
  var size: CGFloat = 34

  private var accent: Color { Color(hex: tool.accentHex) }

  @ViewBuilder private var brandMark: some View {
    switch tool.id {
    case "nmap", "masscan", "rustscan", "naabu", "zmap":
      // Radar eye motif
      ZStack {
        Path { p in
          p.move(to: CGPoint(x: size * 0.16, y: size * 0.5))
          p.addQuadCurve(
            to: CGPoint(x: size * 0.84, y: size * 0.5),
            control: CGPoint(x: size * 0.5, y: size * 0.18))
          p.addQuadCurve(
            to: CGPoint(x: size * 0.16, y: size * 0.5),
            control: CGPoint(x: size * 0.5, y: size * 0.82))
        }
        .stroke(accent, style: StrokeStyle(lineWidth: size * 0.068, lineJoin: .round))
        Circle().fill(accent).frame(width: size * 0.22, height: size * 0.22)
        Circle().fill(.white.opacity(0.85)).frame(width: size * 0.08, height: size * 0.08)
          .offset(x: -size * 0.03, y: -size * 0.03)
      }
    case "tshark", "tcpdump", "zeek", "suricata":
      // Shark fin wave
      Path { p in
        p.move(to: CGPoint(x: size * 0.18, y: size * 0.72))
        p.addQuadCurve(
          to: CGPoint(x: size * 0.62, y: size * 0.22),
          control: CGPoint(x: size * 0.30, y: size * 0.30))
        p.addQuadCurve(
          to: CGPoint(x: size * 0.56, y: size * 0.66),
          control: CGPoint(x: size * 0.52, y: size * 0.44))
        p.addLine(to: CGPoint(x: size * 0.82, y: size * 0.66))
      }
      .stroke(accent, style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round, lineJoin: .round))
    case "docker", "docker-compose", "buildkit", "lazydocker", "dive", "ctop", "podman":
      // Stacked container cubes
      VStack(spacing: size * 0.05) {
        HStack(spacing: size * 0.05) {
          RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: size * 0.18, height: size * 0.15)
          RoundedRectangle(cornerRadius: 2).fill(accent.opacity(0.75)).frame(width: size * 0.18, height: size * 0.15)
        }
        HStack(spacing: size * 0.04) {
          RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: size * 0.16, height: size * 0.15)
          RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: size * 0.16, height: size * 0.15)
          RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: size * 0.16, height: size * 0.15)
        }
        RoundedRectangle(cornerRadius: size * 0.08).fill(accent.opacity(0.92))
          .frame(width: size * 0.62, height: size * 0.14)
      }
    case "kubectl", "helm", "k9s", "kubectx", "kube-bench", "kube-linter", "kubescape", "kube-hunter", "minikube", "kind", "k3d":
      // 7-spoke Kubernetes wheel
      ZStack {
        Circle().stroke(accent, lineWidth: size * 0.065).frame(width: size * 0.48, height: size * 0.48)
        ForEach(0..<7, id: \.self) { i in
          Capsule().fill(accent)
            .frame(width: size * 0.06, height: size * 0.64)
            .rotationEffect(.degrees(Double(i) * (360.0 / 7.0)))
        }
        Circle().fill(Color(hex: 0x0D1420)).frame(width: size * 0.20, height: size * 0.20)
        Circle().stroke(accent, lineWidth: size * 0.05).frame(width: size * 0.20, height: size * 0.20)
      }
    case "terraform", "tofu", "terragrunt", "terrascan", "tfsec", "packer":
      // HashiCorp / IaC diamond blocks
      Path { p in
        p.move(to: CGPoint(x: size * 0.26, y: size * 0.22))
        p.addLine(to: CGPoint(x: size * 0.48, y: size * 0.34))
        p.addLine(to: CGPoint(x: size * 0.48, y: size * 0.56))
        p.addLine(to: CGPoint(x: size * 0.26, y: size * 0.44))
        p.closeSubpath()
        p.move(to: CGPoint(x: size * 0.52, y: size * 0.36))
        p.addLine(to: CGPoint(x: size * 0.74, y: size * 0.24))
        p.addLine(to: CGPoint(x: size * 0.74, y: size * 0.46))
        p.addLine(to: CGPoint(x: size * 0.52, y: size * 0.58))
        p.closeSubpath()
        p.move(to: CGPoint(x: size * 0.52, y: size * 0.61))
        p.addLine(to: CGPoint(x: size * 0.74, y: size * 0.49))
        p.addLine(to: CGPoint(x: size * 0.74, y: size * 0.71))
        p.addLine(to: CGPoint(x: size * 0.52, y: size * 0.83))
        p.closeSubpath()
      }
      .fill(accent)
    case "vault", "boundary", "consul", "nomad":
      // Vault V-triangle
      ZStack {
        Path { p in
          p.move(to: CGPoint(x: size * 0.20, y: size * 0.24))
          p.addLine(to: CGPoint(x: size * 0.80, y: size * 0.24))
          p.addLine(to: CGPoint(x: size * 0.50, y: size * 0.80))
          p.closeSubpath()
        }
        .fill(accent)
        Circle().fill(Color(hex: 0x0D1420)).frame(width: size * 0.14, height: size * 0.14)
          .offset(y: -size * 0.06)
      }
    case "metasploit", "owasp-zap", "dependency-check", "trivy", "grype", "falco", "nuclei", "semgrep":
      // Crisp security shield monogram
      ZStack {
        Image(systemName: "shield.fill")
          .font(.system(size: size * 0.62, weight: .semibold))
          .foregroundStyle(accent.opacity(0.92))
        Text(String(tool.name.prefix(1)).uppercased())
          .font(.system(size: size * 0.28, weight: .black, design: .rounded))
          .foregroundStyle(Color(hex: 0x0A0F18))
          .offset(y: -size * 0.015)
      }
    case "ansible":
      // Circle-A
      ZStack {
        Circle().stroke(accent, lineWidth: size * 0.07).frame(width: size * 0.60, height: size * 0.60)
        Text("A")
          .font(.system(size: size * 0.36, weight: .black, design: .rounded))
          .foregroundStyle(accent)
      }
    case "promtool", "prometheus", "alertmanager", "loki", "grafana":
      Image(systemName: tool.id.contains("prom") || tool.id == "alertmanager" ? "flame.fill" : "chart.xyaxis.line")
        .font(.system(size: size * 0.46, weight: .bold))
        .foregroundStyle(accent)
    case "nginx":
      // Official NGINX emerald hexagon N
      ZStack {
        Image(systemName: "hexagon.fill")
          .font(.system(size: size * 0.68))
          .foregroundStyle(Color(hex: 0x009639))
        Text("N")
          .font(.system(size: size * 0.34, weight: .black, design: .rounded))
          .foregroundStyle(.white)
      }
    case "git", "lazygit":
      // Official Git orange diamond branch
      ZStack {
        RoundedRectangle(cornerRadius: size * 0.14)
          .fill(Color(hex: 0xF05032))
          .frame(width: size * 0.48, height: size * 0.48)
          .rotationEffect(.degrees(45))
        Circle().fill(.white).frame(width: size * 0.11, height: size * 0.11).offset(x: 0, y: -size * 0.10)
        Circle().fill(.white).frame(width: size * 0.11, height: size * 0.11).offset(x: 0, y: size * 0.12)
        Circle().fill(.white).frame(width: size * 0.10, height: size * 0.10).offset(x: size * 0.11, y: 0)
      }
    case "envoy":
      ZStack {
        Image(systemName: "hexagon.fill")
          .font(.system(size: size * 0.66))
          .foregroundStyle(Color(hex: 0xAC6199))
        Text("E")
          .font(.system(size: size * 0.32, weight: .black, design: .rounded))
          .foregroundStyle(.white)
      }
    case "caddy":
      Image(systemName: "lock.shield.fill")
        .font(.system(size: size * 0.56))
        .foregroundStyle(Color(hex: 0x1F88C0))
    case "wireguard":
      Image(systemName: "shield.lefthalf.filled")
        .font(.system(size: size * 0.56))
        .foregroundStyle(Color(hex: 0x88171A))
    case "burp", "burpsuite":
      Text("B")
        .font(.system(size: size * 0.52, weight: .black, design: .rounded))
        .foregroundStyle(Color(hex: 0xFF6633))
    case "gh", "gh-dork":
      Image(systemName: "chevron.left.forwardslash.chevron.right")
        .font(.system(size: size * 0.44, weight: .bold))
        .foregroundStyle(.white)
    case "argocd", "argo":
      Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
        .font(.system(size: size * 0.58))
        .foregroundStyle(Color(hex: 0xEF7B4D))
    case "istioctl":
      Path { p in
        p.move(to: CGPoint(x: size * 0.50, y: size * 0.18))
        p.addLine(to: CGPoint(x: size * 0.72, y: size * 0.68))
        p.addLine(to: CGPoint(x: size * 0.50, y: size * 0.68))
        p.closeSubpath()
        p.move(to: CGPoint(x: size * 0.46, y: size * 0.28))
        p.addLine(to: CGPoint(x: size * 0.28, y: size * 0.68))
        p.addLine(to: CGPoint(x: size * 0.46, y: size * 0.68))
        p.closeSubpath()
        p.move(to: CGPoint(x: size * 0.24, y: size * 0.74))
        p.addLine(to: CGPoint(x: size * 0.76, y: size * 0.74))
        p.addLine(to: CGPoint(x: size * 0.70, y: size * 0.82))
        p.addLine(to: CGPoint(x: size * 0.30, y: size * 0.82))
        p.closeSubpath()
      }
      .fill(Color(hex: 0x466BB0))
    case "traefik":
      Image(systemName: "arrow.branch")
        .font(.system(size: size * 0.48, weight: .bold))
        .foregroundStyle(Color(hex: 0x24A1C1))
    case "hydra", "john", "hashcat":
      Image(systemName: "key.fill")
        .font(.system(size: size * 0.46, weight: .bold))
        .foregroundStyle(accent)
    case "sqlmap":
      Image(systemName: "cylinder.split.1x2.fill")
        .font(.system(size: size * 0.48))
        .foregroundStyle(accent)
    case "nikto", "gobuster", "ffuf", "feroxbuster", "dirsearch":
      Image(systemName: "globe.badge.chevron.backward")
        .font(.system(size: size * 0.46, weight: .bold))
        .foregroundStyle(accent)
    case "ghidra", "radare2", "rizin", "gdb":
      Image(systemName: "cpu.fill")
        .font(.system(size: size * 0.46))
        .foregroundStyle(accent)
    default:
      if tool.icon.hasPrefix("txt:") {
        let label = String(tool.icon.dropFirst(4))
        Text(label)
          .font(.system(size: size * (label.count >= 4 ? 0.24 : label.count == 3 ? 0.29 : 0.36), weight: .black, design: .rounded))
          .foregroundStyle(.white)
          .shadow(color: accent.opacity(0.85), radius: 3)
      } else {
        Image(systemName: tool.icon)
          .font(.system(size: size * 0.44, weight: .semibold))
          .foregroundStyle(accent)
      }
    }
  }

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        .fill(
          LinearGradient(
            colors: [accent.opacity(0.32), Color(hex: 0x0F141D), accent.opacity(0.14)],
            startPoint: .topLeading, endPoint: .bottomTrailing))
      RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        .stroke(
          LinearGradient(
            colors: [.white.opacity(0.34), accent.opacity(0.55), accent.opacity(0.25)],
            startPoint: .topLeading, endPoint: .bottomTrailing),
          lineWidth: 0.95)
      brandMark
    }
    .frame(width: size, height: size)
    .shadow(color: accent.opacity(0.18), radius: 4, y: 1)
    .accessibilityHidden(true)
  }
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
  let accentHex: Int
  let icon: String

  private static let apkFallback: [String: String] = [
    "lynis": "lynis", "chkrootkit": "chkrootkit", "rkhunter": "rkhunter",
    "auditctl": "audit", "apparmor": "apparmor-utils", "ufw": "ufw",
    "nftables": "nftables", "fail2ban": "fail2ban", "strings": "binutils",
    "gdb": "gdb", "strace": "strace", "ltrace": "ltrace",
    "foremost": "foremost", "gpg": "gnupg", "hashcat": "hashcat",
    "age": "age", "arp-scan": "arp-scan", "hping3": "hping3",
    "podman": "podman", "kubectx": "kubectx", "nerdctl": "nerdctl",
    "make": "make", "just": "just", "gh": "github-cli", "act": "act",
    "pre-commit": "py3-pre-commit", "ripgrep": "ripgrep", "fd": "fd",
    "htop": "htop", "btop": "btop", "iotop": "iotop", "ncdu": "ncdu",
    "wireguard": "wireguard-tools", "tailscale": "tailscale",
    "detect-secrets": "py3-pip", "bandit": "py3-bandit", "snyk-iac": "nodejs",
  ]

  private static func shQuote(_ s: String) -> String {
    "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  /// Builds an interactive PTY shell script that runs the tool inside MAC-SL's managed ARM64 VM.
  func interactiveScript(mslPath: String, vmName: String) -> String {
    let safeName = name.replacingOccurrences(of: "'", with: "'\\''")
    let safeCat = category.replacingOccurrences(of: "'", with: "'\\''")
    let cleanBin = binary.replacingOccurrences(of: "sudo -n ", with: "")
    let promptBin = (cleanBin.components(separatedBy: " ").last ?? id)
      .replacingOccurrences(of: "'", with: "")
      .replacingOccurrences(of: "\"", with: "")
    let safeDefault = defaultArgs
      .replacingOccurrences(of: "'", with: "'\\''")
    let guestScript: String
    if id == "docker" || id == "docker-compose" {
      guestScript = """
        printf '\\033]999;READY\\007'
        printf '\\033[2mTip: run %s %s or %s --help\\033[0m\\n\\n' '\(promptBin)' '\(safeDefault)' '\(promptBin)'
        export PS1='\(promptBin) # '
        exec sh -l
        """
    } else if let image = dockerImage {
      let safeImg = Self.shQuote(image)
      guestScript = """
        if ! docker image inspect \(safeImg) >/dev/null 2>&1; then
          printf '\\033]999;LOAD:Pulling %s image…\\007' '\(safeName)'
          printf '\\033[2mDownloading %s environment image (first launch only)…\\033[0m\\n' '\(safeName)'
          docker pull \(safeImg) || exit 1
          printf '\\n'
        fi
        printf '\\033]999;LOAD:Starting %s…\\007' '\(safeName)'
        if docker run --rm --entrypoint /bin/sh \(safeImg) -c true >/dev/null 2>&1; then
          printf '\\033]999;READY\\007'
          printf '\\033[2mTip: run %s %s or %s --help\\033[0m\\n\\n' '\(promptBin)' '\(safeDefault)' '\(promptBin)'
          exec docker run --rm -it -e TERM=xterm-256color -e PS1='\(promptBin) # ' --entrypoint /bin/sh \(safeImg)
        else
          printf '\\033]999;READY\\007'
          printf '\\033[2mInteractive mode: type args for %s (e.g. %s), "help", "clear", or "exit".\\033[0m\\n\\n' '\(promptBin)' '\(safeDefault)'
          while true; do
            printf '\\033[36m%s > \\033[0m' '\(promptBin)'
            IFS= read -r line || break
            case "$line" in
              exit|quit) break ;;
              clear) printf '\\033[2J\\033[H' ;;
              help) docker run --rm -it \(safeImg) --help; printf '\\n' ;;
              "") continue ;;
              *)
                # shellcheck disable=SC2086
                docker run --rm -it \(safeImg) $line
                printf '\\n'
                ;;
            esac
          done
        fi
        """
    } else {
      let pkg = Self.apkFallback[id] ?? aptPkg
      guestScript = """
        printf '\\033]999;LOAD:Starting %s…\\007' '\(safeName)'
        exec docker run --rm -it -e TERM=xterm-256color alpine:3.21 sh -c 'apk add --no-cache \(pkg) >/dev/null 2>&1; printf "\\033]999;READY\\007"; printf "\\033[2mTip: run \(promptBin) \(safeDefault) or \(promptBin) --help\\033[0m\\n\\n"; export PS1="\(promptBin) # "; exec sh'
        """
    }
    return """
      MSL=\(Self.shQuote(mslPath))
      VM=\(Self.shQuote(vmName))
      printf '\\033[36;1mMAC-SL\\033[0m · \\033[1m%s\\033[0m \\033[2m(%s)\\033[0m\\n\\n' '\(safeName)' '\(safeCat)'
      if [ ! -f "$HOME/.mac-sl/vz/$VM/config.json" ] && [ ! -f "$HOME/.mac-sl/vms/$VM/lima.yaml" ]; then
        printf '\\033]999;LOAD:Preparing isolated environment…\\007'
        printf '\\033[2mPreparing isolated tool environment (first-time setup)…\\033[0m\\n'
        "$MSL" create "$VM" docker 2 2 24 || exit 1
        "$MSL" start "$VM" || exit 1
      else
        ST="$("$MSL" status "$VM" 2>/dev/null | cut -f1)"
        if [ "$ST" != "Running" ] && [ "$ST" != "Ready" ]; then
          printf '\\033]999;LOAD:Starting isolated environment…\\007'
          printf '\\033[2mStarting isolated tool environment…\\033[0m\\n'
          "$MSL" start "$VM" || exit 1
        fi
      fi
      printf '\\033]999;LOAD:Connecting to tool runtime…\\007'
      READY=0
      for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        if "$MSL" run "$VM" -- sh -lc 'docker info >/dev/null 2>&1'; then
          READY=1
          break
        fi
        sleep 1
      done
      if [ "$READY" != "1" ]; then
        printf '\\033]999;READY\\007'
        printf 'Tool environment did not become ready in time. Please retry.\\n'
        exit 1
      fi
      printf '\\033]999;LOAD:Opening %s…\\007' '\(safeName)'
      exec "$MSL" tty "$VM" sh -lc \(Self.shQuote(guestScript))
      """
  }

  static func catalog(for mode: LabMode) -> [LabTool] {
    mode == .cybersec ? cybersec : devops
  }

  // MARK: - 140 CyberSec Tools (9 categories)
  static let cybersec: [LabTool] = [
    // Network & Recon (26)
    LabTool(
      id: "nmap", name: "Nmap", category: "Network & Recon",
      summary: "Port scanning & service discovery", binary: "nmap", aptPkg: "nmap",
      dockerImage: "instrumentisto/nmap", defaultArgs: "-sV 127.0.0.1", isCyberSec: true,
      accentHex: 0x4A90D9, icon: "eye.fill"),
    LabTool(
      id: "masscan", name: "Masscan", category: "Network & Recon",
      summary: "High-speed async TCP port scanner", binary: "masscan", aptPkg: "masscan",
      dockerImage: "adarnimrod/masscan", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xE74C3C, icon: "bolt.horizontal.fill"),
    LabTool(
      id: "rustscan", name: "RustScan", category: "Network & Recon",
      summary: "Fast modern port scanner in Rust", binary: "rustscan", aptPkg: "rustscan",
      dockerImage: "rustscan/rustscan:2.1.1", defaultArgs: "-a 127.0.0.1 --ulimit 5000",
      isCyberSec: true, accentHex: 0xF97316, icon: "txt:RS"),
    LabTool(
      id: "netcat", name: "Netcat", category: "Network & Recon",
      summary: "TCP/UDP socket debugging & banners", binary: "nc", aptPkg: "netcat-openbsd",
      dockerImage: "alpine/socat", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0x10B981, icon: "txt:NC"),
    LabTool(
      id: "socat", name: "Socat", category: "Network & Recon",
      summary: "Bidirectional socket relay & tunnels", binary: "socat", aptPkg: "socat",
      dockerImage: "alpine/socat", defaultArgs: "-V", isCyberSec: true,
      accentHex: 0x14B8A6, icon: "arrow.left.arrow.right"),
    LabTool(
      id: "tcpdump", name: "tcpdump", category: "Network & Recon",
      summary: "CLI packet capture & filter analyzer", binary: "tcpdump", aptPkg: "tcpdump",
      dockerImage: "nicolaka/netshoot", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x3B82F6, icon: "waveform.path.ecg"),
    LabTool(
      id: "tshark", name: "Wireshark / TShark", category: "Network & Recon",
      summary: "Terminal Wireshark protocol analyzer", binary: "tshark", aptPkg: "tshark",
      dockerImage: "linuxserver/wireshark", defaultArgs: "-v", isCyberSec: true,
      accentHex: 0x1679A7, icon: "txt:WS"),
    LabTool(
      id: "mtr", name: "MTR", category: "Network & Recon",
      summary: "Traceroute & latency diagnostics", binary: "mtr", aptPkg: "mtr-tiny",
      dockerImage: "nicolaka/netshoot", defaultArgs: "--report -c 3 127.0.0.1", isCyberSec: true,
      accentHex: 0x06B6D4, icon: "point.topleft.down.curvedto.point.bottomright.up"),
    LabTool(
      id: "dig", name: "Dig", category: "Network & Recon",
      summary: "DNS query & record verification", binary: "dig", aptPkg: "dnsutils",
      dockerImage: "nicolaka/netshoot", defaultArgs: "example.com +short", isCyberSec: true,
      accentHex: 0x0EA5E9, icon: "globe"),
    LabTool(
      id: "whois", name: "Whois", category: "Network & Recon",
      summary: "Domain & ASN ownership lookup", binary: "whois", aptPkg: "whois",
      dockerImage: "nicolaka/netshoot", defaultArgs: "example.com", isCyberSec: true,
      accentHex: 0x64748B, icon: "person.text.rectangle.fill"),
    LabTool(
      id: "arp-scan", name: "arp-scan", category: "Network & Recon",
      summary: "Local LAN host discovery via ARP", binary: "sudo -n arp-scan", aptPkg: "arp-scan",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x38BDF8, icon: "wifi.router.fill"),
    LabTool(
      id: "hping3", name: "hping3", category: "Network & Recon",
      summary: "Packet crafting & firewall testing", binary: "sudo -n hping3", aptPkg: "hping3",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xEF4444, icon: "txt:H3"),
    LabTool(
      id: "amass", name: "Amass", category: "Network & Recon",
      summary: "In-depth attack surface & DNS mapping", binary: "amass", aptPkg: "amass",
      dockerImage: "caffix/amass", defaultArgs: "enum -h", isCyberSec: true,
      accentHex: 0x8B5CF6, icon: "txt:AM"),
    LabTool(
      id: "naabu", name: "Naabu", category: "Network & Recon",
      summary: "Fast SYN/CONNECT port scanner", binary: "naabu", aptPkg: "naabu",
      dockerImage: "projectdiscovery/naabu", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x0EA5E9, icon: "txt:NB"),
    LabTool(
      id: "dnsx", name: "dnsx", category: "Network & Recon",
      summary: "Multi-purpose DNS toolkit & resolver", binary: "dnsx", aptPkg: "dnsx",
      dockerImage: "projectdiscovery/dnsx", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x06B6D4, icon: "txt:DX"),
    LabTool(
      id: "asnmap", name: "asnmap", category: "Network & Recon",
      summary: "Organization to ASN & CIDR mapper", binary: "asnmap", aptPkg: "asnmap",
      dockerImage: "projectdiscovery/asnmap", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x3B82F6, icon: "network"),
    LabTool(
      id: "mapcidr", name: "mapCIDR", category: "Network & Recon",
      summary: "Slice, aggregate & expand CIDR ranges", binary: "mapcidr", aptPkg: "mapcidr",
      dockerImage: "projectdiscovery/mapcidr", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x2563EB, icon: "square.stack.3d.up.fill"),
    LabTool(
      id: "uncover", name: "Uncover", category: "Network & Recon",
      summary: "Query internet search engines fast", binary: "uncover", aptPkg: "uncover",
      dockerImage: "projectdiscovery/uncover", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x6366F1, icon: "magnifyingglass"),
    LabTool(
      id: "tlsx", name: "tlsx", category: "Network & Recon",
      summary: "TLS grabber, SAN & cert inspector", binary: "tlsx", aptPkg: "tlsx",
      dockerImage: "projectdiscovery/tlsx", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x10B981, icon: "lock.shield.fill"),
    LabTool(
      id: "shuffledns", name: "ShuffleDNS", category: "Network & Recon",
      summary: "Wrapper for fast DNS bruteforcing", binary: "shuffledns", aptPkg: "shuffledns",
      dockerImage: "projectdiscovery/shuffledns", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x14B8A6, icon: "txt:SD"),
    LabTool(
      id: "zmap", name: "ZMap", category: "Network & Recon",
      summary: "Internet-scale single-packet scanner", binary: "zmap", aptPkg: "zmap",
      dockerImage: "secsi/zmap", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xEF4444, icon: "txt:ZM"),
    LabTool(
      id: "zeek", name: "Zeek", category: "Network & Recon",
      summary: "Network security monitor & analyzer", binary: "zeek", aptPkg: "zeek",
      dockerImage: "zeek/zeek", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x0284C7, icon: "txt:ZK"),
    LabTool(
      id: "bettercap", name: "Bettercap", category: "Network & Recon",
      summary: "Network recon & MITM framework", binary: "bettercap", aptPkg: "bettercap",
      dockerImage: "bettercap/bettercap", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0xF97316, icon: "antenna.radiowaves.left.and.right"),
    LabTool(
      id: "whatweb", name: "WhatWeb", category: "Network & Recon",
      summary: "Web stack & CMS fingerprinter", binary: "whatweb", aptPkg: "whatweb",
      dockerImage: "secsi/whatweb", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x22C55E, icon: "txt:WW"),
    LabTool(
      id: "fierce", name: "Fierce", category: "Network & Recon",
      summary: "DNS reconnaissance & zone scanner", binary: "fierce", aptPkg: "fierce",
      dockerImage: "secsi/fierce", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0xD97706, icon: "txt:FC"),
    LabTool(
      id: "dnsrecon", name: "DNSRecon", category: "Network & Recon",
      summary: "DNS enumeration & SRV discovery", binary: "dnsrecon", aptPkg: "dnsrecon",
      dockerImage: "secsi/dnsrecon", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0x0EA5E9, icon: "txt:DR"),

    // Web & API Security (26)
    LabTool(
      id: "nikto", name: "Nikto", category: "Web & API Security",
      summary: "Web server misconfiguration scanner", binary: "nikto", aptPkg: "nikto",
      dockerImage: "ghcr.io/sullo/nikto", defaultArgs: "-Version", isCyberSec: true,
      accentHex: 0xEF4444, icon: "txt:NK"),
    LabTool(
      id: "gobuster", name: "Gobuster", category: "Web & API Security",
      summary: "URI, DNS & virtual-host discovery", binary: "gobuster", aptPkg: "gobuster",
      dockerImage: "ghcr.io/oj/gobuster", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x00ADD8, icon: "txt:GB"),
    LabTool(
      id: "ffuf", name: "ffuf", category: "Web & API Security",
      summary: "Fast web fuzzer written in Go", binary: "ffuf", aptPkg: "ffuf",
      dockerImage: "secsi/ffuf", defaultArgs: "-V", isCyberSec: true,
      accentHex: 0xF59E0B, icon: "txt:FF"),
    LabTool(
      id: "feroxbuster", name: "Feroxbuster", category: "Web & API Security",
      summary: "Recursive content discovery in Rust", binary: "feroxbuster",
      aptPkg: "feroxbuster", dockerImage: "epi052/feroxbuster", defaultArgs: "--version",
      isCyberSec: true, accentHex: 0xEA580C, icon: "txt:FX"),
    LabTool(
      id: "nuclei", name: "Nuclei", category: "Web & API Security",
      summary: "Template-based vulnerability scanner", binary: "nuclei", aptPkg: "nuclei",
      dockerImage: "projectdiscovery/nuclei", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x6366F1, icon: "atom"),
    LabTool(
      id: "httpx", name: "httpx", category: "Web & API Security",
      summary: "HTTP probing & tech fingerprinting", binary: "httpx", aptPkg: "httpx-toolkit",
      dockerImage: "projectdiscovery/httpx", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x8B5CF6, icon: "bolt.shield.fill"),
    LabTool(
      id: "subfinder", name: "Subfinder", category: "Web & API Security",
      summary: "Passive subdomain discovery utility", binary: "subfinder", aptPkg: "subfinder",
      dockerImage: "projectdiscovery/subfinder", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0xA855F7, icon: "magnifyingglass.circle.fill"),
    LabTool(
      id: "katana", name: "Katana", category: "Web & API Security",
      summary: "Next-gen crawling & spidering engine", binary: "katana", aptPkg: "katana",
      dockerImage: "projectdiscovery/katana", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0xEC4899, icon: "txt:KT"),
    LabTool(
      id: "testssl", name: "testssl.sh", category: "Web & API Security",
      summary: "Deep TLS/SSL cipher & cert auditor", binary: "testssl.sh", aptPkg: "testssl.sh",
      dockerImage: "drwetter/testssl.sh", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x10B981, icon: "lock.rotation"),
    LabTool(
      id: "sslyze", name: "SSLyze", category: "Web & API Security",
      summary: "Fast SSL/TLS configuration analyzer", binary: "sslyze", aptPkg: "sslyze",
      dockerImage: "nablac0d3/sslyze", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x22C55E, icon: "checkmark.shield.fill"),
    LabTool(
      id: "owasp-zap", name: "OWASP ZAP", category: "Web & API Security",
      summary: "Web app baseline security scanner", binary: "zap-baseline.py", aptPkg: "zaproxy",
      dockerImage: "ghcr.io/zaproxy/zaproxy:stable", defaultArgs: "zap-baseline.py -h",
      isCyberSec: true, accentHex: 0x00549E, icon: "txt:ZAP"),
    LabTool(
      id: "curl-headers", name: "cURL Audit", category: "Web & API Security",
      summary: "Inspect HTTP security headers", binary: "curl", aptPkg: "curl",
      dockerImage: "curlimages/curl", defaultArgs: "-sI http://127.0.0.1:8080", isCyberSec: true,
      accentHex: 0x073551, icon: "curlybraces"),
    LabTool(
      id: "sqlmap", name: "SQLMap", category: "Web & API Security",
      summary: "Automated SQL injection testing tool", binary: "sqlmap", aptPkg: "sqlmap",
      dockerImage: "paoloo/sqlmap", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xE11D48, icon: "txt:SQL"),
    LabTool(
      id: "wpscan", name: "WPScan", category: "Web & API Security",
      summary: "WordPress security & plugin scanner", binary: "wpscan", aptPkg: "wpscan",
      dockerImage: "wpscanteam/wpscan", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x21759B, icon: "txt:WP"),
    LabTool(
      id: "dalfox", name: "Dalfox", category: "Web & API Security",
      summary: "Parameter & XSS scanner in Go", binary: "dalfox", aptPkg: "dalfox",
      dockerImage: "hahwul/dalfox", defaultArgs: "version", isCyberSec: true,
      accentHex: 0xF59E0B, icon: "txt:DF"),
    LabTool(
      id: "wfuzz", name: "Wfuzz", category: "Web & API Security",
      summary: "Web app brute-forcer & fuzzer", binary: "wfuzz", aptPkg: "wfuzz",
      dockerImage: "ghcr.io/xmendez/wfuzz", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0xEC4899, icon: "txt:WF"),
    LabTool(
      id: "dirsearch", name: "Dirsearch", category: "Web & API Security",
      summary: "Web path & file brute-forcer", binary: "dirsearch", aptPkg: "dirsearch",
      dockerImage: "secsi/dirsearch", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x10B981, icon: "doc.text.magnifyingglass"),
    LabTool(
      id: "arjun", name: "Arjun", category: "Web & API Security",
      summary: "Hidden HTTP parameter discovery", binary: "arjun", aptPkg: "arjun",
      dockerImage: "secsi/arjun", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0x6366F1, icon: "txt:AJ"),
    LabTool(
      id: "commix", name: "Commix", category: "Web & API Security",
      summary: "Command injection testing utility", binary: "commix", aptPkg: "commix",
      dockerImage: "secsi/commix", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xDC2626, icon: "txt:CX"),
    LabTool(
      id: "xsstrike", name: "XSStrike", category: "Web & API Security",
      summary: "Advanced XSS detection suite", binary: "xsstrike", aptPkg: "xsstrike",
      dockerImage: "secsi/xsstrike", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xF97316, icon: "txt:XS"),
    LabTool(
      id: "gau", name: "gau", category: "Web & API Security",
      summary: "Fetch known URLs from archives", binary: "gau", aptPkg: "gau",
      dockerImage: "sxcurity/gau", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x38BDF8, icon: "link"),
    LabTool(
      id: "waybackurls", name: "waybackurls", category: "Web & API Security",
      summary: "Pull historic URLs from Wayback", binary: "waybackurls", aptPkg: "waybackurls",
      dockerImage: "secsi/waybackurls", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0x64748B, icon: "externaldrive.badge.timemachine"),
    LabTool(
      id: "hakrawler", name: "Hakrawler", category: "Web & API Security",
      summary: "Fast web crawler for endpoints", binary: "hakrawler", aptPkg: "hakrawler",
      dockerImage: "hakluke/hakrawler", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xA855F7, icon: "txt:HK"),
    LabTool(
      id: "mitmproxy", name: "mitmproxy", category: "Web & API Security",
      summary: "Interactive TLS/HTTP intercept proxy", binary: "mitmproxy", aptPkg: "mitmproxy",
      dockerImage: "mitmproxy/mitmproxy", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xEA580C, icon: "arrow.left.arrow.right"),
    LabTool(
      id: "jwt-tool", name: "JWT Tool", category: "Web & API Security",
      summary: "Audit & forge JSON Web Tokens", binary: "jwt_tool", aptPkg: "jwt-tool",
      dockerImage: "ticarpi/jwt_tool", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xF43F5E, icon: "txt:JWT"),
    LabTool(
      id: "interactsh", name: "Interactsh", category: "Web & API Security",
      summary: "OOB DNS/HTTP callback testing", binary: "interactsh-client",
      aptPkg: "interactsh-client", dockerImage: "projectdiscovery/interactsh-client",
      defaultArgs: "-version", isCyberSec: true, accentHex: 0x14B8A6, icon: "paperplane.fill"),

    // Exploitation & Red Team (10)
    LabTool(
      id: "metasploit", name: "Metasploit", category: "Exploitation & Red Team",
      summary: "Penetration testing framework", binary: "msfconsole", aptPkg: "metasploit-framework",
      dockerImage: "metasploitframework/metasploit-framework", defaultArgs: "-v",
      isCyberSec: true, accentHex: 0x2563EB, icon: "txt:MSF"),
    LabTool(
      id: "impacket", name: "Impacket", category: "Exploitation & Red Team",
      summary: "Python network protocol toolkit", binary: "impacket-smbclient",
      aptPkg: "python3-impacket", dockerImage: "fortra/impacket", defaultArgs: "-h",
      isCyberSec: true, accentHex: 0x7C3AED, icon: "txt:IMP"),
    LabTool(
      id: "netexec", name: "NetExec", category: "Exploitation & Red Team",
      summary: "Network service assessment suite", binary: "nxc", aptPkg: "netexec",
      dockerImage: "pennyw0rth/netexec", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xEF4444, icon: "txt:NXC"),
    LabTool(
      id: "hydra", name: "Hydra", category: "Exploitation & Red Team",
      summary: "Parallel network login auditor", binary: "hydra", aptPkg: "hydra",
      dockerImage: "secsi/hydra", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xDC2626, icon: "txt:HY"),
    LabTool(
      id: "medusa", name: "Medusa", category: "Exploitation & Red Team",
      summary: "Fast modular credential tester", binary: "medusa", aptPkg: "medusa",
      dockerImage: "secsi/medusa", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xB91C1C, icon: "txt:MD"),
    LabTool(
      id: "enum4linux-ng", name: "enum4linux-ng", category: "Exploitation & Red Team",
      summary: "SMB & Windows/Samba enumerator", binary: "enum4linux-ng", aptPkg: "enum4linux-ng",
      dockerImage: "secsi/enum4linux-ng", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xF59E0B, icon: "txt:E4L"),
    LabTool(
      id: "sliver", name: "Sliver", category: "Exploitation & Red Team",
      summary: "Cross-platform adversary emulation", binary: "sliver", aptPkg: "sliver",
      dockerImage: "ghcr.io/bishopfox/sliver", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x6366F1, icon: "txt:SLV"),
    LabTool(
      id: "chisel", name: "Chisel", category: "Exploitation & Red Team",
      summary: "Fast TCP/UDP tunnel over HTTP", binary: "chisel", aptPkg: "chisel",
      dockerImage: "jpillora/chisel", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0x10B981, icon: "txt:CH"),
    LabTool(
      id: "kali-shell", name: "Kali Rolling", category: "Exploitation & Red Team",
      summary: "Interactive Kali Linux sandbox shell", binary: "bash", aptPkg: "bash",
      dockerImage: "kalilinux/kali-rolling", defaultArgs: "", isCyberSec: true,
      accentHex: 0x367BF0, icon: "apple.terminal.fill"),
    LabTool(
      id: "parrot-sec", name: "Parrot Security", category: "Exploitation & Red Team",
      summary: "Parrot OS security lab shell", binary: "bash", aptPkg: "bash",
      dockerImage: "parrotsec/security", defaultArgs: "", isCyberSec: true,
      accentHex: 0x06B6D4, icon: "shield.lefthalf.filled"),

    // OSINT & Threat Intel (8)
    LabTool(
      id: "sherlock", name: "Sherlock", category: "OSINT & Threat Intel",
      summary: "Hunt usernames across social sites", binary: "sherlock", aptPkg: "sherlock",
      dockerImage: "sherlock/sherlock", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x3B82F6, icon: "person.crop.circle.badge.questionmark"),
    LabTool(
      id: "theharvester", name: "theHarvester", category: "OSINT & Threat Intel",
      summary: "Email, subdomain & host OSINT", binary: "theHarvester", aptPkg: "theharvester",
      dockerImage: "secsi/theharvester", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0x10B981, icon: "txt:THV"),
    LabTool(
      id: "spiderfoot", name: "SpiderFoot", category: "OSINT & Threat Intel",
      summary: "Automated OSINT threat collection", binary: "sf.py", aptPkg: "spiderfoot",
      dockerImage: "secsi/spiderfoot", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xEF4444, icon: "txt:SF"),
    LabTool(
      id: "maigret", name: "Maigret", category: "OSINT & Threat Intel",
      summary: "Deep username dossier collector", binary: "maigret", aptPkg: "maigret",
      dockerImage: "soxoj/maigret", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x8B5CF6, icon: "txt:MG"),
    LabTool(
      id: "holehe", name: "Holehe", category: "OSINT & Threat Intel",
      summary: "Check email registration footprint", binary: "holehe", aptPkg: "holehe",
      dockerImage: "secsi/holehe", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0xF59E0B, icon: "txt:HH"),
    LabTool(
      id: "recon-ng", name: "Recon-ng", category: "OSINT & Threat Intel",
      summary: "Modular web reconnaissance console", binary: "recon-ng", aptPkg: "recon-ng",
      dockerImage: "secsi/recon-ng", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0x0EA5E9, icon: "txt:RN"),
    LabTool(
      id: "metagoofil", name: "Metagoofil", category: "OSINT & Threat Intel",
      summary: "Public document metadata extractor", binary: "metagoofil", aptPkg: "metagoofil",
      dockerImage: "secsi/metagoofil", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0x64748B, icon: "doc.viewfinder.fill"),
    LabTool(
      id: "shodan-cli", name: "Shodan CLI", category: "OSINT & Threat Intel",
      summary: "Query internet-facing device intel", binary: "shodan", aptPkg: "shodan",
      dockerImage: "secsi/shodan", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0xC62828, icon: "globe"),

    // Container & Cloud Sec (19)
    LabTool(
      id: "trivy", name: "Trivy", category: "Container & Cloud Sec",
      summary: "Container, FS & IaC CVE scanner", binary: "trivy", aptPkg: "trivy",
      dockerImage: "aquasec/trivy", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x27A9FF, icon: "txt:TV"),
    LabTool(
      id: "grype", name: "Grype", category: "Container & Cloud Sec",
      summary: "Image & SBOM vulnerability scanner", binary: "grype", aptPkg: "grype",
      dockerImage: "anchore/grype", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x00B4D8, icon: "txt:GR"),
    LabTool(
      id: "syft", name: "Syft", category: "Container & Cloud Sec",
      summary: "Generate SPDX / CycloneDX SBOMs", binary: "syft", aptPkg: "syft",
      dockerImage: "anchore/syft", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x0096C7, icon: "doc.badge.gearshape.fill"),
    LabTool(
      id: "hadolint", name: "Hadolint", category: "Container & Cloud Sec",
      summary: "Dockerfile best-practice linter", binary: "hadolint", aptPkg: "hadolint",
      dockerImage: "hadolint/hadolint", defaultArgs: "hadolint --version", isCyberSec: true,
      accentHex: 0x38BDF8, icon: "txt:HL"),
    LabTool(
      id: "dockle", name: "Dockle", category: "Container & Cloud Sec",
      summary: "CIS container image security linter", binary: "dockle", aptPkg: "dockle",
      dockerImage: "goodwithtech/dockle", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x0284C7, icon: "checklist.checked"),
    LabTool(
      id: "kube-bench", name: "kube-bench", category: "Container & Cloud Sec",
      summary: "CIS Kubernetes benchmark checker", binary: "kube-bench", aptPkg: "kube-bench",
      dockerImage: "aquasec/kube-bench", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x326CE5, icon: "hexagon.fill"),
    LabTool(
      id: "kube-linter", name: "kube-linter", category: "Container & Cloud Sec",
      summary: "K8s YAML & Helm security analyzer", binary: "kube-linter", aptPkg: "kube-linter",
      dockerImage: "stackrox/kube-linter", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x2563EB, icon: "txt:KL"),
    LabTool(
      id: "checkov", name: "Checkov", category: "Container & Cloud Sec",
      summary: "Terraform, K8s & IaC policy scanner", binary: "checkov", aptPkg: "checkov",
      dockerImage: "bridgecrew/checkov", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x8B5CF6, icon: "checkmark.seal.fill"),
    LabTool(
      id: "falco", name: "Falco", category: "Container & Cloud Sec",
      summary: "Cloud-native runtime threat detection", binary: "falco", aptPkg: "falco",
      dockerImage: "falcosecurity/falco", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x00AEC7, icon: "txt:FA"),
    LabTool(
      id: "tfsec", name: "tfsec", category: "Container & Cloud Sec",
      summary: "Static security scan for Terraform", binary: "tfsec", aptPkg: "tfsec",
      dockerImage: "aquasec/tfsec", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x7B42BC, icon: "txt:TF"),
    LabTool(
      id: "cosign", name: "Cosign", category: "Container & Cloud Sec",
      summary: "Sigstore image signing & verification", binary: "cosign", aptPkg: "cosign",
      dockerImage: "gcr.io/projectsigstore/cosign", defaultArgs: "version", isCyberSec: true,
      accentHex: 0xF59E0B, icon: "signature"),
    LabTool(
      id: "kubescape", name: "Kubescape", category: "Container & Cloud Sec",
      summary: "Kubernetes posture & NSA/CIS scan", binary: "kubescape", aptPkg: "kubescape",
      dockerImage: "quay.io/kubescape/kubescape", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x326CE5, icon: "txt:KS"),
    LabTool(
      id: "kube-hunter", name: "kube-hunter", category: "Container & Cloud Sec",
      summary: "Hunt weaknesses in K8s clusters", binary: "kube-hunter", aptPkg: "kube-hunter",
      dockerImage: "aquasec/kube-hunter", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0x0EA5E9, icon: "txt:KH"),
    LabTool(
      id: "prowler", name: "Prowler", category: "Container & Cloud Sec",
      summary: "AWS, Azure & GCP security auditor", binary: "prowler", aptPkg: "prowler",
      dockerImage: "toniblyx/prowler", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x22C55E, icon: "txt:PR"),
    LabTool(
      id: "scoutsuite", name: "ScoutSuite", category: "Container & Cloud Sec",
      summary: "Multi-cloud security auditing tool", binary: "scout", aptPkg: "scoutsuite",
      dockerImage: "rossja/ncc-scoutsuite", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0x10B981, icon: "txt:SS"),
    LabTool(
      id: "terrascan", name: "Terrascan", category: "Container & Cloud Sec",
      summary: "Detect IaC compliance violations", binary: "terrascan", aptPkg: "terrascan",
      dockerImage: "tenable/terrascan", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x0071E3, icon: "txt:TS"),
    LabTool(
      id: "kics", name: "KICS", category: "Container & Cloud Sec",
      summary: "Keep Infrastructure as Code Secure", binary: "kics", aptPkg: "kics",
      dockerImage: "checkmarx/kics", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x7C3AED, icon: "txt:KICS"),
    LabTool(
      id: "polaris", name: "Polaris", category: "Container & Cloud Sec",
      summary: "Validate K8s deployment best practices", binary: "polaris", aptPkg: "polaris",
      dockerImage: "quay.io/fairwinds/polaris", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x38BDF8, icon: "txt:PL"),
    LabTool(
      id: "conftest", name: "Conftest", category: "Container & Cloud Sec",
      summary: "OPA policy tests for structured config", binary: "conftest", aptPkg: "conftest",
      dockerImage: "openpolicyagent/conftest", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x7D9199, icon: "checkmark.seal.fill"),

    // Code, Secrets & SAST (14)
    LabTool(
      id: "gitleaks", name: "Gitleaks", category: "Code, Secrets & SAST",
      summary: "Detect leaked secrets in Git repos", binary: "gitleaks", aptPkg: "gitleaks",
      dockerImage: "zricethezav/gitleaks", defaultArgs: "version", isCyberSec: true,
      accentHex: 0xE11D48, icon: "key.slash.fill"),
    LabTool(
      id: "trufflehog", name: "TruffleHog", category: "Code, Secrets & SAST",
      summary: "Verified secret scanning across repos", binary: "trufflehog", aptPkg: "trufflehog",
      dockerImage: "trufflesecurity/trufflehog", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xFB7185, icon: "txt:TH"),
    LabTool(
      id: "semgrep", name: "Semgrep", category: "Code, Secrets & SAST",
      summary: "Fast static analysis & SAST rules", binary: "semgrep", aptPkg: "semgrep",
      dockerImage: "semgrep/semgrep", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x2ECC71, icon: "txt:SG"),
    LabTool(
      id: "bandit", name: "Bandit", category: "Code, Secrets & SAST",
      summary: "Python code security issue finder", binary: "bandit", aptPkg: "bandit",
      dockerImage: "ghcr.io/pycqa/bandit/bandit", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x3776AB, icon: "txt:PY"),
    LabTool(
      id: "gosec", name: "gosec", category: "Code, Secrets & SAST",
      summary: "Go AST security vulnerability checker", binary: "gosec", aptPkg: "gosec",
      dockerImage: "securego/gosec", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x00ADD8, icon: "txt:GO"),
    LabTool(
      id: "osv-scanner", name: "OSV-Scanner", category: "Code, Secrets & SAST",
      summary: "Google open-source vulnerability scan", binary: "osv-scanner",
      aptPkg: "osv-scanner", dockerImage: "ghcr.io/google/osv-scanner", defaultArgs: "--version",
      isCyberSec: true, accentHex: 0x4285F4, icon: "txt:OSV"),
    LabTool(
      id: "dependency-check", name: "OWASP Dep-Check", category: "Code, Secrets & SAST",
      summary: "Software composition vuln analyzer", binary: "dependency-check.sh",
      aptPkg: "dependency-check", dockerImage: "owasp/dependency-check", defaultArgs: "--version",
      isCyberSec: true, accentHex: 0x00549E, icon: "shippingbox.and.arrow.backward.fill"),
    LabTool(
      id: "detect-secrets", name: "detect-secrets", category: "Code, Secrets & SAST",
      summary: "Baseline secret-prevention auditor", binary: "detect-secrets",
      aptPkg: "detect-secrets", dockerImage: nil, defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xF59E0B, icon: "eye.slash.fill"),
    LabTool(
      id: "snyk-iac", name: "Snyk CLI", category: "Code, Secrets & SAST",
      summary: "Dependency & IaC security auditing", binary: "snyk", aptPkg: "snyk",
      dockerImage: "snyk/snyk:alpine", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x4C4A73, icon: "txt:SN"),
    LabTool(
      id: "sonar-scanner", name: "SonarScanner", category: "Code, Secrets & SAST",
      summary: "Static code quality & security scan", binary: "sonar-scanner",
      aptPkg: "sonar-scanner", dockerImage: "sonarsource/sonar-scanner-cli",
      defaultArgs: "--version", isCyberSec: true, accentHex: 0x4E9BCD, icon: "txt:SQ"),
    LabTool(
      id: "horusec", name: "Horusec", category: "Code, Secrets & SAST",
      summary: "Multi-language SAST orchestrator", binary: "horusec", aptPkg: "horusec",
      dockerImage: "horuszup/horusec-cli", defaultArgs: "version", isCyberSec: true,
      accentHex: 0xF97316, icon: "txt:HR"),
    LabTool(
      id: "brakeman", name: "Brakeman", category: "Code, Secrets & SAST",
      summary: "Ruby on Rails vulnerability scanner", binary: "brakeman", aptPkg: "brakeman",
      dockerImage: "presidentbeef/brakeman", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xCC342D, icon: "txt:BM"),
    LabTool(
      id: "bearer", name: "Bearer", category: "Code, Secrets & SAST",
      summary: "SAST & sensitive data flow scanner", binary: "bearer", aptPkg: "bearer",
      dockerImage: "bearer/bearer", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x6366F1, icon: "txt:BR"),
    LabTool(
      id: "retirejs", name: "Retire.js", category: "Code, Secrets & SAST",
      summary: "Detect vulnerable JS libraries", binary: "retire", aptPkg: "retire",
      dockerImage: "secsi/retire", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xEAB308, icon: "txt:JS"),

    // Host Hardening & EDR (11)
    LabTool(
      id: "lynis", name: "Lynis", category: "Host Hardening & EDR",
      summary: "Unix/Linux security & CIS audit", binary: "lynis", aptPkg: "lynis",
      dockerImage: nil, defaultArgs: "show version", isCyberSec: true,
      accentHex: 0xF59E0B, icon: "shield.checkered"),
    LabTool(
      id: "osquery", name: "osquery", category: "Host Hardening & EDR",
      summary: "SQL-powered OS instrumentation", binary: "osqueryi", aptPkg: "osquery",
      dockerImage: "osquery/osquery", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x0071E3, icon: "txt:OSQ"),
    LabTool(
      id: "chkrootkit", name: "chkrootkit", category: "Host Hardening & EDR",
      summary: "Local rootkit signature scanner", binary: "chkrootkit", aptPkg: "chkrootkit",
      dockerImage: nil, defaultArgs: "-V", isCyberSec: true,
      accentHex: 0xDC2626, icon: "ant.fill"),
    LabTool(
      id: "rkhunter", name: "rkhunter", category: "Host Hardening & EDR",
      summary: "Rootkit & backdoor integrity hunter", binary: "rkhunter", aptPkg: "rkhunter",
      dockerImage: nil, defaultArgs: "--versioncheck", isCyberSec: true,
      accentHex: 0xB91C1C, icon: "ladybug.fill"),
    LabTool(
      id: "clamav", name: "ClamAV", category: "Host Hardening & EDR",
      summary: "Open-source malware & signature scan", binary: "clamscan", aptPkg: "clamav",
      dockerImage: "clamav/clamav", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xEF4444, icon: "txt:AV"),
    LabTool(
      id: "auditctl", name: "auditd", category: "Host Hardening & EDR",
      summary: "Linux kernel audit rule status", binary: "sudo -n auditctl", aptPkg: "auditd",
      dockerImage: nil, defaultArgs: "-s", isCyberSec: true,
      accentHex: 0x64748B, icon: "list.bullet.clipboard.fill"),
    LabTool(
      id: "apparmor", name: "AppArmor", category: "Host Hardening & EDR",
      summary: "Mandatory access control profiles", binary: "sudo -n aa-status",
      aptPkg: "apparmor-utils", dockerImage: nil, defaultArgs: "", isCyberSec: true,
      accentHex: 0x2563EB, icon: "lock.shield.fill"),
    LabTool(
      id: "ufw", name: "UFW Firewall", category: "Host Hardening & EDR",
      summary: "Firewall status & active policies", binary: "sudo -n ufw", aptPkg: "ufw",
      dockerImage: nil, defaultArgs: "status verbose", isCyberSec: true,
      accentHex: 0xF97316, icon: "flame.fill"),
    LabTool(
      id: "nftables", name: "nftables", category: "Host Hardening & EDR",
      summary: "Kernel packet filtering ruleset", binary: "sudo -n nft", aptPkg: "nftables",
      dockerImage: nil, defaultArgs: "list ruleset", isCyberSec: true,
      accentHex: 0xEA580C, icon: "txt:NFT"),
    LabTool(
      id: "fail2ban", name: "Fail2ban", category: "Host Hardening & EDR",
      summary: "Brute-force intrusion prevention", binary: "sudo -n fail2ban-client",
      aptPkg: "fail2ban", dockerImage: nil, defaultArgs: "status", isCyberSec: true,
      accentHex: 0xD97706, icon: "hand.raised.fill"),
    LabTool(
      id: "suricata", name: "Suricata", category: "Host Hardening & EDR",
      summary: "High-speed IDS / IPS & NSM engine", binary: "suricata", aptPkg: "suricata",
      dockerImage: "jasonish/suricata", defaultArgs: "-V", isCyberSec: true,
      accentHex: 0xF43F5E, icon: "txt:SR"),

    // Forensics, RE & Malware (19)
    LabTool(
      id: "binwalk", name: "Binwalk", category: "Forensics, RE & Malware",
      summary: "Firmware & embedded file extractor", binary: "binwalk", aptPkg: "binwalk",
      dockerImage: "cincan/binwalk", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0x10B981, icon: "doc.viewfinder.fill"),
    LabTool(
      id: "strings", name: "strings", category: "Forensics, RE & Malware",
      summary: "Extract printable text from binaries", binary: "strings", aptPkg: "binutils",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x94A3B8, icon: "text.alignleft"),
    LabTool(
      id: "exiftool", name: "ExifTool", category: "Forensics, RE & Malware",
      summary: "Inspect media & document metadata", binary: "exiftool",
      aptPkg: "libimage-exiftool-perl", dockerImage: "cincan/exiftool", defaultArgs: "-ver",
      isCyberSec: true, accentHex: 0x0EA5E9, icon: "photo.badge.checkmark.fill"),
    LabTool(
      id: "radare2", name: "Radare2", category: "Forensics, RE & Malware",
      summary: "Reverse engineering framework", binary: "r2", aptPkg: "radare2",
      dockerImage: "radare/radare2", defaultArgs: "-v", isCyberSec: true,
      accentHex: 0x8B5CF6, icon: "txt:r2"),
    LabTool(
      id: "gdb", name: "GDB", category: "Forensics, RE & Malware",
      summary: "GNU debugger for Linux binaries", binary: "gdb", aptPkg: "gdb",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x6366F1, icon: "ladybug.fill"),
    LabTool(
      id: "strace", name: "strace", category: "Forensics, RE & Malware",
      summary: "Trace Linux system calls & signals", binary: "strace", aptPkg: "strace",
      dockerImage: nil, defaultArgs: "-V", isCyberSec: true,
      accentHex: 0x14B8A6, icon: "list.number"),
    LabTool(
      id: "ltrace", name: "ltrace", category: "Forensics, RE & Malware",
      summary: "Trace dynamic library calls", binary: "ltrace", aptPkg: "ltrace",
      dockerImage: nil, defaultArgs: "-V", isCyberSec: true,
      accentHex: 0x06B6D4, icon: "square.stack.fill"),
    LabTool(
      id: "foremost", name: "Foremost", category: "Forensics, RE & Malware",
      summary: "File carving & recovery forensics", binary: "foremost", aptPkg: "foremost",
      dockerImage: nil, defaultArgs: "-V", isCyberSec: true,
      accentHex: 0x64748B, icon: "externaldrive.badge.timemachine"),
    LabTool(
      id: "yara", name: "YARA", category: "Forensics, RE & Malware",
      summary: "Malware rule pattern matching", binary: "yara", aptPkg: "yara",
      dockerImage: "blacktop/yara", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xDC2626, icon: "txt:YR"),
    LabTool(
      id: "volatility3", name: "Volatility 3", category: "Forensics, RE & Malware",
      summary: "Memory dump forensics framework", binary: "vol", aptPkg: "volatility3",
      dockerImage: "sk4la/volatility3", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0x7C3AED, icon: "memorychip.fill"),
    LabTool(
      id: "ghidra", name: "Ghidra Headless", category: "Forensics, RE & Malware",
      summary: "NSA binary analysis & decompiler", binary: "analyzeHeadless", aptPkg: "ghidra",
      dockerImage: "blacktop/ghidra", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0xEF4444, icon: "txt:GH"),
    LabTool(
      id: "rizin", name: "Rizin", category: "Forensics, RE & Malware",
      summary: "Modern reverse engineering CLI", binary: "rizin", aptPkg: "rizin",
      dockerImage: "rizinorg/rizin", defaultArgs: "-v", isCyberSec: true,
      accentHex: 0x27A9FF, icon: "txt:RZ"),
    LabTool(
      id: "capa", name: "CAPA", category: "Forensics, RE & Malware",
      summary: "Detect capabilities in executables", binary: "capa", aptPkg: "capa",
      dockerImage: "cincan/capa", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xF59E0B, icon: "txt:CP"),
    LabTool(
      id: "floss", name: "FLOSS", category: "Forensics, RE & Malware",
      summary: "Extract obfuscated malware strings", binary: "floss", aptPkg: "floss",
      dockerImage: "cincan/floss", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xF97316, icon: "txt:FL"),
    LabTool(
      id: "oletools", name: "oletools", category: "Forensics, RE & Malware",
      summary: "Analyze malicious Office macros", binary: "olevba", aptPkg: "oletools",
      dockerImage: "cincan/oletools", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xD97706, icon: "doc.viewfinder.fill"),
    LabTool(
      id: "pdfid", name: "PDFiD", category: "Forensics, RE & Malware",
      summary: "Inspect suspicious PDF objects", binary: "pdfid.py", aptPkg: "pdfid",
      dockerImage: "cincan/pdfid", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0xDC2626, icon: "txt:PDF"),
    LabTool(
      id: "sleuthkit", name: "Sleuth Kit", category: "Forensics, RE & Malware",
      summary: "Disk image & filesystem forensics", binary: "fls", aptPkg: "sleuthkit",
      dockerImage: "cincan/sleuthkit", defaultArgs: "-V", isCyberSec: true,
      accentHex: 0x0EA5E9, icon: "txt:TSK"),
    LabTool(
      id: "apktool", name: "Apktool", category: "Forensics, RE & Malware",
      summary: "Decode & inspect Android APKs", binary: "apktool", aptPkg: "apktool",
      dockerImage: "cincan/apktool", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x3DDC84, icon: "txt:APK"),
    LabTool(
      id: "jadx", name: "JADX", category: "Forensics, RE & Malware",
      summary: "Dex-to-Java Android decompiler", binary: "jadx", aptPkg: "jadx",
      dockerImage: "cincan/jadx", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x10B981, icon: "txt:JX"),

    // Crypto & Identity (11)
    LabTool(
      id: "openssl", name: "OpenSSL", category: "Crypto & Identity",
      summary: "TLS, certs, hashes & key utilities", binary: "openssl", aptPkg: "openssl",
      dockerImage: "alpine/openssl", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x721412, icon: "lock.fill"),
    LabTool(
      id: "gpg", name: "GnuPG", category: "Crypto & Identity",
      summary: "PGP encryption & artifact signing", binary: "gpg", aptPkg: "gnupg",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x0093DD, icon: "txt:PGP"),
    LabTool(
      id: "john", name: "John the Ripper", category: "Crypto & Identity",
      summary: "Offline password strength auditor", binary: "john", aptPkg: "john",
      dockerImage: "secsi/john", defaultArgs: "--list=formats", isCyberSec: true,
      accentHex: 0xF59E0B, icon: "txt:JR"),
    LabTool(
      id: "hashcat", name: "Hashcat", category: "Crypto & Identity",
      summary: "Hash audit & recovery benchmark", binary: "hashcat", aptPkg: "hashcat",
      dockerImage: "secsi/hashcat", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xF97316, icon: "number"),
    LabTool(
      id: "age", name: "age", category: "Crypto & Identity",
      summary: "Simple modern file encryption", binary: "age", aptPkg: "age",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x10B981, icon: "key.fill"),
    LabTool(
      id: "ssh-audit", name: "ssh-audit", category: "Crypto & Identity",
      summary: "SSH cipher, KEX & policy auditor", binary: "ssh-audit", aptPkg: "ssh-audit",
      dockerImage: "positronsecurity/ssh-audit", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x27A9FF, icon: "server.rack"),
    LabTool(
      id: "certbot", name: "Certbot", category: "Crypto & Identity",
      summary: "Automated ACME / TLS certificates", binary: "certbot", aptPkg: "certbot",
      dockerImage: "certbot/certbot", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x2C3E50, icon: "checkmark.seal.fill"),
    LabTool(
      id: "cyberchef", name: "CyberChef", category: "Crypto & Identity",
      summary: "Swiss-army cyber data encoder", binary: "cyberchef", aptPkg: "cyberchef",
      dockerImage: "mpepping/cyberchef", defaultArgs: "", isCyberSec: true,
      accentHex: 0x0EA5E9, icon: "sparkles"),
    LabTool(
      id: "ciphey", name: "Ciphey", category: "Crypto & Identity",
      summary: "Auto-decrypt & decode ciphertexts", binary: "ciphey", aptPkg: "ciphey",
      dockerImage: "remnux/ciphey", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0x8B5CF6, icon: "txt:CPY"),
    LabTool(
      id: "step-cli", name: "step-cli", category: "Crypto & Identity",
      summary: "Zero-trust certs, JWT & PKI CLI", binary: "step", aptPkg: "step-cli",
      dockerImage: "smallstep/step-cli", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x10B981, icon: "txt:PKI"),
    LabTool(
      id: "mkcert", name: "mkcert", category: "Crypto & Identity",
      summary: "Generate locally-trusted dev certs", binary: "mkcert", aptPkg: "mkcert",
      dockerImage: "alpine/mkcert", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x22C55E, icon: "lock.fill"),
    // Additional CyberSec CLI Tools (24)
    LabTool(
      id: "assetfinder", name: "Assetfinder", category: "Network & Recon",
      summary: "Find related domains & subdomains", binary: "assetfinder", aptPkg: "assetfinder",
      dockerImage: "secsi/assetfinder", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0x38BDF8, icon: "txt:AF"),
    LabTool(
      id: "chaos", name: "Chaos Client", category: "Network & Recon",
      summary: "Query ProjectDiscovery Chaos DNS", binary: "chaos", aptPkg: "chaos",
      dockerImage: "projectdiscovery/chaos-client", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x0EA5E9, icon: "txt:CH"),
    LabTool(
      id: "cdncheck", name: "cdncheck", category: "Network & Recon",
      summary: "Detect CDN / WAF IPs rapidly", binary: "cdncheck", aptPkg: "cdncheck",
      dockerImage: "projectdiscovery/cdncheck", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x06B6D4, icon: "txt:CDN"),
    LabTool(
      id: "alterx", name: "Alterx", category: "Network & Recon",
      summary: "Smart subdomain wordlist generator", binary: "alterx", aptPkg: "alterx",
      dockerImage: "projectdiscovery/alterx", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x14B8A6, icon: "txt:AX"),
    LabTool(
      id: "notify-pd", name: "Notify", category: "Network & Recon",
      summary: "Stream recon alerts to Slack/Discord", binary: "notify", aptPkg: "notify",
      dockerImage: "projectdiscovery/notify", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x22C55E, icon: "bell.fill"),
    LabTool(
      id: "cloudlist", name: "Cloudlist", category: "Container & Cloud Sec",
      summary: "List multi-cloud assets & IPs", binary: "cloudlist", aptPkg: "cloudlist",
      dockerImage: "projectdiscovery/cloudlist", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0x3B82F6, icon: "cloud.fill"),
    LabTool(
      id: "cvemap", name: "CVEmap", category: "Web & API Security",
      summary: "Explore CVEs & EPSS scores from CLI", binary: "cvemap", aptPkg: "cvemap",
      dockerImage: "projectdiscovery/cvemap", defaultArgs: "-version", isCyberSec: true,
      accentHex: 0xEF4444, icon: "txt:CVE"),
    LabTool(
      id: "kiterunner", name: "Kiterunner", category: "Web & API Security",
      summary: "API endpoint & route discovery", binary: "kr", aptPkg: "kiterunner",
      dockerImage: "secsi/kiterunner", defaultArgs: "help", isCyberSec: true,
      accentHex: 0xF97316, icon: "txt:KR"),
    LabTool(
      id: "graphqlmap", name: "GraphQLmap", category: "Web & API Security",
      summary: "Audit GraphQL schemas & resolvers", binary: "graphqlmap", aptPkg: "graphqlmap",
      dockerImage: "secsi/graphqlmap", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xE10098, icon: "txt:GQL"),
    LabTool(
      id: "paramspider", name: "ParamSpider", category: "Web & API Security",
      summary: "Mine URL parameters from archives", binary: "paramspider", aptPkg: "paramspider",
      dockerImage: "secsi/paramspider", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xA855F7, icon: "txt:PS"),
    LabTool(
      id: "linkfinder", name: "LinkFinder", category: "Web & API Security",
      summary: "Extract JS endpoints & routes", binary: "linkfinder", aptPkg: "linkfinder",
      dockerImage: "secsi/linkfinder", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xF59E0B, icon: "txt:LF"),
    LabTool(
      id: "subzy", name: "Subzy", category: "Web & API Security",
      summary: "Check subdomain takeover risks", binary: "subzy", aptPkg: "subzy",
      dockerImage: "secsi/subzy", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0xEC4899, icon: "txt:SZ"),
    LabTool(
      id: "bloodhound-py", name: "BloodHound.py", category: "Exploitation & Red Team",
      summary: "Active Directory graph ingestor", binary: "bloodhound-python", aptPkg: "bloodhound",
      dockerImage: "secsi/bloodhound-python", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xDC2626, icon: "txt:BH"),
    LabTool(
      id: "evil-winrm", name: "Evil-WinRM", category: "Exploitation & Red Team",
      summary: "Windows WinRM pentesting shell", binary: "evil-winrm", aptPkg: "evil-winrm",
      dockerImage: "oscarakaelvis/evil-winrm", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xB91C1C, icon: "txt:WRM"),
    LabTool(
      id: "responder", name: "Responder", category: "Exploitation & Red Team",
      summary: "LLMNR / NBT-NS / MDNS poisoner", binary: "responder", aptPkg: "responder",
      dockerImage: "secsi/responder", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xEA580C, icon: "txt:RSP"),
    LabTool(
      id: "ligolo-ng", name: "Ligolo-ng", category: "Exploitation & Red Team",
      summary: "TUN-based pivoting & tunneling", binary: "proxy", aptPkg: "ligolo-ng",
      dockerImage: "secsi/ligolo-ng", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0x10B981, icon: "txt:LG"),
    LabTool(
      id: "searchsploit", name: "SearchSploit", category: "Exploitation & Red Team",
      summary: "Offline Exploit-DB CLI search", binary: "searchsploit", aptPkg: "exploitdb",
      dockerImage: "secsi/searchsploit", defaultArgs: "-h", isCyberSec: true,
      accentHex: 0xE74C3C, icon: "txt:EXP"),
    LabTool(
      id: "slither", name: "Slither", category: "Code, Secrets & SAST",
      summary: "Solidity smart contract analyzer", binary: "slither", aptPkg: "slither",
      dockerImage: "trailofbits/eth-security-toolbox", defaultArgs: "slither --version", isCyberSec: true,
      accentHex: 0x6366F1, icon: "txt:SLT"),
    LabTool(
      id: "mythril", name: "Mythril", category: "Code, Secrets & SAST",
      summary: "EVM bytecode security analyzer", binary: "myth", aptPkg: "mythril",
      dockerImage: "mythril/myth", defaultArgs: "version", isCyberSec: true,
      accentHex: 0x8B5CF6, icon: "txt:MYT"),
    LabTool(
      id: "gitleaks-ci", name: "Nosey Parker", category: "Code, Secrets & SAST",
      summary: "High-speed secret & token scanner", binary: "noseyparker", aptPkg: "noseyparker",
      dockerImage: "ghcr.io/praetorian-inc/noseyparker", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0xF43F5E, icon: "txt:NP"),
    LabTool(
      id: "mobsf", name: "MobSF CLI", category: "Forensics, RE & Malware",
      summary: "Mobile APK/IPA security scanner", binary: "mobsf", aptPkg: "mobsf",
      dockerImage: "opensecurity/mobile-security-framework-mobsf", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0x0EA5E9, icon: "iphone"),
    LabTool(
      id: "gh-secret", name: "Garak", category: "Host Hardening & EDR",
      summary: "LLM vulnerability & red-team scanner", binary: "garak", aptPkg: "garak",
      dockerImage: "secsi/garak", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0x27A9FF, icon: "sparkles"),
    LabTool(
      id: "pyrit", name: "Checksec", category: "Forensics, RE & Malware",
      summary: "Verify ELF binary mitigations", binary: "checksec", aptPkg: "checksec",
      dockerImage: "secsi/checksec", defaultArgs: "--version", isCyberSec: true,
      accentHex: 0x10B981, icon: "txt:CHK"),
    LabTool(
      id: "gh-dork", name: "GH-Dork", category: "OSINT & Threat Intel",
      summary: "GitHub OSINT code search helper", binary: "gh", aptPkg: "gh",
      dockerImage: "secsi/gitrob", defaultArgs: "--help", isCyberSec: true,
      accentHex: 0x64748B, icon: "txt:GHD"),
  ]

  // MARK: - 80 DevOps Tools (6 categories)
  static let devops: [LabTool] = [
    // Containers & Registries (10)
    LabTool(
      id: "docker", name: "Docker", category: "Containers & Registries",
      summary: "Container runtime info & status", binary: "docker", aptPkg: "docker.io",
      dockerImage: nil, defaultArgs: "version", isCyberSec: false,
      accentHex: 0x2496ED, icon: "shippingbox.fill"),
    LabTool(
      id: "docker-compose", name: "Docker Compose", category: "Containers & Registries",
      summary: "Multi-container stack orchestrator", binary: "docker compose",
      aptPkg: "docker-compose-plugin", dockerImage: nil, defaultArgs: "version", isCyberSec: false,
      accentHex: 0x1D63ED, icon: "square.stack.3d.up.fill"),
    LabTool(
      id: "podman", name: "Podman", category: "Containers & Registries",
      summary: "Daemonless rootless container engine", binary: "podman", aptPkg: "podman",
      dockerImage: nil, defaultArgs: "version", isCyberSec: false,
      accentHex: 0x892CA0, icon: "cube.box.fill"),
    LabTool(
      id: "buildah", name: "Buildah", category: "Containers & Registries",
      summary: "OCI container image builder", binary: "buildah", aptPkg: "buildah",
      dockerImage: "quay.io/buildah/stable", defaultArgs: "buildah version", isCyberSec: false,
      accentHex: 0x06B6D4, icon: "hammer.fill"),
    LabTool(
      id: "skopeo", name: "Skopeo", category: "Containers & Registries",
      summary: "Inspect & copy remote images", binary: "skopeo", aptPkg: "skopeo",
      dockerImage: "quay.io/skopeo/stable", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x38BDF8, icon: "doc.on.doc.fill"),
    LabTool(
      id: "dive", name: "Dive", category: "Containers & Registries",
      summary: "Explore container image layer sizes", binary: "dive", aptPkg: "dive",
      dockerImage: "wagoodman/dive", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x0EA5E9, icon: "square.3.layers.3d"),
    LabTool(
      id: "ctop", name: "ctop", category: "Containers & Registries",
      summary: "Top-like container metrics monitor", binary: "ctop", aptPkg: "ctop",
      dockerImage: "quay.io/vektorlab/ctop", defaultArgs: "-v", isCyberSec: false,
      accentHex: 0x10B981, icon: "chart.bar.fill"),
    LabTool(
      id: "lazydocker", name: "LazyDocker", category: "Containers & Registries",
      summary: "Terminal UI for Docker & Compose", binary: "lazydocker", aptPkg: "lazydocker",
      dockerImage: "lazyteam/lazydocker", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x3B82F6, icon: "txt:LD"),
    LabTool(
      id: "crane", name: "Crane", category: "Containers & Registries",
      summary: "Fast OCI registry interaction CLI", binary: "crane", aptPkg: "crane",
      dockerImage: "gcr.io/go-containerregistry/crane", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x4285F4, icon: "arrow.up.arrow.down"),
    LabTool(
      id: "nerdctl", name: "nerdctl", category: "Containers & Registries",
      summary: "Docker-compatible CLI for containerd", binary: "nerdctl", aptPkg: "nerdctl",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x64748B, icon: "cube.fill"),

    // Kubernetes & GitOps (10)
    LabTool(
      id: "kubectl", name: "kubectl", category: "Kubernetes & GitOps",
      summary: "Kubernetes cluster control CLI", binary: "kubectl", aptPkg: "kubectl",
      dockerImage: "bitnami/kubectl", defaultArgs: "version --client", isCyberSec: false,
      accentHex: 0x326CE5, icon: "hexagon.fill"),
    LabTool(
      id: "helm", name: "Helm", category: "Kubernetes & GitOps",
      summary: "Kubernetes chart package manager", binary: "helm", aptPkg: "helm",
      dockerImage: "alpine/helm", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x0F1689, icon: "steeringwheel"),
    LabTool(
      id: "k9s", name: "k9s", category: "Kubernetes & GitOps",
      summary: "Interactive Kubernetes cluster TUI", binary: "k9s", aptPkg: "k9s",
      dockerImage: "derailed/k9s", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x2563EB, icon: "txt:k9s"),
    LabTool(
      id: "kustomize", name: "Kustomize", category: "Kubernetes & GitOps",
      summary: "Template-free K8s YAML overlays", binary: "kustomize", aptPkg: "kustomize",
      dockerImage: "registry.k8s.io/kustomize/kustomize", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x38BDF8, icon: "square.on.square.dashed"),
    LabTool(
      id: "stern", name: "Stern", category: "Kubernetes & GitOps",
      summary: "Multi-pod Kubernetes log tailing", binary: "stern", aptPkg: "stern",
      dockerImage: "ghcr.io/stern/stern", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xF59E0B, icon: "star.fill"),
    LabTool(
      id: "kubectx", name: "kubectx", category: "Kubernetes & GitOps",
      summary: "Fast K8s context & namespace switcher", binary: "kubectx", aptPkg: "kubectx",
      dockerImage: nil, defaultArgs: "-h", isCyberSec: false,
      accentHex: 0x60A5FA, icon: "arrow.triangle.swap"),
    LabTool(
      id: "argocd", name: "Argo CD", category: "Kubernetes & GitOps",
      summary: "GitOps continuous delivery CLI", binary: "argocd", aptPkg: "argocd",
      dockerImage: "quay.io/argoproj/argocd", defaultArgs: "argocd version --client",
      isCyberSec: false, accentHex: 0xEF7B4D, icon: "txt:AR"),
    LabTool(
      id: "flux", name: "Flux", category: "Kubernetes & GitOps",
      summary: "CNCF GitOps controller CLI", binary: "flux", aptPkg: "flux",
      dockerImage: "ghcr.io/fluxcd/flux-cli", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x5468FF, icon: "txt:FX"),
    LabTool(
      id: "velero", name: "Velero", category: "Kubernetes & GitOps",
      summary: "K8s backup & disaster recovery", binary: "velero", aptPkg: "velero",
      dockerImage: "velero/velero", defaultArgs: "version --client-only", isCyberSec: false,
      accentHex: 0x0EA5E9, icon: "arrow.clockwise.icloud.fill"),
    LabTool(
      id: "istioctl", name: "Istio", category: "Kubernetes & GitOps",
      summary: "Service mesh control plane CLI", binary: "istioctl", aptPkg: "istioctl",
      dockerImage: "istio/istioctl", defaultArgs: "version --remote=false", isCyberSec: false,
      accentHex: 0x466BB0, icon: "txt:IS"),

    // IaC & Secrets (10)
    LabTool(
      id: "terraform", name: "Terraform", category: "IaC & Secrets",
      summary: "Infrastructure as Code provisioning", binary: "terraform", aptPkg: "terraform",
      dockerImage: "hashicorp/terraform", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x7B42BC, icon: "txt:TF"),
    LabTool(
      id: "opentofu", name: "OpenTofu", category: "IaC & Secrets",
      summary: "Open-source Terraform-compatible IaC", binary: "tofu", aptPkg: "opentofu",
      dockerImage: "ghcr.io/opentofu/opentofu", defaultArgs: "version", isCyberSec: false,
      accentHex: 0xFFDA18, icon: "txt:OT"),
    LabTool(
      id: "ansible", name: "Ansible", category: "IaC & Secrets",
      summary: "Agentless Linux config automation", binary: "ansible", aptPkg: "ansible",
      dockerImage: "cytopia/ansible", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xEE0000, icon: "txt:A"),
    LabTool(
      id: "packer", name: "Packer", category: "IaC & Secrets",
      summary: "Automated VM & cloud image builder", binary: "packer", aptPkg: "packer",
      dockerImage: "hashicorp/packer", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x02A8EF, icon: "txt:PK"),
    LabTool(
      id: "pulumi", name: "Pulumi", category: "IaC & Secrets",
      summary: "Multi-language cloud IaC engine", binary: "pulumi", aptPkg: "pulumi",
      dockerImage: "pulumi/pulumi", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x8A3391, icon: "txt:PU"),
    LabTool(
      id: "vault", name: "HashiCorp Vault", category: "IaC & Secrets",
      summary: "Secrets & encryption management", binary: "vault", aptPkg: "vault",
      dockerImage: "hashicorp/vault", defaultArgs: "version", isCyberSec: false,
      accentHex: 0xFFD814, icon: "lock.square.fill"),
    LabTool(
      id: "consul", name: "Consul", category: "IaC & Secrets",
      summary: "Service discovery & KV store", binary: "consul", aptPkg: "consul",
      dockerImage: "hashicorp/consul", defaultArgs: "version", isCyberSec: false,
      accentHex: 0xCA2171, icon: "circle.hexagongrid.fill"),
    LabTool(
      id: "nomad", name: "Nomad", category: "IaC & Secrets",
      summary: "Simple workload orchestrator", binary: "nomad", aptPkg: "nomad",
      dockerImage: "hashicorp/nomad", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x00CA8E, icon: "txt:NM"),
    LabTool(
      id: "make", name: "GNU Make", category: "IaC & Secrets",
      summary: "Classic build & task runner", binary: "make", aptPkg: "make",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x94A3B8, icon: "wrench.fill"),
    LabTool(
      id: "just", name: "just", category: "IaC & Secrets",
      summary: "Modern Rust command runner", binary: "just", aptPkg: "just",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xF97316, icon: "txt:JS"),

    // CI/CD, Linting & Data (10)
    LabTool(
      id: "gh", name: "GitHub CLI", category: "CI/CD, Linting & Data",
      summary: "PRs, Actions & repo CLI workflows", binary: "gh", aptPkg: "gh",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xE2E8F0, icon: "txt:GH"),
    LabTool(
      id: "act", name: "act", category: "CI/CD, Linting & Data",
      summary: "Run GitHub Actions locally", binary: "act", aptPkg: "act",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x22C55E, icon: "play.circle.fill"),
    LabTool(
      id: "shellcheck", name: "ShellCheck", category: "CI/CD, Linting & Data",
      summary: "Static analysis for shell scripts", binary: "shellcheck", aptPkg: "shellcheck",
      dockerImage: "koalaman/shellcheck", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x10B981, icon: "txt:SC"),
    LabTool(
      id: "yamllint", name: "yamllint", category: "CI/CD, Linting & Data",
      summary: "YAML syntax & style linter", binary: "yamllint", aptPkg: "yamllint",
      dockerImage: "pipelinecomponents/yamllint", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xCB171E, icon: "doc.text.fill"),
    LabTool(
      id: "jq", name: "jq", category: "CI/CD, Linting & Data",
      summary: "Slice & transform JSON streams", binary: "jq", aptPkg: "jq",
      dockerImage: "ghcr.io/jqlang/jq", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x38BDF8, icon: "txt:jq"),
    LabTool(
      id: "yq", name: "yq", category: "CI/CD, Linting & Data",
      summary: "Query & edit YAML/JSON/TOML files", binary: "yq", aptPkg: "yq",
      dockerImage: "mikefarah/yq", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x14B8A6, icon: "txt:yq"),
    LabTool(
      id: "pre-commit", name: "pre-commit", category: "CI/CD, Linting & Data",
      summary: "Multi-language Git hook manager", binary: "pre-commit", aptPkg: "pre-commit",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xF8B424, icon: "checkmark.circle.fill"),
    LabTool(
      id: "git", name: "Git", category: "CI/CD, Linting & Data",
      summary: "Distributed version control system", binary: "git", aptPkg: "git",
      dockerImage: "alpine/git", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xF05032, icon: "arrow.triangle.branch"),
    LabTool(
      id: "ripgrep", name: "ripgrep", category: "CI/CD, Linting & Data",
      summary: "Blazing-fast recursive text search", binary: "rg", aptPkg: "ripgrep",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xEA580C, icon: "txt:rg"),
    LabTool(
      id: "fd", name: "fd", category: "CI/CD, Linting & Data",
      summary: "Fast user-friendly file finder", binary: "fd", aptPkg: "fd-find",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xA855F7, icon: "txt:fd"),

    // Proxies, Mesh & Edge (8)
    LabTool(
      id: "nginx", name: "Nginx", category: "Proxies, Mesh & Edge",
      summary: "Reverse proxy & web server", binary: "nginx", aptPkg: "nginx",
      dockerImage: "nginx:alpine", defaultArgs: "nginx -v", isCyberSec: false,
      accentHex: 0x009639, icon: "txt:N"),
    LabTool(
      id: "traefik", name: "Traefik", category: "Proxies, Mesh & Edge",
      summary: "Cloud-native edge router & proxy", binary: "traefik", aptPkg: "traefik",
      dockerImage: "traefik:latest", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x24A1C1, icon: "txt:TR"),
    LabTool(
      id: "caddy", name: "Caddy", category: "Proxies, Mesh & Edge",
      summary: "Automatic HTTPS web server", binary: "caddy", aptPkg: "caddy",
      dockerImage: "caddy:alpine", defaultArgs: "caddy version", isCyberSec: false,
      accentHex: 0x22C55E, icon: "txt:CD"),
    LabTool(
      id: "haproxy", name: "HAProxy", category: "Proxies, Mesh & Edge",
      summary: "High-availability TCP/HTTP balancer", binary: "haproxy", aptPkg: "haproxy",
      dockerImage: "haproxy:alpine", defaultArgs: "haproxy -v", isCyberSec: false,
      accentHex: 0x106DA9, icon: "txt:HA"),
    LabTool(
      id: "envoy", name: "Envoy", category: "Proxies, Mesh & Edge",
      summary: "Modern L7 service proxy", binary: "envoy", aptPkg: "envoy",
      dockerImage: "envoyproxy/envoy:v1.31-latest", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xAC6199, icon: "txt:EV"),
    LabTool(
      id: "cloudflared", name: "Cloudflared", category: "Proxies, Mesh & Edge",
      summary: "Zero-trust Cloudflare tunnel CLI", binary: "cloudflared", aptPkg: "cloudflared",
      dockerImage: "cloudflare/cloudflared", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xF38020, icon: "cloud.fill"),
    LabTool(
      id: "wireguard", name: "WireGuard", category: "Proxies, Mesh & Edge",
      summary: "Fast modern kernel VPN tunnel", binary: "wg", aptPkg: "wireguard-tools",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x88171A, icon: "txt:WG"),
    LabTool(
      id: "tailscale", name: "Tailscale", category: "Proxies, Mesh & Edge",
      summary: "Zero-config WireGuard mesh VPN", binary: "tailscale", aptPkg: "tailscale",
      dockerImage: nil, defaultArgs: "version", isCyberSec: false,
      accentHex: 0x4B5563, icon: "circle.grid.3x3.fill"),

    // Observability & Load (8)
    LabTool(
      id: "htop", name: "htop", category: "Observability & Load",
      summary: "Interactive process & CPU viewer", binary: "htop", aptPkg: "htop",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x22C55E, icon: "cpu.fill"),
    LabTool(
      id: "btop", name: "btop", category: "Observability & Load",
      summary: "Rich system resource monitor", binary: "btop", aptPkg: "btop",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xEC4899, icon: "gauge.with.dots.needle.67percent"),
    LabTool(
      id: "iotop", name: "iotop", category: "Observability & Load",
      summary: "Monitor per-process disk I/O", binary: "sudo -n iotop", aptPkg: "iotop",
      dockerImage: nil, defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xF59E0B, icon: "internaldrive.fill"),
    LabTool(
      id: "ncdu", name: "ncdu", category: "Observability & Load",
      summary: "Fast disk usage analyzer", binary: "ncdu", aptPkg: "ncdu",
      dockerImage: nil, defaultArgs: "-v", isCyberSec: false,
      accentHex: 0x0EA5E9, icon: "chart.pie.fill"),
    LabTool(
      id: "wrk", name: "wrk", category: "Observability & Load",
      summary: "HTTP load benchmarking tool", binary: "wrk", aptPkg: "wrk",
      dockerImage: "williamyeh/wrk", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x38BDF8, icon: "speedometer"),
    LabTool(
      id: "hey", name: "hey", category: "Observability & Load",
      summary: "HTTP load & latency generator", binary: "hey", aptPkg: "hey",
      dockerImage: "williamyeh/hey", defaultArgs: "-h", isCyberSec: false,
      accentHex: 0x8B5CF6, icon: "bolt.fill"),
    LabTool(
      id: "k6", name: "Grafana k6", category: "Observability & Load",
      summary: "Modern developer load testing", binary: "k6", aptPkg: "k6",
      dockerImage: "grafana/k6", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x7D64FF, icon: "txt:k6"),
    LabTool(
      id: "promtool", name: "Prometheus", category: "Observability & Load",
      summary: "Validate Prometheus configs & rules", binary: "promtool",
      aptPkg: "prometheus", dockerImage: "prom/prometheus", defaultArgs: "--version",
      isCyberSec: false, accentHex: 0xE6522C, icon: "flame.fill"),
    // Additional DevOps CLI Tools (24)
    LabTool(
      id: "tilt", name: "Tilt", category: "Kubernetes & GitOps",
      summary: "Local K8s microservice dev loop", binary: "tilt", aptPkg: "tilt",
      dockerImage: "tiltdev/tilt", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x20C997, icon: "txt:TLT"),
    LabTool(
      id: "skaffold", name: "Skaffold", category: "Kubernetes & GitOps",
      summary: "Continuous K8s build & deploy CLI", binary: "skaffold", aptPkg: "skaffold",
      dockerImage: "gcr.io/k8s-skaffold/skaffold", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x4285F4, icon: "txt:SKF"),
    LabTool(
      id: "kubebuilder", name: "Kubebuilder", category: "Kubernetes & GitOps",
      summary: "Scaffold Kubernetes operators", binary: "kubebuilder", aptPkg: "kubebuilder",
      dockerImage: "bitnami/kubectl", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x326CE5, icon: "txt:KB"),
    LabTool(
      id: "kyverno", name: "Kyverno CLI", category: "Kubernetes & GitOps",
      summary: "Kubernetes-native policy validation", binary: "kyverno", aptPkg: "kyverno",
      dockerImage: "ghcr.io/kyverno/kyverno-cli", defaultArgs: "version", isCyberSec: false,
      accentHex: 0xF59E0B, icon: "txt:KYV"),
    LabTool(
      id: "boundary", name: "Boundary", category: "Proxies, Mesh & Edge",
      summary: "Identity-based zero-trust access", binary: "boundary", aptPkg: "boundary",
      dockerImage: "hashicorp/boundary", defaultArgs: "version", isCyberSec: false,
      accentHex: 0xF24C53, icon: "txt:BN"),
    LabTool(
      id: "opa", name: "OPA", category: "IaC & Secrets",
      summary: "Open Policy Agent policy-as-code CLI", binary: "opa", aptPkg: "opa",
      dockerImage: "openpolicyagent/opa", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x7D9199, icon: "txt:OPA"),
    LabTool(
      id: "terragrunt", name: "Terragrunt", category: "IaC & Secrets",
      summary: "DRY wrapper for Terraform/OpenTofu", binary: "terragrunt", aptPkg: "terragrunt",
      dockerImage: "alpine/terragrunt", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x5C4EE5, icon: "txt:TG"),
    LabTool(
      id: "ansible-lint", name: "Ansible Lint", category: "IaC & Secrets",
      summary: "Lint Ansible playbooks & roles", binary: "ansible-lint", aptPkg: "ansible-lint",
      dockerImage: "cytopia/ansible-lint", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xEE0000, icon: "txt:AL"),
    LabTool(
      id: "cdktf", name: "Crossplane CLI", category: "Kubernetes & GitOps",
      summary: "Cloud control plane on Kubernetes", binary: "crossplane", aptPkg: "crossplane",
      dockerImage: "xpkg.upbound.io/crossplane/crossplane", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x35D0BA, icon: "txt:XP"),
    LabTool(
      id: "etcdctl", name: "etcdctl", category: "Kubernetes & GitOps",
      summary: "Inspect & snapshot etcd clusters", binary: "etcdctl", aptPkg: "etcd-client",
      dockerImage: "quay.io/coreos/etcd", defaultArgs: "etcdctl version", isCyberSec: false,
      accentHex: 0x419EDA, icon: "txt:ETC"),
    LabTool(
      id: "helmfile", name: "Helmfile", category: "Kubernetes & GitOps",
      summary: "Declarative spec for Helm charts", binary: "helmfile", aptPkg: "helmfile",
      dockerImage: "ghcr.io/helmfile/helmfile", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x0F1689, icon: "txt:HF"),
    LabTool(
      id: "minio-mc", name: "MinIO Client", category: "Containers & Registries",
      summary: "S3-compatible object storage CLI", binary: "mc", aptPkg: "minio-client",
      dockerImage: "minio/mc", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xC72C48, icon: "txt:MC"),
    LabTool(
      id: "cilium-cli", name: "Cilium CLI", category: "Proxies, Mesh & Edge",
      summary: "eBPF networking & security for K8s", binary: "cilium", aptPkg: "cilium-cli",
      dockerImage: "quay.io/cilium/cilium-cli", defaultArgs: "version --client", isCyberSec: false,
      accentHex: 0xF8C517, icon: "txt:CLM"),
    LabTool(
      id: "goreleaser", name: "GoReleaser", category: "CI/CD, Linting & Data",
      summary: "Release Go binaries & containers", binary: "goreleaser", aptPkg: "goreleaser",
      dockerImage: "goreleaser/goreleaser", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x00ADD8, icon: "txt:GRL"),
    LabTool(
      id: "tekton-cli", name: "Tekton CLI", category: "CI/CD, Linting & Data",
      summary: "Cloud-native K8s CI/CD pipelines", binary: "tkn", aptPkg: "tekton-cli",
      dockerImage: "gcr.io/tekton-releases/dogfooding/tkn", defaultArgs: "version", isCyberSec: false,
      accentHex: 0xFD495C, icon: "txt:TKN"),
    LabTool(
      id: "dagger", name: "Dagger", category: "CI/CD, Linting & Data",
      summary: "Programmable container CI engine", binary: "dagger", aptPkg: "dagger",
      dockerImage: "registry.dagger.io/engine", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x10B981, icon: "txt:DG"),
    LabTool(
      id: "ko", name: "ko", category: "Containers & Registries",
      summary: "Fast Go container image builder", binary: "ko", aptPkg: "ko",
      dockerImage: "ghcr.io/ko-build/ko", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x00ADD8, icon: "txt:ko"),
    LabTool(
      id: "regctl", name: "regctl", category: "Containers & Registries",
      summary: "Manage OCI registries & manifests", binary: "regctl", aptPkg: "regctl",
      dockerImage: "regclient/regctl", defaultArgs: "version", isCyberSec: false,
      accentHex: 0x38BDF8, icon: "txt:RC"),
    LabTool(
      id: "sops", name: "SOPS", category: "IaC & Secrets",
      summary: "Encrypt YAML/JSON secrets in Git", binary: "sops", aptPkg: "sops",
      dockerImage: "ghcr.io/getsops/sops", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x22C55E, icon: "lock.fill"),
    LabTool(
      id: "task", name: "Taskfile", category: "CI/CD, Linting & Data",
      summary: "Fast YAML task runner alternative", binary: "task", aptPkg: "task",
      dockerImage: "go-task/task", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0x38BDF8, icon: "txt:TSK"),
    LabTool(
      id: "lazygit", name: "Lazygit", category: "CI/CD, Linting & Data",
      summary: "Interactive terminal UI for Git", binary: "lazygit", aptPkg: "lazygit",
      dockerImage: "alpine/git", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xF05032, icon: "txt:LG"),
    LabTool(
      id: "loki", name: "Grafana LogCLI", category: "Observability & Load",
      summary: "Query Grafana Loki logs from CLI", binary: "logcli", aptPkg: "logcli",
      dockerImage: "grafana/logcli", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xF46800, icon: "txt:LKI"),
    LabTool(
      id: "alertmanager", name: "amtool", category: "Observability & Load",
      summary: "Manage Prometheus Alertmanager", binary: "amtool", aptPkg: "alertmanager",
      dockerImage: "prom/alertmanager", defaultArgs: "--version", isCyberSec: false,
      accentHex: 0xE6522C, icon: "bell.badge.fill"),
    LabTool(
      id: "vegeta", name: "Vegeta", category: "Observability & Load",
      summary: "Constant-rate HTTP load tester", binary: "vegeta", aptPkg: "vegeta",
      dockerImage: "peterevans/vegeta", defaultArgs: "-version", isCyberSec: false,
      accentHex: 0xA855F7, icon: "txt:VG"),
  ]
}

struct LabToolsView: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  let mode: LabMode
  @Binding var category: String
  @Binding var highlightedToolID: String?

  @ViewState private var search = ""
  @ViewState private var showSandboxLog = false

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
  private var groupedTools: [(category: String, items: [LabTool])] {
    let grouped = Dictionary(grouping: filteredTools, by: \.category)
    return categories.compactMap { cat in
      guard let items = grouped[cat], !items.isEmpty else { return nil }
      return (cat, items)
    }
  }

  private static func icon(for category: String) -> String {
    switch category {
    case "Network & Recon": "antenna.radiowaves.left.and.right"
    case "Web & API Security": "globe"
    case "Exploitation & Red Team": "flame.fill"
    case "OSINT & Threat Intel": "magnifyingglass.circle.fill"
    case "Container & Cloud Sec": "cloud.fill"
    case "Code, Secrets & SAST": "chevron.left.forwardslash.chevron.right"
    case "Host Hardening & EDR": "shield.checkered"
    case "Forensics, RE & Malware": "doc.viewfinder.fill"
    case "Crypto & Identity": "lock.fill"
    case "Containers & Registries": "shippingbox.fill"
    case "Kubernetes & GitOps", "Kubernetes & Mesh": "hexagon.fill"
    case "CI/CD, Linting & Data", "CI/CD & GitOps": "arrow.triangle.2.circlepath"
    case "IaC & Secrets", "IaC & Config": "square.stack.3d.up.fill"
    case "Proxies, Mesh & Edge": "point.3.connected.trianglepath.dotted"
    case "Linux & Sysadmin": "apple.terminal.fill"
    case "Observability & Load": "waveform.path.ecg"
    default: "wrench.and.screwdriver.fill"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      // Enable / Download Built-in Sandbox Environment Card (Disabled by default until downloaded)
      if let job = store.busy, job.name == "macsl-tools" || job.name == store.toolEnvMachine?.id {
        HStack(spacing: 12) {
          LoadingSpinner()
          VStack(alignment: .leading, spacing: 2) {
            Text(job.label)
              .font(.system(size: 13.5, weight: .semibold))
              .foregroundStyle(.white)
            if let dl = job.download {
              Text(dl.summary)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color.neon)
            } else {
              Text("Step \(job.step + 1) of \(job.stages.count)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color.muted)
            }
          }
          Spacer()
          Button {
            store.minimized = false
          } label: {
            Label("Show Progress", systemImage: "arrow.up.left.and.arrow.down.right")
          }
          .buttonStyle(QuietButton())
          Button {
            store.cancelActivity()
          } label: {
            Label("Cancel", systemImage: "xmark")
          }
          .buttonStyle(QuietButton())
        }
        .padding(14)
        .glass(12, 0.055)
      } else if !store.labToolsReady {
        HStack(spacing: 14) {
          Image(systemName: store.labToolsInstalled ? "cube.box.fill" : "arrow.down.circle.fill")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(Color.neon)
            .frame(width: 40, height: 40)
            .background(Color.neon.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
          VStack(alignment: .leading, spacing: 3) {
            Text(store.labToolsInstalled ? l10n.t("sandbox_stopped") : l10n.t("sandbox_download_title"))
              .font(.system(size: 14, weight: .semibold))
              .foregroundStyle(.white)
            Text(l10n.t("sandbox_download_desc"))
              .font(.caption)
              .foregroundStyle(Color.muted)
            if let err = store.labToolsError {
              Text(err)
                .font(.caption)
                .foregroundStyle(Color.red)
                .lineLimit(2)
            }
          }
          Spacer(minLength: 10)
          Button {
            store.enableLabTools()
          } label: {
            Label(
              store.labToolsInstalled ? l10n.t("sandbox_start_btn") : l10n.t("sandbox_download_btn"),
              systemImage: store.labToolsInstalled ? "play.fill" : "arrow.down.circle.fill")
          }
          .buttonStyle(MainButton())
        }
        .padding(14)
        .glass(12, 0.05)
      }

      // Clean Search Toolbar
      HStack(spacing: 10) {
        HStack(spacing: 8) {
          Image(systemName: "magnifyingglass")
            .font(.system(size: 12.5))
            .foregroundStyle(Color.muted)
          TextField(l10n.t("search_tools"), text: $search)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
          if !search.isEmpty {
            Button {
              search = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
            }
          }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 38)
        .glass(10, 0.045)

        if store.labToolsReady {
          HStack(spacing: 6) {
            Circle().fill(Color.green).frame(width: 7, height: 7)
            Text("Sandbox Ready")
              .font(.system(size: 11.5, weight: .semibold))
              .foregroundStyle(Color.green)
          }
          .padding(.horizontal, 12)
          .frame(height: 38)
          .background(Color.green.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
        }

        Text("\(filteredTools.count) tools")
          .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
          .foregroundStyle(Color.neon)
          .padding(.horizontal, 12)
          .frame(height: 38)
          .glass(10, 0.04)
      }

      // Two-Column Master-Detail: Vertical Scrollable Categories + Right Scrollable Tools Grid
      HStack(alignment: .top, spacing: 14) {
        // Left Vertical Category Sidebar
        ScrollView(.vertical, showsIndicators: true) {
          VStack(alignment: .leading, spacing: 4) {
            categoryRow(
              id: "All", title: "All Categories", icon: "square.grid.2x2.fill",
              count: allTools.count)
            Divider().padding(.vertical, 4).opacity(0.45)
            ForEach(categories, id: \.self) { cat in
              let cnt = allTools.filter { $0.category == cat }.count
              categoryRow(id: cat, title: cat, icon: Self.icon(for: cat), count: cnt)
            }
          }
          .padding(8)
        }
        .frame(width: 248)
        .frame(maxHeight: .infinity)
        .glass(13, 0.035)

        // Right Scrollable Tools List
        ScrollViewReader { proxy in
          ScrollView(.vertical, showsIndicators: true) {
            if groupedTools.isEmpty {
              HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
                Text("No tools match \"\(search)\"")
                  .font(.system(size: 13)).foregroundStyle(Color.muted)
                Spacer()
                Button("Clear") { search = "" }
                  .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.neon)
              }
              .padding(16)
              .glass(12, 0.035)
            } else {
              VStack(alignment: .leading, spacing: 20) {
                ForEach(groupedTools, id: \.category) { section in
                  VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                      Image(systemName: Self.icon(for: section.category))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.neon)
                      Cap(section.category)
                      Text("\(section.items.count)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.neon)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.neon.opacity(0.13), in: Capsule())
                      Spacer()
                    }
                    LazyVGrid(
                      columns: [GridItem(.adaptive(minimum: 250, maximum: 460), spacing: 10)],
                      spacing: 10
                    ) {
                      ForEach(section.items) { tool in
                        Button {
                          guard store.labToolsReady else { return }
                          highlightedToolID = tool.id
                          store.launchTool(tool)
                        } label: {
                          HStack(spacing: 11) {
                            ToolLogo(tool: tool, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                              Text(tool.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                              Text(tool.summary)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color.muted)
                                .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: store.labToolsReady ? "apple.terminal" : "lock.fill")
                              .font(.system(size: 12, weight: .medium))
                              .foregroundStyle(
                                highlightedToolID == tool.id ? Color.neon : Color.muted)
                          }
                          .padding(.horizontal, 12)
                          .padding(.vertical, 10)
                          .frame(maxWidth: .infinity, alignment: .leading)
                          .modifier(Highlight(active: highlightedToolID == tool.id))
                        }
                        .disabled(!store.labToolsReady)
                        .opacity(store.labToolsReady ? 1 : 0.56)
                        .id(tool.id)
                        .help(store.labToolsReady ? "Open interactive \(tool.name) session" : "Download the sandbox above to enable tools")
                      }
                    }
                  }
                }
              }
              .padding(.trailing, 6)
              .padding(.bottom, 16)
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .onAppear {
            if let id = highlightedToolID {
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                withAnimation(.easeOut(duration: 0.25)) {
                  proxy.scrollTo(id, anchor: .center)
                }
              }
            }
          }
          .onChange(of: highlightedToolID) { _, id in
            if let id {
              withAnimation(.easeOut(duration: 0.25)) {
                proxy.scrollTo(id, anchor: .center)
              }
            }
          }
        }
      }
      .frame(maxHeight: .infinity)
    }
    .frame(maxHeight: .infinity, alignment: .top)
    .onChange(of: mode) { _, _ in
      search = ""
    }
  }

  private func categoryRow(id: String, title: String, icon: String, count: Int) -> some View {
    let active = category == id
    return Button {
      category = id
    } label: {
      HStack(spacing: 9) {
        Image(systemName: icon)
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(active ? Color.neon : Color.muted)
          .frame(width: 18)
        Text(title)
          .font(.system(size: 12, weight: active ? .semibold : .medium))
          .foregroundStyle(active ? .white : Color.muted)
          .lineLimit(1)
          .truncationMode(.tail)
        Spacer(minLength: 4)
        Text("\(count)")
          .font(.system(size: 9.5, weight: .bold, design: .monospaced))
          .foregroundStyle(active ? Color.neon : .white.opacity(0.45))
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(
            (active ? Color.neon : Color.white).opacity(active ? 0.16 : 0.06),
            in: Capsule())
      }
      .padding(.horizontal, 10)
      .frame(height: 34)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        active ? Color.neon.opacity(0.13) : Color.clear,
        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .stroke(active ? Color.neon.opacity(0.32) : .clear, lineWidth: 0.8))
    }
  }
}
