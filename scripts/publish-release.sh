#!/usr/bin/env bash
#
# Puts what make-release.sh made on the public releases page. From then on, people can
# download it and installed copies of the app offer it as an update.
#
# Usage:  scripts/publish-release.sh

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

REPO="khulegu/swifttorrent"   # public, and holds only releases: the code is somewhere else
UPLOAD="dist/upload"
APP="dist/SwiftTorrent.app"

for file in "$UPLOAD"/{SwiftTorrent.dmg,SwiftTorrent.md,appcast.xml}; do [[ -f "$file" ]] || die "$file is missing. Run scripts/make-release.sh first."; done
VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
xcrun stapler validate -q "$UPLOAD/SwiftTorrent.dmg" || die "The dmg isn't notarized."
grep -q "download/v$VERSION/SwiftTorrent.dmg" "$UPLOAD/appcast.xml" || die "appcast.xml isn't about $VERSION."

read -r -p "Publish SwiftTorrent $VERSION on github.com/$REPO, for everyone? Type the version: " answer
[[ "$answer" == "$VERSION" ]] || die "Not published."
gh release create "v$VERSION" --repo "$REPO" --title "SwiftTorrent $VERSION" --notes-file "$UPLOAD/SwiftTorrent.md" \
  "$UPLOAD/SwiftTorrent.dmg" "$UPLOAD/appcast.xml"
