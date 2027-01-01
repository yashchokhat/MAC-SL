// MAC-SL Native Apple Virtualization.framework Runner (msl-vz)
// Zero-dependency Swift binary signed with `com.apple.security.virtualization`.
// Boots ARM64 Linux directly via VZEFIBootLoader + VirtioBlock + VirtioFS + VirtioNet
// (or hardware air-gapped private mode) + VirtioBalloon + VirtioSocket + VirtioConsole
// + Live SCDynamicStore Host DNS Proxy (host.docker.internal / host.macsl.internal).
import Darwin
import Foundation
import SystemConfiguration
import Virtualization

struct NativeMount: Decodable {
  let tag: String
  let hostPath: String
  let readOnly: Bool
}

struct NativeConfig: Decodable {
  let name: String
  let template: String
  let cpus: Int
  let ramGiB: Int
  let diskGiB: Int
  let rosetta: Bool
  let nested: Bool
  let gui: Bool?
  let network: String?
  let macAddress: String?
  let dns: [String]?
  let mounts: [NativeMount]?
  let balloon: Bool?
  let audio: Bool?
  let displayWidth: Int?
  let displayHeight: Int?
  let hostAliases: Bool?
}

private let forbiddenMountRoots: Set<String> = [
  "/", "/System", "/usr", "/bin", "/sbin", "/etc", "/var", "/private",
]

private func isValidMountTag(_ tag: String) -> Bool {
  guard !tag.isEmpty, tag.utf8.count <= 36 else { return false }
  return tag.utf8.allSatisfy { b in
    (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 95 || b == 45
  }
}

private func validateHostMountPath(_ raw: String) -> URL? {
  guard raw.hasPrefix("/"), !raw.contains("\0") else { return nil }
  let url = URL(fileURLWithPath: raw).standardizedFileURL
  let path = url.path
  if forbiddenMountRoots.contains(path) { return nil }
  if raw.split(separator: "/").contains("..") { return nil }
  var st = stat()
  guard lstat(raw, &st) == 0 else { return nil }
  let mode = st.st_mode & S_IFMT
  if mode == S_IFLNK || mode != S_IFDIR { return nil }
  return url
}

private func isValidIPv4(_ s: String) -> Bool {
  var addr = in_addr()
  return inet_pton(AF_INET, s, &addr) == 1
}

private func ipv4Bytes(_ s: String) -> [UInt8]? {
  var addr = in_addr()
  guard inet_pton(AF_INET, s, &addr) == 1 else { return nil }
  return withUnsafeBytes(of: &addr.s_addr) { Array($0) }
}

func detectHostGatewayIP() -> String {
  var ifaddr: UnsafeMutablePointer<ifaddrs>?
  guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "192.168.64.1" }
  defer { freeifaddrs(ifaddr) }
  var cur: UnsafeMutablePointer<ifaddrs>? = first
  while let iface = cur?.pointee {
    let name = String(cString: iface.ifa_name)
    if name == "bridge100", let sa = iface.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
      var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
      var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
      if inet_ntop(AF_INET, &addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
        return String(cString: buf)
      }
    }
    cur = iface.ifa_next
  }
  return "192.168.64.1"
}

func readSystemDNSServers() -> [String] {
  var found = [String]()
  if let store = SCDynamicStoreCreate(nil, "macsl.dns.read" as CFString, nil, nil),
    let raw = SCDynamicStoreCopyValue(store, "State:/Network/Global/DNS" as CFString)
      as? [String: Any],
    let addrs = raw["ServerAddresses"] as? [String]
  {
    for a in addrs where isValidIPv4(a) && !found.contains(a) {
      found.append(a)
    }
  }
  if found.isEmpty, let resolv = try? String(contentsOfFile: "/etc/resolv.conf", encoding: .utf8) {
    for line in resolv.split(separator: "\n") {
      let parts = line.trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0.isWhitespace })
      if parts.count >= 2, parts[0] == "nameserver" {
        let ip = String(parts[1])
        if isValidIPv4(ip) && !found.contains(ip) { found.append(ip) }
      }
    }
  }
  return found
}

// Watches macOS SystemConfiguration for live Wi-Fi / VPN / DNS resolver changes.
final class HostDNSMonitor {
  private var store: SCDynamicStore?
  private let queue = DispatchQueue(label: "macsl.vz.dns.monitor")
  private let onChange: ([String]) -> Void

  init(onChange: @escaping ([String]) -> Void) {
    self.onChange = onChange
  }

  func start() {
    var ctx = SCDynamicStoreContext(
      version: 0,
      info: Unmanaged.passUnretained(self).toOpaque(),
      retain: nil,
      release: nil,
      copyDescription: nil)
    let callback: SCDynamicStoreCallBack = { _, _, info in
      guard let info else { return }
      let mon = Unmanaged<HostDNSMonitor>.fromOpaque(info).takeUnretainedValue()
      let servers = readSystemDNSServers()
      mon.onChange(servers)
    }
    guard let s = SCDynamicStoreCreate(nil, "macsl.vz.dns.watch" as CFString, callback, &ctx) else {
      return
    }
    let keys = ["State:/Network/Global/DNS", "State:/Network/Global/IPv4"] as CFArray
    SCDynamicStoreSetNotificationKeys(s, keys, nil)
    SCDynamicStoreSetDispatchQueue(s, queue)
    store = s
  }

  func stop() {
    if let s = store {
      SCDynamicStoreSetDispatchQueue(s, nil)
      store = nil
    }
  }
}

private func parseDNSQuestion(_ packet: [UInt8]) -> (name: String, qtype: UInt16, qclass: UInt16, end: Int)? {
  guard packet.count >= 17 else { return nil }
  let qdcount = (UInt16(packet[4]) << 8) | UInt16(packet[5])
  guard qdcount >= 1 else { return nil }
  var off = 12
  var labels = [String]()
  while off < packet.count {
    let len = Int(packet[off])
    off += 1
    if len == 0 { break }
    // Reject compressed pointers in question section
    if len & 0xC0 != 0 || off + len > packet.count { return nil }
    if let part = String(bytes: packet[off..<off + len], encoding: .utf8) {
      labels.append(part)
    } else {
      return nil
    }
    off += len
  }
  guard off + 4 <= packet.count else { return nil }
  let qtype = (UInt16(packet[off]) << 8) | UInt16(packet[off + 1])
  let qclass = (UInt16(packet[off + 2]) << 8) | UInt16(packet[off + 3])
  return (labels.joined(separator: ".").lowercased(), qtype, qclass, off + 4)
}

