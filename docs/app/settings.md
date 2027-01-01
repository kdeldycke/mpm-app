# {octicon}`sliders` Settings

To open the Settings, click the gear button at the bottom of the panel. The panel closes, and the Settings open on its screen. Once closed, they open again on the *Managers* pane, at their default size and place, scrolled to the top. Over an app in full screen, they stay over that app. The screen does not move to a desktop Space.

The sidebar groups the Settings in five panes. The pictures show the default values, as the current sources of the app draw them: see [the contributing guide](contributing.md#the-app). Three settings differ in them: one manager is on *Accept*, one is on *Block*, and *Launch at login* is off.

## Managers

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/settings-managers-light.png
:alt: The Managers pane of the Settings of mpm.app: the default policy, then a table of the managers, each on Default, Accept or Block
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-managers-dark.png
:alt: The Managers pane of the Settings of mpm.app: the default policy, then a table of the managers, each on Default, Accept or Block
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

```{image} ../assets/settings-managers-touch-light.png
:alt: The Managers pane of the Settings of mpm.app: the default policy, then a table of the managers, each on Default, Accept or Block, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-managers-touch-dark.png
:alt: The Managers pane of the Settings of mpm.app: the default policy, then a table of the managers, each on Default, Accept or Block, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

The list holds each manager that mpm finds on the Mac, with its version and a link to its page in the mpm documentation. Pick one of three rules for each manager:

- *Default*: the manager follows the default policy.
- *Accept*: the app checks and upgrades the packages of the manager, whatever the default policy.
- *Block*: the app leaves the manager out, whatever the default policy.

*Default policy* decides for each manager on *Default*, and for a manager that mpm finds later:

- *Accept all*: the app checks and upgrades its packages.
- *Block all*: the app leaves it out.

The name of a manager that the app leaves out is gray. From macOS 26 on, its rule is gray too, and the rule of a manager that the app uses takes the accent color. So a manager on *Default* shows what the default policy decides for it.

*Select All* puts each manager of the list on *Accept*, *Select None* puts each one on *Block*, and *Revert to Default* puts each one back on *Default*. None of them changes the default policy. When the Settings block every manager, the app has nothing to check, and *Upgrade everything* is off.

A manager on *Accept* or *Block* stays in the list when mpm does not find it. It comes after the other managers, in gray, and shows *not found* in place of its version. Its rule applies again once mpm finds the manager. To take the manager off the list, put it on *Default*: it is gone the next time the Settings open.

The app asks mpm for the list each time the Settings open, and shows the last list until mpm answers. The first time after a launch, the pane shows that the list loads. You can change the default policy during that time.

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/settings-managers-loading-light.png
:alt: The Managers pane of the Settings of mpm.app as it loads: the default policy, then a spinner in the place of the list of managers
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-managers-loading-dark.png
:alt: The Managers pane of the Settings of mpm.app as it loads: the default policy, then a spinner in the place of the list of managers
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

```{image} ../assets/settings-managers-loading-touch-light.png
:alt: The Managers pane of the Settings of mpm.app as it loads: the default policy, then a spinner in the place of the list of managers, with no touch area drawn: the default policy takes the touch area of the system
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-managers-loading-touch-dark.png
:alt: The Managers pane of the Settings of mpm.app as it loads: the default policy, then a spinner in the place of the list of managers, with no touch area drawn: the default policy takes the touch area of the system
:align: center
:scale: 50
```
`````
``````
```````
````````

When mpm fails and the app has no list yet, the pane shows the command, the exit code and the output of mpm in place of the list, as the panel does after a [failed check](tutorial.md#read-the-error-of-a-failed-check). One cause is a wrong value in the [configuration file](https://mpm.run/cli/configuration/) of mpm, like a word where mpm needs a number. Close the Settings and open them again to ask mpm once more.

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/settings-managers-error-light.png
:alt: The Managers pane of the Settings of mpm.app after a failure of mpm: the default policy, then the command, the exit code and the output of mpm in the place of the list of managers
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-managers-error-dark.png
:alt: The Managers pane of the Settings of mpm.app after a failure of mpm: the default policy, then the command, the exit code and the output of mpm in the place of the list of managers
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

```{image} ../assets/settings-managers-error-touch-light.png
:alt: The Managers pane of the Settings of mpm.app after a failure of mpm: the default policy, then the command, the exit code and the output of mpm in the place of the list of managers, and the touch area of both copy buttons drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-managers-error-touch-dark.png
:alt: The Managers pane of the Settings of mpm.app after a failure of mpm: the default policy, then the command, the exit code and the output of mpm in the place of the list of managers, and the touch area of both copy buttons drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

## General

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/settings-general-light.png
:alt: The General pane of the Settings of mpm.app: the period of the checks, the layout of the panel, the menu bar and the launch at login
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-general-dark.png
:alt: The General pane of the Settings of mpm.app: the period of the checks, the layout of the panel, the menu bar and the launch at login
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

```{image} ../assets/settings-general-touch-light.png
:alt: The General pane of the Settings of mpm.app: the period of the checks, the layout of the panel, the menu bar and the launch at login, with no touch area drawn: its controls take the touch area of the system
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-general-touch-dark.png
:alt: The General pane of the Settings of mpm.app: the period of the checks, the layout of the panel, the menu bar and the launch at login, with no touch area drawn: its controls take the touch area of the system
:align: center
:scale: 50
```
`````
``````
```````
````````

### Refresh

*Check every* sets the period between two automatic checks for outdated packages: 13 or 31 minutes, 2, 7 or 23 hours, 3 or 5 days, or a week. Each period is a prime number of minutes, hours or days, so the checks seldom start at the same time as the jobs of other apps that run each hour or each day. A check uses many resources, and a short period can use up the GitHub API quota that Homebrew needs: the shortest period is 13 minutes.

The footer of the panel shows when the last check ran and when the next one runs. When the Mac wakes from sleep, the app checks at once if the last check is older than the period.

### Layout

By default, the panel lists the packages of every manager one under the other, with their versions in columns:

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/panel-ungrouped-light.png
:alt: The panel in its default layout: the packages of four managers one under the other, with their versions in columns
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-ungrouped-dark.png
:alt: The panel in its default layout: the packages of four managers one under the other, with their versions in columns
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

```{image} ../assets/panel-ungrouped-touch-light.png
:alt: The panel in its default layout: the packages of four managers one under the other, with their versions in columns, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/panel-ungrouped-touch-dark.png
:alt: The panel in its default layout: the packages of four managers one under the other, with their versions in columns, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

*Group packages by manager* folds the section of each manager. A click on its header opens or closes it.

*Align versions in a table* puts each package on a monospaced line, with the versions of all the managers in the same columns.

### Menu bar

*Icon during an upgrade* sets what the menu bar shows while an upgrade runs: a spinner, by default, or an hourglass.

*Show the states that need attention in color* draws the box of the menu bar in the accent color when packages are outdated, and its triangle in yellow after an error. It is off by default. The other states always keep the color of the menu bar. With *Group packages by manager* on, the panel draws the same yellow triangle on the header of a manager that fails.

```{todo}
For much later: let the menu bar show the outdated packages as a ticker, in place of the number beside the box.
Each package scrolls by with its manager and its two versions, like `brew git 2.51.2 → 2.52.0`, in the colors that the panel gives to versions.
Add it as a choice of this section of the Settings, off by default.
`Sources/mpm-app/MenuBarLabel.swift` says what the menu bar allows: it draws still images only, and it keeps the colors of an image that is no template. The ticker then draws each step as an image, like the spinner.
Give the ticker a fixed width, as a wide item leaves less room for the icons of other apps.
Measure its energy use, as it moves all day, where the spinner stops with the upgrade.
```

### System

*Launch at login* starts the app when you log in. It is on by default: the app turns it on at its first launch from the Applications folder. It follows a change in the *Login Items* of System Settings.

## Upgrades

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/settings-upgrades-light.png
:alt: The Upgrades pane of the Settings of mpm.app: where an upgrade runs, the cooldown policy and the configuration of mpm
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-upgrades-dark.png
:alt: The Upgrades pane of the Settings of mpm.app: where an upgrade runs, the cooldown policy and the configuration of mpm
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

```{image} ../assets/settings-upgrades-touch-light.png
:alt: The Upgrades pane of the Settings of mpm.app: where an upgrade runs, the cooldown policy and the configuration of mpm, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-upgrades-touch-dark.png
:alt: The Upgrades pane of the Settings of mpm.app: where an upgrade runs, the cooldown policy and the configuration of mpm, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

*Run an upgrade* sets where an upgrade runs:

- *In the panel*: a console in the panel shows the output of mpm, then what the upgrade changed.
- *In a terminal*: a new terminal window runs mpm. macOS opens it in the app that opens `.command` files: Terminal.app, unless you chose another app. The panel shows the upgrade as running until mpm exits, then checks again.

To run one upgrade the other way, hold Option while you click it, or pick the place in its shortcut menu: see [the tutorial](tutorial.md#use-a-touchscreen).

An upgrade that replaces an app, like the upgrade of a Homebrew cask, needs the *App Management* permission of macOS. In the panel, mpm.app needs it. In a terminal, the terminal app needs it. Without it, macOS stops the upgrade and shows a notification, like *"mpm" was prevented from modifying apps on your Mac*. A click on that notification opens *System Settings* > *Privacy & Security* > *App Management*: turn on the app that the notification names, then run the upgrade again.

*Cooldown policy* tells mpm what to do with a manager that cannot hold back the releases younger than the [cooldown](https://mpm.run/cli/cooldown/) period:

- *Best effort* upgrades such a manager anyway.
- *Enforce* skips it.
- *Off* ignores the cooldown for every manager.
- *From the mpm configuration* lets the `policy` key of `[mpm.cooldown]` decide.

*mpm configuration* shows the [configuration file](https://mpm.run/cli/configuration/) that mpm loads, with a button to open it and a button to show it in the Finder. Without a file, it shows the folder where mpm looks for one. The file applies to each mpm call of the app.

## Notifications

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/settings-notifications-light.png
:alt: The Notifications pane of the Settings of mpm.app: a switch for new outdated packages, failed checks, finished upgrades and updates of mpm.app
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-notifications-dark.png
:alt: The Notifications pane of the Settings of mpm.app: a switch for new outdated packages, failed checks, finished upgrades and updates of mpm.app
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

```{image} ../assets/settings-notifications-touch-light.png
:alt: The Notifications pane of the Settings of mpm.app: a switch for new outdated packages, failed checks, finished upgrades and updates of mpm.app, with no touch area drawn: its controls take the touch area of the system
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-notifications-touch-dark.png
:alt: The Notifications pane of the Settings of mpm.app: a switch for new outdated packages, failed checks, finished upgrades and updates of mpm.app, with no touch area drawn: its controls take the touch area of the system
:align: center
:scale: 50
```
`````
``````
```````
````````

Each switch turns on the notifications of one event. They are all off by default. macOS asks for your permission when you turn on the first switch. If macOS shows no notification of the app, the pane says so, with a button that opens System Settings.

*New outdated packages* names the packages that a check finds and that the check before it did not list. A package that stays outdated is not new, even when a newer version comes out. A manager that failed or was off in the check before reports no new package.

*Failed checks* reports a check that fails with an error that the check before it did not report. It also reports a manager that starts to fail.

*Finished upgrades* gives the outcome of an upgrade that runs in the panel: the versions of the one package that it changed, the count of each outcome, or the first error when no package changed. An upgrade that runs in a terminal shows its outcome there.

*Updates of mpm.app* announces a new version that the panel offers when no alert opens for it, once for each version. A click on the notification opens the alert. Only a bundle that reads the update feed, like a release, shows this switch.

A new notification of an event takes the place of the one before it in Notification Center.

## About

A click on the icon of the app, at the top left of the panel, opens the Settings on this pane.

````````{tab-set}
```````{tab-item} Default
:sync: default

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} ../assets/settings-about-light.png
:alt: The About pane of the Settings of mpm.app: its icon, version and links, the updates of the app, then the version and the path of its mpm
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-about-dark.png
:alt: The About pane of the Settings of mpm.app: its icon, version and links, the updates of the app, then the version and the path of its mpm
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

```{image} ../assets/settings-about-touch-light.png
:alt: The About pane of the Settings of mpm.app: its icon, version and links, the updates of the app, then the version and the path of its mpm, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} ../assets/settings-about-touch-dark.png
:alt: The About pane of the Settings of mpm.app: its icon, version and links, the updates of the app, then the version and the path of its mpm, and the touch area of each small control drawn over it
:align: center
:scale: 50
```
`````
``````
```````
````````

The icon of mpm.app heads the pane, with the version of the app and links to its changelog and its release. Below them, links open the website of mpm, the documentation of the app, its source code and its license. The copyright notice of the app closes the pane.

### Updates

Only a bundle that reads the update feed, like a release, shows these settings.

*Check for updates automatically* lets the app look for a new version on its own, once a day. *Check for Updates…* looks now.

When a check finds a new version, the app opens an alert if the alert can open in front of your windows. Until you install or skip the new version, the panel also shows it at the top, like an outdated package: a click on its row opens the alert. The row stays after *Remind Me Later*, and after a relaunch too. The app waits for a running upgrade to end before it restarts for an update.

*Download and install updates automatically* downloads a new version in the background, and installs it when the app quits. It is off by default, and applies only while the app checks for updates automatically. If the app runs for a week without quitting, it shows the new version that waits, like a check that finds it.

### Diagnostics

The last section shows the mpm CLI that the app runs: *mpm CLI version* gives its version, with links to its changelog and its release, and *mpm CLI binary* gives its path. Put the versions of mpm.app and of mpm in a bug report.

## Defaults keys

The app keeps the settings in the `run.mpm.app` defaults domain. A key appears there once you change its setting:

```shell-session
$ defaults read run.mpm.app
```

| Setting                                        | Key                       | Values                                             | Default       |
| :--------------------------------------------- | :------------------------ | :------------------------------------------------- | :------------ |
| *Default policy*                               | `managerPolicy`           | `acceptAll` or `blockAll`                          | `acceptAll`   |
| The managers on *Accept*                       | `managersAccepted`        | The IDs of the managers, with commas               | Empty         |
| The managers on *Block*                        | `managersBlocked`         | The IDs of the managers, with commas               | Empty         |
| *Check every*                                  | `refreshIntervalHours`    | A number of hours, 13 minutes or more              | `7`           |
| *Group packages by manager*                    | `groupByManager`          | Boolean                                            | `false`       |
| *Align versions in a table*                    | `tableRendering`          | Boolean                                            | `true`        |
| *Icon during an upgrade*                       | `upgradeIndicator`        | `spinner` or `hourglass`                           | `spinner`     |
| *Show the states that need attention in color* | `menuBarColor`            | Boolean                                            | `false`       |
| *New outdated packages*                        | `notifyNewOutdated`       | Boolean                                            | `false`       |
| *Failed checks*                                | `notifyFailedCheck`       | Boolean                                            | `false`       |
| *Finished upgrades*                            | `notifyFinishedUpgrade`   | Boolean                                            | `false`       |
| *Updates of mpm.app*                           | `notifyAppUpdate`         | Boolean                                            | `false`       |
| *Run an upgrade*                               | `upgradeInTerminal`       | `false` in the panel, `true` in a terminal         | `false`       |
| *Cooldown policy*                              | `cooldownPolicy`          | `best-effort`, `enforce`, `off` or `configuration` | `best-effort` |
| *Check for updates automatically*              | `SUEnableAutomaticChecks` | Boolean                                            | `true`        |
| *Download and install updates automatically*   | `SUAutomaticallyUpdate`   | Boolean                                            | `false`       |
