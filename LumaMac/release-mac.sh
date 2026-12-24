#!/bin/zsh
# Builds, notarizes, and publishes a macOS release of Luma with Sparkle auto-update metadata.
#
#   LumaMac/release-mac.sh 1.0.0      builds 1.0.0, notarizes it, and publishes a GitHub
#                                     release holding Luma-1.0.0.zip and appcast.xml
#
# Environment:
#   LUMA_DRY_RUN=1          builds and exports without notarizing or publishing
#   LUMA_NOTES_FILE=<path>  uses custom markdown release notes instead of --generate-notes
#   NOTARY_PROFILE=<name>   uses a notarytool keychain profile instead of ~/.appstoreconnect/env
#
# Needs a Developer ID Application certificate, `gh` authenticated, and either a notarytool
# keychain profile or ~/.appstoreconnect/env (ASC_KEY_ID, ASC_ISSUER_ID, AuthKey_<id>.p8).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

REPO="MaxiG0D/Luma"
TEAM="NZN9M2VV5J"
PROJECT="$REPO_ROOT/VoidLink.xcodeproj"
SCHEME="Luma macOS"
OUT="$REPO_ROOT/build/release"
SPARKLE_BIN="$OUT/SourcePackages/artifacts/sparkle/Sparkle/bin"

VERSION="${1:?usage: LumaMac/release-mac.sh <version>}"
BUILD="$(git rev-list --count HEAD)"
KEY="$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" LumaMac/Info.plist 2>/dev/null || true)"
FEED_URL="$(/usr/libexec/PlistBuddy -c "Print :SUFeedURL" LumaMac/Info.plist 2>/dev/null || true)"

[[ -n "$KEY" ]] || { echo "ERROR: SUPublicEDKey missing in LumaMac/Info.plist" >&2; exit 1; }
[[ -n "$FEED_URL" ]] || { echo "ERROR: SUFeedURL missing in LumaMac/Info.plist" >&2; exit 1; }
if [[ "${LUMA_DRY_RUN:-}" != "1" && -n "$(git status --porcelain --untracked-files=no)" ]]; then
    echo "ERROR: Commit your changes before publishing a release." >&2
    exit 1
fi

echo "==> Building Luma $VERSION (build $BUILD)"
rm -rf "$OUT/Luma.xcarchive" "$OUT/export" "$OUT/updates"
mkdir -p "$OUT/updates"

xcodebuild archive \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -destination 'generic/platform=macOS' \
    -archivePath "$OUT/Luma.xcarchive" \
    -derivedDataPath "$OUT" \
    -allowProvisioningUpdates \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD" \
    ARCHS=arm64

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>developer-id</string>
	<key>teamID</key>
	<string>$TEAM</string>
	<key>signingStyle</key>
	<string>automatic</string>
</dict>
</plist>
PLIST

echo "==> Exporting Developer ID app"
xcodebuild -exportArchive \
    -archivePath "$OUT/Luma.xcarchive" \
    -exportPath "$OUT/export" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" \
    -allowProvisioningUpdates

APP="$OUT/export/Luma.app"
[[ -d "$APP" ]] || { echo "ERROR: Exported app not found at $APP" >&2; exit 1; }
[[ -d "$APP/Contents/Frameworks/Sparkle.framework" ]] || { echo "ERROR: Sparkle.framework not embedded in $APP" >&2; exit 1; }

echo "==> Verifying code signature"
codesign --verify --deep --strict --verbose=2 "$APP"

if [[ "${LUMA_DRY_RUN:-}" = "1" ]]; then
    echo "Release app: $APP"
    echo "Dry run: nothing was notarized or published."
    exit 0
fi

NOTARY_ARGS=()
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -f "$HOME/.appstoreconnect/env" ]]; then
    set -a
    source "$HOME/.appstoreconnect/env"
    set +a
    ASC_KEY_PATH="$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8"
    [[ -f "$ASC_KEY_PATH" ]] || { echo "ERROR: Missing ASC key at $ASC_KEY_PATH" >&2; exit 1; }
    NOTARY_ARGS=(--key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
else
    echo "ERROR: Set NOTARY_PROFILE or configure ~/.appstoreconnect/env" >&2
    exit 1
fi

ZIP="$OUT/updates/Luma-$VERSION.zip"
echo "==> Notarizing $ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" "${NOTARY_ARGS[@]}" --wait
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose=2 "$APP"
rm "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "==> Generating Sparkle appcast"
[[ -x "$SPARKLE_BIN/generate_appcast" ]] || { echo "ERROR: Sparkle generate_appcast not found at $SPARKLE_BIN" >&2; exit 1; }
"$SPARKLE_BIN/generate_appcast" "$OUT/updates" \
    --download-url-prefix "https://github.com/$REPO/releases/download/v$VERSION/" \
    --maximum-versions 1 \
    --maximum-deltas 0

echo "==> Publishing GitHub release v$VERSION to $REPO"
NOTES=(--generate-notes)
if [[ -n "${LUMA_NOTES_FILE:-}" ]]; then
    NOTES=(--notes-file "$LUMA_NOTES_FILE")
fi
gh release create "v$VERSION" "$ZIP" "$OUT/updates/appcast.xml" \
    --repo "$REPO" \
    --title "Luma $VERSION" \
    "${NOTES[@]}"

echo "Luma $VERSION is published. Installed copies check $FEED_URL."
