# 🎁 mpm.app

A native macOS menubar app for [Meta Package Manager](https://github.com/kdeldycke/meta-package-manager): outdated packages from every package manager on your system, one click away.

mpm.app vendors the standalone `mpm` binary (pinned in [`vendor/mpm.json`](vendor/mpm.json)) and recreates the [Xbar/SwiftBar plugin](https://kdeldycke.github.io/meta-package-manager/bar-plugin.html) as a self-contained, signed app.

Status: pre-alpha playground.

## Installation

mpm.app runs on Apple silicon Macs with macOS 14 or later. This repository is also a [Homebrew](https://brew.sh) tap:

```shell-session
$ brew tap kdeldycke/mpm-app https://github.com/kdeldycke/mpm-app
$ brew install --cask mpm
```

No release is out yet, so the cask has nothing to install until the first one. See [`docs/install.md`](docs/install.md) for the other methods, and for the first launch, which macOS blocks while the app is not notarized.

## Development

Requires macOS 14+ and a Swift 6 toolchain (Xcode command line tools).

```shell-session
$ python3 tools/vendor_mpm.py
$ swift build
$ swift test
$ swift run mpm-app --status
```

`swift run mpm-app` launches the menubar app without a bundle. `tools/package.sh` assembles an ad-hoc-signed `dist/mpm.app`. `open Package.swift` gives the full Xcode IDE experience; no `.xcodeproj` is checked in.

The suite uses Swift Testing. The Command Line Tools ship `Testing.framework` outside the folders that SwiftPM searches, so `Package.swift` adds these folders to the build. `swift test` runs the whole suite with the Command Line Tools (checked with Swift `6.4.2`), and CI runs it with the full Xcode toolchain.

The Command Line Tools lack the `SwiftUIMacros` plugin. Under the macOS 27 SDK, SwiftUI's `@State` needs it, and the build fails with `plugin for module 'SwiftUIMacros' not found`. Build against the macOS 26 SDK that the Command Line Tools also ship, and set the same variable for `swift run`, `swift test` and `tools/package.sh`:

```shell-session
$ SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build
```
