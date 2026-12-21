# {octicon}`download` Installation

mpm.app runs on Apple silicon Macs with macOS 14 (Sonoma) or later. It bundles its own `mpm`, so it needs no other installation.

## With Homebrew

This repository is a Homebrew tap. Its name does not start with `homebrew-`, so the tap command needs its address. Homebrew then loads the cask only once you trust it:

```shell-session
$ brew tap kdeldycke/mpm-app https://github.com/kdeldycke/mpm-app
$ brew trust --cask kdeldycke/mpm-app/mpm
$ brew install --cask mpm
```

The app updates itself, so `brew upgrade` leaves it out. To upgrade it with Homebrew:

```shell-session
$ brew upgrade --cask mpm
```

To remove the app, run the command below. Its `--zap` option also deletes the settings of the app, its cached list of outdated packages and the updates it downloaded:

```shell-session
$ brew uninstall --cask --zap mpm
```

```{todo}
Once the app is notarized, submit `Casks/mpm.rb` to homebrew/cask, so that `brew install --cask mpm` works without the tap.
Homebrew accepts only apps that pass its Gatekeeper checks ([Acceptable Casks](https://docs.brew.sh/Acceptable-Casks)), and an app that is not notarized fails them.
The token `mpm` clashes with no formula: the formula of the CLI is `meta-package-manager`.
```

## From a release

1. Download `mpm-<version>.dmg` from the [releases](https://github.com/kdeldycke/mpm-app/releases).
2. Open it.
3. Drag `mpm.app` onto the `Applications` shortcut.

## First launch

The app is ad-hoc signed and not notarized yet, so macOS refuses to open it the first time:

1. Open mpm.app, and close the warning.
2. In System Settings, open *Privacy & Security*.
3. Next to the message about mpm.app, click *Open Anyway*.

```{todo}
Notarize the app, so a downloaded copy opens without the *Open Anyway* steps above.
The repository secrets hold a *Developer ID Application* certificate and an App Store Connect API key with the *Developer* role: `DEVELOPER_ID_P12` (base64 of the `.p12`), `DEVELOPER_ID_P12_PASSWORD`, `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID` and `NOTARY_KEY` (the `.p8`).
The certificate expires on 2028-01-20.
`.github/workflows/package.yaml` declares them under `workflow_call`, and the `build` job of `.github/workflows/release-app.yaml` passes them: a called workflow gets no secret that its caller does not pass.
In `tools/package.sh`, when `DEVELOPER_ID_P12` exists: import the certificate into a temporary keychain, then sign with the Developer ID identity, `--timestamp --options runtime`.
The files to sign are the ones that the ad-hoc `codesign` calls of the script sign, in the same order: the bundled `mpm-arm64.bin`, `Autoupdate` and `Updater.app` of Sparkle, `Sparkle.framework`, then the bundle.
The hardened runtime is what the notary requires.
Keep the ad-hoc path for builds without the secrets, so pull requests still build.
The release build then submits a zip of the app with `xcrun notarytool submit --wait`, staples the app with `xcrun stapler staple`, and packs the stapled app into the disk image.
Add `spctl --assess --type execute` to the *Check the bundle* step of `.github/workflows/package.yaml`.
Attest the disk image, like `.github/workflows/release-app.yaml` attests the GNOME Shell extension.
The bundled mpm is a Nuitka onefile binary, which unpacks a payload when it starts.
Check that the notarized app still runs it from a quarantined download, on a Mac that never ran it.
If it does not, build a Nuitka `--standalone` folder from the pinned mpm tag in CI, and sign each Mach-O file in it.
As a last resort, bundle CPython from python-build-standalone, with the `meta-package-manager` wheel and its dependencies.
When the first notarized release ships: delete this section, and the sentence about the blocked first launch in the readme.
```

## From source

See the [contributing guide](contributing.md).

## Mac App Store

mpm.app is not on the Mac App Store. An app from the store runs in the App Sandbox, and so does every process it starts. The bundled `mpm` could then upgrade nothing: package managers keep their packages outside the sandbox, like in `/opt/homebrew` or `~/.npm`.

```{todo}
Evaluate a Mac App Store edition with a test build that runs one of these designs from end to end:

- A monitor-only edition, which lists the outdated packages and leaves each upgrade to Terminal. `mpm outdated` also runs the package managers, so the sandbox can block it too.
- A sandboxed front end that talks over a local socket to an agent, which the user installs from Homebrew. App Review accepts such front ends case by case.

The review refuses the known ways around the sandbox: temporary-exception entitlements, privileged helpers, and XPC services that run outside it.
An edition that bundles mpm also conflicts with its license, GPL-2.0-or-later.
The terms of the store add restrictions that the GPL forbids: VLC left the App Store in 2011 for that reason.
An exception to the license needs the consent of every contributor of mpm.
Keep the code that runs mpm in `MPMKit`, apart from the UI, so that nothing rules out such an edition.
```
