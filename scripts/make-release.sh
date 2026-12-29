#!/usr/bin/env bash
#
# Build a Developer ID-signed, Apple-notarized release of SwiftTorrent.
#
# libtorrent + OpenSSL are linked STATICALLY (see scripts/build-deps.sh), so the
# only framework in the bundle is Sparkle, which installs updates. We build, sign
# Sparkle's helpers, the Finder preview and the app, notarize, staple, and write the list of versions
# (appcast.xml) that installed copies of the app look at. Nothing is uploaded:
# scripts/publish-release.sh does that.
#
# One-time prerequisites (see RELEASE.md):
#   1. scripts/build-deps.sh has been run (populates ./Vendor)
#   2. a "Developer ID Application" certificate in the keychain
#   3. a notarytool keychain profile (default name: QBT_NOTARY)
#   4. the key that signs updates, in the keychain (account: swifttorrent)
#
# Usage:  scripts/make-release.sh
# Env overrides:
#   DEVID           full signing identity (default: auto-detected)
#   NOTARY_PROFILE  notarytool keychain profile name (default: QBT_NOTARY)
#   ALLOW_UNTAGGED=1  for a test build: skip the check that this commit is a tagged version
#   SKIP_DMG=1      stop after the stapled .app, skip building/notarizing the dmg

set -euo pipefail

# --- locations -------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

PROJECT="SwiftTorrent.xcodeproj"
SCHEME="SwiftTorrent"
ENTITLEMENTS="SwiftTorrent.entitlements"
NOTARY_PROFILE="${NOTARY_PROFILE:-QBT_NOTARY}"
TEAM_ID="Y5B2XRS72W"   # Khulegu Batnasan; never sign with another team's certificate
BUILD_DIR="$ROOT/build"
DIST_DIR="$ROOT/dist"
SPARKLE_BIN="$BUILD_DIR/SourcePackages/artifacts/sparkle/Sparkle/bin"
SPARKLE_ACCOUNT="swifttorrent"
RELEASES="https://github.com/khulegu/SwiftTorrent/releases"

bold() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
die()  { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# --- 1. preflight ----------------------------------------------------------
bold "Preflight"

[[ -f "$ROOT/Vendor/lib/libtorrent-rasterbar.a" ]] || die \
  "Vendor/ not built. Run:  scripts/build-deps.sh   (see RELEASE.md)"

if [[ -z "${DEVID:-}" ]]; then
  DEVID="$(security find-identity -v -p codesigning 2>/dev/null \
    | sed -n "s/.*\"\(Developer ID Application: [^\"]*($TEAM_ID)\)\".*/\1/p" | head -1)"
fi
[[ -n "$DEVID" ]] || die \
  "No 'Developer ID Application' certificate for team $TEAM_ID in the keychain. Create one in
  Xcode > Settings > Accounts > Manage Certificates, then re-run. See RELEASE.md."

xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 || die \
  "notarytool profile '$NOTARY_PROFILE' not found. Create it with:
  xcrun notarytool store-credentials $NOTARY_PROFILE ...   (see RELEASE.md)"

plutil -extract SUPublicEDKey raw Info.plist >/dev/null 2>&1 || die \
  "Info.plist has no SUPublicEDKey, so this build could never update itself. See RELEASE.md."

SETTINGS="$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
  -showBuildSettings 2>/dev/null)"
setting() { awk -F' = ' -v k="$1" '$1 ~ "^ *"k"$" {print $2; exit}' <<<"$SETTINGS"; }
VERSION="$(setting MARKETING_VERSION)"
FULL_PRODUCT_NAME="$(setting FULL_PRODUCT_NAME)"   # SwiftTorrent.app
EXECUTABLE_NAME="$(setting EXECUTABLE_NAME)"        # SwiftTorrent
[[ -n "$FULL_PRODUCT_NAME" && -n "$EXECUTABLE_NAME" ]] || die "Could not read build settings."

# What is given out has to be findable in git later.
if [[ "${ALLOW_UNTAGGED:-0}" != "1" ]]; then
  [[ -z "$(git status --porcelain)" ]] || die "There are changes that aren't committed. Commit them first, or set ALLOW_UNTAGGED=1 for a test."
  [[ "$(git rev-parse -q --verify "v$VERSION^{commit}" || true)" == "$(git rev-parse HEAD)" ]] || die \
    "This commit isn't tagged v$VERSION. Run scripts/new-version.sh first, or set ALLOW_UNTAGGED=1 for a test."
fi

# "## 1.2.0 (date)" up to the next version. A test build can have its notes still under "## Unreleased".
notes() { awk -v v="$1" '/^## /{on = ($2 == v); next} on' CHANGELOG.md; }
NOTES="$(notes "$VERSION")"
[[ -n "${NOTES//[[:space:]]/}" || "${ALLOW_UNTAGGED:-0}" != "1" ]] || NOTES="$(notes Unreleased)"
[[ -n "${NOTES//[[:space:]]/}" ]] || die "CHANGELOG.md says nothing about $VERSION."

