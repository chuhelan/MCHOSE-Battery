#!/usr/bin/env zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
WORK_DIR="$ROOT_DIR/work"
OUT_DIR="$ROOT_DIR/outputs"
APP_NAME="MCHOSE Battery.app"
APP_DIR="$OUT_DIR/$APP_NAME"
DMG_NAME="MCHOSE Battery.dmg"
DMG_PATH="$OUT_DIR/$DMG_NAME"
VOL_NAME="MCHOSE Battery"
BUNDLE_ID="local.mchose.battery"
APP_VERSION="${APP_VERSION:-$(tr -d '[:space:]' < "$ROOT_DIR/VERSION" 2>/dev/null || echo "1.0.0")}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
GITHUB_URL="https://github.com/chuhelan/MCHOSE-Battery"

APP_ONLY=false
DO_INSTALL=false
OPEN_DMG=false

for arg in "$@"; do
  case "$arg" in
    --install)
      DO_INSTALL=true
      ;;
    --app-only)
      APP_ONLY=true
      ;;
    --open-dmg)
      OPEN_DMG=true
      ;;
    -h|--help)
      cat <<USAGE
Usage: ./scripts/build-app.sh [options]

Options:
  --app-only   Build only outputs/$APP_NAME (skip DMG packaging)
  --install    Install $APP_NAME into /Applications (or ~/Applications) and launch it
  --open-dmg   Mount and open the generated DMG in Finder
USAGE
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

mkdir -p "$WORK_DIR/clang-module-cache" "$OUT_DIR"

echo "Building release binary..."
HOME=/tmp TMPDIR=/tmp CLANG_MODULE_CACHE_PATH="$WORK_DIR/clang-module-cache" \
  swift build -c release --scratch-path "$WORK_DIR/.build" --disable-sandbox --package-path "$ROOT_DIR"

BIN_PATH="$WORK_DIR/.build/out/Products/Release/MchoseBattery"
if [[ ! -x "$BIN_PATH" ]]; then
  BIN_PATH="$(find "$WORK_DIR/.build" -type f -name MchoseBattery -perm -111 | head -n 1)"
fi
if [[ -z "${BIN_PATH:-}" || ! -x "$BIN_PATH" ]]; then
  echo "Error: compiled MchoseBattery binary not found." >&2
  exit 1
fi

echo "Generating app icon..."
ICNS_PATH="$WORK_DIR/AppIcon.icns"
rm -rf "$WORK_DIR/AppIcon.iconset" "$ICNS_PATH"
swift -module-cache-path "$WORK_DIR/clang-module-cache" "$ROOT_DIR/scripts/generate-icon.swift" "$ICNS_PATH"

echo "Assembling $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/MchoseBattery"
cp "$ICNS_PATH" "$APP_DIR/Contents/Resources/AppIcon.icns"

cat <<EOF > "$APP_DIR/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>zh_CN</string>
        <string>en</string>
    </array>
    <key>CFBundleDisplayName</key>
    <string>MCHOSE Battery</string>
    <key>CFBundleExecutable</key>
    <string>MchoseBattery</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>MCHOSE Battery</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$APP_VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>NSHumanReadableCopyright</key>
    <string>v$APP_VERSION · $GITHUB_URL</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSUserNotificationAlertStyle</key>
    <string>banner</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_DIR"
echo "Built app: $APP_DIR"

