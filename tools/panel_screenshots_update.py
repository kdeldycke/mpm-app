#!/usr/bin/env python3
"""Render the Settings and the panel of mpm.app into the pictures of the docs.

Writes `docs/assets/settings-{pane}-{light,dark}.png`, which the settings page of
the documentation shows: one pair per pane of the Settings, one of the *Managers*
pane as it loads, and one of its error. Also writes the pictures of the panel, one
pair per state, which the tutorial and the settings page show (see
`POINTER_RENDERS`). Each picture has a touchscreen twin,
`{name}-touch-{light,dark}.png`, that draws the touch area of each small control
over it. Last, writes `docs/assets/panel-{light,dark}.png`, the panel in the banner
at the top of the docs, which has no twin.

Opening a window of the app takes a real click or an accessibility press on the
status item, since SwiftUI ignores a synthetic click:
`tools/desktop_screenshots_update.py` presses it for the pictures of the
desktop. This script draws the view instead: it compiles
`tools/panel_snapshot.swift` with the sources of the app into one module, and
runs it once per picture. Each run hosts the real `SettingsView` of a real
`AppStore` in an offscreen window, under a scratch home folder so the cache and
the preferences of an installed app stay untouched, against a stand-in `mpm`.
That stand-in serves `bar-plugin/docs/outdated-sample.json`, the packages of the
SwiftBar captures, and the managers of that machine, from
`tools/managers-sample.json`, which the Settings list.

For an upgrade, the store of the app calls the stand-in, which answers with a
report, then lists the packages that the report leaves outdated: see
`upgrade_answers`. To look at a change of the panel without a privacy prompt,
set `ASSETS` to a scratch folder, then call `main`. For the plain panel alone,
set `RENDERS` to `(BANNER_RENDER,)`.

Off screen, the sidebar of the Settings comes out blank on macOS 26: AppKit
draws no glass there. With `--on-screen`, which the workflow passes, each
window of the Settings goes on a 2x display, and `screencapture` photographs it.
That takes the Screen Recording grant, which a runner holds and a terminal of a
Mac does not: a local run would open a privacy prompt. A photograph replaces the
committed picture only when it differs from it by more than the noise of a
capture.

Locally, run it with the `SDKROOT` that the Swift build of this machine needs.

Usage: ``tools/panel_screenshots_update.py [--on-screen]``
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from contextlib import ExitStack
from pathlib import Path

import desktop_screenshots_update as desktop

TYPE_CHECKING = False
if TYPE_CHECKING:
    from collections.abc import Container

ROOT = Path(__file__).resolve().parent.parent

APP_ICON = ROOT / "docs" / "assets" / "app-icon-1024.png"
"""Icon that `tools/package.sh` packs into the bundle, and that the panel and the
Settings show.

The renderer runs outside a bundle, so it sets this icon on the app itself.
"""

ASSETS = ROOT / "docs" / "assets"
"""Folder of the pictures, beside the captures of the bar plugin."""

FIXTURE = ROOT / "bar-plugin" / "docs" / "outdated-sample.json"
"""Outdated packages the stand-in `mpm` reports, the ones of the SwiftBar captures."""

MANAGERS_FIXTURE = ROOT / "tools" / "managers-sample.json"
"""Managers the stand-in `mpm` detects: those of the outdated packages."""

GROUPED = ("-groupByManager", "YES", "-tableRendering", "YES")
"""Layout of the panel in every picture but the one of the default layout: a group
per manager, in columns.

The app reads these arguments like any user default.
"""

PREFERENCES = (*GROUPED, "-expandedManagers", "brew,mas")
"""Layout of the panel of the banner: two groups unfolded.

