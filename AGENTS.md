# Agent instructions

The commands to build the app, to run its tests and to render its pictures are on the [contributing page](docs/contributing.md).

## Interface

- **An up arrow means one thing: a click that upgrades.** In the panel, the menu bar and the Settings, an up arrow, like `arrow.up.circle` or `arrow.up.square.fill`, marks a control that upgrades a package, a manager, everything, or the app itself. It never shows a state, a count, an outcome or a capability. A running upgrade shows a spinner, or in the menu bar the hourglass that the Settings can pick instead, and a finished one a check mark.
- **A big action spells itself out.** A control that acts on many packages at once, like *Upgrade everything*, shows its full label beside its icon. An icon alone fits a small or frequent action, like the upgrade of one package or the gear of the Settings, with its name in the tooltip.
- **A symbol carries one meaning across the app.** Before you give a control or a state a symbol, check that no other part of the app gives that symbol another meaning, and that no other symbol already carries the meaning.