build_dmg() {
  local staging_dir="$WORK_DIR/dmg-staging"
  local bg_filename="background.tiff"
  local bg_path="$WORK_DIR/$bg_filename"
  local rw_dmg="$WORK_DIR/MCHOSE-Battery-rw.dmg"
  local dev_name=""
  local mount_dir=""

  cleanup_dmg() {
    if [[ -n "$dev_name" ]]; then
      hdiutil detach "$dev_name" -quiet >/dev/null 2>&1 || hdiutil detach "$dev_name" -force -quiet >/dev/null 2>&1 || true
    fi
  }
  trap cleanup_dmg EXIT

  echo "Generating DMG background..."
  rm -f "$bg_path"
  swift -module-cache-path "$WORK_DIR/clang-module-cache" "$ROOT_DIR/scripts/generate-dmg-background.swift" "$bg_path" "$APP_VERSION"

  echo "Staging DMG contents..."
  rm -rf "$staging_dir" "$rw_dmg"
  mkdir -p "$staging_dir/.background"
  cp -R "$APP_DIR" "$staging_dir/$APP_NAME"
  ln -s /Applications "$staging_dir/Applications"
  cp "$bg_path" "$staging_dir/.background/$bg_filename"

  # Detach any already-mounted disk image sharing the same volume name
  if [[ -d "/Volumes/$VOL_NAME" ]]; then
    local existing_dev
    existing_dev="$(hdiutil info | awk -v vol="/Volumes/$VOL_NAME" '/^\/dev\// {d=$1} index($0, vol) {print d; exit}')"
    if [[ -n "${existing_dev:-}" ]]; then
      hdiutil detach "$existing_dev" -quiet || hdiutil detach "$existing_dev" -force -quiet || true
    fi
  fi

  local staging_mb dmg_size_mb
  staging_mb="$(du -sm "$staging_dir" | awk '{print $1}')"
  dmg_size_mb=$((staging_mb + 24))

  echo "Creating writable DMG (${dmg_size_mb} MB)..."
  hdiutil create \
    -srcfolder "$staging_dir" \
    -volname "$VOL_NAME" \
    -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" \
    -format UDRW \
    -size "${dmg_size_mb}m" \
    "$rw_dmg" >/dev/null

  echo "Mounting DMG to configure drag-to-Applications Finder layout..."
  local attach_info
  attach_info="$(hdiutil attach -readwrite -noverify -noautoopen "$rw_dmg")"
  dev_name="$(printf '%s\n' "$attach_info" | awk '/^\/dev\// {print $1; exit}')"
  mount_dir="$(printf '%s\n' "$attach_info" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

  if [[ -z "$dev_name" || -z "$mount_dir" || ! -d "$mount_dir" ]]; then
    echo "Error: failed to attach writable DMG." >&2
    exit 1
  fi

  local mount_vol_name="${mount_dir:t}"

  if osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$mount_vol_name"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 140, 840, 568}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 104
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:$bg_filename"
    set position of item "$APP_NAME" of container window to {180, 198}
    set position of item "Applications" of container window to {460, 198}
    close
    open
    update without registering applications
    delay 2
    close
  end tell
end tell
APPLESCRIPT
  then
    echo "Finder layout applied."
  else
    echo "Warning: Finder AppleScript styling failed; DMG will still include $APP_NAME and Applications shortcut." >&2
  fi

  # Apply custom volume icon and hide helper folders after Finder finishes updating .DS_Store
  cp "$ICNS_PATH" "$mount_dir/.VolumeIcon.icns"
  if command -v SetFile >/dev/null 2>&1; then
    SetFile -a C "$mount_dir" || true
    SetFile -a V "$mount_dir/.background" || true
  fi

  rm -rf "$mount_dir/.Trashes" >/dev/null 2>&1 || true
  sync
  sleep 1

  echo "Detaching temporary DMG..."
  local detached=false
  for _ in {1..5}; do
    if hdiutil detach "$dev_name" -quiet >/dev/null 2>&1; then
      detached=true
      break
    fi
    sleep 1
  done
  if [[ "$detached" != true ]]; then
    hdiutil detach "$dev_name" -force -quiet
  fi
  dev_name=""

  echo "Compressing final DMG..."
  rm -f "$DMG_PATH"
  hdiutil convert "$rw_dmg" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH" >/dev/null
  rm -rf "$rw_dmg" "$staging_dir"
  trap - EXIT

  echo "Built DMG: $DMG_PATH"
}

if [[ "$APP_ONLY" != true ]]; then
  build_dmg
fi

if [[ "$DO_INSTALL" == true ]]; then
  INSTALL_DIR="/Applications"
  if [[ ! -w "$INSTALL_DIR" ]]; then
    INSTALL_DIR="$HOME/Applications"
    mkdir -p "$INSTALL_DIR"
  fi
  TARGET="$INSTALL_DIR/$APP_NAME"
  rm -rf "$TARGET"
  cp -R "$APP_DIR" "$TARGET"
  codesign --force --deep --sign - "$TARGET"
  echo "Installed: $TARGET"
  open "$TARGET"
fi

if [[ "$OPEN_DMG" == true && -f "$DMG_PATH" ]]; then
  open "$DMG_PATH"
fi
