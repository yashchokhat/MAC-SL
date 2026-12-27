#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

REAL_HOME="$HOME"
LIVE_CYCLES="${LIVE_CYCLES:-3}"
LIVE_WARM_CALLS="${LIVE_WARM_CALLS:-20}"
VM_NAME="lu"
DISTRO="ubuntu-24.04"

# Verify Apple Silicon virtualization hardware is available
if [[ "$(uname -m)" != "arm64" ]] || [[ "$(sysctl -n kern.hv_support 2>/dev/null || echo 0)" != "1" ]]; then
  echo "SKIP: Apple Silicon virtualization hardware unavailable — live-vm test skipped"
  exit 0
fi

if [[ "${SKIP_BUILD:-0}" != "1" && ! -x MAC-SL.app/Contents/Resources/runtime/bin/msl ]]; then
  source_dir="${LIMA_PREFIX:-/opt/homebrew/opt/lima}"
  bottle="$HOME/Library/Caches/Homebrew/lima--2.3.2"
  if [[ ! -x "$source_dir/bin/limactl" && ! -f "$bottle" ]]; then
    echo "SKIP: Lima 2.3.2 runtime not installed on runner — live-vm test skipped"
    exit 0
  fi
  ./Scripts/build.sh
fi

MSL="$PWD/MAC-SL.app/Contents/Resources/runtime/bin/msl"
if [[ ! -x "$MSL" ]]; then
  echo "Missing $MSL — build MAC-SL.app first." >&2
  exit 1
fi

if ! "$MSL" vz-check >/dev/null 2>&1; then
  echo "SKIP: Apple Virtualization.framework entitlement check unavailable — live-vm test skipped"
  exit 0
fi

# Keep disposable HOME short so Lima's SSH control socket stays well below macOS UNIX_PATH_MAX (104 bytes)
TEMP_HOME="$(mktemp -d /tmp/ml.XXXX)"
mkdir -p "$TEMP_HOME/Library/Caches"
if [[ -d "$REAL_HOME/Library/Caches/lima" ]]; then
  ln -s "$REAL_HOME/Library/Caches/lima" "$TEMP_HOME/Library/Caches/lima"
fi

cleanup() {
  echo "Cleaning up disposable VM ($VM_NAME)..."
  HOME="$TEMP_HOME" "$MSL" stop "$VM_NAME" >/dev/null 2>&1 || true
  HOME="$TEMP_HOME" "$MSL" delete "$VM_NAME" --confirm "$VM_NAME" >/dev/null 2>&1 || true
  rm -rf "$TEMP_HOME"
}
trap cleanup EXIT

now_ms() {
  python3 -c 'import time; print(int(time.time() * 1000))'
}

percentile_stats() {
  python3 -c '
import sys, math
vals = sorted(float(x) for x in sys.argv[1:] if x)
if not vals:
    print("n/a n/a")
    sys.exit(0)
n = len(vals)
med = vals[n // 2] if n % 2 else (vals[n // 2 - 1] + vals[n // 2]) / 2
p95 = vals[min(n - 1, math.ceil(0.95 * n) - 1)]
print(f"{med:.2f} {p95:.2f}")
' "$@"
}

echo "=== MAC-SL Live VM Test ($DISTRO, 2 vCPU, 2 GiB RAM) ==="
echo "Mac model : $(sysctl -n hw.model 2>/dev/null || echo unknown)"
echo "macOS     : $(sw_vers -productVersion 2>/dev/null || echo unknown) ($(sw_vers -buildVersion 2>/dev/null || echo unknown))"
echo "Cycles    : $LIVE_CYCLES   Warm calls: $LIVE_WARM_CALLS"
echo "Temp HOME : $TEMP_HOME"

HOME="$TEMP_HOME" "$MSL" create "$VM_NAME" "$DISTRO" 2 2 16

echo "--- Initial boot & readiness ---"
t0=$(now_ms)
HOME="$TEMP_HOME" "$MSL" start "$VM_NAME"
arch=""
for _ in $(seq 1 60); do
  if arch=$(HOME="$TEMP_HOME" "$MSL" shell "$VM_NAME" uname -m 2>/dev/null | tr -d '\r\n'); then
    if [[ "$arch" == "aarch64" ]]; then break; fi
  fi
  sleep 1
done
t1=$(now_ms)
init_boot_s=$(python3 -c "print(f'{($t1 - $t0)/1000:.2f}')")
if [[ "$arch" != "aarch64" ]]; then
  echo "FAIL: guest did not report aarch64 (got '$arch')" >&2
  exit 1
fi
echo "Initial boot ready in ${init_boot_s}s (arch=$arch)"

MARKER="macsl-live-$(date +%s)-$$"
MARKER_FILE="/var/tmp/.mac-sl-live-marker"
printf "echo '%s' > %s\n" "$MARKER" "$MARKER_FILE" | HOME="$TEMP_HOME" "$MSL" shell "$VM_NAME" sh -s

BOOT_TIMES=()
echo "--- Running $LIVE_CYCLES stop/start persistence cycles ---"
for i in $(seq 1 "$LIVE_CYCLES"); do
  HOME="$TEMP_HOME" "$MSL" stop "$VM_NAME"
  c0=$(now_ms)
  HOME="$TEMP_HOME" "$MSL" start "$VM_NAME"
  got=""
  for _ in $(seq 1 60); do
    if got=$(HOME="$TEMP_HOME" "$MSL" shell "$VM_NAME" cat "$MARKER_FILE" 2>/dev/null | tr -d '\r\n'); then
      if [[ -n "$got" ]]; then break; fi
    fi
    sleep 1
  done
  c1=$(now_ms)
  elapsed_s=$(python3 -c "print(f'{($c1 - $c0)/1000:.2f}')")
  if [[ "$got" != "$MARKER" ]]; then
    echo "FAIL: cycle $i marker mismatch (expected '$MARKER', got '$got')" >&2
    exit 1
  fi
  BOOT_TIMES+=("$elapsed_s")
  echo "  Cycle $i/$LIVE_CYCLES: PASS (${elapsed_s}s, marker intact)"
done

WARM_TIMES=()
echo "--- Timing $LIVE_WARM_CALLS warm guest commands ---"
for _ in $(seq 1 "$LIVE_WARM_CALLS"); do
  w0=$(now_ms)
  HOME="$TEMP_HOME" "$MSL" shell "$VM_NAME" true
  w1=$(now_ms)
  WARM_TIMES+=("$((w1 - w0))")
done

read -r boot_med boot_p95 <<< "$(percentile_stats "${BOOT_TIMES[@]}")"
read -r warm_med warm_p95 <<< "$(percentile_stats "${WARM_TIMES[@]}")"

echo "=== Live VM Baseline Summary ==="
echo "Persistence cycles : ${LIVE_CYCLES}/${LIVE_CYCLES} PASSED"
echo "Cached boot (s)    : median=${boot_med}s  p95=${boot_p95}s  (target <= 15s)"
echo "Warm command (ms)  : median=${warm_med}ms  p95=${warm_p95}ms  (target <= 250ms)"