private func buildARecordReply(query: [UInt8], questionEnd: Int, ip: String) -> [UInt8]? {
  guard let octets = ipv4Bytes(ip), octets.count == 4, questionEnd <= query.count else {
    return nil
  }
  var resp = [UInt8]()
  resp.reserveCapacity(questionEnd + 16)
  // Transaction ID
  resp.append(query[0])
  resp.append(query[1])
  // Flags: QR=1, AA=1, RD=1, RA=1, RCODE=0
  resp.append(contentsOf: [0x85, 0x80])
  // QDCOUNT=1, ANCOUNT=1, NSCOUNT=0, ARCOUNT=0
  resp.append(contentsOf: [0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00])
  // Original question section
  resp.append(contentsOf: query[12..<questionEnd])
  // Answer: pointer to qname (0xC00C), TYPE A, CLASS IN, TTL 30s, RDLENGTH 4, IPv4 bytes
  resp.append(contentsOf: [
    0xC0, 0x0C,
    0x00, 0x01,
    0x00, 0x01,
    0x00, 0x00, 0x00, 0x1E,
    0x00, 0x04,
  ])
  resp.append(contentsOf: octets)
  return resp
}

private func buildServFailReply(query: [UInt8]) -> [UInt8] {
  var resp = query.count >= 12 ? Array(query[0..<12]) : [UInt8](repeating: 0, count: 12)
  resp[2] = 0x81
  resp[3] = 0x82
  resp[6] = 0; resp[7] = 0; resp[8] = 0; resp[9] = 0; resp[10] = 0; resp[11] = 0
  return resp
}

// Lightweight host DNS proxy with live upstream updates & host alias synthesis.
// Serves both loopback UDP (`127.0.0.1:0`) and vsock port `5353` (RFC 1035 2-byte length prefix).
final class HostDNSProxy: NSObject, VZVirtioSocketListenerDelegate {
  static let vsockPort: UInt32 = 5353
  private let lock = NSLock()
  private var upstreams: [String]
  private var gatewayIP: String
  private let stateURL: URL?
  private var udpFD: Int32 = -1
  private var running = false
  private(set) var udpPort: UInt16 = 0
  private let pinnedDNS: Bool
  private let hostAliases: Bool

  init(
    gatewayIP: String, upstreams: [String], pinnedDNS: Bool, stateURL: URL?,
    hostAliases: Bool = true
  ) {
    self.gatewayIP = gatewayIP
    self.upstreams = upstreams
    self.pinnedDNS = pinnedDNS
    self.stateURL = stateURL
    self.hostAliases = hostAliases
    super.init()
  }

  var currentUpstreams: [String] {
    lock.lock()
    defer { lock.unlock() }
    return upstreams
  }

  var currentGatewayIP: String {
    lock.lock()
    defer { lock.unlock() }
    return gatewayIP
  }

  func updateUpstreams(_ newUpstreams: [String], gateway: String? = nil) {
    lock.lock()
    if !pinnedDNS {
      upstreams = newUpstreams.filter(isValidIPv4)
    }
    if let gw = gateway, isValidIPv4(gw) {
      gatewayIP = gw
    }
    let snapshotUp = upstreams
    let snapshotGW = gatewayIP
    let port = udpPort
    lock.unlock()
    persistState(gateway: snapshotGW, upstreams: snapshotUp, port: port)
  }

  private func persistState(gateway: String, upstreams: [String], port: UInt16) {
    guard let url = stateURL else { return }
    let payload: [String: Any] = [
      "gateway": gateway,
      "upstreams": upstreams,
      "udpPort": Int(port),
      "vsockPort": Int(Self.vsockPort),
      "updatedAt": Int(Date().timeIntervalSince1970),
    ]
    if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]) {
      try? data.write(to: url, options: .atomic)
      chmod(url.path, 0o600)
    }
  }

  func startUDP() throws {
    let fd = socket(AF_INET, SOCK_DGRAM, 0)
    guard fd >= 0 else { throw POSIXError(.EIO) }
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    let bound = withUnsafePointer(to: &addr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
        Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard bound == 0 else {
      close(fd)
      throw POSIXError(.EADDRINUSE)
    }
    var actual = sockaddr_in()
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    let got = withUnsafeMutablePointer(to: &actual) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
        getsockname(fd, sockPtr, &len)
      }
    }
    guard got == 0 else {
      close(fd)
      throw POSIXError(.EIO)
    }
    udpPort = UInt16(bigEndian: actual.sin_port)
    udpFD = fd
    running = true
    persistState(gateway: currentGatewayIP, upstreams: currentUpstreams, port: udpPort)

    DispatchQueue.global(qos: .utility).async { [weak self] in
      guard let self else { return }
      var buf = [UInt8](repeating: 0, count: 4096)
      while self.running && self.udpFD >= 0 {
        var client = sockaddr_in()
        var clen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let n = withUnsafeMutablePointer(to: &client) { ptr in
          ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
            recvfrom(self.udpFD, &buf, buf.count, 0, sockPtr, &clen)
          }
        }
        if n <= 0 { break }
        let query = Array(buf[0..<n])
        let reply = self.handleQuery(query)
        reply.withUnsafeBytes { raw in
          guard let base = raw.baseAddress else { return }
          withUnsafePointer(to: &client) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
              _ = sendto(self.udpFD, base, raw.count, 0, sockPtr, clen)
            }
          }
        }
      }
    }
  }

  func stop() {
    running = false
    if udpFD >= 0 {
      close(udpFD)
      udpFD = -1
    }
  }

  func handleQuery(_ query: [UInt8]) -> [UInt8] {
    guard let q = parseDNSQuestion(query) else {
      return buildServFailReply(query: query)
    }
    if hostAliases && q.qtype == 1 && q.qclass == 1
      && (q.name == "host.docker.internal" || q.name == "host.macsl.internal")
    {
      if let reply = buildARecordReply(query: query, questionEnd: q.end, ip: currentGatewayIP) {
        return reply
      }
    }
    let servers = currentUpstreams
    for server in servers {
      if let forwarded = forwardUDP(query: query, to: server) {
        return forwarded
      }
    }
    return buildServFailReply(query: query)
  }

  private func forwardUDP(query: [UInt8], to ip: String) -> [UInt8]? {
    let fd = socket(AF_INET, SOCK_DGRAM, 0)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var tv = timeval(tv_sec: 2, tv_usec: 500_000)
    _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    var target = sockaddr_in()
    target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    target.sin_family = sa_family_t(AF_INET)
    target.sin_port = UInt16(53).bigEndian
    guard inet_pton(AF_INET, ip, &target.sin_addr) == 1 else { return nil }
    let sent = query.withUnsafeBytes { raw -> Int in
      guard let base = raw.baseAddress else { return -1 }
      return withUnsafePointer(to: &target) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
          sendto(fd, base, raw.count, 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
      }
    }
    guard sent == query.count else { return nil }
    var buf = [UInt8](repeating: 0, count: 4096)
    let n = recv(fd, &buf, buf.count, 0)
    guard n > 0 else { return nil }
    return Array(buf[0..<n])
  }

  func listener(
    _ listener: VZVirtioSocketListener,
    shouldAcceptNewConnection connection: VZVirtioSocketConnection,
    from socketDevice: VZVirtioSocketDevice
  ) -> Bool {
    DispatchQueue.global(qos: .utility).async { [weak self] in
      guard let self else {
        connection.close()
        return
      }
      let fd = connection.fileDescriptor
      defer { connection.close() }
      while self.running {
        var lenBuf = [UInt8](repeating: 0, count: 2)
        if !readExact(fd: fd, into: &lenBuf, count: 2) { break }
        let msgLen = (Int(lenBuf[0]) << 8) | Int(lenBuf[1])
        guard msgLen >= 12 && msgLen <= 4096 else { break }
        var query = [UInt8](repeating: 0, count: msgLen)
        if !readExact(fd: fd, into: &query, count: msgLen) { break }
        let reply = self.handleQuery(query)
        let rLen = reply.count
        var frame = [UInt8](repeating: 0, count: 2 + rLen)
        frame[0] = UInt8((rLen >> 8) & 0xFF)
        frame[1] = UInt8(rLen & 0xFF)
        frame.replaceSubrange(2..<(2 + rLen), with: reply)
        if !writeAll(fd: fd, bytes: frame) { break }
      }
    }
    return true
  }
}

