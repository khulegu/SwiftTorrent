# QbittorrentSwift

A native macOS qBittorrent-style torrent client, written in SwiftUI on top of
**libtorrent-rasterbar** (linked in-process via an Objective-C++ bridge — no WebUI, no Qt).

The UI talks to a `TorrentEngine` protocol: `LibTorrentEngine` drives a real libtorrent
session (add magnet/`.torrent`, live progress, files, trackers, resume-data persistence,
speed limits, categories/tags), while `MockTorrentEngine` serves sample data for previews.

Remaining work — notably bundling the libtorrent/OpenSSL dylibs so the `.app` runs on a
Mac without Homebrew — is tracked in [BACKLOG.md](BACKLOG.md).

## Requirements

- macOS 14.0+
- Xcode 16+ (built and tested with Xcode 27 / Swift 6.4)

## Build & run

Open in Xcode and press ⌘R:

```sh
open QbittorrentSwift.xcodeproj
```

Or from the command line:

```sh
xcodebuild -project QbittorrentSwift.xcodeproj -scheme QbittorrentSwift -configuration Debug build
open "$(xcodebuild -project QbittorrentSwift.xcodeproj -scheme QbittorrentSwift -configuration Debug -showBuildSettings 2>/dev/null | awk '/ BUILT_PRODUCTS_DIR /{print $3}')/QbittorrentSwift.app"
```

## Layout

```
QbittorrentSwift/
├── QbittorrentSwiftApp.swift     # @main App
├── ContentView.swift             # root: toolbar + split view + status bar
├── Models/                       # Torrent, TorrentFile, TorrentState, Peer, TrackerInfo, filters
├── ViewModel/AppModel.swift      # @Observable state; filtering, selection, file toggles
├── MockData/MockData.swift       # all sample data (the only thing the backend replaces)
├── Views/
│   ├── MainToolbar.swift         # toolbar buttons, search, filter menu, lock
│   ├── SidebarView.swift         # STATUS / CATEGORIES / TAGS / TRACKERS
│   ├── TorrentTableView.swift    # the torrent list
│   ├── DetailPanelView.swift     # bottom panel host + DetailTabBar
│   └── Detail/                   # General, Trackers, Peers, HTTP Sources, Content, Speed tabs
├── Components/QBProgressBar.swift
├── Utilities/Formatters.swift    # binary size/speed/ETA formatting
└── Theme/QBColors.swift          # the qBittorrent palette
```

## Engine

`AppModel` talks to the `TorrentEngine` protocol; the live implementation is
`Engine/LibTorrentEngine.swift`, which polls `Bridge/LTEngineBridge` (Objective-C++) once
a second and maps the libtorrent session onto the models. Categories, tags and custom
names — which libtorrent has no concept of — are kept and persisted by the engine;
resume data is written under `~/Library/Application Support/QbittorrentSwift/`.

## License

MIT — see [LICENSE](LICENSE). The BitTorrent engine, libtorrent-rasterbar, is BSD-3-Clause;
it is *linked*, not vendored. No qBittorrent (GPL) source is used.
