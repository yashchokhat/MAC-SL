#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/cache
cargo build --offline --release --manifest-path Engine/Cargo.toml
swiftc -module-cache-path .build/cache Scripts/Icon.swift -o .build/icon
.build/icon
target="${OUTPUT:-MAC-SL.app}"
app="$target/Contents"
runtime="$app/Resources/runtime"
rm -rf "$target"
mkdir -p "$app/MacOS" "$runtime/bin"
if [[ -d Agent ]]; then
  mkdir -p "$app/Resources/Agent"
  cp -f Agent/{assistant.py,requirements.txt} "$app/Resources/Agent/"
fi
cp -f App/Assets/*.png "$app/Resources/"
if [[ -f LICENSE ]]; then cp -f LICENSE "$app/Resources/LICENSE"; fi
if [[ -f NOTICE ]]; then cp -f NOTICE "$app/Resources/NOTICE"; fi
cp -f App/Info.plist "$app/"
plutil -lint "$app/Info.plist"
cp -f Engine/target/release/msl "$runtime/bin/msl"
chmod 755 "$runtime/bin/msl"
# Verify 55-template parity between Rust catalog and native VZ manifest
test "$("$runtime/bin/msl" catalog | wc -l | tr -d ' ')" = "55"
test "$("$runtime/bin/msl" vz-catalog | awk -F'\t' '$2=="primary"' | wc -l | tr -d ' ')" = "55"
swiftc -module-cache-path .build/cache -target arm64-apple-macosx14.0 -swift-version 5 -O -whole-module-optimization App/*.swift -o .build/MAC-SL
strip -x .build/MAC-SL
mv -f .build/MAC-SL "$app/MacOS/MAC-SL"
swiftc -module-cache-path .build/cache -target arm64-apple-macosx14.0 -swift-version 5 -O -parse-as-library Hypervisor/msl-vz.swift -o .build/msl-vz
strip -x .build/msl-vz
mv -f .build/msl-vz "$runtime/bin/msl-vz"
if rustup target list --installed 2>/dev/null | grep -qx "aarch64-unknown-linux-musl"; then
  LLD="$(find "$(rustc --print sysroot)" -name rust-lld 2>/dev/null | head -n 1)"
  if [[ -n "$LLD" ]]; then
    mkdir -p .build/bin
    ln -sf "$LLD" .build/bin/ld.lld
    CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER="$PWD/.build/bin/ld.lld" \
      RUSTFLAGS="-C target-feature=+crt-static -C link-self-contained=yes" \
      cargo build --offline --release --target aarch64-unknown-linux-musl --manifest-path Guest/Cargo.toml
    cp -f Guest/target/aarch64-unknown-linux-musl/release/msl-guest "$runtime/bin/msl-guest"
    chmod 755 "$runtime/bin/msl-guest"
  fi
fi
if [[ -f .build/AppIcon.icns ]]; then cp -f .build/AppIcon.icns "$app/Resources/"; fi

identity="${CODESIGN_IDENTITY:--}"
sign_flags=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then
  sign_flags+=(--options runtime --timestamp)
fi
codesign "${sign_flags[@]}" --entitlements App/MAC-SL.entitlements "$runtime/bin/msl-vz"
codesign "${sign_flags[@]}" "$target"
codesign --verify --deep --strict "$target"
