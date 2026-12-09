---
args: [version]
title: Bump the mpm cask and update feed
commit_message: Bump the `mpm` cask and update feed
footer: false
---

### Cask

Points `Casks/mpm.rb` at release `v$version`: its version, the URL of its disk image and the SHA-256 of that image.

### Update feed

Adds release `v$version` to `docs/appcast.xml`, the Sparkle feed that installed copies of the app read: the URL, size and EdDSA signature of its disk image, its versions and its changelog section.
