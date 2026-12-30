# {octicon}`milestone` History

mpm.app descends from the [Xbar and SwiftBar plugin](bar-plugin.md) of [Meta Package Manager](https://github.com/kdeldycke/meta-package-manager). The [history of Meta Package Manager](https://mpm.run/cli/history/) tells where that plugin comes from.

The plugin is a Python script that Xbar or SwiftBar runs on a schedule. It prints the outdated packages that `mpm` reports as a menu in the macOS menu bar, and each item of the menu upgrades one package.

mpm.app recreates that menu as a native app. It bundles its own `mpm` binary, so it needs no Xbar, no SwiftBar and no Python installation.

The plugin also lives in this repository, in [`bar-plugin/`](https://github.com/kdeldycke/mpm-app/tree/main/bar-plugin), with its tests and the tool that captures its screenshots. Its documentation is the [bar plugin page](bar-plugin.md). Meta Package Manager `8.3.1` and older ship the previous copy, which is deprecated.

The GNOME Shell extension of Meta Package Manager moved here too, in [`gnome-shell/`](https://github.com/kdeldycke/mpm-app/tree/main/gnome-shell), with its tests and the tool that captures its screenshots. Its documentation is the [GNOME Shell extension page](gnome-shell.md). The releases of Meta Package Manager up to `8.3.1` carry its previous zip.
