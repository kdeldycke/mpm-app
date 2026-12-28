# {octicon}`git-pull-request` Contributing

## The app

Requires macOS 14+ and a Swift 6 toolchain (Xcode command line tools).

```shell-session
$ python3 tools/vendor_mpm.py
$ swift build
$ swift test
$ swift run mpm-app --status
```

`swift run mpm-app` launches the menubar app without a bundle. `tools/package.sh` assembles `dist/mpm.app`, ad-hoc signed unless the Developer ID secrets are set: see [Signing and notarization](#signing-and-notarization). `open Package.swift` gives the full Xcode IDE experience. No `.xcodeproj` is checked in, so the build runs from the command line and a review reads its configuration as plain text. Add a project only when an asset catalog or a Mac App Store build needs one.

The suite uses Swift Testing. No test runs mpm or a package manager: the tests read the JSON output of mpm from `Tests/MPMKitTests/Fixtures/`. The Command Line Tools ship `Testing.framework` outside the folders that SwiftPM searches, so `Package.swift` adds these folders to the build. `swift test` runs the whole suite with the Command Line Tools (checked with Swift `6.4.2`), and CI runs it with the full Xcode toolchain.

`swift format`, which the toolchain ships, formats and lints the Swift code in the style of `.swift-format`:

```shell-session
$ swift format --in-place --recursive --parallel .
$ swift format lint --strict --recursive --parallel .
```

CI runs both with Swift `6.4.4`. The `lint-swift` job of the *Lint* workflow checks the style, and the `format-swift` job of the *Autofix* workflow opens a pull request that applies it.

The Command Line Tools lack the `SwiftUIMacros` plugin. Under the macOS 27 SDK, SwiftUI's `@State` needs it, and the build fails with `plugin for module 'SwiftUIMacros' not found`. Build against the macOS 26 SDK that the Command Line Tools also ship, and set the same variable for `swift run`, `swift test` and `tools/package.sh`:

```shell-session
$ SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build
```

Under the Command Line Tools, the default build system of SwiftPM records the deployment target, macOS 14, as the SDK version of the app. macOS then draws the app in the design of macOS 14. `tools/package.sh` builds with the native build system there, which records the SDK. Add `--build-system native` to `swift run` to see the design of a release.

The pictures of the Settings and of the panel come from `tools/panel_screenshots_update.py`, which the *Panel screenshots* workflow runs on a hosted macOS runner. It draws them off screen from the sources of the app. Off screen, the sidebar of the Settings comes out blank, so the workflow passes `--on-screen`, which photographs each pane on the screen of the runner. That flag takes the Screen Recording grant of the runner. Without it, the script also runs locally, with the same `SDKROOT`:

```shell-session
$ SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk python3 tools/panel_screenshots_update.py
```

The workflow runs after each change on `main` to the sources of the app or to the tools that draw the pictures. It also runs after a change to the data that the pictures show: the sample packages, managers and upgrade report, the pinned mpm, the app icon and the wallpaper. The same run builds the app with `tools/package.sh` and photographs its panel open on the desktop with `tools/desktop_screenshots_update.py`, which writes `docs/assets/desktop-light.png` and `docs/assets/desktop-dark.png` for the readme, the tutorial and the landing page of mpm.run. Last, `tools/terminal_screenshots_update.py` photographs Terminal.app while it runs an upgrade that the panel started, for the tutorial. When a picture changes, it opens a pull request with the new pictures: review it as a picture of the change.

Each picture of the app has a touchscreen twin, named with `-touch`, like `docs/assets/desktop-touch-light.png`. For the twin, the tools turn on the `showsTouchTargets` user default, which draws the touch area of each small control over the control. The *Touchscreen* tab of the docs shows the twin. Two small controls side by side keep `TouchTarget.spacing` between them, so that the touch area of neither covers the other.

The app icon is the package box of [meta-package-manager](https://github.com/kdeldycke/meta-package-manager), its `docs/assets/icon.svg`, on the squircle that a macOS icon needs. `tools/package.sh` packs the PNG into the `.icns` of the bundle. Render that PNG after a change to `docs/assets/app-icon.svg`:

```shell-session
$ rsvg-convert --output docs/assets/app-icon-1024.png --width 1024 --height 1024 docs/assets/app-icon.svg
```

```{todo}
Check what the console of the panel shows for an upgrade that asks for input, like a password for `sudo`.
The panel runs mpm with no terminal, and with `/dev/null` as standard input.
If such an upgrade fails or waits there, make the console offer to run it again in a terminal.
```

The Python scripts of `tools/` have their own tests, in `tools/tests/`. The *Test tools* workflow runs them on Linux:

```shell-session
$ uv run --frozen --group release --group test -- pytest tools/tests
```

### The bundled mpm

`vendor/mpm.json` pins the version of mpm that the app bundles, and the SHA-256 checksum of its Apple silicon binary. `tools/vendor_mpm.py` downloads that binary from the GitHub release of Meta Package Manager, and checks it against the checksum. The app gets a new version of mpm, and any change in its JSON output, only through a change of this manifest.

```{todo}
Bump `vendor/mpm.json` from a scheduled workflow: for each new release of Meta Package Manager, open a pull request with its version and checksum.
In the same pull request, record the JSON fixtures of the tests again from the new binary.
A change in the output of mpm then fails the tests before it reaches a release.
In CI, also verify the attestation of the binary with `gh attestation verify --repo kdeldycke/meta-package-manager`.
```

## The bar plugin

The plugin is its own uv project, in `bar-plugin/`. Run its tests with:

```shell-session
$ uv run --directory bar-plugin --frozen -- pytest
```

The tests marked `integration` run the plugin against the mpm of that project and the package managers of the machine, on macOS only. The *Test bar plugin* workflow runs the other tests on Linux, and the `integration` tests on a hosted macOS runner.

Its screenshots come from `bar-plugin/docs/bar_screenshots_update.py`, which the *Bar plugin screenshots* workflow runs on a hosted macOS runner.

```{todo}
Delete the Xbar sentence and the `XXX` line of the comment above the *Download the hosts* step of `.github/workflows/bar-plugin-screenshots.yaml`, once the repomatic release that this repository pins holds [kdeldycke/repomatic@42080a7](https://github.com/kdeldycke/repomatic/commit/42080a782eb04a8a7396942c110e61eb3b55d110).
That commit lets `sync-workflow-pins` move a tag on a prerelease, like the `v2.1.7-beta` of Xbar, to a newer prerelease.
```

## Releasing

A release follows the changelog, the way repomatic releases a Python package:

1. Each change adds a bullet to the unreleased section of `changelog.md`.
2. Once that section holds a bullet, the *Changelog & versions* workflow opens a draft pull request, `Release vX.Y.Z`. Its first commit freezes the section, and writes the version into `pyproject.toml`, `uv.lock` and `Sources/mpm-app/AppVersion.swift`, the version that the app shows in its settings. Its second commit opens the section of the next version, and writes its `.dev0` version into the same files.
3. Mark the pull request ready for review, then merge it with *Rebase and merge*. A squash merge loses the release commit, and the *Build & release* workflow then opens an issue instead of releasing.
4. *Build & release* builds the app of the release commit, tags it, and publishes the GitHub release, with `mpm-<version>.dmg`, the SwiftBar and Xbar plugin as `meta_package_manager.7h.py`, and the notes of the changelog section. A release that ships a new version of the GNOME Shell extension also attaches it, packed as `mpm-gnome-shell-extension-<extension version>.zip`. It also starts the *GNOME Shell extension screenshots* workflow on the tag.
5. It signs the image with the private key of Sparkle, adds it to the update feed, `docs/appcast.xml`, and opens the `Bump the mpm cask and update feed` pull request. A macOS job then reads the image back out of the release, mounts it and runs the app it holds. It checks the image against the digest of the cask, and against the signature and versions of the feed item, with the public key of that app. When these checks pass, the workflow merges the pull request. From then on, Homebrew installs that version, and once the docs workflow deploys the feed, installed copies update to it.
6. Once that pull request lands and mpm.run serves the new feed, a macOS job installs the release before from its disk image, and lets it update itself to the new release through Sparkle, the way each installed copy does: see `.github/workflows/update-test.yaml`.
7. The *Changelog & versions* run that follows lands the availability note it writes, so the release needs no hand merge after the pull request of step 3.

`.github/workflows/release-app.yaml` runs steps 4 to 6, and the job appended to `.github/workflows/changelog.yaml` runs step 7.

A macOS job can end cancelled with `The job was not acquired by Runner of type hosted even after multiple attempts`, when GitHub runs short of macOS runners. Re-run the failed jobs of the run: the tag, the release and the cask pull request skip what an earlier attempt already made, so the release goes on from where it stopped. It replaces the release workflow of repomatic, which builds a Python wheel and publishes it to PyPI.

The private key of Sparkle is the `SPARKLE_ED_PRIVATE_KEY` secret of the repository, which only the `bump-cask` job reads. Its public half is `SPARKLE_PUBLIC_ED_KEY` in `tools/package.sh`, which every bundle carries. A copy of the app installs only an update that this key signed, so keep a backup of it: without the key, no update reaches a copy already installed.

```{todo}
After a couple of `0.x.0` releases, contribute this release flow to repomatic, so that an app gets it from `repomatic init`. These gaps keep this repository on a release workflow of its own:

- `repomatic init` scopes `changelog.yaml` and `release.yaml` to Python packages: `[tool.repomatic] include` opts this repository in to the first one.
- The build and PyPI lanes of `release.yaml` run for any `[project]` table, so they would also run for a project with `[tool.uv] package = false`, like this one.
- The release notes that repomatic writes say the version is on PyPI as soon as `[project] name` is set: hence `github-releases.sync = false`, and `tools/release_notes.py`.
- The prepare-release pull request lists a PyPI release among its steps.
```

### Signing and notarization

`tools/package.sh` signs the app with the *Developer ID Application* certificate of the repository and the hardened runtime. For a release, it also has Apple's notary service check the app, and staples the ticket of the notary to the bundle. The notary can take more than 20 minutes, so the other builds skip that step. The script reads five secrets of the repository:

| Secret                      | Value                                                                 |
| --------------------------- | --------------------------------------------------------------------- |
| `DEVELOPER_ID_P12`          | The base64 of a `.p12` that holds the certificate and its private key |
| `DEVELOPER_ID_P12_PASSWORD` | The password of that `.p12`                                           |
| `NOTARY_KEY`                | The `.p8` of an App Store Connect API key with the *Developer* role   |
| `NOTARY_KEY_ID`             | The ID of that key                                                    |
| `NOTARY_ISSUER_ID`          | The issuer ID of the App Store Connect API keys of the team           |

Without these secrets, as in a pull request from a fork, the script signs the app ad-hoc. A release build refuses the ad-hoc path.

The certificate expires on 2028-01-20. To replace it:

1. Make a private key and a certificate request:

   ```shell-session
   $ (umask 077 && /usr/bin/openssl req -new -newkey rsa:2048 -nodes -keyout developer-id.key -out developer-id.certSigningRequest -subj '/CN=Kevin Deldycke')
   ```

2. On the [Certificates](https://developer.apple.com/account/resources/certificates/add) page of the Apple Developer account, create a *Developer ID Application* certificate from the request, with the *G2 Sub-CA*, and download it.

3. Pack the certificate and the key into a `.p12`. `/usr/bin/openssl`, the LibreSSL of macOS, makes a `.p12` that `security import` reads, as the build does. Its password prompt takes at most 49 characters:

   ```shell-session
   $ /usr/bin/openssl x509 -inform DER -in developerID_application.cer -out developer-id.pem
   $ (umask 077 && /usr/bin/openssl pkcs12 -export -inkey developer-id.key -in developer-id.pem -out developer-id.p12)
   ```

4. Set the two secrets, then delete the four files:

   ```shell-session
   $ /usr/bin/base64 -i developer-id.p12 | gh secret set DEVELOPER_ID_P12
   $ gh secret set DEVELOPER_ID_P12_PASSWORD
   ```

## The documentation

```shell-session
$ uv run --frozen --group docs -- sphinx-build -b dirhtml docs docs/_build
```

```{todo}
Title `docs/settings.md` with the `sliders` octicon in place of `gear`, once the repomatic release that this repository pins holds [kdeldycke/repomatic@4626b02](https://github.com/kdeldycke/repomatic/commit/4626b023c4fc1d8dcc85abbf2ceaf9bbb7083197).
That commit gives `sliders` to a `settings.md` page, in the registry of the `title-octicons` check.
```

```{todo}
Serve the root of `mpm.run` from this repository, in the pull request that upgrades repomatic to `9.0.0`.
The documentation of the CLI then moves under `/cli/`, and [the infrastructure page of mpm.run](https://mpm.run/infrastructure/) holds that half of the move.
That release moves the site lane from Pages to Workers ([kdeldycke/repomatic@15d352a](https://github.com/kdeldycke/repomatic/commit/15d352a52dd4003e261fb550b8607dd24a38c589)), and adds the `site.path-prefix` that the CLI site sets ([kdeldycke/repomatic@f684f69](https://github.com/kdeldycke/repomatic/commit/f684f696fc2e40e8ac5245d0459ebe042249c725)).
In this repository:

- Move the pages into `docs/app/`, so that they keep their `/app/` URLs, and set `root_doc` to `app/index`.
- Take over the landing page, the infrastructure page at its current URL, and a `robots.txt` that lists the sitemap of `/cli/`.
- Write a `_redirects` table that sends each page path of the CLI site at the cutover to its `/cli/` path. Keep it while old links exist: released builds of the app, the bar plugin, the GNOME Shell extension and the CLI link to those paths.
- Keep serving `/_static/icon.png` and the social image of the CLI at their old paths, which published packages and shared links name.
- Fill in the version on each card of the landing page at build time: the app from `docs/appcast.xml`, the CLI from `vendor/mpm.json`, the GNOME Shell extension from its `metadata.json`, and the bar plugin from its `<xbar.version>` header. A bump of the bundled mpm then also moves the CLI card.
- Delete `cloudflare/app-router.js` and the `mpm-app-router` Worker: routes run before the custom domain, so its `/app/` routes would hide the pages of this repository.
- Move the custom domain `mpm.run` to the Worker of this repository, and point the redirect rule of `*.mpm.run` at `/cli/managers/<label>/`.
```
