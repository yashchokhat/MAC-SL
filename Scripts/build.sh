#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/{cache,vendor}
if [[ ! -x .build/vendor/bin/limactl ]]; then
  source_dir="${LIMA_PREFIX:-/opt/homebrew/opt/lima}"
  if [[ -x "$source_dir/bin/limactl" ]]; then
    cp -RL "$source_dir/." .build/vendor/
  else
    bottle="$HOME/Library/Caches/Homebrew/lima--2.3.2"
    if [[ ! -f "$bottle" ]] || [[ "$(shasum -a 256 "$bottle" | cut -d' ' -f1)" != 9723b03733a6cf6606c3c814ebe510b91bde023cbf6036ff33bff30426711989 ]]; then
      echo 'Install Lima 2.3.2 with Homebrew or set LIMA_PREFIX to a compatible distribution.' >&2; exit 1
    fi
    tar xzf "$bottle" -C .build/vendor --strip-components 2
  fi
fi
cargo build --offline --release --manifest-path Engine/Cargo.toml
swiftc -module-cache-path .build/cache Scripts/Icon.swift -o .build/icon
.build/icon
target="${OUTPUT:-MAC-SL.app}"
app="$target/Contents"
runtime="$app/Resources/runtime"
mkdir -p "$app/MacOS" "$runtime/bin" "$runtime/share/lima"
cp -f App/Assets/*.png "$app/Resources/"
if [[ -f LICENSE ]]; then cp -f LICENSE "$app/Resources/LICENSE"; fi
cp -f App/Info.plist "$app/"
minos=$(otool -l .build/vendor/bin/limactl | awk '/minos/{print $2;exit}')
if [[ -n "$minos" ]] && (( ${minos%%.*} >= 14 )); then
  plutil -replace LSMinimumSystemVersion -string "$minos" "$app/Info.plist"
fi
plutil -lint "$app/Info.plist"
for tool in Engine/target/release/msl .build/vendor/bin/limactl; do
  dest="$runtime/bin/${tool##*/}"
  if ! cmp -s "$tool" "$dest"; then
    cp "$tool" "$dest.new"
    mv -f "$dest.new" "$dest"
  fi
done
cp -f .build/vendor/{LICENSE,NOTICE} "$runtime/"
cp -f -R .build/vendor/share/lima/{templates,lima-guestagent.Linux-aarch64.gz} "$runtime/share/lima/"
for id in $("$runtime/bin/msl" catalog); do
  test -f "$runtime/share/lima/templates/$id.yaml" || { echo "Missing template $id"; exit 1; }
done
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
