# {octicon}`gear` Settings

To open the Settings, click the gear button at the bottom of the panel. They open on the screen of the panel. Once closed, they open again at their default size and place, scrolled to the top.

``````{tab-set}
`````{tab-item} Light
:sync: light

```{image} assets/settings-light.png
:alt: The Settings of mpm.app, with each setting at its default value
:align: center
:scale: 50
```
`````

`````{tab-item} Dark
:sync: dark

```{image} assets/settings-dark.png
:alt: The Settings of mpm.app, with each setting at its default value
:align: center
:scale: 50
```
`````
``````

The pictures show the default values, as the current sources of the app draw them: see [the contributing guide](contributing.md#the-app).

## Managers

The list holds each manager that mpm detects on the Mac, with its version and a link to its page in the mpm documentation. The app checks and upgrades only the managers whose switch is on.

*Default policy* decides for a manager that mpm detects later:

- *Accept all*: mpm checks each manager except those turned off.
- *Block all*: mpm checks only the managers turned on.

A change of the default policy leaves each switch as it is. *Select All* and *Select None* turn every switch on or off, and set the default policy to match.

## Refresh

*Check every 7 hours* sets the period between two automatic checks for outdated packages, from 1 to 48 hours. A check uses many resources, and a short period can use up the GitHub API quota that Homebrew needs.

The footer of the panel shows when the last check ran and when the next one runs. When the Mac wakes from sleep, the app checks at once if the last check is older than the period.

## Layout

*Group packages by manager* puts the packages of each manager in a section that you can fold.

*Align versions in a table* puts each package on a monospaced line, with the versions of all the managers in the same columns.

## Menu bar

*Icon during an upgrade* sets what the menu bar shows while an upgrade runs: a spinner, by default, or an hourglass.

*Show the states that need attention in color* draws the box of the menu bar in the accent color when packages are outdated, and its triangle in yellow after an error, like the triangle of a manager that fails in the panel. It is off by default. The other states always keep the color of the menu bar.

## Upgrades

*Run an upgrade* sets where an upgrade runs:

- *In the panel*: a console in the panel shows the output of mpm, then what the upgrade changed.
- *In Terminal*: a new Terminal window runs mpm. The panel shows the upgrade as running until mpm exits, then checks again.

To run one upgrade the other way, hold Option while you click it.

*Cooldown policy* tells mpm what to do with a manager that cannot hold back the releases younger than the [cooldown](https://mpm.run/cooldown/) period:

- *Best effort* upgrades such a manager anyway.
- *Enforce* skips it.
- *Off* ignores the cooldown for every manager.
- *From the mpm configuration* lets the `policy` key of `[mpm.cooldown]` decide.

*mpm configuration* shows the [configuration file](https://mpm.run/configuration/) that mpm loads, with a button to open it and a button to show it in the Finder. Without a file, it shows the folder where mpm looks for one. The file applies to each mpm call of the app.

## System

*Launch at login* starts the app when you log in. It is on by default: the app turns it on at its first launch from the Applications folder.

## Updates

Only a bundle that reads the update feed, like a release, shows this section.

*Check for updates automatically* lets the app look for a new version on its own, once a day. *Check for Updates…* looks now.

When a check finds a new version, the app opens an alert if the alert can open in front of your windows. Until you install or skip the new version, the panel also shows it at the top, like an outdated package: a click on its row opens the alert. The row stays after *Remind Me Later*, and after a relaunch too. The app waits for a running upgrade to end before it restarts for an update.

*Download and install updates automatically* downloads a new version in the background, and installs it when the app quits. It is off by default, and applies only while the app checks for updates automatically. If the app runs for a week without quitting, it shows the new version that waits, like a check that finds it.

## Diagnostics

This section shows the versions of mpm.app and of its mpm, each with links to its changelog and its release. It also shows the path of the mpm that the app runs. Put both versions in a bug report.

## Defaults keys

The app keeps the settings in the `run.mpm.app` defaults domain. A key appears there once you change its setting:

```shell-session
$ defaults read run.mpm.app
```

| Setting                                        | Key                       | Values                                                                            | Default       |
| :--------------------------------------------- | :------------------------ | :-------------------------------------------------------------------------------- | :------------ |
| *Default policy*                               | `managerPolicy`           | `acceptAll` or `blockAll`                                                         | `acceptAll`   |
| The switch of each manager                     | `managerExceptions`       | The IDs of the managers whose switch differs from the default policy, with commas | Empty         |
| *Check every 7 hours*                          | `refreshIntervalHours`    | 1 to 48                                                                           | `7`           |
| *Group packages by manager*                    | `groupByManager`          | Boolean                                                                           | `false`       |
| *Align versions in a table*                    | `tableRendering`          | Boolean                                                                           | `true`        |
| *Icon during an upgrade*                       | `upgradeIndicator`        | `spinner` or `hourglass`                                                          | `spinner`     |
| *Show the states that need attention in color* | `menuBarColor`            | Boolean                                                                           | `false`       |
| *Run an upgrade*                               | `upgradeInTerminal`       | `false` in the panel, `true` in Terminal                                          | `false`       |
| *Cooldown policy*                              | `cooldownPolicy`          | `best-effort`, `enforce`, `off` or `configuration`                                | `best-effort` |
| *Check for updates automatically*              | `SUEnableAutomaticChecks` | Boolean                                                                           | `true`        |
| *Download and install updates automatically*   | `SUAutomaticallyUpdate`   | Boolean                                                                           | `false`       |
