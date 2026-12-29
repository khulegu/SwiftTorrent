#!/usr/bin/env bash
#
# Writes dist/swifttorrent.rb, what Homebrew needs to install the version in dist/upload.
# make-release.sh runs it, and publish-release.sh puts the file in the tap, khulegu/homebrew-tap.
#
# Usage:  scripts/homebrew-cask.sh

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

DMG="dist/upload/SwiftTorrent.dmg"
VERSION="$(plutil -extract CFBundleShortVersionString raw dist/SwiftTorrent.app/Contents/Info.plist)"
SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"

cat > dist/swifttorrent.rb <<RUBY
cask "swifttorrent" do
  version "$VERSION"
  sha256 "$SHA"

  url "https://github.com/khulegu/SwiftTorrent/releases/download/v#{version}/SwiftTorrent.dmg",
      verified: "github.com/khulegu/SwiftTorrent/"
  name "SwiftTorrent"
  desc "Torrent client modelled on qBittorrent"
  homepage "https://swifttorrent.khulegu.com/"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "SwiftTorrent.app"

  uninstall quit: "com.khulegu.swifttorrent"

  zap trash: [
    "~/Library/Application Support/SwiftTorrent",
    "~/Library/Caches/com.khulegu.swifttorrent",
    "~/Library/HTTPStorages/com.khulegu.swifttorrent",
    "~/Library/Preferences/com.khulegu.swifttorrent.plist",
    "~/Library/Saved Application State/com.khulegu.swifttorrent.savedState",
  ]
end
RUBY
echo "Homebrew cask: dist/swifttorrent.rb"
