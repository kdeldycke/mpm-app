# {octicon}`git-pull-request` Contributing

## The app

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

The pictures of the panel come from `tools/panel_screenshots_update.py`, which the *Panel screenshots* workflow runs on a hosted macOS runner. It renders the panel off screen from the sources of the app, so it also runs locally, with the same `SDKROOT`:

```shell-session
$ SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk python3 tools/panel_screenshots_update.py
```

The app icon is the package box of [meta-package-manager](https://github.com/kdeldycke/meta-package-manager), its `docs/assets/icon.svg`, on the squircle that a macOS icon needs. `tools/package.sh` packs the PNG into the `.icns` of the bundle. Render that PNG after a change to `assets/app-icon.svg`:

```shell-session
$ rsvg-convert --output assets/app-icon-1024.png --width 1024 --height 1024 assets/app-icon.svg
```

## The bar plugin

The plugin is its own uv project, in `bar-plugin/`. Run its tests with:

```shell-session
$ uv run --directory bar-plugin --frozen -- pytest
```

Its screenshots come from `bar-plugin/docs/bar_screenshots_update.py`, which the *Bar plugin screenshots* workflow runs on a hosted macOS runner.

## Releasing

A release follows the changelog, the way repomatic releases a Python package:

1. Each change adds a bullet to the unreleased section of `changelog.md`.
2. Once that section holds a bullet, the *Changelog & versions* workflow opens a draft pull request, `Release vX.Y.Z`. Its first commit freezes the section, and writes the version into `pyproject.toml`, `uv.lock` and `Sources/mpm-app/AppVersion.swift`, the version that the app shows in its settings. Its second commit opens the section of the next version, and writes its `.dev0` version into the same files.
3. Mark the pull request ready for review, then merge it with *Rebase and merge*. A squash merge loses the release commit, and the *Build & release* workflow then opens an issue instead of releasing.
4. *Build & release* builds the app of the release commit, tags it, and publishes the GitHub release, with `mpm-<version>.dmg` and the notes of the changelog section.
5. It then reads the image back out of the release, checks its digest against the one the cask carries, mounts it and runs the app it holds. It publishes the `Bump the mpm cask` pull request and merges it, which points `Casks/mpm.rb` at the release and its checksum: from then on, Homebrew installs that version.
6. The *Changelog & versions* run that follows lands the availability note it writes, so the release needs no hand merge after the pull request of step 3.

`.github/workflows/release-app.yaml` runs steps 4 and 5, and the job appended to `.github/workflows/changelog.yaml` runs step 6. It replaces the release workflow of repomatic, which builds a Python wheel and publishes it to PyPI.

```{todo}
After a couple of `0.x.0` releases, contribute this release flow to repomatic, so that an app gets it from `repomatic init`. These gaps keep this repository on a release workflow of its own:

- `repomatic init` scopes `changelog.yaml` and `release.yaml` to Python packages: `[tool.repomatic] include` opts this repository in to the first one.
- The build and PyPI lanes of `release.yaml` run for any `[project]` table, so they would also run for a project with `[tool.uv] package = false`, like this one.
- The release notes that repomatic writes say the version is on PyPI as soon as `[project] name` is set: hence `github-releases.sync = false`, and `tools/release_notes.py`.
- The prepare-release pull request lists a PyPI release among its steps.
```

## The documentation

```shell-session
$ uv run --frozen --group docs -- sphinx-build -b dirhtml docs docs/_build
```
