# Changelog

## [`0.5.0.dev0` (unreleased)](https://github.com/kdeldycke/mpm-app/compare/v0.4.0...main)

> [!WARNING]
> This version is **not released yet** and is under active development.

- **Breaking:** Read the managers to accept and to block from the `managersAccepted` and `managersBlocked` defaults keys. The app converts `managerExceptions` at its first launch.
- Add a *Notifications* pane to the Settings, with a switch for new outdated packages, failed checks, finished upgrades and updates of the app.
- Set each manager of the Settings to *Default*, *Accept* or *Block* in one click, where *Default* follows the default policy and gray marks a manager left out.
- Keep a manager on *Accept* or *Block* in the list of the Settings, in gray, when mpm does not find it.
- Add a *Revert to Default* button to the list of managers. *Select All* and *Select None* no longer change the default policy.
- Put the default policy of the Settings in its own group, which takes a change while mpm still lists the managers.
- Stop a running check or upgrade with a click on its spinner, which shows a stop square in its center under the pointer.
- Pick the period of the automatic checks from 13 and 31 minutes, 2, 7 and 23 hours, 3 and 5 days, and a week, in place of 1 to 48 hours.
- Show the icon of the app in place of its name at the top of the panel, as tall as the search field.
- Open the *About* pane of the Settings with a click on the icon of the app at the top of the panel.
- Show the command of an upgrade behind a `$` prompt in its tooltip, like in the console.
- Show `⌥ + Click to run in a terminal` under the command in the tooltip of each upgrade, also on the *Upgrade all* rows.
- Name the place of an upgrade outside the panel *In a terminal* in the Settings and *Upgrade in a Terminal* in its shortcut menu, in place of *Terminal*.
- Ask mpm for the list of managers each time the Settings open, in place of once per launch of the app.
- Draw the console of an upgrade in a light panel as a translucent shade, which stays darker than the package list over a dark window.
- Open and close the log of an upgrade with a click anywhere on its row, not only on its chevron.
- Put the copy button of the log in its top right corner, left of the scroll bar and clear of the text.
- Copy the command of an upgrade with a button at the end of its line in the console.
- Copy the log of an upgrade along with its command and its exit code, for a bug report.
- Show the command, the exit code and the output of mpm after a failed check, like the console of an upgrade, with two copy buttons.
- Show *Could not open a terminal.* and the command of the upgrade when no terminal opens, in place of *Refresh failed.* or an endless spinner.
- Line up the versions and the icon of the update row of the app with the columns of the package list.
- Highlight the whole update row of the app under the pointer, and read *Self-update mpm.app to its latest version* in its tooltip.
- Center the icons at the right edge of the panel in one column, from the refresh button to the close button of the console.
- Put the mark of each outcome before the name of its package, in the report of an upgrade.
- Line up the marks at the left edge of the console, from the dot of its title to the chevron of its log.
- Line up the text of the log of an upgrade with the texts above it, right of the marks of the console.
- Line up the version arrows of an upgrade report with those of the package list, and never cut a version.
- Show the version of a removed package in red before the arrows, and of an installed package in green after them.
- Set the errors of an upgrade apart from its packages, each behind a yellow triangle.
- Show *Password needed* and a lock for an upgrade that stopped at a password prompt, in place of a question mark.
- Draw the square icon of *Upgrade all* and *Upgrade everything* as wide as the round icon of a package.
- Show a wrench and a screwdriver for the *Upgrades* pane of the Settings, in place of sliders.
- Space the versions of the *About* pane evenly from their links, and put dots between its text links.
- Name the rows of mpm in the *About* pane *mpm CLI version* and *mpm CLI binary*.
- Give the sidebar of the Settings a fixed width, like System Settings, and show it again when `0.4.0` saved it hidden.
- Center the title of each pane of the Settings over the pane, in a title bar that hides the rows under it.
- Open the panel under its icon at each opening, not to the side of the icon or on the other display.
- Keep the panel under its icon when a finger opens it on a touchscreen, where it opened to the side of the icon.
- Make each row of the panel 36 points tall when a finger opens the panel, for the tap targets of the guidelines.
- Close the panel with a tap on its icon on a touchscreen, where the panel closed and opened again.
- Close the panel when its gear opens the Settings, so that the panel never covers them.
- Take an upgraded package off the list when its upgrade ends during a check, where it stayed until the next check.
- Show *Stopped* and a red dot for an upgrade that you stop, in place of the green dot of a success.
- Show errors, outcomes and versions in colors that read on a light and on a dark panel, with a black mark in the yellow triangle.
- Open the Settings on the current Space, in place of moving the screen to the Space where they stayed open.
- Keep the Settings over an app in full screen, instead of moving the screen to a desktop Space.
- Show the Dock icon and the menus of mpm while its Settings are open, so that a click on the menu bar keeps them in front.
- Turn off *Upgrade everything* when the Settings block every manager, with the reason in its tooltip and in its shortcut menu.
- Show the managers and the cooldown of the Settings at once in the command of an upgrade, where the panel kept the old ones.
- Show the error of mpm in the *Managers* pane when mpm cannot list the managers, in place of a spinner that never stops.
- Give each icon its name in VoiceOver, like *Settings* for the gear of the panel, in place of *Gear Shape*.
- Count one manager, or one outdated package, in the singular, in the panel and in the VoiceOver text of the menu bar.
- Say in the docs that an upgrade that replaces an app, like a cask, needs the *App Management* permission of macOS.
- Raise the GNOME Shell extension to `8.4.2`: its only change is a description that opens with its 70+ package managers.
- Show a banner for mpm.app at the top of each page of the docs, and of the docs of the mpm CLI.
- Center the name of the app on the home page of the docs, and under its icon in the sidebar.
- Open the readme with *40+ package managers, one icon in your menu bar*, and describe the bar plugin with the same sentence.
- Show in the tutorial the report of an upgrade with each outcome, and the one of an upgrade that changed nothing.
- Show the dark colors of mpm in the dark picture of an upgrade in a terminal, in the tutorial, where the name of its job was black.
- Point the links to the documentation of the mpm CLI at its new address, under `https://mpm.run/cli/`.
- Publish the landing page of `https://mpm.run/` from this repository, with the version of each component read at build time.

