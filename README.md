# MAC-SL

MAC-SL runs ARM64 Linux on Apple silicon using a native SwiftUI and AppKit desktop, a Rust process called `msl` and a bundled Lima runtime with Apple's VZ driver. This is a local development build.

## First use

1. Open `MAC-SL.app` from Finder. The five illustrated slides can be replayed through **About MAC-SL**.
2. Choose **New machine**, select a distribution, enter a unique name, and choose the CPU count, memory and disk limit. Plan enough free space for the image download, conversion and a growing virtual disk.
3. Choose **Start Linux**. First boot needs a network connection. A shell opens once the machine is running.
4. Use **⌘T** to open another shell in the selected running VM. The plus menu also opens shells in other running machines. Select a tab or use **⌘1–9** to switch. Click its × or use **⇧⌘W** to close the shell.
5. Use **Save & Stop** to shut down cleanly. Restart the same environment from the sidebar to access your files, installed packages and configuration. Closing a tab or quitting the desktop does not request a VM shutdown. Use Save & Stop before moving the app or turning off your Mac.

Guest disk contents persist. Shell processes, unsaved editor buffers and in-memory state are not restored after shutdown. Save files before stopping. Guest disks are not backups. Home folder sharing is off. Lima may forward guest service ports to localhost.

## Machine controls and progress

Select a machine to view its resources and power state. The **…** menu and right-click menu include **Copy shell command** for use with macOS Terminal. Running machines also offer **Restart** and **Save & Stop**. Both close the machine’s shell sessions after confirmation.

**Delete machine…** asks for the exact machine name. Confirming permanently removes the virtual disk, packages, files and profile. A running machine shuts down first. If the runtime cannot verify a stopped state, MAC-SL refuses deletion. The shared download cache stays in place.

**Settings** (⌘,) changes the default allocation preset for new machines, terminal text size and terminal status bar. Choose individual values with the steppers. Search becomes available above four machines.

During setup, **Show log** displays recent runtime messages. **Run in background** puts progress in the sidebar so other shells remain usable while MAC-SL stays open. One machine operation runs at a time. Download tracking reads the matching partial image in the Lima cache and asks the image server for its size. The transfer panel shows bytes, speed and an estimated time left. When the server reports a total, the panel, minimized sidebar and Dock show the percentage. If no total is available, the panel and sidebar show received bytes and the bar stays indeterminate. Reusing an existing disk skips the download step.

## Comparing MAC-SL with WSL 2

Slide two and **Benchmark** in the sidebar show the last local and WSL 2 measurements. Start a Linux guest with Python 3 and click **Run test**. Use **Copy command** to run the same workload inside WSL 2, then enter its result in milliseconds. Both tests time five batches of 50 launches of /bin/true through Python. The result is the median batch time divided by 50. Lower is faster. Compare similar hardware, VM allocations, Python versions and loads. This measures process launches inside Linux and does not predict overall VM performance.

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

The test script uses a temporary home and stand-in runtime to exercise the Rust argument checks, saved configuration, stop and restart, two real pseudo-terminals, tab isolation, keyboard input and terminal parser, restart, confirmation checks, deletion failures, profile cleanup and download tracking. It does not boot a VM. For a manual test use a disposable VM, create a file in its home, save and stop, restart, then check the file. Verify a second tab has a different shell PID using `echo $$`.

Ubuntu 24.04 has been booted on Apple silicon. Other templates depend on upstream cloud image availability and need individual testing. The built-in terminal implements common ANSI controls and limited scrollback. Full-screen applications, advanced color modes and wide-character rendering can differ from Terminal.app. For advanced terminal use, run the bundled CLI's shell command in Terminal.app.
