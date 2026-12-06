# 🎁 mpm.app

A native macOS menubar app for [Meta Package Manager](https://github.com/kdeldycke/meta-package-manager): outdated packages from every package manager on your system, one click away.

mpm.app vendors the standalone `mpm` binary (pinned in [`vendor/mpm.json`](vendor/mpm.json)) and recreates the [Xbar/SwiftBar plugin](https://kdeldycke.github.io/meta-package-manager/bar-plugin.html) as a self-contained, signed app.

Status: pre-alpha playground.

## Development

Requires macOS 14+ and a Swift 6 toolchain (Xcode command line tools).

```shell-session
$ python3 tools/vendor_mpm.py
$ swift build
$ swift test
$ swift run mpm-app --status
```

`swift run mpm-app` launches the menubar app without a bundle. `tools/package.sh` assembles an ad-hoc-signed `dist/mpm.app`. `open Package.swift` gives the full Xcode IDE experience; no `.xcodeproj` is checked in.

Known toolchain gap: the suite uses Swift Testing, and the stock Command Line Tools ship `Testing.framework` without the SwiftPM glue to execute it (`Package.swift` wires up compile and link manually, but the run stays silent and reports zero tests). Tests execute normally under a full Xcode toolchain, which is what CI uses.

The Command Line Tools also lack the `SwiftUIMacros` plugin. Under the macOS 27 SDK, SwiftUI's `@State` needs it, and the build fails with `plugin for module 'SwiftUIMacros' not found`. Build against the macOS 26 SDK that the Command Line Tools also ship, and set the same variable for `swift run` and `tools/package.sh`:

```shell-session
$ SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build
```