## [`0.4.0` (2026-12-24)](https://github.com/kdeldycke/mpm-app/compare/v0.3.2...v0.4.0)

> [!NOTE]
> `0.4.0` is available on [🐙 GitHub](https://github.com/kdeldycke/mpm-app/releases/tag/v0.4.0).

- Add a *Download and install updates automatically* setting, off by default, which installs a new version of the app when it quits.
- Show a new version of the app at the top of the panel, as a tinted row like an outdated package, until you install or skip it, even after *Remind Me Later* or a relaunch.
- Add a *Menu bar* section to the *General* pane of the Settings, to show an hourglass in place of the spinner, and the states that need attention in color.
- Add a shortcut menu to each upgrade, which runs it in the panel or in Terminal and copies its command.
- Give each small control of the panel and the Settings a touch area of at least 36 by 36 points, for a Mac with a touchscreen.
- Open each menu of the SwiftBar and Xbar plugin on a 🆕 invitation to switch to mpm.app, which links to its repository.
- Group the Settings in a sidebar of four panes, like System Settings: *Managers*, *General*, *Upgrades* and *About*, which holds the updates of the app under its icon, version, links and copyright.
- Open the Settings on the screen of the panel, and open closed Settings at their default size and place, on their first pane.
- Set the group headers of the panel apart from its package rows, in a semibold font, between lines across the whole panel.
- Show the upgrade icon beside the label of *Upgrade everything*, and the power icon in place of *Quit*, at the bottom of the panel.
- Align the check times at the bottom of the panel with the top of its buttons.
- Keep the up arrow for the controls that upgrade or update: the menu bar shows a spinner during an upgrade, and the report a check mark.
- Draw the console of an upgrade like a terminal, on light gray or on black, and its report like the rows of the package list.
- Show the command of an upgrade behind a `$` prompt in the console, and copy it without the prompt at a double click.
- Show a spinner in place of the orange dot of a running upgrade, in the console of the panel.
- Start the Terminal window of an upgrade on its command, without the login banner and the path of its script.
- End the Terminal window of an upgrade on a ✓ or ✘ exit line, a gray link to report a wrong output, and a bold invitation to press a key.
- Run an upgrade in Terminal with the light or dark palette of mpm that matches the appearance of the Mac, so its output reads on a white window.
- Draw the up arrow of each *Upgrade all* row in gray, the *Installed* outcome in teal, and each changelog link as a list.
- Disable *Upgrade everything* while an upgrade of everything runs in Terminal, where a click started a second one.
- Tell VoiceOver that a check failed when the menu bar item shows the triangle of an error.
- Let a key press close the Terminal window of a failed upgrade, like the window of an upgrade that succeeds.
- Add a tutorial to the docs, a picture of each pane of the Settings, and a *Touchscreen* tab beside each picture of the app.
- Offer two channels to install the SwiftBar and Xbar plugin: *Stable*, the copy of the newest release, and *Latest*, the file of `main`.
- Rework the readme around a picture of the panel, the features and the Homebrew tap, and show the GNOME Shell extension and the bar plugin.
- Show the app icon at the top of the readme, and as the logo, the favicon and the link preview of the docs.
- Ask the users of an Intel Mac or of a macOS older than 14 to request support in an issue, on the installation page.
- Show which distributions package the GNOME Shell extension, with a Repology badge on its page.

## [`0.3.2` (2026-12-22)](https://github.com/kdeldycke/mpm-app/compare/v0.3.1...v0.3.2)

> [!NOTE]
> `0.3.2` is available on [🐙 GitHub](https://github.com/kdeldycke/mpm-app/releases/tag/v0.3.2).

- Attach the SwiftBar and Xbar plugin to each release, as an attested `meta_package_manager.7h.py`.
- Attest the disk image of each release, so that `gh attestation verify` proves that the release workflow built it.
- Fix *Launch at login*, which `0.3.1` did not turn on at its first launch.

## [`0.3.1` (2026-12-22)](https://github.com/kdeldycke/mpm-app/compare/v0.3.0...v0.3.1)

> [!NOTE]
> `0.3.1` is available on [🐙 GitHub](https://github.com/kdeldycke/mpm-app/releases/tag/v0.3.1).

- Turn *Launch at login* on by default, at the first launch of the app from the Applications folder.
- Raise the GNOME Shell extension to `8.4.1`: its only change is the `AGPL-3.0-or-later` license.
- Name the GNOME Shell extension zip after its version, `mpm-gnome-shell-extension-<version>.zip`, and attach it only to the release that ships each version.

## [`0.3.0` (2026-12-21)](https://github.com/kdeldycke/mpm-app/compare/v0.2.0...v0.3.0)

> [!NOTE]
> `0.3.0` is available on [🐙 GitHub](https://github.com/kdeldycke/mpm-app/releases/tag/v0.3.0).

- **Breaking:** Rename the bundle ID of the app from `com.deldycke.mpm` to `run.mpm.app`, which moves its settings to a new defaults domain. To keep the settings of `0.2.0` or older, quit the app, run `defaults export com.deldycke.mpm - | defaults import run.mpm.app -`, open it again, and check its *Launch at login* switch.
- Sign the app with a Developer ID certificate and have Apple notarize it, so that macOS opens a downloaded copy without the *Open Anyway* steps.
- Add a search field at the top of the panel, which shows only the packages whose name, ID or manager holds each typed word.
- Show the app icon beside the versions of mpm.app and mpm in the Diagnostics section of the settings.
- Move the Settings button from the top of the panel to its footer, beside the Quit button.
- Remove the line above the *Upgrade all* row of each manager when the panel groups packages by manager.
- License the app, the GNOME Shell extension and the SwiftBar and Xbar plugin under `AGPL-3.0-or-later`, in place of `GPL-2.0-or-later` for the last two.

## [`0.2.0` (2026-12-15)](https://github.com/kdeldycke/mpm-app/compare/v0.1.1...v0.2.0)

> [!NOTE]
> `0.2.0` is available on [🐙 GitHub](https://github.com/kdeldycke/mpm-app/releases/tag/v0.2.0).

- Update the app in place with Sparkle, which checks for new versions on its own or from the settings. Upgrade once by hand from earlier versions.
- Mark the Homebrew cask as self-updating, so `brew upgrade` skips the app. `brew upgrade --cask mpm` still upgrades it.
- Mount each release image as `mpm <version>`, so two mounted releases stay apart in the Finder sidebar.
- Make the Settings window resizable, and open it at 520 by 640 points instead of a wider and shorter size.
- Show the path of the mpm binary in the settings from `~` when it sits in the home folder, like the path of the mpm configuration.
- Host the GNOME Shell extension `8.4.0`, which moved here from Meta Package Manager and keeps its own version: each release attaches its attested zip.
- Fix the panel cutting the package table on both sides when a long name or version makes the table wider than the panel.
- Fix the output of an `mpm` call that exits at once going missing, which showed the mpm version as `unknown` in the settings.
- Fix the extra space above the first row and below the last row of the package list in the panel.
- Add a settings page that describes each setting of the app, with pictures of the Settings in light and dark mode.
- Explain on the installation page why mpm.app is not on the Mac App Store.
- Add an upstream page that records what the bar plugin and the GNOME Shell extension sent to Xbar, SwiftBar and GNOME Shell.
- Fix the screenshot cards of the bar plugin page, which linked to the site of the mpm CLI instead of the full-size image.

## [`0.1.1` (2026-12-08)](https://github.com/kdeldycke/mpm-app/compare/v0.1.0...v0.1.1)

> [!NOTE]
> `0.1.1` is available on [🐙 GitHub](https://github.com/kdeldycke/mpm-app/releases/tag/v0.1.1).

- Show the version of the app in its settings, with links to its changelog and release, and in the output of `mpm-app --status`.
- Builds made outside a release now carry the version of their sources, like `0.1.1.dev0`, in place of `0.0.0`.
- Ship the app with the official mpm icon, the package box of the tool itself.
- Publish each release as the disk image `mpm-<version>.dmg`, named after its version, which opens on the app and its `Applications` shortcut.
- Drop the stale pre-alpha status line from the readme, now that `0.1.0` is released and its Homebrew cask is live.
- Fix the panel dropping away from the menu bar when its content gets shorter, like after you close the console of an upgrade.

## [`0.1.0` (2026-12-08)](https://github.com/kdeldycke/mpm-app/commits/v0.1.0)

> [!NOTE]
> `0.1.0` is the *first version* available on [🐙 GitHub](https://github.com/kdeldycke/mpm-app/releases/tag/v0.1.0).

- First release: a menu bar app that lists the outdated packages of every manager `mpm` supports, and upgrades them one by one, per manager or all at once.
- Bundle `mpm` `8.3.1` for Apple silicon, so the app needs no Python and no other installation.
- Install the app with Homebrew, from the cask of the `kdeldycke/mpm-app` tap.
- Host the SwiftBar and Xbar plugin, which moved here from Meta Package Manager, and invite its users to switch to the app.