private func readExact(fd: Int32, into buf: inout [UInt8], count: Int) -> Bool {
  var readTotal = 0
  while readTotal < count {
    let n = buf.withUnsafeMutableBytes { raw -> Int in
      guard let base = raw.baseAddress else { return -1 }
      return Darwin.read(fd, base.advanced(by: readTotal), count - readTotal)
    }
    if n <= 0 { return false }
    readTotal += n
  }
  return true
}

private func writeAll(fd: Int32, bytes: [UInt8]) -> Bool {
  var written = 0
  while written < bytes.count {
    let n = bytes.withUnsafeBytes { raw -> Int in
      guard let base = raw.baseAddress else { return -1 }
      return Darwin.write(fd, base.advanced(by: written), bytes.count - written)
    }
    if n <= 0 { return false }
    written += n
  }
  return true
}

private func buildDNSQueryPacket(id: UInt16, hostname: String) -> [UInt8] {
  var pkt = [
    UInt8((id >> 8) & 0xFF), UInt8(id & 0xFF),
    0x01, 0x00,  // RD=1
    0x00, 0x01,  // QDCOUNT=1
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  ]
  for label in hostname.split(separator: ".") {
    let bytes = Array(label.utf8)
    pkt.append(UInt8(bytes.count))
    pkt.append(contentsOf: bytes)
  }
  pkt.append(0x00)
  pkt.append(contentsOf: [0x00, 0x01, 0x00, 0x01])  // QTYPE=A, QCLASS=IN
  return pkt
}

private func runDNSCheck() -> Int32 {
  let gw = detectHostGatewayIP()
  let systemDNS = readSystemDNSServers()
  let proxy = HostDNSProxy(gatewayIP: gw, upstreams: systemDNS, pinnedDNS: false, stateURL: nil)
  do {
    try proxy.startUDP()
  } catch {
    fputs("DNS proxy start failed: \(error.localizedDescription)\n", stderr)
    return 1
  }
  defer { proxy.stop() }

  guard let expectedBytes = ipv4Bytes(gw) else {
    fputs("Invalid detected gateway IP: \(gw)\n", stderr)
    return 1
  }

  let fd = socket(AF_INET, SOCK_DGRAM, 0)
  guard fd >= 0 else { return 1 }
  defer { close(fd) }
  var tv = timeval(tv_sec: 2, tv_usec: 0)
  _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

  var target = sockaddr_in()
  target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
  target.sin_family = sa_family_t(AF_INET)
  target.sin_port = proxy.udpPort.bigEndian
  target.sin_addr.s_addr = inet_addr("127.0.0.1")

  for (idx, host) in ["host.docker.internal", "host.macsl.internal"].enumerated() {
    let query = buildDNSQueryPacket(id: UInt16(0x1234 + idx), hostname: host)
    _ = query.withUnsafeBytes { raw in
      withUnsafePointer(to: &target) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
          sendto(fd, raw.baseAddress, raw.count, 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
      }
    }
    var buf = [UInt8](repeating: 0, count: 512)
    let n = recv(fd, &buf, buf.count, 0)
    guard n >= 28, buf[0] == query[0], buf[1] == query[1], buf[7] == 1 else {
      fputs("DNS alias query failed for \(host)\n", stderr)
      return 1
    }
    let replyIP = Array(buf[(n - 4)..<n])
    guard replyIP == expectedBytes else {
      fputs("DNS alias IP mismatch for \(host)\n", stderr)
      return 1
    }
  }

  // Verify live upstream update propagation
  let monitor = HostDNSMonitor { _ in }
  monitor.start()
  defer { monitor.stop() }
  proxy.updateUpstreams(["1.1.1.1", "8.8.8.8"])
  guard proxy.currentUpstreams == ["1.1.1.1", "8.8.8.8"] else {
    fputs("DNS proxy failed to apply live upstream update\n", stderr)
    return 1
  }

  print("DNS_PROXY_OK\tgateway=\(gw)\tupstreams=\(systemDNS.count)\tudpPort=\(proxy.udpPort)")
  return 0
}

final class ConsoleBridge {
  let guestToHost = Pipe()
  let hostToGuest = Pipe()
  private var listenFD: Int32 = -1
  private var clientFD: Int32 = -1
  private let lock = NSLock()
  private let socketPath: String

  init(socketPath: String) {
    self.socketPath = socketPath
  }

  func start() throws {
    unlink(socketPath)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw POSIXError(.EIO) }
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
    guard socketPath.utf8.count < maxLen else {
      close(fd)
      throw POSIXError(.ENAMETOOLONG)
    }
    withUnsafeMutableBytes(of: &addr.sun_path) { buf in
      socketPath.utf8.enumerated().forEach { i, b in buf[i] = b }
    }
    let bindResult = withUnsafePointer(to: &addr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
        bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard bindResult == 0, listen(fd, 4) == 0 else {
      close(fd)
      throw POSIXError(.EADDRINUSE)
    }
    chmod(socketPath, 0o600)
    listenFD = fd

    guestToHost.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let data = handle.availableData
      guard !data.isEmpty, let self else { return }
      self.lock.lock()
      let cfd = self.clientFD
      self.lock.unlock()
      if cfd >= 0 {
        data.withUnsafeBytes { raw in
          if let base = raw.baseAddress { _ = Darwin.write(cfd, base, raw.count) }
        }
      }
    }

    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      guard let self else { return }
      while self.listenFD >= 0 {
        let cfd = accept(self.listenFD, nil, nil)
        if cfd < 0 { break }
        self.lock.lock()
        if self.clientFD >= 0 { close(self.clientFD) }
        self.clientFD = cfd
        self.lock.unlock()
        var buf = [UInt8](repeating: 0, count: 1024)
        while true {
          let n = Darwin.read(cfd, &buf, buf.count)
          if n <= 0 { break }
          try? self.hostToGuest.fileHandleForWriting.write(contentsOf: Data(buf[..<n]))
        }
        self.lock.lock()
        if self.clientFD == cfd { self.clientFD = -1 }
        self.lock.unlock()
        close(cfd)
      }
    }
  }

  func stop() {
    guestToHost.fileHandleForReading.readabilityHandler = nil
    lock.lock()
    if clientFD >= 0 { close(clientFD); clientFD = -1 }
    lock.unlock()
    if listenFD >= 0 { close(listenFD); listenFD = -1 }
    unlink(socketPath)
  }
}

