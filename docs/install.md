# {octicon}`download` Installation

mpm.app runs on Apple silicon Macs with macOS 14 (Sonoma) or later. It bundles its own `mpm`, so it needs no other installation.

No release is out yet: the methods below work from the first one.

## With Homebrew

This repository is a Homebrew tap. Its name does not start with `homebrew-`, so the tap command needs its address. Homebrew then loads the cask only once you trust it:

```shell-session
$ brew tap kdeldycke/mpm-app https://github.com/kdeldycke/mpm-app
$ brew trust --cask kdeldycke/mpm-app/mpm
$ brew install --cask mpm
```

`brew upgrade` also upgrades the app. To upgrade it alone:

```shell-session
$ brew upgrade --cask mpm
```

To remove the app. `--zap` also deletes its settings and its cached list of outdated packages:

```shell-session
$ brew uninstall --cask --zap mpm
```

## From a release

1. Download `mpm.zip` from the [releases](https://github.com/kdeldycke/mpm-app/releases).
2. Unzip it.
3. Move `mpm.app` to the `Applications` folder.

## First launch

The app is ad-hoc signed and not notarized yet, so macOS refuses to open it the first time:

1. Open mpm.app, and close the warning.
2. In System Settings, open *Privacy & Security*.
3. Next to the message about mpm.app, click *Open Anyway*.

## From source

See the [contributing guide](contributing.md).
