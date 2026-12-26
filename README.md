# MAC-SL

MAC-SL runs ARM64 Linux on Apple silicon using a native SwiftUI and AppKit desktop, a Rust process called `msl` and a bundled Lima runtime with Apple's VZ driver. This is a local development build.

## First use

1. Open `MAC-SL.app` from Finder. Replay the six-slide tour through **About MAC-SL**. Use the arrow keys or the slide controls. Slide four shows how the engine works. Use **Pause** and **Next step** to explore it. macOS Reduce Motion disables automatic playback.
2. Choose **New machine**, select a distribution, enter a unique name, and choose the CPU count, memory and disk limit. Plan enough free space for the image download, conversion and a growing virtual disk.
3. Choose **Start Linux**. First boot needs a network connection. A shell opens once the machine is running.
4. Use **⌘T** to open another shell in the selected running VM. The plus menu also opens shells in other running machines. Select a tab or use **⌘1–9** to switch. Click its × or use **⇧⌘W** to close the shell.
5. Use **Save & Stop** to shut down cleanly. Restart the same environment from the sidebar to access your files, installed packages and configuration. Closing a tab or quitting the desktop does not request a VM shutdown. Use Save & Stop before moving the app or turning off your Mac.

Guest disk contents persist. Shell processes, unsaved editor buffers and in-memory state are not restored after shutdown. Save files before stopping. Guest disks are not backups. Home folder sharing is off. Lima may forward guest service ports to localhost.

## Linux images

In **New machine**, choose one of nine operating systems. Use the **Version** menu above the grid to select a release. Each OS appears once. The bundled ARM64 templates include Ubuntu 22.04, 24.04, 26.04 and 26.10, Debian 12 and 13, Fedora 44 and 45, Alpine 3.25, Rocky Linux 9 and 10, AlmaLinux 9 and 10, Oracle Linux 9 and 10, CentOS Stream 10, openSUSE Leap 16 and openSUSE Tumbleweed. Tumbleweed uses an experimental Lima template. Internet access is required for the first download of each image.

## Remote SSH tabs

Choose **Connect SSH** or press **⇧⌘S**. Enter a hostname or IP address and optionally a username, or paste a destination like **dev@server.local**. The port defaults to 22. For IPv6, enter the address without a port and use the separate Port field. Leave the username empty to use the OpenSSH default. The other computer needs a reachable SSH server.

The app launches the Mac’s OpenSSH client in its own terminal tab. Verify the fingerprint with the server owner before accepting a new host key. Authentication prompts appear in the terminal. MAC-SL does not save passwords. Agent forwarding and port forwarding are disabled for these sessions. Use **⌘T** to open another shell on the same host or **Disconnect** to close that tab.

## Machine controls and progress

Select a machine to view its resources and power state. The **…** menu and right-click menu include **Copy shell command** for use with macOS Terminal. Running machines also offer **Restart** and **Save & Stop**. Both close the machine’s shell sessions after confirmation.

**Delete machine…** asks for the exact machine name. Confirming permanently removes the virtual disk, packages, files and profile. A running machine shuts down first. If the runtime cannot verify a stopped state, MAC-SL refuses deletion. The shared download cache stays in place.

**Settings** (⌘,) changes the default allocation preset for new machines, terminal text size and terminal status bar. Choose individual values with the steppers. Search becomes available above four machines.

During setup, **Show log** displays recent runtime messages. **Run in background** puts progress in the sidebar so other shells remain usable while MAC-SL stays open. One machine operation runs at a time. Download tracking reads the matching partial image in the Lima cache and asks the image server for its size. The transfer panel shows bytes, speed and an estimated time left. When the server reports a total, the panel, minimized sidebar and Dock show the percentage. If no total is available, the panel and sidebar show received bytes and the bar stays indeterminate. Reusing an existing disk skips the download step.

## Mac benchmark

Open **Benchmark → Run test** to time 192 calls to the local Rust engine. Each call launches the process and reads the Linux catalog. No VM or network is needed. The dial shows calls per second for each batch of eight while running, then overall throughput when stopped or complete. The history shows all recorded batches. Peak speed is the fastest batch. The median and 95th percentile measure individual call latency, including process startup and reading the output. Pauses between batches are excluded. Results describe MAC-SL engine performance on this Mac only.

The last slide previews a future API-based agent. This version does not request API credentials, run an AI agent or send terminal output to one.

## Local development

On an Apple silicon Mac with Xcode, Rust and Lima 2.3.2 installed, run these commands from the project root.

```sh
./Scripts/build.sh
./Tests/test.sh
open MAC-SL.app
```

The build script can also use a previously extracted Lima prefix specified by LIMA_PREFIX or the matching verified cached Homebrew bottle. It copies Lima, the Linux guest agent, templates and notices into the app. End users of this build do not need Homebrew, Docker or Rust. The bundle uses an ad hoc local signature. It needs a Developer ID distribution build, license review and notarization before public release. SwiftUI code targets macOS 14. The bundled Homebrew runtime requires macOS 27 on Apple silicon, so this local build requires macOS 27. The build script reads the runtime deployment target when packaging.

## Command line

```sh
msl="$PWD/MAC-SL.app/Contents/Resources/runtime/bin/msl"
"$msl" catalog
"$msl" list
"$msl" create my-lab ubuntu-24.04 2 2 24
"$msl" start my-lab
"$msl" shell my-lab
"$msl" stop my-lab
```

The three creation numbers are virtual CPUs, GiB of memory and maximum disk GiB. Refresh the sidebar after making CLI changes. The instance specs live in `~/.mac-sl`, virtual disks in `~/.mac-sl/vms` and cached images in `~/Library/Caches/lima`. Keep these separate from source and releases.

## Tests and limits

The GitHub Actions workflow in .github/workflows/test.yml runs on pushes, pull requests and manual dispatch. It checks Rust formatting and Clippy, compiles the SwiftUI app and icon generator, and runs the test suite on macOS. SSH tests use a local fixture and OpenSSH configuration output without connecting to a server. The tests also check tour sizing, artwork and agreement between the Swift and Rust image catalogs.

The test script uses a temporary home and stand-in runtime to exercise the Rust argument checks, saved configuration, stop and restart, two real pseudo-terminals, tab isolation, keyboard input and terminal parser, restart, confirmation checks, deletion failures, profile cleanup and download tracking. It does not boot a VM. For a manual test use a disposable VM, create a file in its home, save and stop, restart, then check the file. Verify a second tab has a different shell PID using `echo $$`.

Ubuntu 24.04 and Fedora 45 have been run on Apple silicon. Other templates depend on upstream cloud image availability and need individual testing. The built-in terminal implements common ANSI controls and limited scrollback. Full-screen applications, advanced color modes and wide-character rendering can differ from Terminal.app. For advanced terminal use, run the bundled CLI's shell command in Terminal.app.
