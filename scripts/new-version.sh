#!/usr/bin/env bash
#
# Makes a new version: sets the number, dates the changelog, commits and tags. Doesn't push.
#
# Usage:  scripts/new-version.sh 1.2.0

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

NEW="${1:-}"
PROJECT="SwiftTorrent.xcodeproj/project.pbxproj"

[[ "$NEW" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Give a version like 1.2.0."
[[ -z "$(git status --porcelain)" ]] || die "There are changes that aren't committed."
git rev-parse -q --verify "refs/tags/v$NEW" >/dev/null && die "v$NEW exists already."

value() { sed -n "s/.*$1 = \(.*\);/\1/p" "$PROJECT" | sort -u; }
OLD="$(value MARKETING_VERSION)"
BUILD="$(value CURRENT_PROJECT_VERSION)"
[[ "$BUILD" =~ ^[0-9]+$ ]] || die "Debug and Release have different build numbers: $BUILD"
[[ "$OLD" != *$'\n'* ]] || die "Debug and Release have different versions: $OLD"
# The same number is fine as long as it was never tagged, as for the first version.
[[ "$(printf '%s\n%s\n' "$OLD" "$NEW" | sort -V | tail -1)" == "$NEW" ]] || die "$NEW is older than $OLD."

NOTES="$(awk '/^## /{on = ($0 == "## Unreleased"); next} on' CHANGELOG.md | sed '/^$/d')"
[[ -n "$NOTES" ]] || die "Nothing is written under \"## Unreleased\" in CHANGELOG.md."

sed -i '' -e "s/MARKETING_VERSION = .*;/MARKETING_VERSION = $NEW;/" \
          -e "s/CURRENT_PROJECT_VERSION = .*;/CURRENT_PROJECT_VERSION = $((BUILD + 1));/" "$PROJECT"
sed -i '' "s/^## Unreleased\$/## Unreleased\\
\\
## $NEW ($(date +%Y-%m-%d))/" CHANGELOG.md

git commit -q -m "Version $NEW" -- "$PROJECT" CHANGELOG.md
git tag -a "v$NEW" -m "SwiftTorrent $NEW" -m "$NOTES"
echo "$OLD ($BUILD) -> $NEW ($((BUILD + 1))), tagged v$NEW. Not pushed."
