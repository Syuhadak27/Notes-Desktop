#!/usr/bin/env bash
# Package the built .app into a ZIP and (when available) a DMG.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${CONFIG:-Release}"
APP="$ROOT/build/DerivedData/Build/Products/$CONFIG/MyNote.app"
OUT="$ROOT/artifacts"
VERSION="${VERSION:-1.2.0}"

fail() { echo "error: $*" >&2; exit 1; }

[[ -d "$APP" ]] || fail "Aplikasi belum dibangun ($APP). Jalankan scripts/build-macos.sh dulu."

mkdir -p "$OUT"

ZIP="$OUT/MyNote-macOS-$VERSION.zip"
rm -f "$ZIP"
echo "==> ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
echo "    $ZIP"

if command -v hdiutil >/dev/null 2>&1; then
    echo "==> DMG"
    STAGE="$(mktemp -d)"
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    DMG="$OUT/MyNote-macOS-$VERSION.dmg"
    rm -f "$DMG"
    hdiutil create -volname "MyNote" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
    rm -rf "$STAGE"
    echo "    $DMG"
else
    echo "hdiutil tidak tersedia; DMG dilewati."
fi

echo ""
echo "Artefak di: $OUT"