final class RunnerDelegate: NSObject, VZVirtualMachineDelegate {
  let onStop: (Error?) -> Void
  init(onStop: @escaping (Error?) -> Void) { self.onStop = onStop }
  func guestDidStop(_ virtualMachine: VZVirtualMachine) { onStop(nil) }
  func virtualMachine(_ virtualMachine: VZVirtualMachine, didStopWithError error: Error) {
    onStop(error)
  }
}

private func resolvePersistentMAC(dir: URL, configured: String?) throws -> VZMACAddress {
  if let raw = configured, let parsed = VZMACAddress(string: raw) {
    return parsed
  }
  let macURL = dir.appendingPathComponent("mac-address")
  if let text = try? String(contentsOf: macURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
    let existing = VZMACAddress(string: text)
  {
    return existing
  }
  let fresh = VZMACAddress.randomLocallyAdministered()
  try Data((fresh.string + "\n").utf8).write(to: macURL, options: .atomic)
  chmod(macURL.path, 0o600)
  return fresh
}

func buildVMConfig(dir: URL, cfg: NativeConfig, bridge: ConsoleBridge) throws
  -> VZVirtualMachineConfiguration
{
  let vm = VZVirtualMachineConfiguration()
  vm.cpuCount = max(
    VZVirtualMachineConfiguration.minimumAllowedCPUCount,
    min(cfg.cpus, VZVirtualMachineConfiguration.maximumAllowedCPUCount))
  vm.memorySize = max(
    VZVirtualMachineConfiguration.minimumAllowedMemorySize,
    min(
      UInt64(cfg.ramGiB) * 1024 * 1024 * 1024,
      VZVirtualMachineConfiguration.maximumAllowedMemorySize))

  // Platform with persistent MachineIdentifier
  let platform = VZGenericPlatformConfiguration()
  let idURL = dir.appendingPathComponent("machine-id")
  if let data = try? Data(contentsOf: idURL),
    let existing = VZGenericMachineIdentifier(dataRepresentation: data)
  {
    platform.machineIdentifier = existing
  } else {
    let fresh = VZGenericMachineIdentifier()
    try fresh.dataRepresentation.write(to: idURL)
    platform.machineIdentifier = fresh
  }
  if #available(macOS 15.0, *), cfg.nested, VZGenericPlatformConfiguration.isNestedVirtualizationSupported {
    platform.isNestedVirtualizationEnabled = true
  }
  vm.platform = platform

  // UEFI Bootloader with persistent NVRAM variable store
  let boot = VZEFIBootLoader()
  let efiURL = dir.appendingPathComponent("efi-vars.fd")
  if FileManager.default.fileExists(atPath: efiURL.path) {
    boot.variableStore = VZEFIVariableStore(url: efiURL)
  } else {
    boot.variableStore = try VZEFIVariableStore(creatingVariableStoreAt: efiURL)
  }
  vm.bootLoader = boot

  // Storage: sparse disk.raw (RW) + cloud-init seed.iso (RO)
  var storage = [VZStorageDeviceConfiguration]()
  let diskURL = dir.appendingPathComponent("disk.raw")
  storage.append(
    VZVirtioBlockDeviceConfiguration(
      attachment: try VZDiskImageStorageDeviceAttachment(url: diskURL, readOnly: false)))
  let seedURL = dir.appendingPathComponent("seed.iso")
  if FileManager.default.fileExists(atPath: seedURL.path) {
    storage.append(
      VZVirtioBlockDeviceConfiguration(
        attachment: try VZDiskImageStorageDeviceAttachment(url: seedURL, readOnly: true)))
  }
  vm.storageDevices = storage

  // Networking: internet (NAT with persistent MAC) OR private (hardware air-gap: blackhole socketpair, zero NAT/LAN/host route)
  if cfg.network == "private" {
    var fds: [Int32] = [-1, -1]
    if socketpair(AF_UNIX, SOCK_DGRAM, 0, &fds) == 0 {
      let guestFD = fds[0]
      let sinkFD = fds[1]
      // Drain and discard any transmitted frames so the socket buffer never blocks
      // and no packet can ever reach the host, LAN, or internet.
      DispatchQueue.global(qos: .background).async {
        var trash = [UInt8](repeating: 0, count: 2048)
        while Darwin.read(sinkFD, &trash, trash.count) > 0 {}
        close(sinkFD)
      }
      let net = VZVirtioNetworkDeviceConfiguration()
      net.macAddress = try resolvePersistentMAC(dir: dir, configured: cfg.macAddress)
      net.attachment = VZFileHandleNetworkDeviceAttachment(
        fileHandle: FileHandle(fileDescriptor: guestFD, closeOnDealloc: true))
      vm.networkDevices = [net]
    }
  } else {
    let net = VZVirtioNetworkDeviceConfiguration()
    net.macAddress = try resolvePersistentMAC(dir: dir, configured: cfg.macAddress)
    net.attachment = VZNATNetworkDeviceAttachment()
    vm.networkDevices = [net]
  }
  vm.entropyDevices = [VZVirtioEntropyDeviceConfiguration()]
  if cfg.balloon ?? true {
    vm.memoryBalloonDevices = [VZVirtioTraditionalMemoryBalloonDeviceConfiguration()]
  }
  vm.socketDevices = [VZVirtioSocketDeviceConfiguration()]

  // Zero-SSH VirtioConsole Serial Port
  let serial = VZVirtioConsoleDeviceSerialPortConfiguration()
  serial.attachment = VZFileHandleSerialPortAttachment(
    fileHandleForReading: bridge.hostToGuest.fileHandleForReading,
    fileHandleForWriting: bridge.guestToHost.fileHandleForWriting)
  vm.serialPorts = [serial]

  // Optional native Apple Virtualization GUI display, keyboard, pointer & audio
  if cfg.gui == true {
    let w = max(800, min(3840, cfg.displayWidth ?? 1920))
    let h = max(600, min(2160, cfg.displayHeight ?? 1200))
    let gfx = VZVirtioGraphicsDeviceConfiguration()
    gfx.scanouts = [VZVirtioGraphicsScanoutConfiguration(widthInPixels: w, heightInPixels: h)]
    vm.graphicsDevices = [gfx]
    vm.keyboards = [VZUSBKeyboardConfiguration()]
    vm.pointingDevices = [VZUSBScreenCoordinatePointingDeviceConfiguration()]
    if cfg.audio ?? true {
      let audio = VZVirtioSoundDeviceConfiguration()
      let output = VZVirtioSoundDeviceOutputStreamConfiguration()
      output.sink = VZHostAudioOutputStreamSink()
      audio.streams = [output]
      vm.audioDevices = [audio]
    }
  }

  // VirtioFS directory shares: optional Rosetta + macsl-runtime (msl-guest) + validated shared project folders
  var shares = [VZDirectorySharingDeviceConfiguration]()
  if cfg.rosetta, VZLinuxRosettaDirectoryShare.availability == .installed {
    let rosetta = try VZLinuxRosettaDirectoryShare()
    let fs = VZVirtioFileSystemDeviceConfiguration(tag: "rosetta")
    fs.share = rosetta
    shares.append(fs)
  }
  let rtDir = dir.appendingPathComponent("runtime")
  if let rtValid = validateHostMountPath(rtDir.path) {
    let fs = VZVirtioFileSystemDeviceConfiguration(tag: "macsl-runtime")
    fs.share = VZSingleDirectoryShare(directory: VZSharedDirectory(url: rtValid, readOnly: true))
    shares.append(fs)
  }
  for mount in cfg.mounts ?? [] {
    guard isValidMountTag(mount.tag), let url = validateHostMountPath(mount.hostPath) else {
      throw NSError(
        domain: "MAC-SL-VZ", code: 22,
        userInfo: [NSLocalizedDescriptionKey: "Invalid VirtioFS mount '\(mount.tag)'"])
    }
    let fs = VZVirtioFileSystemDeviceConfiguration(tag: mount.tag)
    fs.share = VZSingleDirectoryShare(directory: VZSharedDirectory(url: url, readOnly: mount.readOnly))
    shares.append(fs)
  }
  vm.directorySharingDevices = shares

  try vm.validate()
  return vm
}

