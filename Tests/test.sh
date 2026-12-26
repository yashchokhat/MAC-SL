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
create) mkdir -p "$LIMA_HOME/demo";touch "$LIMA_HOME/demo/lima.yaml";;
stop) test "$3" = demo || exit 3; touch "$LIMA_HOME/demo/stopped";;
start) test "$3" = demo || exit 3; test -e "$LIMA_HOME/demo/lima.yaml" || exit 4; rm -f "$LIMA_HOME/demo/stopped";;
delete) test "$2" = -y && test "$3" = demo && test -e "$LIMA_HOME/demo/stopped" || exit 10
test ! -f "$LIMA_HOME/demo/blocked" || exit 11
rm "$LIMA_HOME/demo/lima.yaml" "$LIMA_HOME/demo/stopped"; rmdir "$LIMA_HOME/demo";;
list) [[ -e "$LIMA_HOME/demo/lima.yaml" ]] || exit 0
status=Running; if [[ -e "$LIMA_HOME/demo/stopped" ]]; then status=Stopped; fi
printf 'demo\t%s\n' "$status";;
shell) test -t 0 || exit 1
while read -r cmd value; do echo "result-$value"; done;;
*) exit 2;;
esac
SCRIPT
chmod +x "$dir/limactl"
HOME="$temp" "$dir/msl" create demo ubuntu-24.04 2 2 24
if HOME="$temp" "$dir/msl" create demo ubuntu-24.04 2 2 24; then exit 1; fi
expect_failure() { if HOME="$temp" "$dir/msl" "$@"; then echo "Unexpected success" >&2; exit 1; fi; }
expect_failure delete demo --confirm demo
HOME="$temp" "$dir/msl" stop demo
expect_failure delete demo
expect_failure delete demo --confirm wrong
expect_failure delete ../demo --confirm ../demo
touch "$temp/.mac-sl/vms/demo/blocked"
expect_failure delete demo --confirm demo
test -f "$temp/.mac-sl/demo.spec"
rm "$temp/.mac-sl/vms/demo/blocked"
HOME="$temp" "$dir/msl" start demo
swiftc -module-cache-path .build/cache -swift-version 5 App/{Model,Design,Terminal,Activity,Panels,Benchmark,Tour}.swift Tests/Smoke.swift -o "$temp/test"
HOME="$temp" "$temp/test"

test ! -e "$temp/.mac-sl/demo.spec"
test ! -e "$temp/.mac-sl/vms/demo"
HOME="$temp" "$dir/msl" create demo ubuntu-24.04 2 2 24
echo "Name reusable after confirmed deletion"
