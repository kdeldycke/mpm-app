# {octicon}`download` Installation

mpm.app runs on Apple silicon Macs with macOS 14 (Sonoma) or later. It bundles its own `mpm`, so it needs no other installation.

To run mpm.app on an Intel Mac or on an older macOS, [ask for support in an issue](https://github.com/kdeldycke/mpm-app/issues/new). Give the model of your Mac and its macOS version.

```{todo}
Try lower deployment targets, so that mpm.app runs on Macs older than macOS 14.
`@Observable` sets the floor today, as `Package.swift` says, and a build with `.macOS(.v13)` lists the other APIs that need macOS 14.
macOS 13 is the first with `MenuBarExtra` and `SMAppService`, and the bundled `mpm` binary runs from macOS 11.
Test each target on a runner or a virtual machine with that macOS.
Then lower `.macOS(.v14)` in `Package.swift`, `LSMinimumSystemVersion` in `tools/package.sh`, `depends_on macos:` in `Casks/mpm.rb`, and each page that names macOS 14, together.
```

## With Homebrew

This repository is a Homebrew tap. Its name does not start with `homebrew-`, so the tap command needs its address. Homebrew then loads the cask only once you trust it:

```shell-session
$ brew tap kdeldycke/mpm-app https://github.com/kdeldycke/mpm-app
$ brew trust --cask kdeldycke/mpm-app/mpm
$ brew install --cask mpm
```

The app updates itself, so `brew upgrade` leaves it out. To update it with Homebrew, name its cask:

```shell-session
$ brew upgrade --cask mpm
```

To remove the app, run the command below. Its `--zap` option also deletes the settings of the app, its cached list of outdated packages and the updates it downloaded:

```shell-session
$ brew uninstall --cask --zap mpm
```

```{todo}
Once the repository meets the notability thresholds of Homebrew, submit `Casks/mpm.rb` to homebrew/cask, so that `brew install --cask mpm` works without the tap.
A cask that the owner of its repository submits needs at least 225 stars, 90 forks or 90 watchers there ([Package Acceptance Policy](https://docs.brew.sh/Package-Acceptance-Policy#notability)).
A local `brew audit --new --cask mpm` has no pull request to read the author from, so it checks only the lower thresholds: 75 stars, 30 forks or 30 watchers.
The app already passes the Gatekeeper checks of [Acceptable Casks](https://docs.brew.sh/Acceptable-Casks), as it is notarized.
The token `mpm` clashes with no formula: the formula of the CLI is `meta-package-manager`.
```

```{todo}
Once the repository reaches 225 stars, submit mpm.app to MacPorts and nixpkgs too.
Neither sets a number, but both expect users beyond the author, so use the number that Homebrew asks of an author.
The [rules of nixpkgs](https://github.com/NixOS/nixpkgs/blob/master/pkgs/README.md#quick-start-to-adding-a-package) ask whether other people will use the package.
MacPorts has no written rule, and its maintainers [discuss one](https://lists.macports.org/pipermail/macports-dev/2026-December/047100.html): read what they decided first.
MacPorts asks for a build from source, and nixpkgs prefers one. That build needs three changes:

- Leave Sparkle out, as the [`abendrot`](https://github.com/macports/macports-ports/tree/master/aqua/abendrot) port does. The app compiles without its two dependency lines in `Package.swift`.
- Run the `mpm` of the `meta-package-manager` package in place of the bundled binary, as the [`syncthing-macos`](https://github.com/macports/macports-ports/tree/master/net/syncthing-macos) port does with `syncthing`. `MPMBinary.locate()` finds it only through the `MPM_APP_BINARY` variable.
- Build against the macOS 26 SDK, as `SettingsView.swift` calls two functions that older SDKs lack. MacPorts defaults to the SDK of the running macOS, so set `configure.sdk_version` to `26`, as the [`unxip`](https://github.com/macports/macports-ports/tree/master/archivers/unxip) port does with `13`. No Xcode with the macOS 26 SDK [runs on macOS 14](https://developer.apple.com/support/xcode/), so start the port at macOS 15. nixpkgs defaults to the macOS 14 SDK, so add `apple-sdk_26`.
```

## From a release

1. Download `mpm-<version>.dmg` from the [releases](https://github.com/kdeldycke/mpm-app/releases).
2. Open it.
3. Drag `mpm.app` onto the `Applications` shortcut.

The app is signed with a Developer ID certificate and notarized by Apple, so macOS opens a downloaded copy once you confirm it at the first launch.

The provenance of the disk image is attested, so you can verify that the release workflow of this repository built it:

```shell-session
$ gh attestation verify mpm-*.dmg --repo kdeldycke/mpm-app
```

```{todo}
The bundled mpm is a Nuitka onefile binary, which unpacks a payload when it starts.
Check that the notarized app runs it from a quarantined download, on a Mac that never ran it.
If it does not, build a Nuitka `--standalone` folder from the pinned mpm tag in CI, and sign each Mach-O file in it.
As a last resort, bundle CPython from python-build-standalone, with the `meta-package-manager` wheel and its dependencies.
```

## From source

See the [contributing guide](contributing.md).

## Mac App Store

mpm.app is not on the Mac App Store. An app from the store runs in the App Sandbox, and so does every process it starts. The bundled `mpm` could then upgrade nothing: package managers keep their packages outside the sandbox, like in `/opt/homebrew` or `~/.npm`.

```{todo}
Evaluate a Mac App Store edition with a test build that runs one of these designs from end to end:

- A monitor-only edition, which lists the outdated packages and leaves each upgrade to a terminal. `mpm outdated` also runs the package managers, so the sandbox can block it too.
- A sandboxed front end that talks over a local socket to an agent, which the user installs from Homebrew. App Review accepts such front ends case by case.

The review refuses the known ways around the sandbox: temporary-exception entitlements, privileged helpers, and XPC services that run outside it.
An edition that bundles mpm also conflicts with its license, GPL-2.0-or-later.
The terms of the store add restrictions that the GPL forbids: VLC left the App Store in 2011 for that reason.
An exception to the license needs the consent of every contributor of mpm.
Keep the code that runs mpm in `MPMKit`, apart from the UI, so that nothing rules out such an edition.
```
