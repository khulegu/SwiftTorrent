# Security

## Report a problem

Please don't open a public issue for a security problem. Report it privately instead:
[**Report a vulnerability**](https://github.com/khulegu/SwiftTorrent/security/advisories/new).

Tell what can go wrong, how to make it happen, and the version of the app (SwiftTorrent > About SwiftTorrent).
One person makes this app in their free time, so an answer can take a few days.

## Which versions get repairs

Only the newest [release](https://github.com/khulegu/SwiftTorrent/releases/latest). The app looks for new versions by itself.

## How to know that a download is real

Releases are signed with Khulegu Batnasan's Apple Developer ID (team `Y5B2XRS72W`) and notarized by Apple. To check a copy:

```sh
codesign --verify --deep --strict /Applications/SwiftTorrent.app
codesign -dv --verbose=2 /Applications/SwiftTorrent.app 2>&1 | grep TeamIdentifier   # TeamIdentifier=Y5B2XRS72W
```

Updates are signed with a key of their own, and the app refuses one that doesn't match.
