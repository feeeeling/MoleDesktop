#!/usr/bin/env bash
set -euo pipefail

# Updates version and sha256 in packaging/homebrew/moledesktop.rb (or a custom Cask path).
#
# Usage:
#   scripts/update-cask.sh <version> <sha256-or-sha256-file> [cask-file]
#
# Examples:
#   scripts/update-cask.sh 1.1.1 dist/MoleDesktop-1.1.1-arm64.dmg.sha256
#   scripts/update-cask.sh v1.1.1 012345...abcdef packaging/homebrew/moledesktop.rb

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

if [[ $# -lt 2 ]]; then
    echo "Usage: $0 <version> <sha256-or-sha256-file> [cask-file]" >&2
    exit 1
fi

RAW_VERSION="$1"
SHA_INPUT="$2"
CASK_FILE="${3:-$PROJECT_DIR/packaging/homebrew/moledesktop.rb}"

VERSION="${RAW_VERSION#v}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]]; then
    echo "Error: invalid semantic version '$RAW_VERSION'." >&2
    exit 1
fi

if [[ -f "$SHA_INPUT" ]]; then
    SHA256="$(awk '{print $1; exit}' "$SHA_INPUT" | tr '[:upper:]' '[:lower:]')"
else
    SHA256="$(printf '%s' "$SHA_INPUT" | tr '[:upper:]' '[:lower:]')"
fi

if [[ ! "$SHA256" =~ ^[0-9a-f]{64}$ ]]; then
    echo "Error: expected a 64-character hex SHA-256 hash or .sha256 file, got '$SHA_INPUT'." >&2
    exit 1
fi

if [[ ! -f "$CASK_FILE" ]]; then
    echo "Error: Cask file not found at $CASK_FILE." >&2
    exit 1
fi

VERSION="$VERSION" SHA256="$SHA256" CASK_FILE="$CASK_FILE" python3 - <<'PY'
import os
import re
from pathlib import Path

cask_path = Path(os.environ["CASK_FILE"])
version = os.environ["VERSION"]
sha256 = os.environ["SHA256"]

content = cask_path.read_text(encoding="utf-8")

content, v_count = re.subn(
    r'^(\s*version\s+)"[^"]+"',
    rf'\1"{version}"',
    content,
    count=1,
    flags=re.MULTILINE,
)
content, s_count = re.subn(
    r'^(\s*sha256\s+)"[0-9a-fA-F]{64}"',
    rf'\1"{sha256}"',
    content,
    count=1,
    flags=re.MULTILINE,
)

if v_count != 1 or s_count != 1:
    raise SystemExit(f"Failed to update version ({v_count}) or sha256 ({s_count}) in {cask_path}")

cask_path.write_text(content, encoding="utf-8")
PY

if command -v ruby >/dev/null 2>&1; then
    ruby -c "$CASK_FILE" >/dev/null
fi

echo "==> Updated $CASK_FILE"
echo "    version : $VERSION"
echo "    sha256  : $SHA256"
