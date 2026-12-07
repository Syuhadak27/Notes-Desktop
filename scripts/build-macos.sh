#!/usr/bin/env bash
# Build the native macOS app. Requires Xcode (xcodebuild), not just the
# Command Line Tools.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$ROOT/macOS/MyNote.xcodeproj"
SCHEME="MyNote"
CONFIG="${CONFIG:-Release}"
DERIVED="$ROOT/build/DerivedData"

fail() { echo "error: $*" >&2; exit 1; }

if [[ "$(uname -s)" != "Darwin" ]]; then
    fail "Skrip ini hanya untuk macOS."
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
    fail "xcodebuild tidak ditemukan. Pasang Xcode dari App Store / developer.apple.com."
fi

if ! xcodebuild -version >/dev/null 2>&1; then
    fail "xcodebuild gagal dijalankan. Pastikan 'xcode-select -p' menunjuk ke Xcode.app, bukan Command Line Tools."
fi

[[ -d "$PROJECT" ]] || fail "Project tidak ditemukan: $PROJECT"

echo "==> Xcode"
xcodebuild -version

echo "==> Validasi project & scheme"
xcodebuild -project "$PROJECT" -list

echo "==> Build ($CONFIG, deployment target 13.0)"
xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$CONFIG" \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$DERIVED" \
    MACOSX_DEPLOYMENT_TARGET=13.0 \
    CODE_SIGNING_ALLOWED=NO \
    build

APP="$DERIVED/Build/Products/$CONFIG/MyNote.app"
[[ -d "$APP" ]] || fail "Build selesai tetapi $APP tidak ditemukan."

echo ""
echo "Aplikasi: $APP"
echo "Jalankan dengan: open \"$APP\""
