#!/bin/sh
# One-line installer:
#   curl -fsSL https://raw.githubusercontent.com/JIRAYUTRPY/claude-sessions/main/scripts/install.sh | sh
set -eu
REPO="${REPO:-JIRAYUTRPY/claude-sessions}"
ASSET="ClaudeSessions-macOS.zip"
URL="https://github.com/$REPO/releases/latest/download/$ASSET"
DEST="${DEST:-$HOME/Applications}"
APP="Claude Sessions.app"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "→ Downloading $URL"
curl -fsSL "$URL" -o "$tmp/$ASSET"
curl -fsSL "$URL.sha256" -o "$tmp/$ASSET.sha256"

echo "→ Verifying checksum"
(cd "$tmp" && shasum -a 256 -c "$ASSET.sha256")

ditto -x -k "$tmp/$ASSET" "$tmp/unpacked"
mkdir -p "$DEST"
pkill -x ClaudeSessions 2>/dev/null || true
rm -rf "$DEST/$APP"
mv "$tmp/unpacked/$APP" "$DEST/"
xattr -dr com.apple.quarantine "$DEST/$APP" 2>/dev/null || true

echo "✓ Installed $DEST/$APP"
open "$DEST/$APP"
