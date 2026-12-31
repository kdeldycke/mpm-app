# {octicon}`mortar-board` Tutorial

This page shows a first upgrade with mpm.app, from the panel and from a terminal, then the update of mpm.app itself, the error of a failed check and the use of a touchscreen.

## Open the panel

Click the icon of mpm.app in the menu bar: a box, or a triangle after an error. The panel lists the outdated packages of each package manager, with the installed version and the new one. The pictures of this page group the packages by manager, an option of the [Settings](settings.md#layout):

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/desktop-light.png
:alt: The panel of mpm.app open below its icon in the menu bar, with the outdated packages of four managers
:align: center
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/desktop-dark.png
:alt: The panel of mpm.app open below its icon in the menu bar, with the outdated packages of four managers
:align: center
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/desktop-touch-light.png
:alt: The panel of mpm.app open below its icon in the menu bar, with the outdated packages of four managers, and the touch area of each small control drawn over it
:align: center
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/desktop-touch-dark.png
:alt: The panel of mpm.app open below its icon in the menu bar, with the outdated packages of four managers, and the touch area of each small control drawn over it
:align: center
```
`````
``````
```````
````````

Until the first check ends, the panel has no package to list:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-first-check-light.png
:alt: The panel during the first check, with a spinner in the place of the list and another one in the place of the refresh button
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-first-check-dark.png
:alt: The panel during the first check, with a spinner in the place of the list and another one in the place of the refresh button
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-first-check-touch-light.png
:alt: The panel during the first check, with a spinner in the place of the list and another one in the place of the refresh button, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-first-check-touch-dark.png
:alt: The panel during the first check, with a spinner in the place of the list and another one in the place of the refresh button, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

When every package is up to date, the panel says so, with the number of managers that mpm checked:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-up-to-date-light.png
:alt: The panel when every package is up to date: a green check mark, then the number of managers that mpm checked
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-up-to-date-dark.png
:alt: The panel when every package is up to date: a green check mark, then the number of managers that mpm checked
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-up-to-date-touch-light.png
:alt: The panel when every package is up to date: a green check mark, then the number of managers that mpm checked, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-up-to-date-touch-dark.png
:alt: The panel when every package is up to date: a green check mark, then the number of managers that mpm checked, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

## Search the packages

Type in the search field at the top of the panel to see only some of the outdated packages. A package shows when each word matches its name, its ID, or the ID or the name of its manager. Case and accents do not count. Here, *node* finds a package of `brew` by its name, and the packages of `npm` by the name of the manager, *Node npm*:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-search-light.png
:alt: The panel during a search for node: one package of brew, then the two packages of npm with their Upgrade all row
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-search-dark.png
:alt: The panel during a search for node: one package of brew, then the two packages of npm with their Upgrade all row
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-search-touch-light.png
:alt: The panel during a search for node: one package of brew, then the two packages of npm with their Upgrade all row, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-search-touch-dark.png
:alt: The panel during a search for node: one package of brew, then the two packages of npm with their Upgrade all row, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

The search also shows the packages of a folded section, and hides the errors of the managers. A manager keeps its *Upgrade all* row only when the search hides none of its packages: the row upgrades them all. *Upgrade everything* still upgrades every outdated package, also the ones that the search hides. Delete the words to see the whole list again.

The search field is off before the first check, and when every package is up to date.

## Upgrade a package in the panel

Click the row of a package to upgrade it. A console opens at the bottom of the panel. It shows the command that runs, with a button that copies it, and a spinner until mpm exits:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-running-light.png
:alt: The panel during the upgrade of typescript, with a spinner on its row and in the console
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-running-dark.png
:alt: The panel during the upgrade of typescript, with a spinner on its row and in the console
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-running-touch-light.png
:alt: The panel during the upgrade of typescript, with a spinner on its row and in the console, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-running-touch-dark.png
:alt: The panel during the upgrade of typescript, with a spinner on its row and in the console, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

A click on the spinner of the row stops the console:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-stopped-light.png
:alt: The panel after a click on the spinner: typescript is still in the list, and the console says that the upgrade stopped
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-stopped-dark.png
:alt: The panel after a click on the spinner: typescript is still in the list, and the console says that the upgrade stopped
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-stopped-touch-light.png
:alt: The panel after a click on the spinner: typescript is still in the list, and the console says that the upgrade stopped, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-stopped-touch-dark.png
:alt: The panel after a click on the spinner: typescript is still in the list, and the console says that the upgrade stopped, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

mpm still completes the upgrade in the background, and the next upgrade waits for its end.

Without a stop, the console lists what the upgrade changed once mpm exits. The panel then checks again for outdated packages, and the upgraded package leaves the list:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-done-light.png
:alt: The console of the panel after the upgrade, which reports typescript as upgraded from 5.9.2 to 5.9.3
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-done-dark.png
:alt: The console of the panel after the upgrade, which reports typescript as upgraded from 5.9.2 to 5.9.3
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-done-touch-light.png
:alt: The console of the panel after the upgrade, which reports typescript as upgraded from 5.9.2 to 5.9.3, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-done-touch-dark.png
:alt: The console of the panel after the upgrade, which reports typescript as upgraded from 5.9.2 to 5.9.3, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

*Log* opens the output of mpm, with a button that copies the whole run for a bug report. The *Upgrade all* row of each manager, like *Upgrade all npm packages*, and the *Upgrade everything* button at the bottom of the panel run the same way. The report then gives the [outcome](https://mpm.run/cli/augmentations/#a-report-of-what-each-command-changed) of each package, and the errors of the managers under the packages:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-outcomes-light.png
:alt: The console of the panel after an upgrade of everything, which reports seven packages, each with another outcome, then the errors of two managers
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-outcomes-dark.png
:alt: The console of the panel after an upgrade of everything, which reports seven packages, each with another outcome, then the errors of two managers
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-outcomes-touch-light.png
:alt: The console of the panel after an upgrade of everything, which reports seven packages, each with another outcome, then the errors of two managers, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-outcomes-touch-dark.png
:alt: The console of the panel after an upgrade of everything, which reports seven packages, each with another outcome, then the errors of two managers, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

When an upgrade fails, the report shows the package as still outdated, then the error of its manager and the exit code of mpm. Here, another run of `brew` upgrades the same package:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-failed-light.png
:alt: The console of the panel after the upgrade of node failed, which reports the package as still outdated, then the error of brew and the exit code of mpm
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-failed-dark.png
:alt: The console of the panel after the upgrade of node failed, which reports the package as still outdated, then the error of brew and the exit code of mpm
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-failed-touch-light.png
:alt: The console of the panel after the upgrade of node failed, which reports the package as still outdated, then the error of brew and the exit code of mpm, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-failed-touch-dark.png
:alt: The console of the panel after the upgrade of node failed, which reports the package as still outdated, then the error of brew and the exit code of mpm, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

The list dates from the last check, so it can show a package that you upgraded in a terminal since. A click on its row then changes nothing, and the package leaves the list:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-unchanged-light.png
:alt: The console of the panel after the upgrade of typescript, which reports that nothing changed
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-unchanged-dark.png
:alt: The console of the panel after the upgrade of typescript, which reports that nothing changed
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-upgrade-unchanged-touch-light.png
:alt: The console of the panel after the upgrade of typescript, which reports that nothing changed, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-upgrade-unchanged-touch-dark.png
:alt: The console of the panel after the upgrade of typescript, which reports that nothing changed, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

## Upgrade a package in a terminal

Hold Option while you click a row, or choose *Upgrade in a Terminal* in its shortcut menu, and a terminal window runs the upgrade instead, with the colors and the progress lines of mpm:

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/terminal-upgrade-light.png
:alt: A Terminal.app window that runs the upgrade of typescript, then waits for a key
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/terminal-upgrade-dark.png
:alt: A Terminal.app window that runs the upgrade of typescript, then waits for a key
:align: center
:scale: 50
```
`````
``````

When mpm exits, the window shows its exit code and a link to report a bug, then closes at the next key press. The panel shows the upgrade as running until mpm exits, then checks again. To make a terminal the default, set *Run an upgrade* to *In a terminal* in the [Settings](settings.md#upgrades).

When no terminal opens, the panel shows the command of the upgrade and the reason of the failure, until the next upgrade or check. The button at the end of the command copies it, to run it in a terminal:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-terminal-failed-light.png
:alt: The panel after an upgrade that opened no terminal: the package managers, then the command of the upgrade with a copy button, and the reason of the failure
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-terminal-failed-dark.png
:alt: The panel after an upgrade that opened no terminal: the package managers, then the command of the upgrade with a copy button, and the reason of the failure
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-terminal-failed-touch-light.png
:alt: The panel after an upgrade that opened no terminal: the package managers, then the command of the upgrade with a copy button, and the reason of the failure, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-terminal-failed-touch-dark.png
:alt: The panel after an upgrade that opened no terminal: the package managers, then the command of the upgrade with a copy button, and the reason of the failure, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

## Update mpm.app

When a new version of mpm.app is out, the panel shows it at the top, until you install or skip it:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-update-light.png
:alt: The panel with a tinted row above the managers, which offers a new version of mpm.app
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-update-dark.png
:alt: The panel with a tinted row above the managers, which offers a new version of mpm.app
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-update-touch-light.png
:alt: The panel with a tinted row above the managers, which offers a new version of mpm.app, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-update-touch-dark.png
:alt: The panel with a tinted row above the managers, which offers a new version of mpm.app, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

A click on its row opens the update alert. The alert shows the release notes, and *Install Update* installs the new version. To install new versions with no click, turn on *Download and install updates automatically* in the [Settings](settings.md#updates).

## Read the error of a failed check

When mpm fails during a check, the panel keeps the packages of the check before it, and shows the command, the exit code and the output of mpm under them. Here, the [configuration file](https://mpm.run/cli/configuration/) of mpm holds a word where mpm needs a number:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-check-failed-light.png
:alt: The panel after a failed check: the package managers of the check before it, then the command, the exit code and the output of mpm, with two copy buttons
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-check-failed-dark.png
:alt: The panel after a failed check: the package managers of the check before it, then the command, the exit code and the output of mpm, with two copy buttons
:align: center
:scale: 50
```
`````
``````
```````

```````{tab-item} Touchscreen
:sync: touchscreen

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-check-failed-touch-light.png
:alt: The panel after a failed check: the package managers of the check before it, then the command, the exit code and the output of mpm, with two copy buttons, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-check-failed-touch-dark.png
:alt: The panel after a failed check: the package managers of the check before it, then the command, the exit code and the output of mpm, with two copy buttons, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

The button at the end of the command copies it, to run it in a terminal. The button of the output copies the command, the output and the exit code in one text, for a bug report.

## Use a touchscreen

On a Mac with a touchscreen, a tap acts like a click. Each small control of the panel and of the Settings takes the taps in an area of at least 36 by 36 points around it, larger than its symbol. The pictures of the *Touchscreen* tabs draw these areas.

When a finger opens the panel, each row of the panel is 36 points tall, until the panel closes. A click on the icon in the menu bar opens the panel with its rows at their usual height. A tap less than a second after a click opens the panel with the rows of a click.

````{todo}
Replace the rule that tells a tap of a finger from a click on the icon when macOS names the source of an interaction with a status item, or when it sends the touch of a tap on the icon to the app.
Until then, `PanelInput` in `Sources/mpm-app/PanelView.swift` decides by the clicks of the mouse that mpm sees: no click in the second before an opening tells a finger.
Check the two signs again on each new release of macOS.
The system log of `MenuBarAgent` names the source of each interaction with the icon, `source: touch` or `source: click`, which a test compares with the opening of the panel:

```shell-session
$ log show --last 10m --predicate 'process == "MenuBarAgent" AND eventMessage CONTAINS "MenuBar.menu.opened"' --info
```

````

````{todo}
Remove `undoReopen` and `reopenLimit` from `Sources/mpm-app/PanelView.swift` once a tap on the icon of an open panel only closes the panel.
On macOS 27.3.1, macOS then opens the panel again, and mpm closes it a second time and logs the close.
On each new release of macOS, tap the icon of the open panel, then read the log: no line means that macOS no longer opens the panel again.

```shell-session
$ log show --last 10m --predicate 'subsystem == "run.mpm.app" AND eventMessage BEGINSWITH "Closed the panel"'
```

````

A touch and hold on an upgrade opens its shortcut menu, like a right-click. The menu runs the upgrade in the panel or in a terminal, and copies its command. For a package whose row cuts the versions, it also shows the full versions. On the command line of the console, the shortcut menu copies the command.

To draw the touch areas in the app, set this key:

```shell-session
$ defaults write run.mpm.app showsTouchTargets -bool YES
```

To remove them, delete the key:

```shell-session
$ defaults delete run.mpm.app showsTouchTargets
```
