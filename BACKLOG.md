# Backlog

Deferred work, roughly in priority order. Nothing here is broken — it's not built yet.

## Differences from qBittorrent 5.2

- **Translations.** The app is in English only.
- **Web access.** Search plugins, the run-a-program commands and the sign-in can't be changed
  from the web, on purpose.
- **Other servers.** Their RSS, search, log and most preferences are only on their web page. Two
  servers can't be shown at the same time.
- **Incomplete folder per category.** There is one for all torrents, and one per torrent.
- Import from qBittorrent when it keeps its torrents in SQLite (`torrents.db`). The import
  sheet explains how to switch qBittorrent to files.
- "When Downloads Finish" goes back to Do Nothing at every launch, on purpose.

## Posters

- Films were never tried with a real TMDB key, only with a wrong one.
- No covers for music. MusicBrainz has them without a key.

## Preferences

- **Peer Exchange (PeX)** takes effect at the next launch: it is a session plugin in
  libtorrent 2.0, so it can't be changed while running.

## Robustness

- Never tried for real: email, dynamic DNS, a proxy, I2P, HTTPS for web access, the API key,
  shutting down or sleeping when downloads finish, and the monthly country list download.
- The official search plugins were tried on 2026-12-29, next to qBittorrent's own code, with the same results. EZTV and
  TorLock block programs, Solid Torrents has moved, and TorrentProject answers with nothing: that is up to the sites. The app
  shows this only as a triangle with technical words, such as "Connection error: Forbidden".
- Controlling a server was tested with qBittorrent 5.2.3, a copy of this app, and a stand-in for
  4.4 (5.2.3 behind a proxy that hides the newer commands). No real older version was tried.
- Removing with files from a network disk without a Trash was never tried on a real one.
- Interactive click-test of every context-menu action and dialog.
