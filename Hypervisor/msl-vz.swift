// MAC-SL Native Apple Virtualization.framework Runner (msl-vz)
// Zero-dependency Swift binary signed with `com.apple.security.virtualization`.
// Boots ARM64 Linux directly via VZEFIBootLoader + VirtioBlock + VirtioNet + VirtioBalloon
// + VirtioConsole bridged to a local Unix socket (`console.sock`) — zero SSH required!
import Darwin
import Foundation
import Virtualization

struct NativeConfig: Decodable {
  let name: String
  let template: String
  let cpus: Int
  let ramGiB: Int
  let diskGiB: Int
  let rosetta: Bool
  let nested: Bool
  let gui: Bool?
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

    // Forward guest console output -> currently attached client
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

    // Accept local console clients on a background thread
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

  // Networking (Apple NAT), Entropy, Memory Balloon, Vsock
  let net = VZVirtioNetworkDeviceConfiguration()
  net.attachment = VZNATNetworkDeviceAttachment()
  vm.networkDevices = [net]
  vm.entropyDevices = [VZVirtioEntropyDeviceConfiguration()]
  vm.memoryBalloonDevices = [VZVirtioTraditionalMemoryBalloonDeviceConfiguration()]
  vm.socketDevices = [VZVirtioSocketDeviceConfiguration()]

  // Zero-SSH VirtioConsole Serial Port
  let serial = VZVirtioConsoleDeviceSerialPortConfiguration()
  serial.attachment = VZFileHandleSerialPortAttachment(
    fileHandleForReading: bridge.hostToGuest.fileHandleForReading,
    fileHandleForWriting: bridge.guestToHost.fileHandleForWriting)
  vm.serialPorts = [serial]

  // Optional native Apple Virtualization GUI display, keyboard, pointer & audio
  if cfg.gui == true {
    let gfx = VZVirtioGraphicsDeviceConfiguration()
    gfx.scanouts = [VZVirtioGraphicsScanoutConfiguration(widthInPixels: 1920, heightInPixels: 1200)]
    vm.graphicsDevices = [gfx]
    vm.keyboards = [VZUSBKeyboardConfiguration()]
    vm.pointingDevices = [VZUSBScreenCoordinatePointingDeviceConfiguration()]
    let audio = VZVirtioSoundDeviceConfiguration()
    let output = VZVirtioSoundDeviceOutputStreamConfiguration()
    output.sink = VZHostAudioOutputStreamSink()
    audio.streams = [output]
    vm.audioDevices = [audio]
  }

  // Optional Rosetta x86_64 binary translation share
  if cfg.rosetta, VZLinuxRosettaDirectoryShare.availability == .installed {
    let rosetta = try VZLinuxRosettaDirectoryShare()
    let fs = VZVirtioFileSystemDeviceConfiguration(tag: "rosetta")
    fs.share = rosetta
    vm.directorySharingDevices = [fs]
  }

  try vm.validate()
  return vm
}

@main struct MSLVZMain {
  static func main() {
    let args = CommandLine.arguments
    guard args.count >= 2 else {
      fputs("Usage: msl-vz check | run <vm-dir>\n", stderr)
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
    guard args[1] == "run", args.count == 3 else {
      fputs("Usage: msl-vz check | run <vm-dir>\n", stderr)
      exit(1)
    }
    let dir = URL(fileURLWithPath: args[2])
    let pidURL = dir.appendingPathComponent("vz.pid")
    let sockPath = dir.appendingPathComponent("console.sock").path
    let bridge = ConsoleBridge(socketPath: sockPath)
    do {
      let data = try Data(contentsOf: dir.appendingPathComponent("config.json"))
      let cfg = try JSONDecoder().decode(NativeConfig.self, from: data)
      try bridge.start()
      let vmConfig = try buildVMConfig(dir: dir, cfg: cfg, bridge: bridge)
      let queue = DispatchQueue(label: "macsl.vz.vm")
      let vm = VZVirtualMachine(configuration: vmConfig, queue: queue)
      let cleanup = {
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

      // Handle SIGTERM/SIGINT with graceful ACPI requestStop()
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
      bridge.stop()
      try? FileManager.default.removeItem(at: pidURL)
      fputs("VZ error: \(error.localizedDescription)\n", stderr)
      exit(1)
    }
  }
}
