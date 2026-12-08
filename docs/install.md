# {octicon}`download` Installation

mpm.app runs on Apple silicon Macs with macOS 14 (Sonoma) or later. It bundles its own `mpm`, so it needs no other installation.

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
Blocked on an Apple Developer Program membership ($99/year): it is the only source of a Developer ID certificate and of the notary service.
On that account: a *Developer ID Application* certificate exported as a `.p12`, and an App Store Connect API key with the *Developer* role.
As repository secrets: `DEVELOPER_ID_P12` (base64 of the `.p12`), `DEVELOPER_ID_P12_PASSWORD`, `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID` and `NOTARY_KEY` (the `.p8`).
In `tools/package.sh`, when `DEVELOPER_ID_P12` exists: import the certificate into a temporary keychain, then sign the nested binary and the bundle with the Developer ID identity, `--timestamp --options runtime`.
The hardened runtime is what the notary requires.
Keep the ad-hoc path for builds without the secrets, so pull requests still build.
The release build then submits the zip with `xcrun notarytool submit --wait`, staples the app with `xcrun stapler staple`, and zips it again.
Add `spctl --assess --type execute` to the *Check the bundle* step of `.github/workflows/package.yaml`.
When the first notarized release ships: delete this section, and the sentence about the blocked first launch in the readme.
```

## From source

See the [contributing guide](contributing.md).
