# {octicon}`cross-reference` Upstream

The bar plugin and the GNOME Shell extension run inside hosts of their own: Xbar, SwiftBar and GNOME Shell. This page records what the project sends back to those hosts: merged contributions, bug reports, and the workarounds it carries where an upstream declined or has not moved yet.

The entries from before each frontend moved here come from [the upstream page of Meta Package Manager](https://mpm.run/upstream/), which keeps the contributions of the `mpm` CLI.

## Code contributed upstream

### [xbar plugin repository](https://github.com/matryer/xbar-plugins)

The [bar plugin](bar-plugin.md) started its life inside the central plugin repository of BitBar, the project since reborn as Xbar:

- [matryer/xbar-plugins#466](https://github.com/matryer/xbar-plugins/pull/466) is the initial submission of a generic package manager plugin, and [matryer/xbar-plugins#469](https://github.com/matryer/xbar-plugins/pull/469) extended it to Python packages. Fifteen further release-upgrade pull requests were merged after those two.
- When the repository went dormant, two upgrades ([matryer/xbar-plugins#1459](https://github.com/matryer/xbar-plugins/pull/1459), [matryer/xbar-plugins#1479](https://github.com/matryer/xbar-plugins/pull/1479)) sat unreviewed until they were obsolete, so [matryer/xbar-plugins#525](https://github.com/matryer/xbar-plugins/issues/525) moved the plugin into the repository of Meta Package Manager, which shipped it with each `mpm` release until it moved here.
- The copy in the plugin repository was last refreshed by [matryer/xbar-plugins#2195](https://github.com/matryer/xbar-plugins/pull/2195).

## Upstreamed

Problems the frontends hit first and reported to [SwiftBar](https://github.com/swiftbar/SwiftBar), since fixed there.

- [swiftbar/SwiftBar#445](https://github.com/swiftbar/SwiftBar/issues/445): environment variable defaults were mangled by escaping. The plugin still quotes its defaults, so it keeps working on the SwiftBar releases from before the fix.
- [swiftbar/SwiftBar#308](https://github.com/swiftbar/SwiftBar/issues/308): shell parameters were over-escaped.
- [swiftbar/SwiftBar#306](https://github.com/swiftbar/SwiftBar/issues/306): a `font=` parameter blocked execution of the menu entry carrying it.

## Addressed by the frontends

### Bar plugin

Xbar mangles quoted version specifiers in dependency metadata ([matryer/xbar#831](https://github.com/matryer/xbar/issues/831)) and truncates a variable default at its first `=` character ([matryer/xbar#832](https://github.com/matryer/xbar/issues/832)). The plugin therefore pins no version in its metadata and declares its font variables SwiftBar-only. SwiftBar closed the request for plugin input parameters as not planned ([swiftbar/SwiftBar#160](https://github.com/swiftbar/SwiftBar/issues/160)), so configuration goes through plugin variables instead.

### GNOME Shell extension

GNOME Shell raises a `TypeError` when a submenu opens or closes in a `PopupMenuSection` that no menu registered with `addMenuItem()` ([GNOME/gnome-shell#9424](https://gitlab.gnome.org/GNOME/gnome-shell/-/work_items/9424)). The [extension](gnome-shell.md) holds its scrollable report in such a section. It therefore gives that section its own `_setOpenedSubMenu` method.

`shexli`, the static analyzer extensions.gnome.org runs on each upload, segfaults with `tree-sitter` `0.26.0` ([Infrastructure/extensions-web#398](https://gitlab.gnome.org/Infrastructure/extensions-web/-/work_items/398)). Its `tree-sitter>=0.25.0` requirement allows that version, so the extension's `shexli` CI job caps it with `tree-sitter<0.26`.

## Open upstream

Reports to [SwiftBar](https://github.com/swiftbar/SwiftBar) that are still open.

- [swiftbar/SwiftBar#578](https://github.com/swiftbar/SwiftBar/issues/578): a `terminal=true` action reaches the terminal cut to 1024 bytes, counting the `export` prefix SwiftBar adds, and waits at the prompt without running.
- [swiftbar/SwiftBar#557](https://github.com/swiftbar/SwiftBar/issues/557): the badge count on a `fold=true` row sits right of its pill's center.
- [swiftbar/SwiftBar#555](https://github.com/swiftbar/SwiftBar/issues/555): nothing shows that plugin settings continue below the window edge, and the preferences window cannot be resized.
