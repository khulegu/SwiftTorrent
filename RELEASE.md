# Releasing qBittorrentSwift

The native dependencies (libtorrent, OpenSSL) are built from source as **static
libraries** into `./Vendor` and linked into the app. The shipped `.app` contains
no third-party dylibs — nothing to bundle or relink, no Homebrew needed at build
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

## Build a release

```sh
scripts/make-release.sh
```

Outputs in `dist/`:

- `qBittorrentSwift.app` — stapled, ready to run
- `SwiftTorrent-<version>.dmg` — notarized + stapled, for distribution

Overrides: `SKIP_DMG=1` (app only), `NOTARY_PROFILE=other`, `DEVID="Developer ID Application: Name (TEAMID)"`.

## What `make-release.sh` does

1. Clean **unsigned** Release build (arm64).
2. Sanity gate: `otool -L` asserts the binary references only system/Swift dylibs
   (no third-party dynamic deps — they're statically linked).
3. Sign once with Developer ID under the hardened runtime (no per-dylib pass; the
   bundle has no nested dylibs).
4. Zip → `notarytool submit --wait` → `stapler staple` the app.
5. Build a `.dmg`, sign + notarize + staple it too.

## Verifying a build

```sh
spctl -a -vvv -t exec dist/qBittorrentSwift.app   # → accepted, source=Notarized Developer ID
xcrun stapler validate dist/qBittorrentSwift.app  # → The validate action worked!
otool -L dist/qBittorrentSwift.app/Contents/MacOS/qBittorrentSwift   # → only /usr/lib, /System, /usr/lib/swift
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
