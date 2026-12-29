# Releasing SwiftTorrent

The native dependencies (libtorrent, OpenSSL) are built from source as **static
libraries** into `./Vendor` and linked into the app. The shipped `.app` contains
one framework, Sparkle, which installs updates; no Homebrew is needed at build
or run time, and we control the architecture and minimum macOS instead of
inheriting Homebrew's choices.

Two scripts:

- `scripts/build-deps.sh` — builds OpenSSL + Boost + libtorrent into `Vendor/` (run once).
- `scripts/make-release.sh` — builds, signs (Developer ID), notarizes, and packages a `.dmg`.

## One-time setup

### 1. Build the native dependencies

```sh
scripts/build-deps.sh
```

Produces `Vendor/{include,lib}` with static `libtorrent-rasterbar.a`, `libssl.a`,
`libcrypto.a` (arm64, min macOS 14) plus headers. `Vendor/` is gitignored;
re-run this on a fresh checkout or to change versions/arch (see the variables at
the top of the script). Idempotent — re-running skips stages whose output exists.

This is also all you need for a normal **debug build in Xcode**: once `Vendor/`
exists, open the project and build/run as usual.

### 2. Developer ID Application certificate

Needs a **paid** Apple Developer Program membership; can't be created for you.
Xcode → Settings → Accounts → select your team (`Y5B2XRS72W`) → **Manage
Certificates** → **+** → **Developer ID Application**. Confirm:

```sh
security find-identity -v -p codesigning | grep "Developer ID Application"
```

### 3. Notarization credentials (keychain profile `QBT_NOTARY`)

App Store Connect API key (recommended):

```sh
xcrun notarytool store-credentials QBT_NOTARY \
  --key AuthKey_XXXX.p8 --key-id <KEY_ID> --issuer <ISSUER_UUID>
```

or Apple ID + app-specific password (from appleid.apple.com):

```sh
xcrun notarytool store-credentials QBT_NOTARY \
  --apple-id <you@example.com> --team-id Y5B2XRS72W --password <app-specific-password>
```

### 4. The key that signs updates

Sparkle installs an update only if it is signed with this key. It was made on 2026-12-29; this is how:

```sh
build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys --account swifttorrent
```

The private key goes into the login keychain. The public key it prints goes into `Info.plist` as
`SUPublicEDKey`; until it is there, the app shows nothing about updates. Keep a copy of the
private key somewhere safe (`generate_keys --account swifttorrent -x <file>`), never in a
repository: without it, installed copies can't be updated any more.

### 5. The public repository

`khulegu/SwiftTorrent` holds the code and the releases. The app looks at `releases/latest/download/appcast.xml` there (`SUFeedURL` in `Info.plist`).

## Build a release

```sh
scripts/make-release.sh
```

Outputs in `dist/`:

- `SwiftTorrent.app`: stapled, ready to run
- `upload/SwiftTorrent.dmg`: notarized and stapled
- `upload/appcast.xml`: the list of versions, signed, with the notes from `CHANGELOG.md`

Look at them, then push the version and put the files on the public releases page (it asks first):

```sh
git push origin main v0.0.1
scripts/publish-release.sh
```

A web page can always link to the newest version with
`https://github.com/khulegu/SwiftTorrent/releases/latest/download/SwiftTorrent.dmg`.

Overrides: `SKIP_DMG=1` (app only), `NOTARY_PROFILE=other`, `DEVID="Developer ID Application: Name (TEAMID)"`.

## What `make-release.sh` does

1. Clean **unsigned** Release build (arm64).
2. Sanity gate: `otool -L` asserts that the binary uses only system libraries and Sparkle.
3. Sign with Developer ID under the hardened runtime: Sparkle's helpers, Sparkle, the Finder preview, then the app.
4. Zip, `notarytool submit --wait`, and `stapler staple` the app.
5. Build a `.dmg`, sign, notarize and staple it too.
6. Write and sign `appcast.xml`.
7. Write `dist/swifttorrent.rb`, for Homebrew (`scripts/homebrew-cask.sh`).

## Homebrew

People install it with `brew install --cask khulegu/tap/swifttorrent`. The file for that is in the public repository
`khulegu/homebrew-tap`, in `Casks/`. `publish-release.sh` puts the new one there after the release is out; without that
repository it only says so. Homebrew's own list wants an app that many people know already, so it isn't there.

## Verifying a build

```sh
spctl -a -vvv -t exec dist/SwiftTorrent.app   # → accepted, source=Notarized Developer ID
xcrun stapler validate dist/SwiftTorrent.app  # → The validate action worked!
otool -L dist/SwiftTorrent.app/Contents/MacOS/SwiftTorrent   # → only /usr/lib, /System and Sparkle
```

The real test: copy the `.dmg` to another Apple Silicon Mac (no Homebrew needed)
and open it — the app should launch with no Gatekeeper prompt.

## Architecture & minimum macOS

Set by `scripts/build-deps.sh` (and the project's `ARCHS`), not by Homebrew:

- **Apple Silicon (arm64), minimum macOS 14.0.** The static libs are built with
  `-mmacosx-version-min=14.0`, so the old "requires macOS 26" floor from Homebrew's
  bottles is gone.
- **Intel:** not built. To ship a universal app you'd rebuild the deps for x86_64
  (change `ARCH` in `build-deps.sh` to build both and `lipo` them) and set the
  project's `ARCHS` back to `$(ARCHS_STANDARD)`.

## Making a new version

Write what changed under `## Unreleased` in `CHANGELOG.md` while you work. Then, with everything
committed:

```sh
scripts/new-version.sh 1.2.0
```

It sets the version, raises the build number by one, dates the changelog, commits, and tags the
commit `v1.2.0`. It doesn't push. `make-release.sh` only builds a tagged commit.

- **1.2.1**: only repairs. **1.3.0**: something new. **2.0.0**: something people have to get used to.
- The build number (`CURRENT_PROJECT_VERSION`) must never go down: an updater compares it.
- Day to day: work on a branch, and merge it into `main` when it runs. `main` can always be released.