// Bridges local Unix socket `agent.sock` <-> guest AF_VSOCK port 5000 (unlimited concurrent streams).
final class AgentVsockBridge {
  static let vsockPort: UInt32 = 5000
  private let socketPath: String
  private let vm: VZVirtualMachine
  private let vmQueue: DispatchQueue
  private var listenFD: Int32 = -1
  private var running = false

  init(socketPath: String, vm: VZVirtualMachine, vmQueue: DispatchQueue) {
    self.socketPath = socketPath
    self.vm = vm
    self.vmQueue = vmQueue
  }

  func start() throws {
    unlink(socketPath)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw POSIXError(.EIO) }
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
    guard socketPath.utf8.count < maxLen else {
      close(fd)
      throw POSIXError(.ENAMETOOLONG)
    }
    withUnsafeMutableBytes(of: &addr.sun_path) { buf in
      socketPath.utf8.enumerated().forEach { i, b in buf[i] = b }
    }
    let ok = withUnsafePointer(to: &addr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
        Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard ok == 0, Darwin.listen(fd, 64) == 0 else {
      close(fd)
      throw POSIXError(.EADDRINUSE)
    }
    chmod(socketPath, 0o600)
    listenFD = fd
    running = true
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      guard let self else { return }
      while self.running && self.listenFD >= 0 {
        let cfd = accept(self.listenFD, nil, nil)
        if cfd < 0 { break }
        self.bridgeClient(cfd)
      }
    }
  }

  private func bridgeClient(_ cfd: Int32) {
    vmQueue.async { [weak self] in
      guard let self, let sockDev = self.vm.socketDevices.first as? VZVirtioSocketDevice else {
        close(cfd)
        return
      }
      sockDev.connect(toPort: Self.vsockPort) { result in
        switch result {
        case .success(let conn):
          let gfd = conn.fileDescriptor
          let group = DispatchGroup()
          group.enter()
          DispatchQueue.global(qos: .userInitiated).async {
            var buf = [UInt8](repeating: 0, count: 32768)
            while true {
              let n = Darwin.read(cfd, &buf, buf.count)
              if n <= 0 { break }
              if !writeAll(fd: gfd, bytes: Array(buf[0..<n])) { break }
            }
            shutdown(gfd, SHUT_WR)
            group.leave()
          }
          group.enter()
          DispatchQueue.global(qos: .userInitiated).async {
            var buf = [UInt8](repeating: 0, count: 32768)
            while true {
              let n = Darwin.read(gfd, &buf, buf.count)
              if n <= 0 { break }
              if !writeAll(fd: cfd, bytes: Array(buf[0..<n])) { break }
            }
            shutdown(cfd, SHUT_WR)
            group.leave()
          }
          group.notify(queue: DispatchQueue.global(qos: .utility)) {
            conn.close()
            close(cfd)
          }
        case .failure:
          close(cfd)
        }
      }
    }
  }

  func stop() {
    running = false
    if listenFD >= 0 {
      close(listenFD)
      listenFD = -1
    }
    unlink(socketPath)
  }
}

private func normalizeLeaseMAC(_ mac: String) -> String {
  mac.lowercased().split(separator: ":").map { seg in
    let s = String(seg)
    return s.count == 2 && s.hasPrefix("0") ? String(s.dropFirst()) : s
  }.joined(separator: ":")
}

private func findLeaseIP(vmName: String, mac: String) -> String? {
  guard let txt = try? String(contentsOfFile: "/var/db/dhcpd_leases", encoding: .utf8) else {
    return nil
  }
  let targetHW = "1,\(normalizeLeaseMAC(mac))"
  let targetName = vmName.lowercased()
  var best: (score: (UInt64, Int, Int), ip: String)?
  for block in txt.split(separator: "}") {
    var ip: String?
    var hw: String?
    var name: String?
    var leaseEpoch: UInt64 = 0
    for rawLine in block.split(separator: "\n") {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if let v = line.split(separator: "=", maxSplits: 1).dropFirst().first {
        let val = String(v).trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("ip_address=") {
          ip = val
        } else if line.hasPrefix("hw_address=") {
          hw = val.lowercased()
        } else if line.hasPrefix("name=") {
          name = val.lowercased()
        } else if line.hasPrefix("lease=") {
          let hex = val.hasPrefix("0x") || val.hasPrefix("0X") ? String(val.dropFirst(2)) : val
          leaseEpoch = UInt64(hex, radix: 16) ?? 0
        }
      }
    }
    if let ip, isValidIPv4(ip) {
      let nameMatch = name == targetName ? 1 : 0
      let hwMatch = hw == targetHW ? 1 : 0
      if nameMatch == 1 || hwMatch == 1 {
        let score = (leaseEpoch, nameMatch, hwMatch)
        if best == nil || score > best!.score {
          best = (score, ip)
        }
      }
    }
  }
  return best?.ip
}

