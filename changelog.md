# Changelog

## [`0.5.2.dev0` (unreleased)](https://github.com/kdeldycke/mpm-app/compare/v0.5.1...main)

> [!WARNING]
> This version is **not released yet** and is under active development.

## [`0.5.1` (2027-01-01)](https://github.com/kdeldycke/mpm-app/compare/v0.5.0...v0.5.1)

- Keep the icons at the right edge of the panel in one column beside a scroll bar that always shows, as with a mouse.
- Keep the count badge of each manager left of the icon column in the default layout, and in a search.
- Keep the height of the row of a package while its upgrade runs, where the rows under it moved.
- Center a lone line of status, like *Next check in 7 hours*, on the buttons at the bottom of the panel.
- Say once that the first check runs, in the middle of the panel, where its bottom said it too.
- Read *The check failed.* in the panel, like in the notification, in place of *Refresh failed.*
- Pass the cooldown policy of the Settings to mpm when the app does not know the version of mpm, where an upgrade ran without it.
- Stop the package managers of a check that runs for over 15 minutes, and say in the panel that mpm did not end in time.
- Keep the search field on while it holds a text, where a search could hide the errors of a check with no way to clear it.
- Close a log that opened by itself with a click on its row, where the click did nothing.
- Follow the end of a log past 5000 lines, where the view of a long upgrade stayed behind.
- Show the state of *Launch at login* that macOS gives, also after a change in System Settings.
- Show the check mark of a second copy for as long as the one of the first copy.
- Read *Upgrade* in VoiceOver after the versions of an outdated package, where its arrow had no name.
- Open the Settings on the display of the panel after a tap, where they opened on the display under the pointer.
- Bring open Settings over an app in full screen at a click on the gear, where they could stay on the desktop.
- Give the keyboard and the active colors to Settings that open over an app in full screen, where their buttons stayed gray.
- Show Settings on a desktop with the Dock icon, the menus and the active colors of mpm, where their buttons could stay gray.
- Raise the GNOME Shell extension to `8.4.3`, which stops the package managers of a check that runs too long, and says so in its menu.
- Bundle mpm `8.4.0`, which finds `pip`, and never starts the first-run setup of cpan, which wrote to `~/.zshrc`.
- Show in the docs the first check, a panel with every package up to date, a search, the default layout, and an upgrade that stops or fails.

## [`0.5.0` (2026-12-31)](https://github.com/kdeldycke/mpm-app/compare/v0.4.0...v0.5.0)

> [!NOTE]
> `0.5.0` is available on [🐙 GitHub](https://github.com/kdeldycke/mpm-app/releases/tag/v0.5.0).

- **Breaking:** Read the managers to accept and to block from the `managersAccepted` and `managersBlocked` defaults keys. The app converts `managerExceptions` at its first launch.
- Add a *Notifications* pane to the Settings, with a switch for new outdated packages, failed checks, finished upgrades and updates of the app.
- Set each manager of the Settings to *Default*, *Accept* or *Block* in one click, and all of them back to *Default* with *Revert to Default*.
- Put the default policy of the managers in its own group of the Settings. *Select All* and *Select None* no longer change it.
- Keep a manager on *Accept* or *Block* in the list of the Settings, in gray, when mpm does not find it.
- Stop a running check, or the console of an upgrade, with a click on its spinner, which shows a stop square under the pointer.
- Pick a period from 13 minutes to a week for the automatic checks, in place of 1 to 48 hours.
- Show the icon of the app in place of its name at the top of the panel, where a click opens the *About* pane.
- Copy the command of an upgrade with a button at the end of its line, and its log along with its command and its exit code.
- Show a failed check like the console of an upgrade, with two copy buttons and the whole error of mpm, not its first 500 characters.
- Make each row of the panel 36 points tall when a finger opens the panel, for the tap targets of the guidelines.
- Draw the command of each upgrade in its tooltip behind a `$` prompt, above `⌥ + Click to run in a terminal`, also for *Upgrade all*.
- Name the place of an upgrade outside the panel *In a terminal* in the Settings and *Upgrade in a Terminal* in its shortcut menu, in place of *Terminal*.
- Ask mpm for the list of managers each time the Settings open, in place of once per launch of the app.
- Draw the console of an upgrade in a light panel as a translucent shade, which stays darker than the package list over a dark window.
- Open and close the log of an upgrade with a click anywhere on its row, not only on its chevron.
- Center the icons at the right edge of the panel in one column, and move the icon of each *Upgrade all* row there.
- Line up the marks at the left edge of the console in one column, and its texts in another one, the log included.
- Put the mark of each outcome before the name of its package in the report of an upgrade, and each error behind a yellow triangle.
- Line up the version arrows of an upgrade report with those of the package list, and widen the panel where a row was cut.
- Show the version of a removed package in red before the arrows, and of an installed package in green after them.
- Show *Password needed* and a lock for an upgrade that stopped at a password prompt, in place of a question mark.
- Highlight the whole update row of the app under the pointer, and line up its versions with those of the package list.
- Show errors, outcomes and versions in colors that read on a light and on a dark panel, with a black mark in the yellow triangle.
- Show a wrench and a screwdriver for the *Upgrades* pane of the Settings, in place of sliders.
- Name the rows of mpm in the *About* pane *mpm CLI version* and *mpm CLI binary*, and space its versions evenly from their links.
- Give the sidebar of the Settings a fixed width, like System Settings, and show it again when `0.4.0` saved it hidden.
- Center the title of each pane of the Settings over the pane, where it stood over the sidebar.
- Show the Dock icon and the menus of mpm while its Settings are open, except over an app in full screen.
- Close the panel when its gear opens the Settings, so that the panel never covers them.
- Turn off *Upgrade everything* when the Settings block every manager, with the reason in its tooltip and in its shortcut menu.
- Give each button that shows only an icon its name in VoiceOver, like *Settings* for the gear of the panel, in place of *Gear Shape*.
- Raise the GNOME Shell extension to `8.4.2`, with the new address of the docs in its links and its 70+ package managers in its description.
- Show *Stopped* and a red dot for an upgrade that you stop, in place of the green dot of a success.
- Open the panel under its icon, from a click or a finger, not to the side of the icon or on the other display.
- Close the panel with a tap on its icon on a touchscreen, where the panel closed and opened again.
- Open the Settings on the current Space, also over an app in full screen, in place of moving the screen to another Space.
- Show *Could not open a terminal.* and the command of the upgrade when no terminal opens, in place of *Refresh failed.* or an endless spinner.
- Show the error of mpm in the *Managers* pane when mpm cannot list the managers, in place of a spinner that never stops.
- Take an upgraded package off the list when its upgrade ends during a check, where it stayed until the next check.
- Show the managers and the cooldown of the Settings at once in the command of an upgrade, where the panel kept the old ones.
- Keep the text of the log of an upgrade clear of its copy button, where a long line ran under the button.
- Count one manager, or one outdated package, in the singular, in the panel and in the VoiceOver text of the menu bar.
- Point the links to the documentation of the mpm CLI at its new address, under `https://mpm.run/cli/`.
- Say in the docs that an upgrade that replaces an app, like a cask, needs the *App Management* permission of macOS.
- Show each outcome of an upgrade in the pictures of the tutorial, and the dark colors of mpm in its picture of a terminal.
- Show a banner for mpm.app at the top of each page of the docs, and center the name of the app on the home page.
- Open the readme and the description of the bar plugin with *40+ package managers, one icon in your menu bar*.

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