The photographs of `tools/desktop_screenshots_update.py` show the panel in this
layout.
"""

SETTINGS_PANES = ("managers", "general", "upgrades", "notifications", "about")
"""The panes of the sidebar of the Settings, in its order: one picture each, with
the default values but for `MANAGER_RULES`. `SettingsPane` of the app lists the
same."""

MANAGER_RULES = ("-managersAccepted", "brew", "-managersBlocked", "npm")
"""The managers that the *Managers* pane shows on *Accept* and on *Block*, beside
the others on *Default*: the picture holds each state."""

FOLDED = (*GROUPED, "-expandedManagers", "")
"""Layout of the panel around the update row, a failed check or a search: every
group folded, so that the row, the error or what the search finds stands out."""

UPGRADING = (*GROUPED, "-expandedManagers", "npm")
"""Layout of the panel during and after the upgrade: the group of the upgraded
package unfolded, so the list shows it before the upgrade and lacks it after."""

UPGRADE_FAILED = (*GROUPED, "-expandedManagers", "brew")
"""Layout of the panel after the upgrade of `FAILED_REPORT`: the group of the package
unfolded, so the list still shows it."""

UPGRADED_EVERYTHING = (*GROUPED, "-expandedManagers", "brew")
"""Layout of the panel after the upgrade of `OUTCOMES_REPORT`: the group with the
most packages unfolded, so the list shows what the upgrade left outdated."""

POINTER_RENDERS = (
    *(
        (f"settings-{pane}", MANAGER_RULES if pane == "managers" else ())
        for pane in SETTINGS_PANES
    ),
    ("settings-managers-loading", ()),
    ("settings-managers-error", ()),
    ("panel-ungrouped", ()),
    ("panel-first-check", GROUPED),
    ("panel-up-to-date", GROUPED),
    ("panel-search", FOLDED),
    ("panel-update", FOLDED),
    ("panel-check-failed", FOLDED),
    ("panel-terminal-failed", UPGRADING),
    ("panel-upgrade-running", UPGRADING),
    ("panel-upgrade-stopped", UPGRADING),
    ("panel-upgrade-done", UPGRADING),
    ("panel-upgrade-failed", UPGRADE_FAILED),
    ("panel-upgrade-outcomes", UPGRADED_EVERYTHING),
    ("panel-upgrade-unchanged", UPGRADING),
)
"""The view that each picture draws, which also names the picture, and the user
defaults that the app runs with, if any.

`tools/panel_snapshot.swift` lists the views.
"""

TOUCH_TARGETS = (f"-{desktop.TOUCH_TARGETS}", "YES")
"""User default that draws the touch area of each small control over it, which
the touchscreen twin of a picture shows: the key that the desktop capture
writes."""

BANNER_RENDER = ("panel", "panel", PREFERENCES)
"""The panel that `docs/assets/app-banner.css` shows at the top of the docs of the
app and of the mpm CLI."""

RENDERS = (
    *((view, view, preferences) for view, preferences in POINTER_RENDERS),
    *(
        (view, f"{view}-touch", (*preferences, *TOUCH_TARGETS))
        for view, preferences in POINTER_RENDERS
    ),
    BANNER_RENDER,
)
"""The view, the name and the user defaults of each picture: those of
`POINTER_RENDERS`, then their touchscreen twins, then the one of the banner."""

CONFIGURATION_ERROR = """\
Usage: mpm [OPTIONS] COMMAND [ARGS]...
Try 'mpm --help' for help.

Error: Invalid value for '-t' / '--timeout': 'soon' is not a valid integer range.
"""
"""What the stand-in `mpm` prints when it fails to list the managers or the outdated
packages: the error of mpm `8.4.0` when the `[mpm]` table of its configuration
file holds `timeout = "soon"`."""

UPGRADE_REPORT = ROOT / "tools" / "upgrade-sample.json"
"""What the stand-in `mpm` answers to the upgrade of the panel: the report of a
real `mpm --npm upgrade typescript` from mpm `8.4.0`, with the version that
`FIXTURE` offers in place of the newest one."""

OUTCOMES_REPORT = ROOT / "tools" / "upgrade-outcomes-sample.json"
"""What the stand-in `mpm` answers to the upgrade of everything: a made-up report,
with one package for each outcome of mpm `8.4.0` and one error of each manager.