// Watches /var/db/dhcpd_leases and keeps `ssh.config` fresh for VS Code Remote SSH & SSH fallback.
final class GuestLeaseWatcher {
  private let vmDir: URL
  private let vmName: String
  private let mac: String
  private var timer: DispatchSourceTimer?
  private let queue = DispatchQueue(label: "macsl.vz.lease")
  private var lastIP: String?

  init(vmDir: URL, vmName: String, mac: String) {
    self.vmDir = vmDir
    self.vmName = vmName
    self.mac = mac
  }

  func start() {
    let t = DispatchSource.makeTimerSource(queue: queue)
    t.schedule(deadline: .now() + 0.5, repeating: 1.5)
    t.setEventHandler { [weak self] in self?.poll() }
    t.resume()
    timer = t
  }

  private func poll() {
    guard let ip = findLeaseIP(vmName: vmName, mac: mac), ip != lastIP else { return }
    lastIP = ip
    let keyPath = vmDir.appendingPathComponent("id_ed25519").path
    let cfgPath = vmDir.appendingPathComponent("ssh.config")
    let cfg = """
    Host lima-\(vmName) macsl-\(vmName)
      HostName \(ip)
      User macsl
      Port 22
      IdentityFile \(keyPath)
      StrictHostKeyChecking no
      UserKnownHostsFile /dev/null
      IdentitiesOnly yes
      LogLevel ERROR
      ConnectTimeout 5

    """
    try? Data(cfg.utf8).write(to: cfgPath, options: .atomic)
    chmod(cfgPath.path, 0o600)
  }

  func stop() {
    timer?.cancel()
    timer = nil
  }
}

private func connectAgentSock(_ path: String) -> Int32 {
  let fd = socket(AF_UNIX, SOCK_STREAM, 0)
  guard fd >= 0 else { return -1 }
  var addr = sockaddr_un()
  addr.sun_family = sa_family_t(AF_UNIX)
  guard path.utf8.count < MemoryLayout.size(ofValue: addr.sun_path) else {
    close(fd)
    return -1
  }
  withUnsafeMutableBytes(of: &addr.sun_path) { buf in
    path.utf8.enumerated().forEach { i, b in buf[i] = b }
  }
  let ok = withUnsafePointer(to: &addr) { ptr in
    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
      connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
    }
  }
  if ok != 0 {
    close(fd)
    return -1
  }
  return fd
}

private func writeAgentFrame(fd: Int32, op: UInt8, payload: [UInt8]) -> Bool {
  var hdr = [UInt8](repeating: 0, count: 5)
  hdr[0] = op
  let len = UInt32(payload.count)
  hdr[1] = UInt8((len >> 24) & 0xFF)
  hdr[2] = UInt8((len >> 16) & 0xFF)
  hdr[3] = UInt8((len >> 8) & 0xFF)
  hdr[4] = UInt8(len & 0xFF)
  return writeAll(fd: fd, bytes: hdr) && (payload.isEmpty || writeAll(fd: fd, bytes: payload))
}

private func readAgentFrame(fd: Int32) -> (UInt8, [UInt8])? {
  var hdr = [UInt8](repeating: 0, count: 5)
  guard readExact(fd: fd, into: &hdr, count: 5) else { return nil }
  let len = (Int(hdr[1]) << 24) | (Int(hdr[2]) << 16) | (Int(hdr[3]) << 8) | Int(hdr[4])
  guard len >= 0 && len <= 1_048_576 else { return nil }
  var body = [UInt8](repeating: 0, count: len)
  if len > 0 && !readExact(fd: fd, into: &body, count: len) { return nil }
  return (hdr[0], body)
}

// Dual-stack (127.0.0.1 + [::1] TCP, 127.0.0.1 UDP) loopback port forwarder backed by msl-guest vsock.
final class VsockPortForwarder {
  private let portsFile: URL
  private let agentSockPath: String
  private let lock = NSLock()
  private var rules = [String: [Int32]]()  // "guest:host" -> [tcp4FD, tcp6FD, udp4FD]
  private var timer: DispatchSourceTimer?
  private let queue = DispatchQueue(label: "macsl.vz.ports")
  private var running = false

  init(portsFile: URL, agentSockPath: String) {
    self.portsFile = portsFile
    self.agentSockPath = agentSockPath
  }

  func start() {
    running = true
    reconcile()
    let t = DispatchSource.makeTimerSource(queue: queue)
    t.schedule(deadline: .now() + 1.5, repeating: 1.5)
    t.setEventHandler { [weak self] in self?.reconcile() }
    t.resume()
    timer = t
  }

  private func reconcile() {
    let reserved: Set<UInt16> = [22, 5901, 6080]
    var desired = [String: (UInt16, UInt16)]()
    if let txt = try? String(contentsOf: portsFile, encoding: .utf8) {
      for line in txt.split(separator: "\n") {
        let parts = line.trimmingCharacters(in: .whitespaces).split(separator: "\t")
        if parts.count >= 2, let gp = UInt16(parts[0]), let hp = UInt16(parts[1]),
          gp > 0, hp > 0, !reserved.contains(gp)
        {
          desired["\(gp):\(hp)"] = (gp, hp)
        }
      }
    }
    lock.lock()
    let removed = rules.keys.filter { desired[$0] == nil }
    for k in removed {
      rules.removeValue(forKey: k)?.forEach { close($0) }
    }
    let added = desired.filter { rules[$0.key] == nil }
    lock.unlock()

    for (key, pair) in added {
      let fds = startForwardRule(guestPort: pair.0, hostPort: pair.1)
      if !fds.isEmpty {
        lock.lock()
        if running { rules[key] = fds } else { fds.forEach { close($0) } }
        lock.unlock()
      }
    }
  }

  private func startForwardRule(guestPort: UInt16, hostPort: UInt16) -> [Int32] {
    var created = [Int32]()
    if let fd4 = bindTCP4(port: hostPort) {
      created.append(fd4)
      acceptLoopTCP(listenFD: fd4, isIPv6: false, guestPort: guestPort)
    }
    if let fd6 = bindTCP6(port: hostPort) {
      created.append(fd6)
      acceptLoopTCP(listenFD: fd6, isIPv6: true, guestPort: guestPort)
    }
    if let udp4 = bindUDP4(port: hostPort) {
      created.append(udp4)
      loopUDP(udpFD: udp4, guestPort: guestPort)
    }
    return created
  }

