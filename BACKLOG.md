# Backlog

Deferred work, roughly in priority order. Nothing here is broken — it's not built yet.

## Distribution

libtorrent and OpenSSL are linked statically, and `scripts/make-release.sh` signs with team
`Y5B2XRS72W` only. Still to do:

- **Developer ID certificate.** There is none in the keychain yet, so the app can't be
  notarized for other Macs.

## Differences from qBittorrent 5.2

- **Translations.** The app is in English only.
- **Update check.** Researched, not built (the Updates tab of the design document). The plan is
  Sparkle; it needs a public place for releases, a signing key and a Developer ID certificate.
- **Web access.** Search plugins, the run-a-program commands and the sign-in can't be changed
  from the web, on purpose.
- **Other servers.** Their RSS, search, log and most preferences are only on their web page. Two
  servers can't be shown at the same time.
- **Incomplete folder per category.** There is one for all torrents, and one per torrent.
- Import from qBittorrent when it keeps its torrents in SQLite (`torrents.db`). The import
  sheet explains how to switch qBittorrent to files.
- "When Downloads Finish" goes back to Do Nothing at every launch, on purpose.

## Preferences

- **Peer Exchange (PeX)** takes effect at the next launch: it is a session plugin in
  libtorrent 2.0, so it can't be changed while running.

## Robustness

- Never tried for real: email, dynamic DNS, a proxy, I2P, HTTPS for web access, the API key,
  shutting down or sleeping when downloads finish, the monthly country list download, and
  installing the official search plugins.
- Controlling a server was tested with qBittorrent 5.2.3, a copy of this app, and a stand-in for
  4.4 (5.2.3 behind a proxy that hides the newer commands). No real older version was tried.
- Removing with files from a network disk without a Trash was never tried on a real one.
- Interactive click-test of every context-menu action and dialog.
- The `SwiftUIIntrospect` package is no longer used by any file and can be removed.
