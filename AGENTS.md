# Agent instructions

The commands to build the app, to run its tests and to render its pictures are on the [contributing page](docs/contributing.md).

## Interface

- **An up arrow means one thing: a click that installs a new version.** In the panel, the menu bar and the Settings, an up arrow, like `arrow.up.circle` or `arrow.up.square.fill`, marks a control that upgrades a package, a manager or everything, or that updates the app. It never shows a state, a count, an outcome or a capability. A running upgrade shows a spinner, or in the menu bar the hourglass that the Settings can pick instead, and a finished one a check mark.
- **A big action spells itself out.** A control that acts on many packages at once, like *Upgrade everything*, shows its full label beside its icon. An icon alone fits a small or frequent action, like the upgrade of one package or the gear of the Settings, with its name in the tooltip.
- **A symbol or a color carries one meaning across the app.** Before you give a control or a state a symbol or a color, check that no other part of the app gives it another meaning, and that no other symbol or color already carries the meaning. Orange, for one, marks a package that went down or that the cooldown holds, so an outdated package takes the accent color.
- **Each word names one feature.** *Upgrade* is what mpm does to a package, and *update* is a new version of mpm.app. Never name one feature with the word of the other, and give no two features near names.
- **The user picks how the menu bar shows a state.** The *Menu bar* section of the Settings holds one setting for motion, like the spinner or the hourglass of an upgrade, and one for color. A new state of the menu bar follows both.
- **The panel holds the packages and what acts on them.** Information about the app itself, like its versions and its links, goes in the *About* pane of the Settings. Show no information twice in the panel.
- **A new row reads like the rows around it.** The update row of the app takes the font, the insets and the icon column of a package row. The report of an upgrade takes the same font and icon column, inside the padding of the console.
- **The Settings follow System Settings.** A sidebar of panes, grouped forms, the description of an option under its label, and the version, links and copyright of the app under its icon in *About*.
- **Each color reads in light and in dark.** Check both pictures of a change. Where a color can vanish on one background, like the bright white of a terminal palette on a white window, use the text color of that background.
- **A small control takes taps in an area of at least 36 by 36 points.** Give each button and link smaller than that `.touchTarget(perform:)`, and keep the size of the control: the guidelines for a touchscreen ask for bigger tap targets, not bigger controls. Keep `TouchTarget.spacing` between two small controls. A row of the package list keeps its height, since a taller area would cover the next row, and a toggle or a picker takes the touch area of the system. What only a tooltip or the Option key gives also has a route by touch: the shortcut menu of the control.