  private func bindTCP4(port: UInt16) -> Int32? {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var one: Int32 = 1
    _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    let ok = withUnsafePointer(to: &addr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
        Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard ok == 0, Darwin.listen(fd, 32) == 0 else { close(fd); return nil }
    return fd
  }

  private func bindTCP6(port: UInt16) -> Int32? {
    let fd = socket(AF_INET6, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var one: Int32 = 1
    _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
    _ = setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &one, socklen_t(MemoryLayout<Int32>.size))
    var addr = sockaddr_in6()
    addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
    addr.sin6_family = sa_family_t(AF_INET6)
    addr.sin6_port = port.bigEndian
    addr.sin6_addr = in6addr_loopback
    let ok = withUnsafePointer(to: &addr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
        Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in6>.size))
      }
    }
    guard ok == 0, Darwin.listen(fd, 32) == 0 else { close(fd); return nil }
    return fd
  }

  private func bindUDP4(port: UInt16) -> Int32? {
    let fd = socket(AF_INET, SOCK_DGRAM, 0)
    guard fd >= 0 else { return nil }
    var one: Int32 = 1
    _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    let ok = withUnsafePointer(to: &addr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
        Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard ok == 0 else { close(fd); return nil }
    return fd
  }

  private func acceptLoopTCP(listenFD: Int32, isIPv6: Bool, guestPort: UInt16) {
    let sockPath = agentSockPath
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      while self?.running == true {
        let cfd = accept(listenFD, nil, nil)
        if cfd < 0 { break }
        DispatchQueue.global(qos: .userInitiated).async {
          let afd = connectAgentSock(sockPath)
          guard afd >= 0 else { close(cfd); return }
          let payload: [UInt8] = [
            isIPv6 ? 1 : 0, UInt8((guestPort >> 8) & 0xFF), UInt8(guestPort & 0xFF),
          ]
          guard writeAgentFrame(fd: afd, op: 12, payload: payload),
            let (op, _) = readAgentFrame(fd: afd), op == 14
          else {
            close(afd); close(cfd); return
          }
          let group = DispatchGroup()
          group.enter()
          DispatchQueue.global(qos: .userInitiated).async {
            var buf = [UInt8](repeating: 0, count: 32768)
            while true {
              let n = Darwin.read(cfd, &buf, buf.count)
              if n <= 0 { break }
              if !writeAll(fd: afd, bytes: Array(buf[0..<n])) { break }
            }
            shutdown(afd, SHUT_WR)
            group.leave()
          }
          group.enter()
          DispatchQueue.global(qos: .userInitiated).async {
            var buf = [UInt8](repeating: 0, count: 32768)
            while true {
              let n = Darwin.read(afd, &buf, buf.count)
              if n <= 0 { break }
              if !writeAll(fd: cfd, bytes: Array(buf[0..<n])) { break }
            }
            shutdown(cfd, SHUT_WR)
            group.leave()
          }
          group.notify(queue: DispatchQueue.global(qos: .utility)) {
            close(afd); close(cfd)
          }
        }
      }
    }
  }

  private func loopUDP(udpFD: Int32, guestPort: UInt16) {
    let sockPath = agentSockPath
    DispatchQueue.global(qos: .utility).async { [weak self] in
      var buf = [UInt8](repeating: 0, count: 65507)
      while self?.running == true {
        var client = sockaddr_in()
        var clen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let n = withUnsafeMutablePointer(to: &client) { ptr in
          ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
            recvfrom(udpFD, &buf, buf.count, 0, sockPtr, &clen)
          }
        }
        if n <= 0 { break }
        let dgram = Array(buf[0..<n])
        let replyAddr = client
        let replyLen = clen
        DispatchQueue.global(qos: .utility).async {
          let afd = connectAgentSock(sockPath)
          guard afd >= 0 else { return }
          defer { close(afd) }
          var tv = timeval(tv_sec: 3, tv_usec: 0)
          _ = setsockopt(afd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
          let req: [UInt8] = [0, UInt8((guestPort >> 8) & 0xFF), UInt8(guestPort & 0xFF)]
          guard writeAgentFrame(fd: afd, op: 13, payload: req),
            let (op, _) = readAgentFrame(fd: afd), op == 14,
            writeAgentFrame(fd: afd, op: 16, payload: dgram),
            let (rop, rdata) = readAgentFrame(fd: afd), rop == 16
          else { return }
          rdata.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var addrCopy = replyAddr
            withUnsafePointer(to: &addrCopy) { ptr in
              ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                _ = sendto(udpFD, base, raw.count, 0, sockPtr, replyLen)
              }
            }
          }
        }
      }
    }
  }

  func stop() {
    running = false
    timer?.cancel()
    timer = nil
    lock.lock()
    for (_, fds) in rules {
      fds.forEach { close($0) }
    }
    rules.removeAll()
    lock.unlock()
  }
}

