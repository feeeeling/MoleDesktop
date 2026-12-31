#!/usr/bin/env bash
set -euo pipefail

# MoleDesktop Zero-Friction Installer (macOS Apple Silicon)
# Installs MoleDesktop.app directly into /Applications with built-in Mole engine,
# SHA-256 verification, and automatic quarantine removal — no Homebrew required.
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/feeeeling/MoleDesktop/main/scripts/install.sh | bash
#   MOLE_VERSION=1.1.0 curl -fsSL https://raw.githubusercontent.com/feeeeling/MoleDesktop/main/scripts/install.sh | bash
#   bash scripts/install.sh --dry-run [--version 1.1.0]

REPO="${MOLE_REPO:-feeeeling/MoleDesktop}"
APP_NAME="MoleDesktop"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
REQUESTED_VERSION="${MOLE_VERSION:-}"
DRY_RUN=0

usage() {
    cat <<EOF
MoleDesktop Installer — Zero-dependency macOS installation

Usage:
  install.sh [options]

Options:
  --version <ver>       Install a specific release version (e.g. 1.1.0 or v1.1.0)
  --install-dir <dir>   Target Applications folder (default: /Applications)
  --dry-run             Preview download URLs and install actions without modifying the system
  -h, --help            Show this help message

Environment variables:
  MOLE_VERSION          Same as --version
  MOLE_REPO             GitHub repository (default: feeeeling/MoleDesktop)
  INSTALL_DIR           Same as --install-dir
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version|-v)
            [[ $# -ge 2 ]] || { echo "Error: --version requires a value." >&2; exit 1; }
            REQUESTED_VERSION="$2"
            shift 2
            ;;
        --install-dir)
            [[ $# -ge 2 ]] || { echo "Error: --install-dir requires a value." >&2; exit 1; }
            INSTALL_DIR="$2"
            shift 2
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: unknown option '$1'. Run with --help for usage." >&2
            exit 1
            ;;
    esac
done

info()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn()  { printf '\033[1;33mWarning:\033[0m %s\n' "$*" >&2; }
error() { printf '\033[1;31mError:\033[0m %s\n' "$*" >&2; }

# 1. Platform & architecture checks
if [[ "$(uname -s)" != "Darwin" ]]; then
    error "MoleDesktop only supports macOS (detected: $(uname -s))."
    exit 1
fi

ARCH="$(uname -m)"
if [[ "$ARCH" != "arm64" ]]; then
    error "MoleDesktop currently ships for Apple Silicon (arm64); detected architecture: $ARCH."
    exit 1
fi

MACOS_VERSION="$(sw_vers -productVersion 2>/dev/null || echo "0.0")"
MACOS_MAJOR="${MACOS_VERSION%%.*}"
if [[ "$MACOS_MAJOR" =~ ^[0-9]+$ ]] && [[ "$MACOS_MAJOR" -lt 14 ]]; then
    error "MoleDesktop requires macOS 14 (Sonoma) or newer; detected macOS $MACOS_VERSION."
    exit 1
fi

# 2. Resolve release version from MOLE_VERSION or GitHub Releases API
resolve_latest_version() {
    local api_url="https://api.github.com/repos/${REPO}/releases/latest"
    local json tag=""
    if ! json="$(curl -fsSL -H "Accept: application/vnd.github+json" --connect-timeout 10 --max-time 20 "$api_url" 2>/dev/null)"; then
        return 1
    fi
    if command -v python3 >/dev/null 2>&1; then
        tag="$(printf '%s' "$json" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("tag_name",""))' 2>/dev/null || true)"
    fi
    if [[ -z "$tag" ]]; then
        tag="$(printf '%s\n' "$json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
    fi
    tag="${tag#v}"
    [[ -n "$tag" ]] || return 1
    printf '%s\n' "$tag"
}

if [[ -n "$REQUESTED_VERSION" ]]; then
    VERSION="${REQUESTED_VERSION#v}"
    VERSION_SOURCE="specified"
else
    info "Checking latest MoleDesktop release from github.com/${REPO}..."
    if VERSION="$(resolve_latest_version)"; then
        VERSION_SOURCE="github-latest"
    else
        if [[ "$DRY_RUN" == "1" ]]; then
            VERSION="1.1.0"
            VERSION_SOURCE="fallback-preview (GitHub API unreachable or no release published yet)"
        else
            error "Failed to query the latest release from github.com/${REPO}."
            echo "Tip: specify a version explicitly via MOLE_VERSION=1.1.0" >&2
            exit 1
        fi
    fi
fi

BASE_URL="https://github.com/${REPO}/releases/download/v${VERSION}"
DMG_NAME="${APP_NAME}-${VERSION}-${ARCH}.dmg"
ZIP_NAME="${APP_NAME}-${VERSION}-${ARCH}.zip"
DMG_URL="${BASE_URL}/${DMG_NAME}"
DMG_SHA_URL="${DMG_URL}.sha256"
ZIP_URL="${BASE_URL}/${ZIP_NAME}"
ZIP_SHA_URL="${ZIP_URL}.sha256"
TARGET_APP="${INSTALL_DIR}/${APP_NAME}.app"

if [[ "$DRY_RUN" == "1" ]]; then
    info "[DRY RUN] MoleDesktop installation plan"
    echo "  System         : macOS ${MACOS_VERSION} (${ARCH})"
    echo "  Repository     : ${REPO}"
    echo "  Version        : ${VERSION} (${VERSION_SOURCE})"
    echo "  Primary asset  : ${DMG_URL}"
    echo "  Primary SHA256 : ${DMG_SHA_URL}"
    echo "  Fallback asset : ${ZIP_URL}"
    echo "  Target path    : ${TARGET_APP}"
    echo "  Steps          : download -> verify SHA-256 -> mount DMG -> backup/replace app -> unmount -> clear com.apple.quarantine"
    info "[DRY RUN] Complete — no files were downloaded or modified."
    exit 0
fi

# 3. Prepare temporary workspace with guaranteed cleanup
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/moledesktop-install.XXXXXX")"
MOUNT_DIR="$WORK_DIR/mount"
BACKUP_APP=""
MOUNTED=0

cleanup() {
    set +e
    if [[ "$MOUNTED" == "1" ]] && [[ -d "$MOUNT_DIR" ]]; then
        hdiutil detach "$MOUNT_DIR" -quiet 2>/dev/null || hdiutil detach -force "$MOUNT_DIR" -quiet 2>/dev/null || true
    fi
    if [[ -n "$BACKUP_APP" ]] && [[ -d "$BACKUP_APP" ]] && [[ ! -d "$TARGET_APP" ]]; then
        warn "Restoring previous ${TARGET_APP} from backup..."
        mv "$BACKUP_APP" "$TARGET_APP" 2>/dev/null || true
    fi
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

verify_sha256() {
    local file_path="$1"
    local sha_file="$2"
    local expected actual
    expected="$(awk '{print $1; exit}' "$sha_file" | tr '[:upper:]' '[:lower:]')"
    if [[ ! "$expected" =~ ^[0-9a-f]{64}$ ]]; then
        error "Invalid SHA-256 checksum file format."
        return 1
    fi
    actual="$(shasum -a 256 "$file_path" | awk '{print $1}' | tr '[:upper:]' '[:lower:]')"
    if [[ "$actual" != "$expected" ]]; then
        error "SHA-256 mismatch!"
        echo "  Expected: $expected" >&2
        echo "  Actual  : $actual" >&2
        return 1
    fi
    info "SHA-256 verified (${actual:0:16}...)."
}

# 4. Download DMG (fallback to ZIP if DMG is unavailable)
ARTIFACT_KIND=""
ARTIFACT_PATH=""
SHA_PATH=""

info "Downloading ${DMG_NAME}..."
if curl -fL --progress-bar --connect-timeout 15 --retry 2 "$DMG_URL" -o "$WORK_DIR/$DMG_NAME"; then
    ARTIFACT_KIND="dmg"
    ARTIFACT_PATH="$WORK_DIR/$DMG_NAME"
    if curl -fsSL --connect-timeout 10 "$DMG_SHA_URL" -o "$WORK_DIR/$DMG_NAME.sha256"; then
        SHA_PATH="$WORK_DIR/$DMG_NAME.sha256"
    fi
else
    warn "DMG asset not available; falling back to ${ZIP_NAME}..."
    if curl -fL --progress-bar --connect-timeout 15 --retry 2 "$ZIP_URL" -o "$WORK_DIR/$ZIP_NAME"; then
        ARTIFACT_KIND="zip"
        ARTIFACT_PATH="$WORK_DIR/$ZIP_NAME"
        if curl -fsSL --connect-timeout 10 "$ZIP_SHA_URL" -o "$WORK_DIR/$ZIP_NAME.sha256"; then
            SHA_PATH="$WORK_DIR/$ZIP_NAME.sha256"
        fi
    else
        error "Failed to download ${APP_NAME} v${VERSION} (.dmg and .zip both unavailable)."
        exit 1
    fi
fi

if [[ -n "$SHA_PATH" ]]; then
    verify_sha256 "$ARTIFACT_PATH" "$SHA_PATH"
else
    warn "No .sha256 checksum file found alongside release artifact; continuing."
fi

# 5. Extract / mount and locate MoleDesktop.app
SOURCE_APP=""
if [[ "$ARTIFACT_KIND" == "dmg" ]]; then
    info "Mounting disk image silently..."
    mkdir -p "$MOUNT_DIR"
    hdiutil attach -nobrowse -quiet -mountpoint "$MOUNT_DIR" "$ARTIFACT_PATH"
    MOUNTED=1
    SOURCE_APP="$MOUNT_DIR/${APP_NAME}.app"
else
    info "Extracting archive..."
    mkdir -p "$WORK_DIR/extract"
    ditto -x -k "$ARTIFACT_PATH" "$WORK_DIR/extract"
    SOURCE_APP="$WORK_DIR/extract/${APP_NAME}.app"
fi

if [[ ! -d "$SOURCE_APP" ]]; then
    error "${APP_NAME}.app not found inside downloaded release artifact."
    exit 1
fi

# 6. Install into /Applications with atomic backup/restore protection
run_install_cmd() {
    if [[ -w "$INSTALL_DIR" ]]; then
        "$@"
    else
        info "Administrator privileges required to write to ${INSTALL_DIR}..."
        sudo "$@"
    fi
}

mkdir -p "$INSTALL_DIR" 2>/dev/null || run_install_cmd mkdir -p "$INSTALL_DIR"

if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
    info "Closing running ${APP_NAME} instance..."
    osascript -e "tell application \"${APP_NAME}\" to quit" >/dev/null 2>&1 || true
    sleep 1
fi

if [[ -d "$TARGET_APP" ]]; then
    info "Backing up existing ${TARGET_APP}..."
    BACKUP_APP="$WORK_DIR/${APP_NAME}.backup.app"
    if [[ -w "$INSTALL_DIR" ]]; then
        mv "$TARGET_APP" "$BACKUP_APP"
    else
        sudo rm -rf "$TARGET_APP"
    fi
fi

info "Installing ${APP_NAME} v${VERSION} to ${TARGET_APP}..."
run_install_cmd ditto "$SOURCE_APP" "$TARGET_APP"

if [[ "$MOUNTED" == "1" ]]; then
    info "Unmounting disk image..."
    hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach -force "$MOUNT_DIR" -quiet
    MOUNTED=0
fi

info "Removing macOS Gatekeeper quarantine attribute..."
run_install_cmd xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true

# Installation succeeded; discard backup
BACKUP_APP=""

echo ""
printf '\033[1;32m✓ MoleDesktop v%s 安装完成 / Installed successfully!\033[0m\n' "$VERSION"
echo "  路径 / Location : ${TARGET_APP}"
echo "  内核 / Engine   : 内置 Mole CLI 引擎，开箱即用 (Built-in Mole engine ready)"
echo "  启动 / Launch   : open -a MoleDesktop"
echo ""
