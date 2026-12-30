# {octicon}`plug` SwiftBar & Xbar plugin

```{tip}
[mpm.app](index.md) replaces this plugin on macOS: a native menu bar app that bundles its own `mpm`. See [its installation](install.md). The first row of the plugin menu, *🆕 Switch to mpm.app, the app that replaces this plugin*, links to the repository of the app.
```

The Meta Package Manager project is actively maintaining a plugin that is both compatible with [SwiftBar](https://github.com/swiftbar/SwiftBar) and [Xbar](https://github.com/matryer/xbar).

The plugin is written in Python and is a small wrapper around the `mpm` CLI: the menu it puts in the macOS menu bar lists the outdated packages `mpm outdated` reports across every package manager on the system, and upgrades them one by one or per manager. `mpm` `6.4.0` or newer is required, and is installed separately: see [its installation page](https://mpm.run/cli/install/).

Each outdated package carries its version diff colored with the same convention as `mpm outdated`: unchanged prefix in gray, installed-version suffix in red, latest-version suffix in green. SwiftBar renders the colors natively (package lines carry the `ansi=true` parameter); Xbar strips the color codes and shows plain text. On the translucent menus of recent macOS releases the suffixes adapt to the menu appearance, since the default system colors lose contrast against the material: a light menu darkens both suffixes, and a dark menu brightens the green.

```{hint}
I recommend SwiftBar, because Xbar has 2 outstanding issues:
- [`=` not allowed in variables defaults](https://github.com/matryer/xbar/issues/832)
- [Shell parameters over-escaping](https://github.com/matryer/xbar/issues/831)
```

```{important}
SwiftBar `2.1.0` or newer is required: older releases mangle the variable defaults carrying an `=` sign ([swiftbar/SwiftBar#445](https://github.com/swiftbar/SwiftBar/issues/445)). The plugin detects the host version and renders an error instead of its menu below that threshold. Xbar exposes no version to its plugins, so it is not checked.
```

## Configuration

The plugin is configurable with these environment variables:

| Variable name           | Description                                                                      | Type    | Defaults             | SwiftBar support |                    Xbar support                    |
| ----------------------- | -------------------------------------------------------------------------------- | ------- | -------------------- | :--------------: | :------------------------------------------------: |
| `VAR_GROUP_BY_MANAGER`  | Group each manager's packages into a section of its own.                         | Boolean | `True`               |        ✅        |                         ✅                         |
| `VAR_ALIGN_COLUMNS`     | Centers versions around the arrow and aligns names in a monospaced font.         | Boolean | `True`               |        ✅        |                         ✅                         |
| `VAR_MAX_VERSION_WIDTH` | Widest a version renders in a menu line, in characters.                          | Number  | `18`                 |        ✅        |                         ✅                         |
| `VAR_MPM_OPTIONS`       | Extra options for every `mpm` call, before the subcommand.                       | String  | Empty                |        ✅        |                         ✅                         |
| `VAR_DEFAULT_FONT`      | Font parameters for regular text.                                                | String  | Empty                |        ✅        | [❌\*](https://github.com/matryer/xbar/issues/832) |
| `VAR_MONOSPACE_FONT`    | Font parameters for monospace text. Used for table rendering and error messages. | String  | `font=Menlo size=12` |        ✅        | [❌\*](https://github.com/matryer/xbar/issues/832) |
| `VAR_ALWAYS_VISIBLE`    | Keep the menu bar icon while nothing is outdated and no manager errored.         | Boolean | `True`               |        ✅        |                         ❌                         |

```{note}
SwiftBar renders two things differently from Xbar: the outdated count sits in a native badge on each manager header rather than in its label, and the grouped layout folds every section into an inline accordion ([swiftbar/SwiftBar#480](https://github.com/swiftbar/SwiftBar/pull/480)) that expands in place without dismissing the menu. Both are visible in the screenshots below, where the count on each accordion header sits right of its badge's center ([swiftbar/SwiftBar#557](https://github.com/swiftbar/SwiftBar/issues/557)).
```

These variables drive the menu layout and the options passed to `mpm`: everything else comes from `mpm`'s own configuration file, which applies to every run the plugin triggers. See [the configuration page of `mpm`](https://mpm.run/cli/configuration/) for the search paths and the full schema.

SwiftBar exposes them in its preferences, under *Code Plugins*, in a pane that cannot be resized and opens on the plugin's metadata ([swiftbar/SwiftBar#555](https://github.com/swiftbar/SwiftBar/issues/555)).

``````{tab-set}
`````{tab-item} Light
:sync: light

````{grid} 1 2 2 2
```{grid-item-card} As the pane opens
:img-top: ../assets/swiftbar-preferences-light.png
:link: ../../_images/swiftbar-preferences-light.png
```

```{grid-item-card} Scrolled down to the variables
:img-top: ../assets/swiftbar-preferences-variables-light.png
:link: ../../_images/swiftbar-preferences-variables-light.png
```
````
`````

`````{tab-item} Dark
:sync: dark

````{grid} 1 2 2 2
```{grid-item-card} As the pane opens
:img-top: ../assets/swiftbar-preferences-dark.png
:link: ../../_images/swiftbar-preferences-dark.png
```

```{grid-item-card} Scrolled down to the variables
:img-top: ../assets/swiftbar-preferences-variables-dark.png
:link: ../../_images/swiftbar-preferences-variables-dark.png
```
````
`````
``````

A macOS menu cannot scroll sideways, so `VAR_MAX_VERSION_WIDTH` keeps a row from outgrowing it. A version longer than the cap is shortened with an `…`, always on the side the two versions have in common, so the characters telling them apart stay on screen. SwiftBar carries the untruncated pair in the item tooltip. Homebrew casks are what makes this necessary: their `version,revision` pairs run to 50 characters, against 17 for the longest version anyone reads. Set the variable to `0` to render every version whole.

`VAR_MPM_OPTIONS` goes after the plugin's own options, so an option set twice takes the value given here. That includes `--verbosity`, which the plugin sets to `CRITICAL` to list the outdated packages. A raised level never hides that list: only the exit code of `mpm` marks a refresh as failed. A successful refresh drops its log, and a failed one shows it with the error. An upgrade opened in a terminal shows its log there.

## Menu actions

Clicking a package runs `mpm --<manager-id> upgrade pkg:<manager-id>/<package-id>`, and a section's *Upgrade all* entry runs `mpm --<manager-id> upgrade --all`. The pURL ties the package to its section's manager, so `mpm` upgrades it without first looking for it in the installed packages. Neither command invokes the package manager directly, so a click is subject to the same policy as the `mpm` run that rendered the menu: manager selection, [`sudo` escalation](https://mpm.run/cli/sudo/), [per-manager overrides](https://mpm.run/cli/overrides/) and the [release-age cooldown](https://mpm.run/cli/cooldown/) all apply. The terminal window a click opens closes on the report of what moved: each package upgraded with its versions, and each one left behind (see [augmentations](https://mpm.run/cli/augmentations/)).

With a `cooldown` set, clicking a package of a manager that cannot enforce it natively skips it with a warning instead of upgrading it ungated. Set `policy = "best-effort"` in the `[mpm.cooldown]` table to let those managers run anyway, without the safeguard.

Each entry comes in two variants, and the modifier picks between them: a plain click opens a terminal so the run can be followed, and holding the `Option` key runs it silently.

On a long command, a plain click can leave a cut command waiting at the prompt ([swiftbar/SwiftBar#578](https://github.com/swiftbar/SwiftBar/issues/578)). SwiftBar types the command after an `export` of its environment. While the new shell starts, macOS keeps only the first 1024 bytes of that line. Close that terminal without running the cut command, and hold `Option` instead: that variant runs without a terminal.

## Menu markers

The plugin has no icon files of its own: every state is an emoji, which SwiftBar and Xbar render as text wherever it appears.

| Marker | Where                    | Meaning                                                          |
| :----- | :----------------------- | :--------------------------------------------------------------- |
| 🎁↑N   | Menu bar title           | N packages can be upgraded.                                      |
| 📦✓    | Menu bar title           | Every selected manager reports nothing to upgrade.               |
| ⚠️N    | Menu bar title, appended | N managers reported errors during the run.                       |
| ❗️     | Menu bar title           | No runnable `mpm`: the bootstrap pair replaces the package list. |
| ❗️     | Menu bar title           | `mpm` failed: its error output replaces the package list.        |
| 🆕     | First row of the menu    | Links to the repository of mpm.app, which replaces the plugin.   |
| ⚠️     | Manager section header   | That manager reported an error, in the grouped layout.           |
| 🆙     | *Upgrade all* row        | Upgrades every outdated package of one manager.                  |

## Screenshots

Each layout is captured in both system appearances, and the tabs are synchronized so switching one switches the others. The menu chrome is the host's, and only the version diff is the plugin's: its colors have to stay legible on either appearance, which is what the palette of the `menu_diff_colors()` method of the plugin is picked for.

### SwiftBar

``````{tab-set}
`````{tab-item} Light
:sync: light

````{grid} 1 2 2 2
```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_GROUP_BY_MANAGER = True</code></span><br/><span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_ALIGN_COLUMNS = True</code></span><br/>(default)
:img-top: ../assets/swiftbar-grouped-table-rendering-light.png
:link: ../../_images/swiftbar-grouped-table-rendering-light.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_GROUP_BY_MANAGER = True</code></span><br/><span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_ALIGN_COLUMNS = False</code></span>
:img-top: ../assets/swiftbar-grouped-standard-rendering-light.png
:link: ../../_images/swiftbar-grouped-standard-rendering-light.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_GROUP_BY_MANAGER = False</code></span><br/><span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_ALIGN_COLUMNS = True</code></span>
:img-top: ../assets/swiftbar-flat-table-rendering-light.png
:link: ../../_images/swiftbar-flat-table-rendering-light.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_GROUP_BY_MANAGER = False</code></span><br/><span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_ALIGN_COLUMNS = False</code></span>
:img-top: ../assets/swiftbar-flat-standard-rendering-light.png
:link: ../../_images/swiftbar-flat-standard-rendering-light.png
```
````
`````

`````{tab-item} Dark
:sync: dark

````{grid} 1 2 2 2
```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_GROUP_BY_MANAGER = True</code></span><br/><span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_ALIGN_COLUMNS = True</code></span><br/>(default)
:img-top: ../assets/swiftbar-grouped-table-rendering-dark.png
:link: ../../_images/swiftbar-grouped-table-rendering-dark.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_GROUP_BY_MANAGER = True</code></span><br/><span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_ALIGN_COLUMNS = False</code></span>
:img-top: ../assets/swiftbar-grouped-standard-rendering-dark.png
:link: ../../_images/swiftbar-grouped-standard-rendering-dark.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_GROUP_BY_MANAGER = False</code></span><br/><span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_ALIGN_COLUMNS = True</code></span>
:img-top: ../assets/swiftbar-flat-table-rendering-dark.png
:link: ../../_images/swiftbar-flat-table-rendering-dark.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_GROUP_BY_MANAGER = False</code></span><br/><span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_ALIGN_COLUMNS = False</code></span>
:img-top: ../assets/swiftbar-flat-standard-rendering-dark.png
:link: ../../_images/swiftbar-flat-standard-rendering-dark.png
```
````
`````
``````

### Xbar

``````{tab-set}
`````{tab-item} Light
:sync: light

````{grid} 1 2 2 2
```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_GROUP_BY_MANAGER = True</code></span><br/><span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_ALIGN_COLUMNS = True</code></span><br/>(default)
:img-top: ../assets/xbar-grouped-table-rendering-light.png
:link: ../../_images/xbar-grouped-table-rendering-light.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_GROUP_BY_MANAGER = True</code></span><br/><span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_ALIGN_COLUMNS = False</code></span>
:img-top: ../assets/xbar-grouped-standard-rendering-light.png
:link: ../../_images/xbar-grouped-standard-rendering-light.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_GROUP_BY_MANAGER = False</code></span><br/><span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_ALIGN_COLUMNS = True</code></span>
:img-top: ../assets/xbar-flat-table-rendering-light.png
:link: ../../_images/xbar-flat-table-rendering-light.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_GROUP_BY_MANAGER = False</code></span><br/><span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_ALIGN_COLUMNS = False</code></span>
:img-top: ../assets/xbar-flat-standard-rendering-light.png
:link: ../../_images/xbar-flat-standard-rendering-light.png
```
````
`````

`````{tab-item} Dark
:sync: dark

````{grid} 1 2 2 2
```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_GROUP_BY_MANAGER = True</code></span><br/><span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_ALIGN_COLUMNS = True</code></span><br/>(default)
:img-top: ../assets/xbar-grouped-table-rendering-dark.png
:link: ../../_images/xbar-grouped-table-rendering-dark.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_GROUP_BY_MANAGER = True</code></span><br/><span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_ALIGN_COLUMNS = False</code></span>
:img-top: ../assets/xbar-grouped-standard-rendering-dark.png
:link: ../../_images/xbar-grouped-standard-rendering-dark.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_GROUP_BY_MANAGER = False</code></span><br/><span class="sd-sphinx-override sd-badge sd-bg-success sd-bg-text-success"><code>VAR_ALIGN_COLUMNS = True</code></span>
:img-top: ../assets/xbar-flat-table-rendering-dark.png
:link: ../../_images/xbar-flat-table-rendering-dark.png
```

```{grid-item-card} <span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_GROUP_BY_MANAGER = False</code></span><br/><span class="sd-sphinx-override sd-badge sd-outline-success sd-text-success"><code>VAR_ALIGN_COLUMNS = False</code></span>
:img-top: ../assets/xbar-flat-standard-rendering-dark.png
:link: ../../_images/xbar-flat-standard-rendering-dark.png
```
````
`````
``````

## Installation

The plugin is one file, [`bar-plugin/bar_plugin.py`](https://github.com/kdeldycke/mpm-app/blob/main/bar-plugin/bar_plugin.py) in this repository. The host runs it from its plugin folder, as `meta_package_manager.7h.py`: the `7h` in the name makes the host run it every 7 hours. It comes in two channels:

- *Stable* is the copy attached to each [release of mpm.app](https://github.com/kdeldycke/mpm-app/releases). Its URL always serves the copy of the newest release.
- *Latest* is the file of the `main` branch.

To update the plugin, run the same commands again. Where the plugin folder is, and how it is set, differs between the two hosts:

```````{tab-set}

``````{tab-item} SwiftBar
:sync: swiftbar

SwiftBar has no default plugin folder: it asks for one on first launch, then imports every file it finds there, traversing nested folders and symlinks.

`~/.swiftbar` is the conventional choice. SwiftBar's folder picker hides dotted folders, so point the app at it either by typing the path into that picker, or by writing the preference by hand. A running SwiftBar rewrites its preferences from memory when it quits, so that write only sticks while the app is stopped:

```shell-session
$ mkdir -p ~/.swiftbar
$ killall SwiftBar
$ defaults write com.ameba.SwiftBar PluginDirectory -string "${HOME}/.swiftbar"
$ open -a SwiftBar
```

```{warning}
Do not use `~/Library/Application Support/SwiftBar/Plugins`, tempting as the name is. That is SwiftBar's own data directory, in which it keeps a state and a cache folder per plugin ([swiftbar/SwiftBar#522](https://github.com/swiftbar/SwiftBar/issues/522)). Pointing the plugin folder at it makes SwiftBar scan the tree it writes into, and import its own output as plugins.
```

```{important}
`~/.swiftbar` needs SwiftBar `2.1.1` or newer. `2.1.0` introduced packaged `.swiftbar` plugin bundles and recognized them by the folder name, so it took the whole `.swiftbar` root for one bundle and skipped every file inside it as *not a regular file* ([swiftbar/SwiftBar#508](https://github.com/swiftbar/SwiftBar/issues/508)).
```

Then install the plugin:

`````{tab-set}
:sync-group: channel

````{tab-item} Stable
:sync: stable

SwiftBar downloads the copy of the newest release into its plugin folder, and makes it executable:

```shell-session
$ open "swiftbar://addplugin?src=https://github.com/kdeldycke/mpm-app/releases/latest/download/meta_package_manager.7h.py"
```
````

````{tab-item} Latest
:sync: latest

```shell-session
$ curl --fail --location --output ~/.swiftbar/meta_package_manager.7h.py https://raw.githubusercontent.com/kdeldycke/mpm-app/main/bar-plugin/bar_plugin.py
$ chmod +x ~/.swiftbar/meta_package_manager.7h.py
```
````

`````
``````

``````{tab-item} Xbar
:sync: xbar

Xbar's plugin folder is fixed at `~/Library/Application Support/xbar/plugins`.

`````{tab-set}
:sync-group: channel

````{tab-item} Stable
:sync: stable

```shell-session
$ curl --fail --location --output "${HOME}/Library/Application Support/xbar/plugins/meta_package_manager.7h.py" https://github.com/kdeldycke/mpm-app/releases/latest/download/meta_package_manager.7h.py
$ chmod +x "${HOME}/Library/Application Support/xbar/plugins/meta_package_manager.7h.py"
```
````

````{tab-item} Latest
:sync: latest

```shell-session
$ curl --fail --location --output "${HOME}/Library/Application Support/xbar/plugins/meta_package_manager.7h.py" https://raw.githubusercontent.com/kdeldycke/mpm-app/main/bar-plugin/bar_plugin.py
$ chmod +x "${HOME}/Library/Application Support/xbar/plugins/meta_package_manager.7h.py"
```
````

`````

A copy is also [published on the Xbar website](https://xbarapp.com/docs/plugins/Dev/meta_package_manager.7h.py.html) and in its [plugin repository](https://github.com/matryer/xbar-plugins/blob/master/Dev/meta_package_manager.7h.py), from which the plugin browsers of Xbar and SwiftBar install it. That copy is refreshed by hand, as the [release process](#release-process) below says. It is still `8.0.2`, which since mpm `8.4.0` shows only a notice that the plugin moved.
``````

```````

The provenance of the stable copy is attested, so you can verify that the release workflow of this repository built a downloaded copy:

```shell-session
$ gh attestation verify meta_package_manager.7h.py --repo kdeldycke/mpm-app
```

```{note}
Meta Package Manager `8.3.1` and older ship the previous copy of this plugin, at the path that `mpm --bar-plugin-path` prints. That copy is deprecated: replace a symlink to it with one of the downloads above.
```

## Which `mpm` the plugin runs

The plugin looks for `mpm` in three places, in this order:

1. A project that holds the plugin file: a folder with a `uv.lock` or a `poetry.lock`, from the folder of the file up to the home folder. A symlink is followed first, so a checkout of this repository runs the `mpm` that its `bar-plugin/uv.lock` pins.
2. The `mpm` on the `PATH`.
3. The `meta_package_manager` module, under the interpreter that runs the plugin, then under `python3`.

Every candidate is run before it is ranked, so an unusable one is skipped instead of being picked. The plugin then takes a candidate that runs, at the required version or newer, and the newest of them. Between two equal candidates, the order above decides.

The menu answers that in place, in its *About* row. The plugin and the `mpm` it resolved are installed separately, so a bug report needs both: a plugin file copied into the host's folder stays at the version it was copied at while `mpm` moves under it.

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/swiftbar-about-light.png
:alt: The About submenu of the plugin, naming the mpm it resolved
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/swiftbar-about-dark.png
:alt: The About submenu of the plugin, naming the mpm it resolved
:align: center
:scale: 50
```
`````
``````

When no candidate answers, or the one that answers is older than the version the plugin requires, the menu carries a bootstrap pair in place of the package list: an *Install mpm >= 6.4.0 with uv* entry running `uv tool install --upgrade meta-package-manager`, which reads *Upgrade* in place of *Install* when an `mpm` answers but is too old, and an *Open mpm installation instructions* entry opening [the installation page of `mpm`](https://mpm.run/cli/install/) for the systems `uv` does not answer for.

To see every candidate it considered, and not the winner alone, ask the plugin. It prints each one it found, in the order it ranked them, with the version it answered and the error it failed with:

```shell-session
$ python3 ~/.swiftbar/meta_package_manager.7h.py --search-mpm
```

## The `PATH` the menu sees

A menu bar app starts its plugins outside a terminal, so the `PATH` they get is not the one a terminal builds. SwiftBar runs each plugin through the user's login shell, as `$SHELL -l -c`: `.zprofile` is read, `.zshrc` is not. Xbar runs the plugin directly, with the `PATH` of the desktop session, which is `/usr/bin:/bin:/usr/sbin:/sbin`. A manager installed under the home directory is then invisible to `mpm`, and [`pnpm`](https://mpm.run/cli/managers/pnpm/) refuses its global commands until its bin directory is on that `PATH`.

The plugin therefore passes `--shell-env` to any `mpm` from `8.0.0` on. `mpm` runs the login shell once more, as an interactive login shell this time, adopts the environment it exports, and only then looks for managers: the menu lists what a terminal would. The shell has ten seconds to answer, past which `mpm` keeps the `PATH` it started with and says so at the `WARNING` level. Set `VAR_MPM_OPTIONS` to `--no-shell-env` to opt out.

Two alternatives fix every desktop program at once, `mpm` included. On macOS, `sudo launchctl config user path "$PATH"` writes the `PATH` of the current shell into the user domain of `launchd`, effective after a reboot. On every system, a `PATH` exported from `.zprofile` rather than `.zshrc` reaches the login shell SwiftBar runs.

## Python `>= 3.9` required

The plugin **requires Python 3.9 or newer**, and runs on the interpreter macOS provides, without any extra dependency.

macOS ships no Python of its own: `/usr/bin/python3` is a stub that runs the interpreter bundled with the Command Line Tools, and offers to install them when they are missing:

```shell-session
$ python3 --version
xcode-select: note: no developer tools were found at '/Applications/Xcode.app', requesting install. Choose an option in the dialog to download the command line developer tools.
```

The version that answers therefore tracks the Command Line Tools, not the macOS release:

| macOS              | Released   | Security updates until[^1] | Command Line Tools | `python3`[^2] |
| ------------------ | ---------- | -------------------------- | ------------------ | ------------- |
| 27.x - Golden Gate | 2026-09-14 | current                    | 27                 | 3.9.6         |
| 26.x - Tahoe       | 2025-09-15 | current                    | 26                 | 3.9.6         |
| 15.x - Sequoia     | 2024-09-16 | current                    | 16                 | 3.9.6         |
| 14.x - Sonoma      | 2023-09-26 | 2026-09-14                 | 15                 | 3.9.6         |
| 13.x - Ventura     | 2022-10-24 | 2025-09-15                 | 14                 | 3.9.6         |
| 12.x - Monterey    | 2021-10-25 | 2024-09-16                 | 13                 | 3.8.9         |

Every macOS still receiving security updates answers `3.9.6`. Monterey is the only release below the requirement, and it stopped receiving updates in 2024.

## Development workflow

The plugin lives in the [`bar-plugin/`](https://github.com/kdeldycke/mpm-app/tree/main/bar-plugin) folder of this repository, with its tests and the tool that captures its screenshots. It moved here from Meta Package Manager, where it shipped inside the `mpm` package.

To run a checkout as the installed plugin, symlink its file into the plugin folder of the host, from the root of the checkout. The plugin then runs the `mpm` that `bar-plugin/uv.lock` pins:

```shell-session
$ ln -sf "${PWD}/bar-plugin/bar_plugin.py" ~/.swiftbar/meta_package_manager.7h.py
```

Its version stays at `9.0.0`, above every `8.x` release of Meta Package Manager, which shipped the plugin until `8.3.1`. The plugin is legacy, and mpm.app replaces it.

When the plugin changes, a [copy of it is pushed](https://github.com/matryer/xbar-plugins/pulls?q=is%3Apr%20%22Meta%20Package%20Manager%22) under the name `meta_package_manager.7h.py`, to the [official Xbar plugin repository](https://github.com/matryer/xbar-plugins/blob/master/Dev/meta_package_manager.7h.py).

## Release process

```{todo}
Open a pull request on [matryer/xbar-plugins](https://github.com/matryer/xbar-plugins) that replaces `Dev/meta_package_manager.7h.py` with this plugin, as the steps below say. The copy there is still at `8.0.2`, and renders its menu through `mpm outdated --plugin-output`, which since Meta Package Manager `8.4.0` prints only a notice that the plugin moved.
```

1. [Fork](https://help.github.com/articles/fork-a-repo/) the official [Xbar plugin repository](https://github.com/matryer/xbar-plugins).

2. Fetch a local copy of the fork:

   ```shell-session
   $ git clone https://github.com/kdeldycke/xbar-plugins
   $ cd xbar-plugins
   ```

3. Create a new branch and switch to it:

   ```shell-session
   $ git branch "meta-package-manager-v9.0.0"
   $ git checkout "meta-package-manager-v9.0.0"
   ```

4. Replace the existing copy of the plugin with the one of the `main` branch:

   ```shell-session
   $ curl --fail --location --output ./Dev/meta_package_manager.7h.py https://raw.githubusercontent.com/kdeldycke/mpm-app/main/bar-plugin/bar_plugin.py
   $ chmod 755 ./Dev/meta_package_manager.7h.py
   ```

5. Commit the new plugin:

   ```shell-session
   $ git add ./Dev/meta_package_manager.7h.py
   $ git commit -m "Upgrade to Meta Package Manager plugin v9.0.0"
   ```

6. Push new branch:

   ```shell-session
   $ git push --set-upstream origin "meta-package-manager-v9.0.0"
   ```

7. [Create a pull-request](https://help.github.com/articles/creating-a-pull-request/) in the original repository.

## Changelog

The changes made while the plugin lived in Meta Package Manager are in [its changelog](https://mpm.run/cli/changelog/), under `[bar-plugin]`.

[^1]: Source: [https://endoflife.date/macos](https://endoflife.date/macos)

[^2]: Source: [https://ihaveahax.net/wiki/Python_version_information#Xcode\_(macOS)](https://ihaveahax.net/wiki/Python_version_information#Xcode_(macOS)), whose table is keyed by toolchain version.
