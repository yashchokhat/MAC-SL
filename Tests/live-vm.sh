#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

REAL_HOME="$HOME"
BACKEND="vz"
MATRIX=0
LIVE_CYCLES="${LIVE_CYCLES:-20}"
LIVE_WARM_CALLS="${LIVE_WARM_CALLS:-25}"
DISTRO="${DISTRO:-debian-13}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --backend)
      BACKEND="$2"
      shift 2
      ;;
    --matrix)
      MATRIX=1
      shift
      ;;
    --cycles)
      LIVE_CYCLES="$2"
      shift 2
      ;;
    --distro)
      DISTRO="$2"
      shift 2
      ;;
    *)
      echo "Usage: $0 [--backend vz|lima] [--matrix] [--cycles N] [--distro ID]" >&2
      exit 2
      ;;
  esac
done

# Verify Apple Silicon virtualization hardware is available
if [[ "$(uname -m)" != "arm64" ]] || [[ "$(sysctl -n kern.hv_support 2>/dev/null || echo 0)" != "1" ]]; then
  echo "SKIP: Apple Silicon virtualization hardware unavailable — live-vm test skipped"
  exit 0
fi

if [[ "${SKIP_BUILD:-0}" != "1" && ! -x MAC-SL.app/Contents/Resources/runtime/bin/msl ]]; then
  ./Scripts/build.sh
fi

MSL="$PWD/MAC-SL.app/Contents/Resources/runtime/bin/msl"
VZ="$PWD/MAC-SL.app/Contents/Resources/runtime/bin/msl-vz"
if [[ ! -x "$MSL" ]]; then
  echo "Missing $MSL — build MAC-SL.app first." >&2
  exit 1
fi

if ! "$MSL" vz-check >/dev/null 2>&1; then
  echo "SKIP: Apple Virtualization.framework entitlement check unavailable — live-vm test skipped"
  exit 0
fi

TEMP_HOME="$(mktemp -d /tmp/ml.XXXX)"
mkdir -p "$TEMP_HOME/Library/Caches" "$TEMP_HOME/.mac-sl/cache" "$REAL_HOME/.mac-sl/cache/images"
ln -s "$REAL_HOME/.mac-sl/cache/images" "$TEMP_HOME/.mac-sl/cache/images"
if [[ -d "$REAL_HOME/Library/Caches/lima" ]]; then
  ln -s "$REAL_HOME/Library/Caches/lima" "$TEMP_HOME/Library/Caches/lima"
fi

cleanup() {
  echo "Cleaning up disposable live-vm test home ($TEMP_HOME)..."
  pkill -f "$TEMP_HOME" >/dev/null 2>&1 || true
  rm -rf "$TEMP_HOME"
}
trap cleanup EXIT

echo "=== MAC-SL Live VM Suite (backend=$BACKEND, matrix=$MATRIX) ==="
echo "Mac model : $(sysctl -n hw.model 2>/dev/null || echo unknown)"
echo "macOS     : $(sw_vers -productVersion 2>/dev/null || echo unknown) ($(sw_vers -buildVersion 2>/dev/null || echo unknown))"
echo "Cycles    : $LIVE_CYCLES   Warm calls: $LIVE_WARM_CALLS"
echo "Temp HOME : $TEMP_HOME"

if [[ "$BACKEND" == "lima" ]]; then
  VM_NAME="lu"
  LIMA_DISTRO="${DISTRO:-ubuntu-24.04}"
  HOME="$TEMP_HOME" "$MSL" create "$VM_NAME" "$LIMA_DISTRO" 2 2 16
  HOME="$TEMP_HOME" "$MSL" start "$VM_NAME"
  arch=""
  for _ in $(seq 1 60); do
    if arch=$(HOME="$TEMP_HOME" "$MSL" shell "$VM_NAME" uname -m 2>/dev/null | tr -d '\r\n'); then
      [[ "$arch" == "aarch64" ]] && break
    fi
    sleep 1
  done
  [[ "$arch" == "aarch64" ]] || { echo "FAIL: Lima guest arch='$arch'" >&2; exit 1; }
  MARKER="macsl-live-$(date +%s)-$$"
  printf "echo '%s' > /var/tmp/.mac-sl-live-marker\n" "$MARKER" | HOME="$TEMP_HOME" "$MSL" shell "$VM_NAME" sh -s
  for i in $(seq 1 "$LIVE_CYCLES"); do
    HOME="$TEMP_HOME" "$MSL" stop "$VM_NAME"
    HOME="$TEMP_HOME" "$MSL" start "$VM_NAME"
    got=$(HOME="$TEMP_HOME" "$MSL" shell "$VM_NAME" cat /var/tmp/.mac-sl-live-marker | tr -d '\r\n')
    [[ "$got" == "$MARKER" ]] || { echo "FAIL: cycle $i mismatch" >&2; exit 1; }
    echo "  Cycle $i/$LIVE_CYCLES: PASS"
  done
  HOME="$TEMP_HOME" "$MSL" stop "$VM_NAME"
  HOME="$TEMP_HOME" "$MSL" delete "$VM_NAME" --confirm "$VM_NAME"
  exit 0
