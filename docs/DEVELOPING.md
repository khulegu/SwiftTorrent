# Developing SwiftTorrent

How the app is built, and where things are. What it does is in the [README](../README.md), how a version is released in
[RELEASE.md](../RELEASE.md), and what isn't done yet in [BACKLOG.md](../BACKLOG.md).

SwiftTorrent is written in SwiftUI on top of **libtorrent-rasterbar**, which runs inside the app through an
Objective-C++ bridge: no web page, no Qt.

## Requirements

- macOS 14 or later, and a Mac with an Apple chip
- Xcode 16+ (built and tested with Xcode 27 / Swift 6.4)
- CMake, for libtorrent

## Build & run

Once, build libtorrent, OpenSSL and Boost into `Vendor/` (see [RELEASE.md](../RELEASE.md)):

```sh
scripts/build-deps.sh
```

Then open in Xcode and press ⌘R (choose your own team under Signing first):

```sh
open SwiftTorrent.xcodeproj
```

Or from the command line:

```sh
xcodebuild -project SwiftTorrent.xcodeproj -scheme SwiftTorrent -configuration Debug build
open "$(xcodebuild -project SwiftTorrent.xcodeproj -scheme SwiftTorrent -configuration Debug -showBuildSettings 2>/dev/null | awk '/ BUILT_PRODUCTS_DIR /{print $3}')/SwiftTorrent.app"
```

Set `QBT_MOCK=1` in the environment to run with sample data instead of the real engine.
`QBT_SETUP_PAGE=1` starts the first-launch window on that page; it shows when the setting `setupDone` is off.
`QBT_IGNORE_QBITTORRENT=1` lets you try the import while qBittorrent runs.
`QBT_SPOTLIGHT=1` puts the sample torrents in Spotlight, which otherwise only gets real ones.
`QBT_MOCK_COUNT=5000` makes that a long list that moves, to test the speed.

## Layout

```
SwiftTorrent/
├── SwiftTorrentApp.swift         # @main App
├── ContentView.swift             # root: toolbar + split view + status bar
├── Models/                       # Torrent, TorrentFile, TorrentState, Peer, TrackerInfo, filters
├── Shortcuts/                    # actions for the Shortcuts app, Spotlight and Siri; SpotlightIndex.swift lists the torrents there
├── ViewModel/AppModel.swift      # @Observable state; filtering, selection, file toggles
├── MockData/MockData.swift       # all sample data (the only thing the backend replaces)
├── Views/
│   ├── MainToolbar.swift         # customizable toolbar
│   ├── SidebarView.swift         # STATUS / CATEGORIES / TAGS / TRACKERS
│   ├── TorrentTableView.swift    # the torrent list in its two looks, and its groups
│   ├── DetailPanelView.swift     # bottom panel and its tabs
│   ├── Detail/                   # General, Trackers, Peers, HTTP Sources, Content, Speed tabs
│   ├── AppCommands.swift         # menu bar, Dock and context menu actions
│   ├── MenuBarPanel.swift        # the panel in the menu bar
│   ├── MenuBarLabel.swift        # the icon and speeds in the menu bar, their settings and preview
│   ├── SettingsView.swift        # the settings window: its sidebar and search
│   ├── Settings/                 # its pages; SettingsPage.swift lists what the search finds
│   ├── RemovalViews.swift        # the Remove dialog and the bar with Undo
│   └── ImportSheet.swift         # import from qBittorrent
├── Windows/                      # Create Torrent, Execution Log, Statistics
├── RSS/                          # feeds, rules, the reader
├── Posters/                      # titles from names, TMDB, TVmaze and Steam, the poster view
├── Search/                       # search page; Python/ is what runs the plugins
├── Web/                          # web access, its page, and the built-in tracker
├── System/                       # Dock, notifications, sleep, automation, dynamic DNS
├── Remote/                       # other qBittorrents, over their web API
├── Engine/                       # TorrentEngine, the real and mock engines, qBittorrent reader
├── Components/                   # progress bar, piece bar, rate field, compact tables
├── Utilities/Formatters.swift    # binary size/speed/ETA formatting
└── Theme/QBColors.swift          # the colours, one meaning each
QuickLookExtension/               # Space on a .torrent file in Finder: its own small reader and view
```

## The web page

`site/` is the app's web page, https://swifttorrent.khulegu.com: plain files on a Cloudflare Worker,
published with `wrangler deploy` (see `wrangler.jsonc`). A tool outside this repository writes this folder, so a change made here is lost the next time.

## Engine

The window talks to the `TorrentEngine` protocol. `RemoteEngine` controls a qBittorrent on another computer,
`MockTorrentEngine` serves sample data, and the real one is `Engine/LibTorrentEngine.swift`, which polls `Bridge/LTEngineBridge` (Objective-C++) once
a second and maps the libtorrent session onto the models. Categories, tags and custom
names — which libtorrent has no concept of — are kept and persisted by the engine;
resume data is written under `~/Library/Application Support/SwiftTorrent/`.

A torrent removed in the window only leaves the list at first: it is stopped, and the engine
removes it after 10 seconds, unless Undo is pressed. Its files go to the Trash once libtorrent has
closed them. Requests from web access and share limits act at once, and delete files for good.

## Posters

Off until someone turns them on in Settings > Experimental; without them there is only the list. `TitleGuess` reads a title and a year from a torrent's name;
`PosterStore` asks one service about each title, once, and keeps the pictures in
`~/Library/Application Support/SwiftTorrent/Posters/`. Only the title and the year are sent, and
never those of a private torrent, or of one whose server doesn't say if it is private. TMDB wants a
key from every user; it is kept in the Keychain.

## The pictures in the README

They are in `docs/images`. A tool outside this repository makes them, together with those of the web page.

## Licenses of the parts

The licenses of libtorrent, OpenSSL, Boost and Sparkle are in [Licenses.txt](../SwiftTorrent/Licenses.txt), which the
Licenses window shows; after a new version of one of them, change its number there and look if its license changed.
No qBittorrent (GPL) source is used.
