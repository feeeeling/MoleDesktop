#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="MoleDesktop"
DIST_DIR="${DIST_DIR:-$PROJECT_DIR/dist}"
APP_BUNDLE="${APP_BUNDLE:-$DIST_DIR/$APP_NAME.app}"
ARCH="${DMG_ARCH:-$(uname -m)}"
VOL_NAME="${DMG_VOLUME_NAME:-MoleDesktop}"

if [[ ! -d "$APP_BUNDLE" ]]; then
    echo "Error: $APP_BUNDLE not found. Run ./scripts/build-app.sh first." >&2
    exit 1
fi

# Resolve version from APP_VERSION env or Info.plist
if [[ -n "${APP_VERSION:-}" ]]; then
    VERSION="$APP_VERSION"
elif [[ -f "$APP_BUNDLE/Contents/Info.plist" ]]; then
    VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || echo "1.2.0")"
else
    VERSION="1.2.0"
fi

DMG_FILENAME="${APP_NAME}-${VERSION}-${ARCH}.dmg"
FINAL_DMG="$DIST_DIR/$DMG_FILENAME"
SHA_FILE="${FINAL_DMG}.sha256"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/moledesktop-dmg.XXXXXX")"
STAGING_DIR="$WORK_DIR/staging"
RW_DMG="$WORK_DIR/${APP_NAME}-rw.dmg"
MOUNT_POINT=""
MOUNT_DEVICE=""

cleanup() {
    set +e
    if [[ -n "$MOUNT_DEVICE" ]]; then
        hdiutil detach "$MOUNT_DEVICE" -quiet 2>/dev/null || hdiutil detach -force "$MOUNT_DEVICE" -quiet 2>/dev/null || true
    elif [[ -n "$MOUNT_POINT" ]] && [[ -d "$MOUNT_POINT" ]]; then
        hdiutil detach "$MOUNT_POINT" -quiet 2>/dev/null || hdiutil detach -force "$MOUNT_POINT" -quiet 2>/dev/null || true
    fi
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

echo "==> Preparing DMG staging directory for $DMG_FILENAME..."
mkdir -p "$STAGING_DIR/.background"
ditto "$APP_BUNDLE" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

echo "==> Rendering Retina DMG background image..."
BG_PNG="$STAGING_DIR/.background/background.png"
swift "$SCRIPT_DIR/render-dmg-background.swift" "$BG_PNG" "$VERSION"

# Copy custom volume icon from app icon if available
if [[ -f "$APP_BUNDLE/Contents/Resources/AppIcon.icns" ]]; then
    cp "$APP_BUNDLE/Contents/Resources/AppIcon.icns" "$STAGING_DIR/.VolumeIcon.icns"
fi

# Calculate generous read-write image size (staging MB + 32MB headroom)
STAGING_KB="$(du -sk "$STAGING_DIR" | awk '{print $1}')"
DMG_SIZE_MB=$(( (STAGING_KB / 1024) + 32 ))
if [[ "$DMG_SIZE_MB" -lt 48 ]]; then
    DMG_SIZE_MB=48
fi

echo "==> Creating temporary read-write disk image (${DMG_SIZE_MB}MB)..."
hdiutil create \
    -srcfolder "$STAGING_DIR" \
    -volname "$VOL_NAME" \
    -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" \
    -format UDRW \
    -size "${DMG_SIZE_MB}m" \
    "$RW_DMG" >/dev/null

echo "==> Mounting read-write disk image..."
ATTACH_OUTPUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
MOUNT_DEVICE="$(printf '%s\n' "$ATTACH_OUTPUT" | awk '/\/Volumes\// {print $1; exit}')"
MOUNT_POINT="$(printf '%s\n' "$ATTACH_OUTPUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

if [[ -z "$MOUNT_POINT" ]] || [[ ! -d "$MOUNT_POINT" ]]; then
    echo "Error: failed to mount read-write DMG." >&2
    printf '%s\n' "$ATTACH_OUTPUT" >&2
    exit 1
fi
echo "    Mounted at: $MOUNT_POINT ($MOUNT_DEVICE)"

# Apply custom volume icon attribute & hide background directory if SetFile is available
if command -v SetFile >/dev/null 2>&1; then
    [[ -f "$MOUNT_POINT/.VolumeIcon.icns" ]] && SetFile -c icnC "$MOUNT_POINT/.VolumeIcon.icns" 2>/dev/null || true
    SetFile -a C "$MOUNT_POINT" 2>/dev/null || true
    SetFile -a V "$MOUNT_POINT/.background" 2>/dev/null || true
fi

# Configure Finder window appearance; gracefully degrade in headless CI environments
MOUNT_DISK_NAME="$(basename "$MOUNT_POINT")"
if [[ "${SKIP_FINDER_LAYOUT:-0}" != "1" ]] && pgrep -x Finder >/dev/null 2>&1; then
    echo "==> Applying Finder drag-to-install layout..."
    if osascript <<APPLESCRIPT >/dev/null 2>&1
with timeout of 20 seconds
    tell application "Finder"
        tell disk "$MOUNT_DISK_NAME"
            open
            delay 1
            set current view of container window to icon view
            set toolbar visible of container window to false
            set statusbar visible of container window to false
            set the bounds of container window to {200, 120, 860, 540}
            set viewOptions to the icon view options of container window
            set arrangement of viewOptions to not arranged
            set icon size of viewOptions to 112
            set text size of viewOptions to 13
            set background picture of viewOptions to file ".background:background.png"
            set position of item "$APP_NAME.app" of container window to {175, 205}
            set position of item "Applications" of container window to {485, 205}
            update without registering applications
            delay 1
            close
        end tell
    end tell
end timeout
APPLESCRIPT
    then
        echo "    Finder window layout configured successfully."
    else
        echo "    Note: Finder AppleScript layout skipped (headless/non-GUI session); DMG remains valid."
    fi
else
    echo "==> Headless mode or Finder inactive; skipping AppleScript layout customization."
fi

# Ensure Spotlight/FSEvents clutter does not bloat or lock the image
rm -rf "$MOUNT_POINT/.fseventsd" "$MOUNT_POINT/.Trashes" 2>/dev/null || true
sync

echo "==> Detaching temporary disk image..."
hdiutil detach "$MOUNT_DEVICE" -quiet || {
    sleep 2
    hdiutil detach -force "$MOUNT_DEVICE" -quiet
}
MOUNT_DEVICE=""
MOUNT_POINT=""

echo "==> Compressing final read-only DMG ($DMG_FILENAME)..."
mkdir -p "$DIST_DIR"
rm -f "$FINAL_DMG" "$SHA_FILE"
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$FINAL_DMG" >/dev/null

echo "==> Verifying disk image integrity..."
hdiutil verify "$FINAL_DMG" >/dev/null

echo "==> Generating SHA-256 checksum..."
(
    cd "$DIST_DIR"
    shasum -a 256 "$DMG_FILENAME" > "$SHA_FILE"
)

DMG_SIZE="$(du -sh "$FINAL_DMG" | awk '{print $1}')"
SHA_VALUE="$(awk '{print $1}' "$SHA_FILE")"
echo "==> Done: $FINAL_DMG ($DMG_SIZE)"
echo "    SHA-256: $SHA_VALUE"
echo "    Checksum file: $SHA_FILE"
