#!/usr/bin/env bash
#
# Puts what make-release.sh made on the public releases page. From then on, people can
# download it and installed copies of the app offer it as an update. Then Homebrew gets it too.
#
# Usage:  scripts/publish-release.sh

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

REPO="khulegu/SwiftTorrent"   # public
UPLOAD="dist/upload"
APP="dist/SwiftTorrent.app"
TAP="khulegu/homebrew-tap"      # public; people write it as khulegu/tap
CASK="dist/swifttorrent.rb"

for file in "$UPLOAD"/{SwiftTorrent.dmg,SwiftTorrent.md,appcast.xml} "$CASK"; do [[ -f "$file" ]] || die "$file is missing. Run scripts/make-release.sh first."; done
VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
xcrun stapler validate -q "$UPLOAD/SwiftTorrent.dmg" || die "The dmg isn't notarized."
grep -q "download/v$VERSION/SwiftTorrent.dmg" "$UPLOAD/appcast.xml" || die "appcast.xml isn't about $VERSION."
grep -q "sha256 \"$(shasum -a 256 "$UPLOAD/SwiftTorrent.dmg" | cut -d' ' -f1)\"" "$CASK" || die "$CASK is about another dmg. Run scripts/homebrew-cask.sh."

read -r -p "Publish SwiftTorrent $VERSION on github.com/$REPO, for everyone? Type the version: " answer
[[ "$answer" == "$VERSION" ]] || die "Not published."
gh release create "v$VERSION" --repo "$REPO" --verify-tag --title "SwiftTorrent $VERSION" --notes-file "$UPLOAD/SwiftTorrent.md" \
  "$UPLOAD/SwiftTorrent.dmg" "$UPLOAD/appcast.xml"

# Only now: Homebrew downloads the dmg from the release.
if ! gh api "repos/$TAP" --silent 2>/dev/null; then echo "There is no $TAP yet, so Homebrew doesn't have this version."; exit 0; fi
OLD="$(gh api "repos/$TAP/contents/Casks/swifttorrent.rb" --jq .sha 2>/dev/null || true)"
[[ "$OLD" =~ ^[0-9a-f]{40}$ ]] || OLD=""   # not there yet
gh api -X PUT "repos/$TAP/contents/Casks/swifttorrent.rb" --silent -f message="SwiftTorrent $VERSION" \
  -f content="$(base64 -i "$CASK")" ${OLD:+-f sha="$OLD"}
echo "Homebrew: brew install --cask khulegu/tap/swifttorrent"