An unanswered password leaves all the packages of a manager in the same outcome,
so it takes a manager of its own.
"""

FAILED_REPORT = ROOT / "tools" / "upgrade-failed-sample.json"
"""What the stand-in `mpm` answers to the upgrade that fails: the report of mpm `8.4.0`
when another process of Homebrew `7.0.25` upgrades the same package.

It names no package of `npm`: after an upgrade that fails there, mpm `8.4.0` reports
each package of `npm` as removed.
"""

LEFT_OUTDATED = frozenset({"cooldown", "no password", "still outdated"})
"""The outcomes of mpm that leave a package outdated."""

UPGRADED = ("npm", "typescript")
"""The manager and the package that a picture upgrades, unless `UPGRADE_TARGETS`
names its view."""

FAILED = ("brew", "node")
"""The manager and the package of the upgrade that fails, in `FAILED_REPORT`."""

UPGRADE_TARGETS = {
    "panel-upgrade-failed": "/".join(FAILED),
    "panel-upgrade-outcomes": "everything",
}
"""What the view of each other upgrade than the one of `UPGRADED` upgrades, in the
words of `upgradedTarget` in `tools/panel_snapshot.swift`."""

UPGRADE_TRANSCRIPT = (
    "\x1b[32m✓\x1b[0m \x1b[97m\x1b[1mnpm.upgrade\x1b[0m: typescript"
    "\x1b[2m (1.1s)\x1b[0m\n"
    "\x1b[32m✓\x1b[0m Upgraded 1/1 packages\n"
    "╭────────────┬──────┬─────────┬───────┬───────┬─────────────╮\n"
    "│ Package ID │ Name │ Manager │ From  │ To    │ Status      │\n"
    "├────────────┼──────┼─────────┼───────┼───────┼─────────────┤\n"
    "│ typescript │      │ npm     │ \x1b[31m5.9.2\x1b[0m │ "
    "\x1b[32m5.9.3\x1b[0m │ 🆙 upgraded │\n"
    "╰────────────┴──────┴─────────┴───────┴───────┴─────────────╯\n"
)
"""What the stand-in `mpm` prints for the upgrade of Terminal: what the same
upgrade as `UPGRADE_REPORT` printed in a terminal, progress lines then table,
in the `dark` palette of click-extra."""

UPGRADE_TRANSCRIPTS = {
    "dark": UPGRADE_TRANSCRIPT,
    "light": UPGRADE_TRANSCRIPT.replace("\x1b[97m", "\x1b[30m"),
}
"""The transcript in each palette that mpm `8.4.0` picks from `CLITHEME`.

The `light` palette draws the name of the operation in black, where the `dark`
one draws it in bright white.
"""

UPGRADE_TRANSCRIPT_NAME = "mpm-upgrade-transcript-{palette}.txt"
"""The file beside the stand-in that holds the transcript of a palette.

Terminal runs the upgrade without the environment of the app, so the stand-in
finds the transcript from its own path.
"""

STAND_IN = Path("Applications", "mpm.app", "Contents", "Resources", "mpm-arm64.bin")
"""Where the stand-in `mpm` sits in each scratch home.

That is where a copy of the app in `~/Applications` keeps its `mpm`. The Settings
write the path from `~`, so the picture reads the same from run to run.
"""

STAND_IN_MPM = """#!/bin/sh
# Stand-in mpm: answers the calls the app makes, from captured outputs.

# Holds an answer until the gate opens, for the picture of an app that waits:
# a minute at most, so a stand-in that nobody lets go still exits.
wait_for_gate() {
  if [ -n "$FAKE_MPM_GATE" ]; then
    waited=0
    while [ ! -e "$FAKE_MPM_GATE" ] && [ "$waited" -lt 600 ]; do
      sleep 0.1
      waited=$((waited + 1))
    done
  fi
}