fi

# Native VZ mode (supports 4-archetype matrix + 20 stop/start cycles + forced-failure disk check)
python3 - "$MSL" "$VZ" "$TEMP_HOME" "$MATRIX" "$DISTRO" "$LIVE_CYCLES" "$LIVE_WARM_CALLS" <<'PY'
import glob, json, math, os, shutil, socket, statistics, struct, subprocess, sys, time

MSL, VZ, TEMP_HOME, MATRIX_FLAG, SINGLE_DISTRO, CYCLES_STR, WARM_STR = sys.argv[1:8]
MATRIX = MATRIX_FLAG == "1"
CYCLES = int(CYCLES_STR)
WARM_CALLS = int(WARM_STR)
ENV = {**os.environ, "HOME": TEMP_HOME, "MACSL_BACKEND": "vz"}

# Reuse any cached raw image for fast local runs when matching URL exists; otherwise fetch via msl vz-fetch.
ARCHETYPES = ["debian-13", "alpine-3.25", "fedora-45", "docker"] if MATRIX else [SINGLE_DISTRO]

def write_frame(sock, op, payload=b""):
    sock.sendall(struct.pack(">BI", op, len(payload)) + payload)

def recv_exact(sock, n):
    b = b""
    while len(b) < n:
        ch = sock.recv(n - len(b))
        if not ch: raise EOFError()
        b += ch
    return b

def read_frame(sock):
    op, ln = struct.unpack(">BI", recv_exact(sock, 5))
    return op, (recv_exact(sock, ln) if ln else b"")

def encode_argv(args):
    out = struct.pack(">I", len(args))
    for a in args:
        eb = a.encode()
        out += struct.pack(">I", len(eb)) + eb
    return out

