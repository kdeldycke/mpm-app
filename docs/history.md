# {octicon}`milestone` History

mpm.app descends from the [Xbar and SwiftBar plugin](https://mpm.run/bar-plugin/) of [Meta Package Manager](https://github.com/kdeldycke/meta-package-manager). The [history of Meta Package Manager](https://mpm.run/history/) tells where that plugin comes from.

The plugin is a Python script that Xbar or SwiftBar runs on a schedule. It prints the outdated packages that `mpm` reports as a menu in the macOS menu bar, and each item of the menu upgrades one package.

mpm.app recreates that menu as a native app. It bundles its own `mpm` binary, so it needs no Xbar, no SwiftBar and no Python installation.

The plugin also lives in this repository, in [`bar-plugin/`](https://github.com/kdeldycke/mpm-app/tree/main/bar-plugin), with its tests and the tool that captures its screenshots. Its documentation is the [bar plugin page](bar-plugin.md). Meta Package Manager ships its own copy too.
