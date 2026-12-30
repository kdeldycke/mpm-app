<p align="center">
  <img src="https://raw.githubusercontent.com/kdeldycke/mpm-app/main/docs/assets/app-icon.svg" width="128" alt="">
</p>

<!-- docs-include-start -->

<div align="center">

# mpm.app

[![Last release](https://img.shields.io/github/v/release/kdeldycke/mpm-app)](https://github.com/kdeldycke/mpm-app/releases/latest) [![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)](https://mpm.run/app/install/) [![Downloads](https://img.shields.io/github/downloads/kdeldycke/mpm-app/total)](https://github.com/kdeldycke/mpm-app/releases) [![Unittests status](https://img.shields.io/github/actions/workflow/status/kdeldycke/mpm-app/tests.yaml?branch=main&label=%F0%9F%94%AC%20Tests)](https://github.com/kdeldycke/mpm-app/actions/workflows/tests.yaml?query=branch%3Amain) [![Documentation status](https://img.shields.io/github/actions/workflow/status/kdeldycke/mpm-app/docs.yaml?branch=main&label=%F0%9F%93%9A%20Docs)](https://github.com/kdeldycke/mpm-app/actions/workflows/docs.yaml?query=branch%3Amain)

**40+ package managers, one icon in your menu bar.**

A native macOS menu bar app for [Meta Package Manager](https://github.com/kdeldycke/meta-package-manager). It lists the outdated packages of each package manager on the Mac, and upgrades them in one click.

</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/kdeldycke/mpm-app/main/docs/assets/desktop-dark.png">
    <img src="https://raw.githubusercontent.com/kdeldycke/mpm-app/main/docs/assets/desktop-light.png" width="480" alt="The panel of mpm.app open under its menu bar item, over the desktop, with outdated packages grouped by manager">
  </picture>
</p>

## Features

- List the outdated packages of every manager that mpm detects in one panel, with the changed part of each version in color, and [fold](https://mpm.run/app/settings/#layout) the section of each manager.
- [Upgrade](https://mpm.run/app/settings/#upgrades) one package, every package of one manager, or everything, in the panel or in a terminal window.
- Apply the release-age [cooldown](https://mpm.run/cli/cooldown/) that the configuration of mpm sets, and [choose](https://mpm.run/app/settings/#upgrades) what an upgrade does with a manager that cannot enforce it.
- [Check](https://mpm.run/app/settings/#refresh) for outdated packages on a period from 13 minutes to a week, 7 hours by default, and again when the Mac wakes after that period.
- [Notify](https://mpm.run/app/settings/#notifications) you of new outdated packages, failed checks, finished upgrades and updates of the app, each behind its own switch.
- [Accept or block](https://mpm.run/app/settings/#managers) each manager, or let it follow the default policy, which also decides for the managers that mpm detects later.
- Ship with its own [`mpm`](https://github.com/kdeldycke/mpm-app/blob/main/vendor/mpm.json) binary, so the app needs no other installation.
- [Update itself](https://mpm.run/app/settings/#updates). Each release is signed with a Developer ID and notarized by Apple.

## Installation

mpm.app runs on Apple silicon Macs with macOS 14 (Sonoma) or later. To run it on an Intel Mac or on an older macOS, [ask for support in an issue](https://github.com/kdeldycke/mpm-app/issues/new).

This repository is a [Homebrew](https://brew.sh) tap. Install the app from it with:

```shell-session
$ brew tap kdeldycke/mpm-app https://github.com/kdeldycke/mpm-app
$ brew trust --cask kdeldycke/mpm-app/mpm
$ brew install --cask mpm
```

Or download `mpm-<version>.dmg` from the [latest release](https://github.com/kdeldycke/mpm-app/releases/latest), open it, and drag `mpm.app` onto the `Applications` shortcut.

The [installation page](https://mpm.run/app/install/) has the other methods, and the commands to update and remove the app.

## Other desktops

This repository also holds two other front ends of mpm:

- The [GNOME Shell extension](https://mpm.run/app/gnome-shell/), a top bar indicator of the GNOME desktop that lists and upgrades the outdated packages.

  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/kdeldycke/mpm-app/main/docs/assets/gnome-shell-grouped-standard-rendering-dark.png">
    <img src="https://raw.githubusercontent.com/kdeldycke/mpm-app/main/docs/assets/gnome-shell-grouped-standard-rendering-light.png" width="430" alt="The GNOME Shell extension menu, with outdated packages grouped by manager">
  </picture>

- The [SwiftBar and Xbar plugin](https://mpm.run/app/bar-plugin/), a Python script around the `mpm` CLI and the original menu bar plugin. On macOS, mpm.app replaces it.

  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/kdeldycke/mpm-app/main/docs/assets/swiftbar-grouped-standard-rendering-dark.png">
    <img src="https://raw.githubusercontent.com/kdeldycke/mpm-app/main/docs/assets/swiftbar-grouped-standard-rendering-light.png" width="415" alt="The menu of the plugin in SwiftBar, with outdated packages grouped by manager">
  </picture>

## Development

See [`docs/app/contributing.md`](docs/app/contributing.md) to build, test and package the app.