last=""
upgrade=""
managers=""
json=""
for arg in "$@"; do
  case "$arg" in
    --version) echo "mpm, version @VERSION@"; exit 0 ;;
    --export-config)
      # The debug log names the configuration file that mpm loads.
      folder="${CFFIXED_USER_HOME:-$HOME}/Library/Application Support/mpm"
      echo "debug: Load configuration matching $folder/{*.toml,*.yaml,*.yml,*.json}" >&2
      echo "debug: Parsing $folder/config.toml with TOML" >&2
      echo "{}"
      exit 0 ;;
    upgrade) upgrade=1 ;;
    managers) managers=1 ;;
    json) json=1 ;;
  esac
  last="$arg"
done
# The upgrade of the panel asks for a JSON report.
if [ -n "$upgrade" ] && [ -n "$json" ]; then
  wait_for_gate
  if [ -n "$FAKE_MPM_UPGRADED" ]; then
    touch "$FAKE_MPM_UPGRADED"
  fi
  cat "$FAKE_MPM_UPGRADE_REPORT"
  exit "${FAKE_MPM_UPGRADE_EXIT:-0}"
fi
# The upgrade of Terminal prints what a terminal shows: Terminal runs it
# without the environment of the app, so the transcript sits beside this file.
# Its palette follows the variables that the script of the app exports, the
# way click-extra reads them.
if [ -n "$upgrade" ]; then
  palette=dark
  case "$CLICK_EXTRA_THEME" in
    light) palette=light ;;
    auto) case "$CLITHEME" in light*) palette=light ;; esac ;;
  esac
  exec cat "$(dirname "$0")/@TRANSCRIPT_NAME@"
fi
if [ -n "$managers" ]; then
  wait_for_gate
  if [ -n "$FAKE_MPM_MANAGERS_ERROR" ]; then
    printf '%s' "$FAKE_MPM_MANAGERS_ERROR" >&2
    exit 2
  fi
  exec cat "$FAKE_MPM_MANAGERS"
fi
case "$last" in
  sync) exit 0 ;;
  outdated)
    if [ -n "$FAKE_MPM_CHECK_WAITS" ]; then
      wait_for_gate
    fi
    # A check fails once the gate is open: the one before it lists the packages.
    if [ -n "$FAKE_MPM_OUTDATED_ERROR" ] && [ -e "$FAKE_MPM_GATE" ]; then
      printf '%s' "$FAKE_MPM_OUTDATED_ERROR" >&2
      exit 2
    fi
    if [ -n "$FAKE_MPM_UPGRADED" ] && [ -e "$FAKE_MPM_UPGRADED" ]; then
      exec cat "$FAKE_MPM_OUTDATED_AFTER"
    fi
    exec cat "$FAKE_MPM_OUTDATED" ;;