[[ "$DEVID" == *"($TEAM_ID)" ]] || die "Refusing to sign with '$DEVID': it is not team $TEAM_ID."

echo "identity : $DEVID"
echo "profile  : $NOTARY_PROFILE"
echo "product  : $FULL_PRODUCT_NAME ($VERSION)"

# --- 2. clean unsigned Release build (arm64) -------------------------------
bold "Building (Release, unsigned, arm64)"
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"
xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
  -derivedDataPath "$BUILD_DIR" CODE_SIGNING_ALLOWED=NO \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO clean build

APP="$DIST_DIR/$FULL_PRODUCT_NAME"
ditto "$BUILD_DIR/Build/Products/Release/$FULL_PRODUCT_NAME" "$APP"

# Sanity: apart from Sparkle, everything is linked statically.
EXT="$(otool -L "$APP/Contents/MacOS/$EXECUTABLE_NAME" | tail -n +2 | awk '{print $1}' \
  | grep -vE '^/usr/lib/|^/System/|^@rpath/Sparkle\.framework/' || true)"
[[ -z "$EXT" ]] || die "Unexpected external dylib references:$(printf '\n  %s' $EXT)"

# --- 3. sign (Developer ID, hardened runtime) ------------------------------
bold "Signing (Developer ID, hardened runtime)"
sign() { codesign --force --timestamp --options runtime --sign "$DEVID" "$@"; }
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
# From the inside out, and never with --deep: the helpers have their own entitlements.
sign "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
sign "$SPARKLE/Versions/B/Autoupdate"
sign "$SPARKLE/Versions/B/Updater.app"
sign "$SPARKLE"
# macOS only loads the Finder preview with its own entitlements: it has to be in the sandbox.
sign --entitlements "QuickLook.entitlements" "$APP/Contents/PlugIns/TorrentQuickLook.appex"
codesign --force --timestamp --options runtime \
  --entitlements "$ENTITLEMENTS" --sign "$DEVID" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

# --- notarization helper ---------------------------------------------------
notarize() {  # $1 = path to zip/dmg to submit
  local payload="$1" json status id
  json="$(mktemp)"
  xcrun notarytool submit "$payload" --keychain-profile "$NOTARY_PROFILE" \
    --wait --output-format json | tee "$json"
  status="$(plutil -extract status raw -o - "$json" 2>/dev/null || echo '?')"
  id="$(plutil -extract id raw -o - "$json" 2>/dev/null || echo '')"
  rm -f "$json"
  if [[ "$status" != "Accepted" ]]; then
    echo "Notarization status: $status — fetching log:"
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" || true
    die "Notarization failed."
  fi
}

# --- 4. notarize + staple the app -----------------------------------------
bold "Notarizing app"
ZIP="$DIST_DIR/$EXECUTABLE_NAME-$VERSION.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
notarize "$ZIP"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

if [[ "${SKIP_DMG:-0}" == "1" ]]; then
  bold "Done (app only)"
  echo "Stapled app: $APP"
  echo "Zip:         $ZIP"
  spctl -a -vvv -t exec "$APP" || true
  exit 0
fi

# --- 5. package as a notarized .dmg ---------------------------------------
bold "Building dmg"
# The same name for every version, so that a web page can always link to the newest one:
# $RELEASES/latest/download/SwiftTorrent.dmg
UPDATE_DIR="$DIST_DIR/upload"
DMG="$UPDATE_DIR/SwiftTorrent.dmg"
STAGE="$(mktemp -d)"
mkdir -p "$UPDATE_DIR"
ditto "$APP" "$STAGE/SwiftTorrent.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "SwiftTorrent" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"
codesign --force --timestamp --sign "$DEVID" "$DMG"
bold "Notarizing dmg"
notarize "$DMG"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"

# --- 6. the list of versions ----------------------------------------------
bold "Writing appcast.xml"
printf '%s\n' "$NOTES" > "$UPDATE_DIR/SwiftTorrent.md"
"$SPARKLE_BIN/generate_appcast" --account "$SPARKLE_ACCOUNT" --embed-release-notes --maximum-deltas 0 \
  --download-url-prefix "$RELEASES/download/v$VERSION/" "$UPDATE_DIR"
grep -q 'sparkle:edSignature=' "$UPDATE_DIR/appcast.xml" || die "The update isn't signed: is the update key in the keychain?"

bold "Writing the Homebrew cask"
scripts/homebrew-cask.sh

bold "Done"
echo "Stapled app:   $APP"
echo "Notarized dmg: $DMG"
echo "Not uploaded yet: scripts/publish-release.sh"
spctl -a -vvv -t exec "$APP" || true
