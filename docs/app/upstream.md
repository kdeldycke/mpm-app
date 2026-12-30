# {octicon}`cross-reference` Upstream

The bar plugin and the GNOME Shell extension run inside hosts of their own: Xbar, SwiftBar and GNOME Shell. The app updates itself with Sparkle. This page records what the project sends back to those projects: merged contributions, bug reports, and the workarounds it carries where an upstream declined or has not moved yet.

The entries from before each frontend moved here come from [the upstream page of Meta Package Manager](https://mpm.run/cli/upstream/), which keeps the contributions of the `mpm` CLI.

## Code contributed upstream

### [xbar plugin repository](https://github.com/matryer/xbar-plugins)

The [bar plugin](bar-plugin.md) started in the central plugin repository of BitBar, the project since reborn as Xbar.

- [matryer/xbar-plugins#466](https://github.com/matryer/xbar-plugins/pull/466): initial submission of a generic package manager plugin. Merged.
- [matryer/xbar-plugins#469](https://github.com/matryer/xbar-plugins/pull/469): Python packages through pip. Merged.
- [matryer/xbar-plugins#525](https://github.com/matryer/xbar-plugins/issues/525): request to move the plugin to a repository of its own, now Meta Package Manager. Done.
- Fifteen upgrades of the plugin, merged. The last one, [matryer/xbar-plugins#2195](https://github.com/matryer/xbar-plugins/pull/2195), moved the copy to plugin `8.0.2`.
- [matryer/xbar-plugins#1459](https://github.com/matryer/xbar-plugins/pull/1459) and [matryer/xbar-plugins#1479](https://github.com/matryer/xbar-plugins/pull/1479): two more upgrades. Closed unmerged.

## Upstreamed

Problems the frontends hit first and reported to [SwiftBar](https://github.com/swiftbar/SwiftBar), since fixed there.

- [swiftbar/SwiftBar#445](https://github.com/swiftbar/SwiftBar/issues/445): environment variable defaults were mangled by escaping. Fixed in `2.1.0`, the oldest release that the plugin accepts.
- [swiftbar/SwiftBar#308](https://github.com/swiftbar/SwiftBar/issues/308): shell parameters were over-escaped.
- [swiftbar/SwiftBar#306](https://github.com/swiftbar/SwiftBar/issues/306): a `font=` parameter blocked execution of the menu entry carrying it.

## Addressed by the frontends

### Bar plugin

- [matryer/xbar#831](https://github.com/matryer/xbar/issues/831): Xbar over-escapes the shell parameters of a menu entry, which breaks a quoted version specifier. Open. The install entry of the plugin carries no version specifier.
- [matryer/xbar#832](https://github.com/matryer/xbar/issues/832): Xbar cuts a variable default at its first `=` character. Open. The font variables are for SwiftBar only.
- [swiftbar/SwiftBar#160](https://github.com/swiftbar/SwiftBar/issues/160): input parameters for plugins. Closed as not planned. The plugin takes its configuration from plugin variables.

### GNOME Shell extension

- [GNOME/gnome-shell#9424](https://gitlab.gnome.org/GNOME/gnome-shell/-/work_items/9424): submenu items in a detached `PopupMenuSection` throw `_setOpenedSubMenu is not a function`. Open. The [extension](gnome-shell.md) gives the section that holds its scrollable report a `_setOpenedSubMenu` method of its own.
- [Infrastructure/extensions-web#398](https://gitlab.gnome.org/Infrastructure/extensions-web/-/work_items/398): `shexli`, the static analyzer that extensions.gnome.org runs on each upload, segfaults with `tree-sitter` `0.26.0`. Open. The `shexli` job of the extension workflow caps `tree-sitter` below `0.26`, and [the todo of the extension page](gnome-shell.md) says when to drop the cap.

## Open upstream

- [sparkle-project/Sparkle#2992](https://github.com/sparkle-project/Sparkle/issues/2992): with its Markdown release notes scrolled down, the update alert of the app keeps stale line breaks, or a blank band at the top, while a drag resizes it. It shows on macOS 15.8.3 and on 27.3.1, and a plain TextKit 2 text view keeps the stale line breaks too. Open: Apple has the stale line breaks of the plain view as FB26179817, which [the thread names](https://github.com/sparkle-project/Sparkle/issues/2992#issuecomment-8221195020). That report leaves out the blank band, which shows only with the view of Sparkle.

## Fixed upstream, not released

Reports to [SwiftBar](https://github.com/swiftbar/SwiftBar) that its maintainer fixed on the `main` branch. The screenshots of the bar plugin come from SwiftBar `2.1.1`, which has none of the fixes.

- [swiftbar/SwiftBar#578](https://github.com/swiftbar/SwiftBar/issues/578): a `terminal=true` action reaches the terminal cut to 1024 bytes. Fixed by [swiftbar/SwiftBar#603](https://github.com/swiftbar/SwiftBar/pull/603), merged after `2.1.2 BETA 5`.
- [swiftbar/SwiftBar#557](https://github.com/swiftbar/SwiftBar/issues/557): the badge count on a `fold=true` row sits right of the center of its pill. Fixed by [swiftbar/SwiftBar#565](https://github.com/swiftbar/SwiftBar/pull/565), in `2.1.2 BETA 4` and later.
- [swiftbar/SwiftBar#555](https://github.com/swiftbar/SwiftBar/issues/555): the preferences window cannot be resized, and nothing shows that plugin settings continue below its edge. Fixed by [swiftbar/SwiftBar#563](https://github.com/swiftbar/SwiftBar/pull/563), in `2.1.2 BETA 4` and later.

```{todo}
Once SwiftBar releases these fixes, merge the pull request of `sync-workflow-pins` that moves the SwiftBar tag in `.github/workflows/bar-plugin-screenshots.yaml`: the merge captures the menus again.
Then update what the [bar plugin page](bar-plugin.md) says about the three bugs, and move the entries above to *Upstreamed*.
```