esac
echo "stand-in mpm: unsupported command: $*" >&2
exit 2
"""


def write_stand_in(path: Path) -> None:
    """Write the stand-in `mpm`, which answers with the release of `vendor/mpm.json`.

    The transcripts of the upgrade of Terminal go beside it, one per palette,
    as `UPGRADE_TRANSCRIPT_NAME`.

    :param path: Where to write the executable script.
    """
    version = json.loads((ROOT / "vendor" / "mpm.json").read_text(encoding="UTF-8"))
    script = STAND_IN_MPM.replace("@VERSION@", version["version"])
    name = UPGRADE_TRANSCRIPT_NAME.format(palette="$palette")
    path.write_text(script.replace("@TRANSCRIPT_NAME@", name), encoding="UTF-8")
    path.chmod(0o755)
    for palette, transcript in UPGRADE_TRANSCRIPTS.items():
        (path.parent / UPGRADE_TRANSCRIPT_NAME.format(palette=palette)).write_text(
            transcript, encoding="UTF-8"
        )


def prepare_home(home: Path, answers: dict[str, dict]) -> dict[str, str]:
    """Make the scratch home folder that a picture runs the app in.

    :param home: The folder to make, which gets the stand-in `mpm` and its answers.
    :param answers: The listings and the report that the stand-in answers with, by
        the variable that names the file of each: see `upgrade_answers`.
    :return: The environment that the renderer takes.
    """
    stand_in = home / STAND_IN
    stand_in.parent.mkdir(parents=True)
    write_stand_in(stand_in)
    files = {}
    for variable, answer in answers.items():
        path = home / f"{variable.lower()}.json"
        path.write_text(json.dumps(answer, indent=2), encoding="UTF-8")
        files[variable] = str(path)
    return {
        **os.environ,
        "CFFIXED_USER_HOME": str(home),
        "MPM_APP_BINARY": str(stand_in),
        **files,
        "FAKE_MPM_GATE": str(home / "gate"),
        "FAKE_MPM_MANAGERS": str(MANAGERS_FIXTURE),
        "FAKE_MPM_UPGRADED": str(home / "upgraded"),
        "SNAPSHOT_APP_ICON": str(APP_ICON),
    }


def build(work: Path) -> Path:
    """Compile the sources of the app and the renderer into one program.

    Two edits make one module of the app and its library, on copies only: the
    `import MPMKit` lines go, and so does `@main`, since the renderer brings its
    own entry point.
    """
    sources = work / "src"
    sources.mkdir()
    for folder in ("MPMKit", "mpm-app"):
        for path in sorted((ROOT / "Sources" / folder).glob("*.swift")):
            text = path.read_text(encoding="UTF-8")
            text = re.sub(r"^import MPMKit\n", "", text, flags=re.MULTILINE)
            text = re.sub(r"^@main\n", "", text, flags=re.MULTILINE)
            (sources / f"{folder}-{path.name}").write_text(text, encoding="UTF-8")
    main = (ROOT / "tools" / "panel_snapshot.swift").read_text(encoding="UTF-8")
    (sources / "main.swift").write_text(main, encoding="UTF-8")

    binary = work / "panel-snapshot"
    subprocess.run(
        (
            "swiftc",
            "-swift-version",
            "5",
            "-module-name",
            "PanelSnapshot",
            "-module-cache-path",
            str(work / "module-cache"),
            "-o",
            str(binary),
            *map(str, sorted(sources.glob("*.swift"))),
        ),
        check=True,
    )
    return binary


def upgrade_answers(view: str) -> dict[str, dict]:
    """Answer the calls of the app around the upgrade of a picture.

    - `panel-upgrade-outcomes` upgrades everything, with `OUTCOMES_REPORT`. The
      packages of the report give the two listings.
    - `panel-upgrade-unchanged` upgrades a package that another terminal upgraded
      since the last check: the report holds no package.
    - `panel-upgrade-failed` leaves the package of `FAILED` outdated, with
      `FAILED_REPORT`.
    - `panel-up-to-date` has nothing to upgrade: no manager lists a package.
    - The other views upgrade the package of `UPGRADED`, with `UPGRADE_REPORT`.

    :param view: The view that the picture draws.
    :return: The outdated packages before the upgrade, its report, and the
        outdated packages after it, by the variable of the stand-in `mpm` that
        names the file of each.
    """
    if view == "panel-upgrade-outcomes":
        report = json.loads(OUTCOMES_REPORT.read_text(encoding="UTF-8"))
        before = outdated_packages(report)
        after = outdated_packages(report, LEFT_OUTDATED)
    elif view == "panel-upgrade-failed":
        report = json.loads(FAILED_REPORT.read_text(encoding="UTF-8"))
        before = after = json.loads(FIXTURE.read_text(encoding="UTF-8"))
    else:
        report = json.loads(UPGRADE_REPORT.read_text(encoding="UTF-8"))
        before = json.loads(FIXTURE.read_text(encoding="UTF-8"))
        after = json.loads(FIXTURE.read_text(encoding="UTF-8"))
        manager_id, package_id = UPGRADED
        packages = after[manager_id]["packages"]
        kept = [package for package in packages if package["id"] != package_id]
        if len(kept) == len(packages):
            raise SystemExit(f"{FIXTURE} lists no {package_id} of {manager_id}.")
        after[manager_id]["packages"] = kept
        if view == "panel-upgrade-unchanged":
            report[manager_id]["packages"] = []
        elif view == "panel-up-to-date":
            for manager in before.values():
                manager.update(packages=[], errors=[])
    return {
        "FAKE_MPM_OUTDATED": before,
        "FAKE_MPM_UPGRADE_REPORT": report,
        "FAKE_MPM_OUTDATED_AFTER": after,
    }


def outdated_packages(
    report: dict[str, dict], statuses: Container[str] | None = None
) -> dict[str, dict]:
    """List the packages of an upgrade report that were outdated.

    A package that the upgrade installed or removed was not: it lacks one of its
    two versions.

    :param report: The report of the upgrade, by manager ID.
    :param statuses: The outcomes to keep, or `None` for all of them.
    :return: The listing that `mpm outdated` gives, by manager ID.
    """
    return {
        manager_id: {
            "errors": [],
            "id": manager["id"],
            "name": manager["name"],
            "packages": [
                {
                    "id": package["id"],
                    "installed_version": package["from_version"],
                    "latest_version": package["to_version"],
                    "name": package["name"],
                }
                for package in manager["packages"]
                if package["from_version"]
                and package["to_version"]
                and (statuses is None or package["status"] in statuses)
            ],
        }
        for manager_id, manager in report.items()
    }


def main(on_screen: bool = False) -> int:
    """Render each picture of `RENDERS`, in both appearances.

    A failed picture leaves the committed one in place, and the others go on.

    :param on_screen: Whether to photograph the Settings on screen, under a 2x
        display, rather than draw them off screen.
    :return: Process exit code: 1 when a picture failed.
    """
    failed = []
    with tempfile.TemporaryDirectory() as temp, ExitStack() as stack:
        work = Path(temp)
        binary = build(work)
        if on_screen:
            # The photographs stay there, for the workflow to upload.
            desktop.DIAGNOSTICS.mkdir(parents=True, exist_ok=True)
            stack.enter_context(desktop.display_helper().virtual_display())
        for view, stem, preferences in RENDERS:
            photographed = on_screen and view.startswith("settings-")
            for appearance in ("light", "dark"):
                home = work / f"home-{stem}-{appearance}"
                environment = {
                    **prepare_home(home, upgrade_answers(view)),
                    "FAKE_MPM_MANAGERS_ERROR": (
                        CONFIGURATION_ERROR if view == "settings-managers-error" else ""
                    ),
                    "FAKE_MPM_OUTDATED_ERROR": (
                        CONFIGURATION_ERROR if view == "panel-check-failed" else ""
                    ),
                    "FAKE_MPM_CHECK_WAITS": (
                        "1" if view == "panel-first-check" else ""
                    ),
                    "FAKE_MPM_UPGRADE_EXIT": (
                        "1" if view == "panel-upgrade-failed" else "0"
                    ),
                    "SNAPSHOT_ON_SCREEN": "1" if photographed else "0",
                    "SNAPSHOT_UPGRADES": UPGRADE_TARGETS.get(view, "/".join(UPGRADED)),
                }
                target = ASSETS / f"{stem}-{appearance}.png"
                frame = desktop.DIAGNOSTICS / target.name if photographed else target
                try:
                    subprocess.run(
                        (str(binary), str(frame), appearance, view, *preferences),
                        env=environment,
                        check=True,
                        timeout=180,
                    )
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                    failed.append(target.name)
                    continue
                finally:
                    # Lets a stand-in that still waits answer and exit.
                    Path(environment["FAKE_MPM_GATE"]).touch()
                if photographed:
                    desktop.update(frame, target, None)
    if failed:
        print(f"failed: {', '.join(failed)}")
        return 1
    return 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--on-screen",
        action="store_true",
        help="photograph the Settings on screen, with the Screen Recording grant",
    )
    sys.exit(main(on_screen=parser.parse_args().on_screen))
