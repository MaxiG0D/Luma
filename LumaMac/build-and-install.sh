#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT="$REPO_ROOT/VoidLink.xcodeproj"
SCHEME="Luma macOS"
CONFIGURATION="Release"
DESTINATION="platform=macOS,arch=arm64"
INSTALL_PATH="/Applications/Luma.app"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

echo "==> Building $SCHEME ($CONFIGURATION, arm64)…"
xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIGURATION" -destination "$DESTINATION" build

BUILD_SETTINGS="$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIGURATION" -destination "$DESTINATION" -showBuildSettings)"
TARGET_BUILD_DIR="$(printf '%s\n' "$BUILD_SETTINGS" | awk -F ' = ' '/^[[:space:]]*TARGET_BUILD_DIR = /{print $2; exit}')"
FULL_PRODUCT_NAME="$(printf '%s\n' "$BUILD_SETTINGS" | awk -F ' = ' '/^[[:space:]]*FULL_PRODUCT_NAME = /{print $2; exit}')"
APP_PATH="$TARGET_BUILD_DIR/$FULL_PRODUCT_NAME"

if [[ ! -d "$APP_PATH" ]]; then
    echo "ERROR: Built app not found at $APP_PATH" >&2
    exit 1
fi

echo "==> Stopping any running Luma instance…"
pkill -x Luma || true
for _ in {1..20}; do
    pgrep -x Luma >/dev/null || break
    sleep 0.1
done

if [[ -d "$INSTALL_PATH" ]]; then
    echo "==> Updating $INSTALL_PATH in-place (preserving bundle inode)…"
    rsync -a --delete "$APP_PATH/" "$INSTALL_PATH/"
else
    echo "==> Installing $INSTALL_PATH…"
    ditto "$APP_PATH" "$INSTALL_PATH"
fi

echo "==> Unregistering and removing DerivedData duplicate(s)…"
for candidate in "$APP_PATH" "${TARGET_BUILD_DIR:h}/Debug/$FULL_PRODUCT_NAME"; do
    if [[ -d "$candidate" ]]; then
        "$LSREG" -u "$candidate" || true
        rm -rf "$candidate"
    fi
done

echo "==> Registering $INSTALL_PATH with LaunchServices…"
"$LSREG" -f "$INSTALL_PATH"

echo "==> Verifying code signature…"
codesign --verify --deep --strict "$INSTALL_PATH"

echo "==> Launching $INSTALL_PATH…"
open "$INSTALL_PATH"
sleep 1
pgrep -fl "$INSTALL_PATH/Contents/MacOS/Luma" || true