@main struct MSLVZMain {
  static func main() {
    signal(SIGPIPE, SIG_IGN)
    let args = CommandLine.arguments
    guard args.count >= 2 else {
      fputs("Usage: msl-vz check | dns-check | run <vm-dir>\n", stderr)
      exit(1)
    }
    if args[1] == "check" {
      let nested =
        if #available(macOS 15.0, *) {
          VZGenericPlatformConfiguration.isNestedVirtualizationSupported
        } else { false }
      let rosetta = VZLinuxRosettaDirectoryShare.availability == .installed
      print(
        "VZ_OK\tmaxCPU=\(VZVirtualMachineConfiguration.maximumAllowedCPUCount)\tmaxRAM=\(VZVirtualMachineConfiguration.maximumAllowedMemorySize / 1_073_741_824)\trosetta=\(rosetta)\tnested=\(nested)"
      )
      exit(0)
    }
    if args[1] == "dns-check" {
      exit(runDNSCheck())
    }
    guard args[1] == "run", args.count == 3 else {
      fputs("Usage: msl-vz check | dns-check | run <vm-dir>\n", stderr)
      exit(1)
    }
    let dir = URL(fileURLWithPath: args[2])
    let pidURL = dir.appendingPathComponent("vz.pid")
    let sockPath = dir.appendingPathComponent("console.sock").path
    let agentSockPath = dir.appendingPathComponent("agent.sock").path
    let bridge = ConsoleBridge(socketPath: sockPath)
    var dnsProxy: HostDNSProxy?
    var dnsMonitor: HostDNSMonitor?
    var dnsListener: VZVirtioSocketListener?
    var agentBridge: AgentVsockBridge?
    var leaseWatcher: GuestLeaseWatcher?
    var portForwarder: VsockPortForwarder?
    do {
      let data = try Data(contentsOf: dir.appendingPathComponent("config.json"))
      let cfg = try JSONDecoder().decode(NativeConfig.self, from: data)
      try bridge.start()
      let vmConfig = try buildVMConfig(dir: dir, cfg: cfg, bridge: bridge)
      let queue = DispatchQueue(label: "macsl.vz.vm")
      let vm = VZVirtualMachine(configuration: vmConfig, queue: queue)

      let aBridge = AgentVsockBridge(socketPath: agentSockPath, vm: vm, vmQueue: queue)
      try aBridge.start()
      agentBridge = aBridge

      // Ports file lives at ~/.mac-sl/<name>.ports (two levels above ~/.mac-sl/vz/<name>)
      let rootDir = dir.deletingLastPathComponent().deletingLastPathComponent()
      let portsFile = rootDir.appendingPathComponent("\(cfg.name).ports")
      let forwarder = VsockPortForwarder(portsFile: portsFile, agentSockPath: agentSockPath)
      forwarder.start()
      portForwarder = forwarder

      if cfg.network != "private" {
        if let macStr = (vmConfig.networkDevices.first as? VZVirtioNetworkDeviceConfiguration)?.macAddress.string {
          let lw = GuestLeaseWatcher(vmDir: dir, vmName: cfg.name, mac: macStr)
          lw.start()
          leaseWatcher = lw
        }
        let pinnedList = (cfg.dns ?? []).filter(isValidIPv4)
        let isPinned = !pinnedList.isEmpty
        let initialUpstreams = isPinned ? pinnedList : readSystemDNSServers()
        let proxy = HostDNSProxy(
          gatewayIP: detectHostGatewayIP(),
          upstreams: initialUpstreams,
          pinnedDNS: isPinned,
          stateURL: dir.appendingPathComponent("host-dns.json"),
          hostAliases: cfg.hostAliases ?? true)
        try proxy.startUDP()
        dnsProxy = proxy
        let mon = HostDNSMonitor { servers in
          proxy.updateUpstreams(servers, gateway: detectHostGatewayIP())
        }
        mon.start()
        dnsMonitor = mon
        let listener = VZVirtioSocketListener()
        listener.delegate = proxy
        dnsListener = listener
      }

      let cleanup = {
        portForwarder?.stop()
        leaseWatcher?.stop()
        agentBridge?.stop()
        dnsMonitor?.stop()
        dnsProxy?.stop()
        if let sockDev = vm.socketDevices.first as? VZVirtioSocketDevice, dnsListener != nil {
          sockDev.removeSocketListener(forPort: HostDNSProxy.vsockPort)
        }
        dnsListener = nil
        bridge.stop()
        try? FileManager.default.removeItem(at: pidURL)
      }
      let delegate = RunnerDelegate { err in
        cleanup()
        if let err {
          fputs("VZ stopped with error: \(err.localizedDescription)\n", stderr)
          exit(1)
        }
        exit(0)
      }
      vm.delegate = delegate

      let attachDNSVsock = {
        if let listener = dnsListener, let sockDev = vm.socketDevices.first as? VZVirtioSocketDevice {
          sockDev.setSocketListener(listener, forPort: HostDNSProxy.vsockPort)
        }
      }

      // Handle SIGTERM/SIGINT (ACPI stop), SIGUSR1 (pause+save), SIGUSR2 (balloon reclaim)
      signal(SIGTERM, SIG_IGN)
      signal(SIGINT, SIG_IGN)
      signal(SIGUSR1, SIG_IGN)
      signal(SIGUSR2, SIG_IGN)
      let sigTerm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: queue)
      let sigInt = DispatchSource.makeSignalSource(signal: SIGINT, queue: queue)
      let sigPause = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: queue)
      let sigReclaim = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: queue)
      let stateURL = dir.appendingPathComponent("state.vzm")
      let stopHandler = {
        if vm.canRequestStop {
          try? vm.requestStop()
          queue.asyncAfter(deadline: .now() + 12) {
            cleanup()
            exit(0)
          }
        } else {
          cleanup()
          exit(0)
        }
      }
      sigTerm.setEventHandler(handler: stopHandler)
      sigInt.setEventHandler(handler: stopHandler)
      sigPause.setEventHandler {
        if #available(macOS 14.0, *) {
          vm.pause { pauseResult in
            switch pauseResult {
            case .success:
              vm.saveMachineStateTo(url: stateURL) { saveErr in
                cleanup()
                if let saveErr {
                  fputs("VZ state save failed: \(saveErr.localizedDescription)\n", stderr)
                  exit(1)
                }
                print("VZ_PAUSED\t\(cfg.name)")
                fflush(stdout)
                exit(0)
              }
            case .failure(let err):
              fputs("VZ pause failed: \(err.localizedDescription)\n", stderr)
            }
          }
        } else {
          stopHandler()
        }
      }
      sigReclaim.setEventHandler {
        if let balloon = vm.memoryBalloonDevices.first
          as? VZVirtioTraditionalMemoryBalloonDevice
        {
          let floor = UInt64(512) * 1024 * 1024
          let half = vmConfig.memorySize / 2
          let target = max(floor, half)
          balloon.targetVirtualMachineMemorySize = target
          print("VZ_RECLAIMED\t\(target)")
          fflush(stdout)
        }
      }
      sigTerm.resume()
      sigInt.resume()
      sigPause.resume()
      sigReclaim.resume()

      try Data("\(getpid())\n".utf8).write(to: pidURL)
      queue.async {
        let coldStart = {
          vm.start { result in
            switch result {
            case .success:
              attachDNSVsock()
              print("VZ_RUNNING\t\(cfg.name)\t\(getpid())")
              fflush(stdout)
            case .failure(let err):
              cleanup()
              fputs("VZ boot failed: \(err.localizedDescription)\n", stderr)
              exit(1)
            }
          }
        }
        if #available(macOS 14.0, *),
          FileManager.default.fileExists(atPath: stateURL.path)
        {
          vm.restoreMachineStateFrom(url: stateURL) { restoreErr in
            if let restoreErr {
              fputs(
                "VZ state restore failed, falling back to cold boot: \(restoreErr.localizedDescription)\n",
                stderr)
              try? FileManager.default.removeItem(at: stateURL)
              coldStart()
              return
            }
            vm.resume { resumeResult in
              switch resumeResult {
              case .success:
                try? FileManager.default.removeItem(at: stateURL)
                attachDNSVsock()
                print("VZ_RESUMED\t\(cfg.name)\t\(getpid())")
                fflush(stdout)
              case .failure(let err):
                fputs(
                  "VZ resume failed, falling back to cold boot: \(err.localizedDescription)\n",
                  stderr)
                try? FileManager.default.removeItem(at: stateURL)
                coldStart()
              }
            }
          }
        } else {
          coldStart()
        }
      }
      dispatchMain()
    } catch {
      portForwarder?.stop()
      leaseWatcher?.stop()
      agentBridge?.stop()
      dnsMonitor?.stop()
      dnsProxy?.stop()
      bridge.stop()
      try? FileManager.default.removeItem(at: pidURL)
      fputs("VZ error: \(error.localizedDescription)\n", stderr)
      exit(1)
    }
  }
}
