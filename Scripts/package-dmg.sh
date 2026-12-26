#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "${SKIP_BUILD:-0}" != "1" ]]; then
  ./Scripts/build.sh
fi

app="MAC-SL.app"
if [[ ! -d "$app" ]]; then
  echo "Missing $app. Run ./Scripts/build.sh first." >&2
  exit 1
fi

version=$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")
mkdir -p dist
dmg="dist/MAC-SL-${version}-arm64.dmg"
rw_dmg=".build/MAC-SL-${version}-rw.dmg"
stage=".build/dmg-stage"
mount_dir=""

cleanup() {
  if [[ -n "$mount_dir" && -d "$mount_dir" ]]; then
    hdiutil detach "$mount_dir" -quiet || hdiutil detach "$mount_dir" -force -quiet || true
  fi
  rm -rf "$stage" "$rw_dmg"
}
trap cleanup EXIT

rm -rf "$stage" "$rw_dmg" "$dmg" "$dmg.sha256"
mkdir -p "$stage"
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
if [[ -f LICENSE ]]; then cp -f LICENSE "$stage/LICENSE"; fi

hdiutil create -volname "MAC-SL" -srcfolder "$stage" -ov -format UDRW "$rw_dmg" >/dev/null
attach_out=$(hdiutil attach -readwrite -noverify -noautoopen "$rw_dmg")
mount_dir=$(echo "$attach_out" | awk -F'\t' '/\/Volumes\//{print $NF; exit}')

if [[ -n "$mount_dir" && -f .build/AppIcon.icns ]]; then
  cp -f .build/AppIcon.icns "$mount_dir/.VolumeIcon.icns"
  if command -v SetFile >/dev/null 2>&1; then
    SetFile -c icnC "$mount_dir/.VolumeIcon.icns" || true
    SetFile -a C "$mount_dir" || true
  fi
fi

if [[ -n "$mount_dir" ]]; then
  sync
  hdiutil detach "$mount_dir" -quiet
  mount_dir=""
fi

hdiutil convert "$rw_dmg" -format UDZO -imagekey zlib-level=9 -o "$dmg" >/dev/null
hdiutil verify "$dmg" >/dev/null
shasum -a 256 "$dmg" > "$dmg.sha256"
echo "Created $dmg ($(du -h "$dmg" | cut -f1))"
cat "$dmg.sha256"
