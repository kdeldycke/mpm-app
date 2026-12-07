# 🎁 mpm.app

A native macOS menubar app for [Meta Package Manager](https://github.com/kdeldycke/meta-package-manager): outdated packages from every package manager on your system, one click away.

mpm.app vendors the standalone `mpm` binary (pinned in [`vendor/mpm.json`](https://github.com/kdeldycke/mpm-app/blob/main/vendor/mpm.json)).

Status: pre-alpha playground.

## Installation

mpm.app runs on Apple silicon Macs with macOS 14 or later. This repository is also a [Homebrew](https://brew.sh) tap:

```shell-session
$ brew tap kdeldycke/mpm-app https://github.com/kdeldycke/mpm-app
$ brew trust --cask kdeldycke/mpm-app/mpm
$ brew install --cask mpm
```

No release is out yet, so the cask has nothing to install until the first one. See [`docs/install.md`](docs/install.md) for the other methods, and for the first launch, which macOS blocks while the app is not notarized.

## Development

See [`docs/contributing.md`](docs/contributing.md) to build, test and package the app.