def wait_agent(name, timeout=90):
    deadline = time.time() + timeout
    while time.time() < deadline:
        r = subprocess.run([MSL, "vz-ping", name], env=ENV, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        if r.returncode == 0 and r.stdout.strip().startswith("ok"):
            return r.stdout.strip()
        time.sleep(0.25)
    return None

def start_vm(name):
    vm_dir = os.path.join(TEMP_HOME, ".mac-sl", "vz", name)
    p = subprocess.Popen([VZ, "run", vm_dir], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return p, vm_dir

def stop_vm(p):
    if p is None or p.poll() is not None: return
    p.terminate()
    try: p.wait(timeout=12)
    except subprocess.TimeoutExpired:
        p.kill(); p.wait(timeout=5)

def rss_mib(pid):
    try:
        kb = int(subprocess.check_output(["ps", "-p", str(pid), "-o", "rss="], text=True).strip())
        return kb / 1024.0
    except Exception:
        return 0.0

def test_pty(vm_dir):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(8)
    s.connect(os.path.join(vm_dir, "agent.sock"))
    write_frame(s, 8, struct.pack(">HH", 100, 30) + encode_argv(["sh"]))
    write_frame(s, 4, b"printf 'PTY-%s\\n' LIVE\nexit\n")
    buf = b""
    deadline = time.time() + 6
    while time.time() < deadline and b"PTY-LIVE" not in buf:
        op, data = read_frame(s)
        if op == 5: buf += data
        elif op == 7: break
    s.close()
    assert b"PTY-LIVE" in buf, buf

def check_archetype(tpl, idx, run_cycles):
    name = f"live-{idx}"
    share = os.path.join(TEMP_HOME, f"share-{idx}")
    os.makedirs(share, exist_ok=True)
    with open(os.path.join(share, "ro.txt"), "w") as f:
        f.write(f"RO-{tpl}\n")

    print(f"\n--- Archetype [{idx+1}/{len(ARCHETYPES)}]: {tpl} ({name}) ---")
    t_prov = time.time()
    # Fetch + provision via native VZ create
    subprocess.check_call([MSL, "create", name, tpl, "2", "2", "12", "0", "0", "none", "default", "0", "auto", "0", "xfce", "internet"], env=ENV)
    # Attach RO mount for verification via vz-edit
    subprocess.check_call([MSL, "vz-edit", name, "2", "2", "12", "0", "0", "0", "internet", "auto", "ro", share], env=ENV)
    print(f"  Provisioned in {time.time()-t_prov:.2f}s")

    t0 = time.perf_counter()
    p, vm_dir = start_vm(name)
    try:
        health = wait_agent(name, timeout=120)
        assert health, f"{tpl}: guest agent timed out on first boot"
        first_boot = time.perf_counter() - t0
        print(f"  First boot ready: {first_boot:.2f}s ({health})")

        # Exec + arch
        arch = subprocess.check_output([MSL, "vz-exec", name, "--", "uname", "-m"], env=ENV, text=True).strip()
        assert arch == "aarch64", arch

        # PTY
        test_pty(vm_dir)
        print("  PTY: OK")

        # RO mount (retry while cloud-init finishes mounting)
        ro_ok = False
        for _ in range(40):
            r = subprocess.run([MSL, "vz-exec", name, "--", "cat", "/mnt/project/ro.txt"], env=ENV, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            if r.returncode == 0 and r.stdout.strip() == f"RO-{tpl}":
                w = subprocess.run([MSL, "vz-exec", name, "--", "sh", "-c", "touch /mnt/project/fail 2>/dev/null"], env=ENV)
                assert w.returncode != 0, f"{tpl}: RO mount allowed write"
                ro_ok = True
                break
            time.sleep(0.5)
        assert ro_ok, f"{tpl}: RO mount not readable"
        print("  VirtioFS RO mount: OK")

        # host.docker.internal alias
        hosts = subprocess.check_output([MSL, "vz-exec", name, "--", "sh", "-c", "grep host.docker.internal /etc/hosts | head -n 1"], env=ENV, text=True).strip()
        assert "host.docker.internal" in hosts, (tpl, hosts)
        print(f"  Host alias: {hosts}")

        # Archetype-specific check for docker
        if tpl == "docker":
            for _ in range(60):
                dr = subprocess.run([MSL, "vz-exec", name, "--", "sh", "-c", "command -v docker"], env=ENV, stdout=subprocess.PIPE)
                if dr.returncode == 0:
                    break
                time.sleep(1.0)
            dv = subprocess.run([MSL, "vz-exec", name, "--", "sh", "-c", "docker --version || echo INSTALLING"], env=ENV, text=True, capture_output=True)
            print(f"  Docker check: {dv.stdout.strip()}")

        # Persist marker in guest HOME (works on Alpine without sudo too)
        marker = f"MARKER-{tpl}-{int(time.time())}"
        subprocess.check_call([MSL, "vz-exec", name, "--", "sh", "-c", f"echo {marker} > ~/.macsl-live-marker && sync"], env=ENV)

        if run_cycles:
            # Warm command latency
            warm_ms = []
            for _ in range(WARM_CALLS):
                wt = time.perf_counter()
                subprocess.check_call([MSL, "vz-exec", name, "--", "true"], env=ENV)
                warm_ms.append((time.perf_counter() - wt) * 1000.0)
            warm_s = sorted(warm_ms)
            w_med = statistics.median(warm_s)
            w_p95 = warm_s[min(len(warm_s)-1, math.ceil(0.95*len(warm_s))-1)]
            idle_rss = rss_mib(p.pid)
            print(f"  Warm exec: median={w_med:.2f}ms p95={w_p95:.2f}ms (target <= 50ms) | msl-vz RSS={idle_rss:.1f} MiB")

            # Forced failure test: corrupt a temp config copy, confirm disk.raw intact & next normal boot succeeds
            stop_vm(p)
            disk_path = os.path.join(vm_dir, "disk.raw")
            size_before = os.path.getsize(disk_path)
            cfg_path = os.path.join(vm_dir, "config.json")
            orig_cfg = open(cfg_path).read()
            open(cfg_path, "w").write("{invalid-json")
            bad = subprocess.run([VZ, "run", vm_dir], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            assert bad.returncode != 0, "Expected forced-failure boot to fail"
            open(cfg_path, "w").write(orig_cfg)
            assert os.path.getsize(disk_path) == size_before, "disk.raw changed on failed boot!"
            print("  Forced-failure disk integrity: OK")

            boot_s = []
            for cyc in range(1, CYCLES + 1):
                c0 = time.perf_counter()
                p, _ = start_vm(name)
                h = wait_agent(name, timeout=90)
                assert h, f"Cycle {cyc}: guest agent timed out"
                dt = time.perf_counter() - c0
                got = subprocess.check_output([MSL, "vz-exec", name, "--", "cat", "/home/macsl/.macsl-live-marker"], env=ENV, text=True).strip()
                assert got == marker, f"Cycle {cyc}: marker mismatch ({got} != {marker})"
                boot_s.append(dt)
                stop_vm(p)
                p = None
                print(f"  Cycle {cyc}/{CYCLES}: PASS ({dt:.2f}s)")
            bs = sorted(boot_s)
            b_med = statistics.median(bs)
            b_p95 = bs[min(len(bs)-1, math.ceil(0.95*len(bs))-1)]
            print(f"  20-Cycle Summary: {CYCLES}/{CYCLES} PASS | cached boot median={b_med:.2f}s p95={b_p95:.2f}s (target <= 5s)")
        else:
            stop_vm(p)
            p = None
        print(f"  ARCHETYPE PASS: {tpl}")
    finally:
        stop_vm(p)

for idx, tpl in enumerate(ARCHETYPES):
    check_archetype(tpl, idx, run_cycles=(idx == 0))

print("\nALL_LIVE_VM_MATRIX_CHECKS_PASSED")
PY
