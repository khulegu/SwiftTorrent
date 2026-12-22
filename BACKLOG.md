# Backlog

Deferred work, roughly in priority order. Nothing here is broken — it's not built yet.

## Distribution (makes the .app runnable off this Mac)

The app currently links Homebrew's dylibs by absolute path, so it only runs on a machine
with Homebrew + `libtorrent-rasterbar` + `openssl@3` installed at `/opt/homebrew`.

- **Bundle the dylibs.** Add a Copy Files build phase that copies
  `libtorrent-rasterbar.2.0.dylib`, `libssl.3.dylib`, `libcrypto.3.dylib` (and any
  transitive deps) into `QbittorrentSwift.app/Contents/Frameworks`, then rewrite the
  load commands with `install_name_tool` to `@rpath/...` (a run script phase, or switch
  to static libtorrent). Verify with `otool -L` that nothing points at `/opt/homebrew`.
- **De-hardcode build settings.** Move `HEADER_SEARCH_PATHS`, `LIBRARY_SEARCH_PATHS`,
  `OTHER_LDFLAGS`, `OTHER_CPLUSPLUSFLAGS` out of the pbxproj into an `.xcconfig` that
  derives the prefix from `brew --prefix` (so it builds on Intel `/usr/local` too).
- **Sign + notarize** for distribution outside the App Store; enable hardened runtime
  with `com.apple.security.cs.disable-library-validation` (needed for the bundled
  third-party dylibs) and the network client entitlement.
- **App icon.**

## Management features not yet built

- Incomplete/temp download folder + `.!qB` suffix (move-on-finish).
- Alternative speed limits **scheduler** — the manual throttle toggle works (toolbar
  turtle); the time-of-day automatic switch is not built.

Done: first/last-piece priority, ratio & seed-time enforcement, queue reordering +
limits, export `.torrent`, per-category save paths, manual alternative speed limits.

## Preferences — panes exist, these toggles aren't wired yet

The Preferences window (Behavior/Downloads/Connection/Speed/BitTorrent) is built and the
settings that map to libtorrent's `settings_pack` are applied live (listen port, UPnP/NAT-PMP,
connection + upload-slot limits, global rate limits, DHT, LSD, encryption mode, anonymous
mode, pre-allocate). Still to do:

- **Peer Exchange (PeX) toggle** — PeX is a session plugin in libtorrent 2.0, not a runtime
  `settings_pack` flag, so it can't be toggled live; it would need to gate the plugin at
  session creation (restart required).
- **"Show options dialog when adding"** / quick-add path — the Add dialog always shows.
- **Torrent content layout** (original / no-subfolder / create-subfolder) — qB renames at
  the storage layer; not yet replicated.

## Add dialog — controls not yet present

The Add dialog has save path + management mode, category/tags, start/sequential/skip-hash/
pre-allocate, an info panel (size, hashes, comment, date, free space) and a file-selection
list. qBittorrent also offers, and we don't yet: "use another path for incomplete torrent"
(needs incomplete-folder support), "add to top of queue" (needs the auto-managed queue),
"stop condition" (metadata/files-checked), "download first and last pieces first", "content
layout" (original / no-subfolder / create-subfolder), and "do not delete .torrent file".

## Live UI completeness

- Trackers tab: per-tracker seeds/leeches/status/message (currently url + tier + working).
  The scrape data lives in `announce_entry::endpoints[].info_hashes[]` (per-protocol), which
  is fiddly to aggregate — deferred from the Peers/Content/General live-data pass.
- Peers tab: country flag column (libtorrent 2.0 dropped peer GeoIP, so it's always blank).

## Robustness

- Move alert polling off the main thread (`post_torrent_updates` + `state_update_alert`
  on a background queue) once torrent/peer counts grow.
- Save resume data on `applicationWillTerminate`, not only on the periodic timer.
- Interactive click-test of every context-menu action and dialog.
