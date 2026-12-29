<div align="center">

<img src="docs/images/icon.webp" width="128" alt="">

# SwiftTorrent

**A torrent app made for the Mac.**<br>
It works the way qBittorrent does, and looks like the rest of your Mac. Free and open source.

[**Download for Mac**](https://github.com/khulegu/SwiftTorrent/releases/latest) &nbsp;·&nbsp; [Web page](https://swifttorrent.khulegu.com) &nbsp;·&nbsp; [What's new](CHANGELOG.md)

</div>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/window-dark.webp"><img src="docs/images/window.webp" width="100%" alt="The SwiftTorrent window: categories on the left, the torrents with their progress, and the details of one torrent below."></picture>

## Install

Download `SwiftTorrent.dmg` from the [latest release](https://github.com/khulegu/SwiftTorrent/releases/latest), open it, and
drag the app to Applications. Or use [Homebrew](https://brew.sh):

```sh
brew install --cask khulegu/tap/swifttorrent
```

You need a Mac with an Apple chip and macOS 14 or later. The app looks for new versions by itself.

## What you get

### Titles without the noise

Torrent names are full of codecs, resolutions and group names. SwiftTorrent finds where the title ends and turns the rest grey.
This is the Minimal look. The Expanded look has every number: choose one at the first launch, or later in Settings.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/titles-dark.webp"><img src="docs/images/titles.webp" width="100%" alt="A list of films. The titles are dark, and the technical part of each name is grey."></picture>

### In your menu bar

The speeds are always in view. Click them to see your transfers, and to pause or slow down.

<img src="docs/images/menu-bar.webp" width="100%" alt="A Mac desktop with the SwiftTorrent panel open under the menu bar.">

### In Spotlight

Type a name and press Return: SwiftTorrent opens with that torrent. There are actions for Shortcuts and Siri too.

<img src="docs/images/spotlight.webp" width="100%" alt="Spotlight finds four torrents for the word linux.">

### In Finder

Press Space on a torrent file to see what is in it, before you add it.

<img src="docs/images/finder.webp" width="100%" alt="Quick Look over a Finder window shows the files in a torrent.">

### And also

- **Undo** for ten seconds after you remove a torrent. If its files go too, they go to the Trash.
- **Categories** with icons, **tags**, and **groups** as in Finder.
- **Subtitles by language**, so you take only the ones you read.
- **Speed limits** with a schedule, a queue, and limits for sharing.
- **Search** with the plugins made for qBittorrent, and **RSS** feeds with rules.
- **Web access**, so phone apps made for qBittorrent can connect. It is off until you turn it on.

## Coming from qBittorrent?

<table><tr>
<td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/move-dark.webp"><img src="docs/images/move.webp" width="100%" alt="The first launch asks what to bring from qBittorrent."></picture></td>
<td width="50%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/servers-dark.webp"><img src="docs/images/servers.webp" width="100%" alt="A menu with this Mac and three other computers."></picture></td>
</tr><tr>
<td valign="top"><b>Bring everything.</b> The first launch moves your torrents with their progress, categories, tags, settings, RSS rules and search plugins. Your files stay where they are, and qBittorrent isn't changed.</td>
<td valign="top"><b>Control your other computers.</b> Is qBittorrent running on a NAS, a Windows PC or a Linux computer? Add it once, then switch with ⌘K. SwiftTorrent shows its torrents as if they were on your Mac.</td>
</tr></table>

<details>
<summary>Good to know before you move</summary>

- Quit qBittorrent first, and don't run the same torrent in both apps at once.
- You can also do it later, with **File > Import from qBittorrent…**
- The proxy's password doesn't come along. "Remove the torrent and its files" at the seeding limit becomes "stop".

</details>

<details>
<summary>Good to know about other computers</summary>

- It works with qBittorrent 4.1 and later, over its Web UI. Sign in with a user name and password or, from 5.2, an API key.
  Another SwiftTorrent with web access turned on works too.
- ⌘1 is this Mac, ⌘2 the first server, and so on. **Settings > Remote Servers** lists them all.
- This Mac's own torrents go on while the window shows a server. RSS, automation, web access and Settings always belong to
  this Mac. For the server's own ones, use **Server > Open Web Page**.
- Folders on the server are typed, not chosen, and files there can't be opened from here.
- Passwords are kept in the keychain. A self-signed certificate is only accepted after you compare its fingerprint, and the
  app warns about http over the internet.

</details>

## Questions

**Is it made by qBittorrent?** No. It is a separate app, and none of qBittorrent's code is in it. Both use
[libtorrent](https://libtorrent.org) to move the data.

**Does it follow what I do?** No. There is no account, no advertising and no tracking.

**Are search plugins safe?** They are Python programs, and a plugin can do anything a program can. Install only ones you trust.
You need Python 3 for them.

**Is something missing?** Look in the [backlog](BACKLOG.md), or [open an issue](https://github.com/khulegu/SwiftTorrent/issues).

## Build it yourself

You need Xcode 16 or later, and CMake. The first command builds libtorrent, OpenSSL and Boost, once:

```sh
scripts/build-deps.sh
open SwiftTorrent.xcodeproj
```

Choose your own team under Signing, then press ⌘R. More is in [Developing SwiftTorrent](docs/DEVELOPING.md).

## License

[MIT](LICENSE). The parts it is built on have [their own licenses](SwiftTorrent/Licenses.txt).
Download and share only what you are allowed to.
