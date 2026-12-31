#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="MoleDesktop"
BUNDLE_ID="fit.mole.MoleDesktop"
VERSION="${APP_VERSION:-1.1.1}"
BUILD_NUMBER="${BUILD_NUMBER:-3}"
DIST_DIR="${DIST_DIR:-$PROJECT_DIR/dist}"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
ICON_ARTWORK="${ICON_ARTWORK:-$PROJECT_DIR/assets/icons/icon-obsidian-raw.png}"
REQUIRE_BUNDLED_MOLE="${REQUIRE_BUNDLED_MOLE:-0}"

resolve_symlink() {
    local target="$1"
    if command -v readlink >/dev/null 2>&1 && readlink -f "$target" >/dev/null 2>&1; then
        readlink -f "$target"
        return 0
    fi
    local source="$target"
    local hops=0
    while [[ -L "$source" ]]; do
        hops=$((hops + 1))
        if [[ "$hops" -gt 32 ]]; then
            return 1
        fi
        local dir
        dir="$(cd -P "$(dirname "$source")" && pwd)"
        source="$(readlink "$source")"
        [[ "$source" != /* ]] && source="$dir/$source"
    done
    printf '%s/%s\n' "$(cd -P "$(dirname "$source")" && pwd)" "$(basename "$source")"
}

is_valid_mole_libexec() {
    local dir="$1"
    [[ -n "$dir" ]] \
        && [[ -f "$dir/mole" ]] \
        && [[ -d "$dir/bin" ]] \
        && [[ -d "$dir/lib" ]] \
        && [[ -f "$dir/lib/core/common.sh" ]]
}

detect_mole_libexec() {
    # 1. Explicit override via MOLE_LIBEXEC_DIR
    if [[ -n "${MOLE_LIBEXEC_DIR:-}" ]]; then
        if is_valid_mole_libexec "$MOLE_LIBEXEC_DIR"; then
            printf '%s\n' "$MOLE_LIBEXEC_DIR"
            return 0
        fi
        echo "Warning: MOLE_LIBEXEC_DIR='$MOLE_LIBEXEC_DIR' is not a valid mole libexec directory." >&2
    fi

    # 2. Infer from `which mo` / `which mole` via symlink resolution
    local cmd_path resolved_path candidate_dir parent_dir
    for cmd_name in mo mole; do
        if cmd_path="$(command -v "$cmd_name" 2>/dev/null || true)" && [[ -n "$cmd_path" ]]; then
            if resolved_path="$(resolve_symlink "$cmd_path" 2>/dev/null || true)" && [[ -n "$resolved_path" ]]; then
                candidate_dir="$(dirname "$resolved_path")"
                if is_valid_mole_libexec "$candidate_dir"; then
                    printf '%s\n' "$candidate_dir"
                    return 0
                fi
                parent_dir="$(dirname "$candidate_dir")"
                if is_valid_mole_libexec "$parent_dir/libexec"; then
                    printf '%s\n' "$parent_dir/libexec"
                    return 0
                fi
            fi
        fi
    done

    # 3. Standard Homebrew opt & Cellar locations (newest version first)
    for opt_dir in /opt/homebrew/opt/mole/libexec /usr/local/opt/mole/libexec; do
        if is_valid_mole_libexec "$opt_dir"; then
            printf '%s\n' "$opt_dir"
            return 0
        fi
    done

    local cellar_candidate
    for cellar_root in /opt/homebrew/Cellar/mole /usr/local/Cellar/mole; do
        if [[ -d "$cellar_root" ]]; then
            while IFS= read -r cellar_candidate; do
                if is_valid_mole_libexec "$cellar_candidate"; then
                    printf '%s\n' "$cellar_candidate"
                    return 0
                fi
            done < <(ls -1d "$cellar_root"/*/libexec 2>/dev/null | sort -Vr || true)
        fi
    done

    return 1
}

echo "==> Building $APP_NAME v$VERSION (Release)..."
cd "$PROJECT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
    echo "Error: compiled binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

echo "==> Generating macOS app icon..."
if [[ -f "$ICON_ARTWORK" ]] && [[ -f "$SCRIPT_DIR/build-icon-from-artwork.swift" ]]; then
    swift "$SCRIPT_DIR/build-icon-from-artwork.swift" \
        --input "$ICON_ARTWORK" \
        --icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
else
    echo "Note: artwork not found at $ICON_ARTWORK, falling back to generate-icon.swift"
    swift "$SCRIPT_DIR/generate-icon.swift" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

# Bundle open-source Mole CLI engine (GPL-3.0-or-later) for zero-dependency execution
BUNDLED_ENGINE_STATUS="not bundled"
DETECTED_LIBEXEC="$(detect_mole_libexec || true)"
if [[ -n "$DETECTED_LIBEXEC" ]]; then
    echo "==> Bundling Mole CLI engine from $DETECTED_LIBEXEC..."
    DEST_MOLE_DIR="$APP_BUNDLE/Contents/Resources/mole"
    mkdir -p "$DEST_MOLE_DIR"
    cp "$DETECTED_LIBEXEC/mole" "$DEST_MOLE_DIR/mole"
    cp -R "$DETECTED_LIBEXEC/bin" "$DEST_MOLE_DIR/bin"
    cp -R "$DETECTED_LIBEXEC/lib" "$DEST_MOLE_DIR/lib"

    # Preserve upstream GPL-3.0 LICENSE alongside bundled engine
    UPSTREAM_LICENSE="$(dirname "$DETECTED_LIBEXEC")/LICENSE"
    if [[ -f "$UPSTREAM_LICENSE" ]]; then
        cp "$UPSTREAM_LICENSE" "$DEST_MOLE_DIR/LICENSE"
    elif [[ -f "$PROJECT_DIR/LICENSE" ]]; then
        cp "$PROJECT_DIR/LICENSE" "$DEST_MOLE_DIR/LICENSE"
    fi

    # Clean stray macOS metadata and enforce executable bits
    find "$DEST_MOLE_DIR" -name '.DS_Store' -delete
    chmod +x "$DEST_MOLE_DIR/mole"
    find "$DEST_MOLE_DIR/bin" -type f -exec chmod +x {} +

    BUNDLED_ENGINE_STATUS="bundled ($DETECTED_LIBEXEC)"
else
    if [[ "$REQUIRE_BUNDLED_MOLE" == "1" ]]; then
        echo "Error: MOLE_LIBEXEC_DIR not found and REQUIRE_BUNDLED_MOLE=1 is set." >&2
        exit 1
    fi
    echo "Warning: Mole CLI libexec not found on this machine; building without bundled engine." >&2
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>MoleDesktop uses Finder to safely move protected applications and associated data to the Trash when macOS App Management permissions require Finder mediation.</string>
    <key>NSHumanReadableCopyright</key>
    <string>Licensed under GNU GPL-3.0-or-later. Powered by open-source Mole CLI (https://mole.fit).</string>
</dict>
</plist>
EOF

echo "==> Stripping extended attributes before signing..."
xattr -cr "$APP_BUNDLE"

echo "==> Ad-hoc signing embedded binaries and $APP_BUNDLE..."
if [[ -d "$APP_BUNDLE/Contents/Resources/mole/bin" ]]; then
    for helper_bin in \
        "$APP_BUNDLE/Contents/Resources/mole/bin/analyze-go" \
        "$APP_BUNDLE/Contents/Resources/mole/bin/status-go"
    do
        if [[ -f "$helper_bin" ]]; then
            codesign --force --sign - "$helper_bin"
        fi
    done
fi

codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Verifying strict code signature..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

APP_SIZE="$(du -sh "$APP_BUNDLE" | awk '{print $1}')"
echo "==> Done: $APP_BUNDLE ($APP_SIZE, version $VERSION, engine: $BUNDLED_ENGINE_STATUS)"
ls -la "$APP_BUNDLE/Contents"
