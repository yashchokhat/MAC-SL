#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
cargo test --manifest-path Engine/Cargo.toml --offline
cargo build --manifest-path Engine/Cargo.toml --release --offline
mkdir -p .build/cache
temp=$(mktemp -d "$PWD/.build/check.XXXX")
trap 'rm -rf "$temp"' EXIT
dir="$temp/runtime/bin"
mkdir -p "$dir"
cp Engine/target/release/msl "$dir/"
cat > "$dir/limactl" <<'SCRIPT'
#!/bin/bash
case "$1" in
create) name=demo; for arg in "$@"; do case "$arg" in --name=*) name="${arg#--name=}";; esac; done
mkdir -p "$LIMA_HOME/$name"; touch "$LIMA_HOME/$name/lima.yaml";;
edit) test "$2" = -y && test "$3" = demo && test -e "$LIMA_HOME/demo/stopped" || exit 13;;
clone) test "$2" = -y && test "$3" = demo && test -n "$4" && test -e "$LIMA_HOME/demo/stopped" || exit 14
mkdir -p "$LIMA_HOME/$4"; touch "$LIMA_HOME/$4/lima.yaml" "$LIMA_HOME/$4/stopped";;
factory-reset) test "$2" = -y && test "$3" = demo && test -e "$LIMA_HOME/demo/stopped" || exit 15;;
stop) test "$3" = demo || exit 3; touch "$LIMA_HOME/demo/stopped";;
start) test "$3" = demo || exit 3; test -e "$LIMA_HOME/demo/lima.yaml" || exit 4; rm -f "$LIMA_HOME/demo/stopped";;
delete) test "$2" = -y && test -n "$3" && test -e "$LIMA_HOME/$3/stopped" || exit 10
test ! -f "$LIMA_HOME/$3/blocked" || exit 11
rm "$LIMA_HOME/$3/lima.yaml" "$LIMA_HOME/$3/stopped"; rmdir "$LIMA_HOME/$3";;
list)
for d in "$LIMA_HOME"/*; do
  [[ -e "$d/lima.yaml" ]] || continue
  n=$(basename "$d")
  if [[ -n "${4:-}" && "$4" != "$n" ]]; then continue; fi
  status=Running; if [[ -e "$d/stopped" ]]; then status=Stopped; fi
  printf '%s\t%s\n' "$n" "$status"
done;;
shell) test -t 0 || exit 1
printf '$ '
while read -r cmd value; do echo "result-$value"; printf '$ '; done;;
*) exit 2;;
esac
SCRIPT
chmod +x "$dir/limactl"
test "$(HOME="$temp" "$dir/msl" engine-get)" = "vz"
export MACSL_BACKEND=lima
HOME="$temp" "$dir/msl" create demo ubuntu-24.04 2 2 24
HOME="$temp" "$dir/msl" create gui-demo ubuntu-24.04 4 4 48 0 0 none default 0 auto 1
grep -Eq $'\t1\t60[0-9]{2}(\txfce|\tgnome|\tkde)?(\tinternet|\tprivate)?$|\t1\t61[0-7][0-9](\txfce|\tgnome|\tkde)?(\tinternet|\tprivate)?$' "$temp/.mac-sl/gui-demo.spec"
HOME="$temp" "$dir/msl" list | grep -Eq $'^gui-demo\t(Ready|Running)\t.*\t1\t6[01][0-9]{2}(\txfce|\tgnome|\tkde)?(\tinternet|\tprivate)?$'
rm -rf "$temp/.mac-sl/gui-demo.spec" "$temp/.mac-sl/vms/gui-demo"
HOME="$temp" "$dir/msl" create priv-demo ubuntu-24.04 2 2 24 0 0 none default 0 auto 0 xfce private
grep -q $'\tprivate$' "$temp/.mac-sl/priv-demo.spec"
grep -q "ip route del default" "$temp/.mac-sl/vms/priv-demo/lima.yaml"
rm -rf "$temp/.mac-sl/priv-demo.spec" "$temp/.mac-sl/vms/priv-demo"
if HOME="$temp" "$dir/msl" create demo ubuntu-24.04 2 2 24; then exit 1; fi
expect_failure() { if HOME="$temp" "$dir/msl" "$@"; then echo "Unexpected success" >&2; exit 1; fi; }
expect_failure delete demo --confirm demo
HOME="$temp" "$dir/msl" stop demo
expect_failure edit demo 4 4 16 1 0 none
HOME="$temp" "$dir/msl" edit demo 4 4 32 1 1 ro
HOME="$temp" "$dir/msl" clone demo demo-copy
HOME="$temp" "$dir/msl" delete demo-copy --confirm demo-copy
HOME="$temp" "$dir/msl" reset demo --confirm demo
HOME="$temp" "$dir/msl" edit demo 2 2 32 0 0 none
expect_failure delete demo
expect_failure delete demo --confirm wrong
expect_failure delete ../demo --confirm ../demo
touch "$temp/.mac-sl/vms/demo/blocked"
expect_failure delete demo --confirm demo
test -f "$temp/.mac-sl/demo.spec"
rm "$temp/.mac-sl/vms/demo/blocked"
HOME="$temp" "$dir/msl" start demo
# Verify Rust fast-path list, stats, and prefetch
echo "$$" > "$temp/.mac-sl/vms/demo/ha.pid"
fast_list=$(HOME="$temp" "$dir/msl" list)
echo "$fast_list" | grep -qE '^demo	(Ready|Running)	'
fast_stats=$(HOME="$temp" "$dir/msl" stats demo)
echo "$fast_stats" | grep -Eq '^[0-9]+	[0-9]+	[0-9]+	[0-9]+$'
batch_stats=$(HOME="$temp" "$dir/msl" stats)
echo "$batch_stats" | grep -Eq '^demo	[0-9]+	[0-9]+	[0-9]+	[0-9]+$'
rm -f "$temp/.mac-sl/vms/demo/ha.pid"
test "$(HOME="$temp" "$dir/msl" stats demo)" = "stopped"
test "$(HOME="$temp" "$dir/msl" prefetch demo)" = "PREFETCH_SKIP"
# Verify Option 3 Native VZ initialization & APFS CoW snapshot
HOME="$temp" "$dir/msl" vz-init native-lab ubuntu-24.04 2 2 16 1 0
test -f "$temp/.mac-sl/vz/native-lab/config.json"
test -f "$temp/.mac-sl/vz/native-lab/seed.iso"
test -f "$temp/.mac-sl/vz/native-lab/disk.raw"
HOME="$temp" "$dir/msl" vz-snapshot native-lab native-snap
test -f "$temp/.mac-sl/vz/native-snap/config.json"
test -f "$temp/.mac-sl/vz/native-snap/seed.iso"
test -f "$temp/.mac-sl/vz/native-snap/disk.raw"
# Verify persistent zero-spawn Rust control daemon over Unix socket
HOME="$temp" "$dir/msl" daemon &
dpid=$!
for _ in $(seq 1 30); do [[ -S "$temp/.mac-sl/msl.sock" ]] && break; sleep 0.05; done
test "$(HOME="$temp" "$dir/msl" query ping)" = "PONG"
test "$(HOME="$temp" "$dir/msl" query catalog | wc -l | tr -d ' ')" = "55"
test "$(HOME="$temp" "$dir/msl" query shutdown)" = "BYE"
wait "$dpid"
swiftc -module-cache-path .build/cache -swift-version 5 App/{Model,Design,Localization,Terminal,Activity,Panels,TerminalAgent,ThinkingOrb,MentionField,AgentPanel,LabTools,AILab,Benchmark,Tour,Scenes,SSH,DesktopDisplay}.swift Tests/AgentSmoke.swift Tests/Smoke.swift -o "$temp/test"
# Keep SSH tests local, including on Macs with custom SSH profiles.
mv "$dir/msl" "$dir/msl-real"
cat > "$dir/msl" <<'WRAPPER'
#!/bin/bash
if [[ "$1" == ssh ]]; then
  [[ "$2" == 192.0.2.1 && "$3" == demo && "$4" == 2222 && -t 0 ]] || exit 12
  while read -r line; do printf 'remote-%s\n' "$line"; done
  exit 0
fi
exec "$0-real" "$@"
WRAPPER
chmod +x "$dir/msl"
MACSL_BACKEND=lima HOME="$temp" "$temp/test"

test ! -e "$temp/.mac-sl/demo.spec"
test ! -e "$temp/.mac-sl/vms/demo"
HOME="$temp" "$dir/msl" create demo ubuntu-24.04 2 2 24
echo "Name reusable after confirmed deletion"
