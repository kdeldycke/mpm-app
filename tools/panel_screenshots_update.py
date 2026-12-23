#!/usr/bin/env python3
"""Render the Settings and the panel of mpm.app into the pictures of the docs.

Writes `docs/assets/settings-{pane}-{light,dark}.png`, one pair per pane of the
Settings, which the settings page of the documentation shows, and the pictures
of the panel that the tutorial shows: the update row of the app, then the
upgrade of a package while it runs and once it ended (see `RENDERS`). Each
picture has a touchscreen twin, `{name}-touch-{light,dark}.png`, that draws the
touch area of each small control over it.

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

For the upgrade, the store of the app calls the stand-in, which answers with a
recorded report and lists the package no more afterwards. To look at a change of
the panel without a privacy prompt, set `ASSETS` to a scratch folder, then call
`main`. For the plain panel, set `RENDERS` to `(("panel", "panel",
PREFERENCES),)`.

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
import shutil
import subprocess
import sys
import tempfile
from contextlib import ExitStack
from pathlib import Path

import desktop_screenshots_update as desktop

ROOT = Path(__file__).resolve().parent.parent

APP_ICON = ROOT / "docs" / "assets" / "app-icon-1024.png"
"""Icon that `tools/package.sh` packs into the bundle, and that the Settings show.

The renderer runs outside a bundle, so it sets this icon on the app itself.
"""

ASSETS = ROOT / "docs" / "assets"
"""Folder of the pictures, beside the captures of the bar plugin."""

FIXTURE = ROOT / "bar-plugin" / "docs" / "outdated-sample.json"
"""Outdated packages the stand-in `mpm` reports, the ones of the SwiftBar captures."""

MANAGERS_FIXTURE = ROOT / "tools" / "managers-sample.json"
"""Managers the stand-in `mpm` detects: those of the outdated packages."""

PREFERENCES = (
    "-groupByManager",
    "YES",
    "-tableRendering",
    "YES",
    "-expandedManagers",
    "brew,mas",
)
"""Layout of the panel: a group per manager, in columns, two of them unfolded.

The app reads these as arguments, like any user default. The photographs of
`tools/desktop_screenshots_update.py` show the panel in this layout.
"""

SETTINGS_PANES = ("managers", "general", "upgrades", "about")
"""The panes of the sidebar of the Settings, in its order: one picture each, with
the default values. `SettingsPane` of the app lists the same."""

FOLDED = ("-groupByManager", "YES", "-tableRendering", "YES", "-expandedManagers", "")
"""Layout of the panel under the update row: every group folded, so the row
stands out."""

UPGRADING = (
    "-groupByManager",
    "YES",
    "-tableRendering",
    "YES",
    "-expandedManagers",
    "npm",
)
"""Layout of the panel during and after the upgrade: the group of the upgraded
package unfolded, so the list shows it before the upgrade and lacks it after."""

POINTER_RENDERS = (
    *((f"settings-{pane}", f"settings-{pane}", ()) for pane in SETTINGS_PANES),
    ("panel-update", "panel-update", FOLDED),
    ("panel-upgrade-running", "panel-upgrade-running", UPGRADING),
    ("panel-upgrade-done", "panel-upgrade-done", UPGRADING),
)
"""The view each picture draws, its name, and the user defaults it runs with.

The panel pictures illustrate the tutorial of the docs. `tools/panel_snapshot.swift`
lists the views.
"""

TOUCH_TARGETS = ("-showsTouchTargets", "YES")
"""User default that draws the touch area of each small control over it, which
the touchscreen twin of a picture shows."""

RENDERS = (
    *POINTER_RENDERS,
    *(
        (view, f"{stem}-touch", (*preferences, *TOUCH_TARGETS))
        for view, stem, preferences in POINTER_RENDERS
    ),
)
"""Each picture of `POINTER_RENDERS`, then its touchscreen twin."""

UPGRADE_REPORT = ROOT / "tools" / "upgrade-sample.json"
"""What the stand-in `mpm` answers to the upgrade of the panel: the report of a
real `mpm --npm upgrade typescript` from mpm `8.3.1`, with the version that
`FIXTURE` offers in place of the newest one."""

UPGRADED = ("npm", "typescript")
"""The manager and the package that the upgrade of the pictures upgrades."""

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
"""The transcript in each palette that mpm `8.3.1` picks from `CLITHEME`.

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
last=""
upgrade=""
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
    json) json=1 ;;
  esac
  last="$arg"
done
# The upgrade of the panel asks for a JSON report. The gate holds it, for the
# picture of a running upgrade: a minute at most, so a stand-in that nobody
# lets go still exits.
if [ -n "$upgrade" ] && [ -n "$json" ]; then
  if [ -n "$FAKE_MPM_GATE" ]; then
    waited=0
    while [ ! -e "$FAKE_MPM_GATE" ] && [ "$waited" -lt 600 ]; do
      sleep 0.1
      waited=$((waited + 1))
    done
  fi
  if [ -n "$FAKE_MPM_UPGRADED" ]; then
    touch "$FAKE_MPM_UPGRADED"
  fi
  exec cat "$FAKE_MPM_UPGRADE_REPORT"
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
case "$last" in
  sync) exit 0 ;;
  outdated)
    if [ -n "$FAKE_MPM_UPGRADED" ] && [ -e "$FAKE_MPM_UPGRADED" ]; then
      exec cat "$FAKE_MPM_OUTDATED_AFTER"
    fi
    exec cat "$FAKE_MPM_OUTDATED" ;;
  managers) exec cat "$FAKE_MPM_MANAGERS" ;;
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


def write_outdated_after(path: Path) -> None:
    """Write `FIXTURE` without the package that the upgrade upgrades.

    The stand-in `mpm` lists this file once the upgrade ran.

    :param path: Where to write the JSON file.
    """
    manager_id, package_id = UPGRADED
    outdated = json.loads(FIXTURE.read_text(encoding="UTF-8"))
    packages = outdated[manager_id]["packages"]
    kept = [package for package in packages if package["id"] != package_id]
    if len(kept) == len(packages):
        raise SystemExit(f"{FIXTURE} lists no {package_id} of {manager_id}.")
    outdated[manager_id]["packages"] = kept
    path.write_text(json.dumps(outdated, indent=2), encoding="UTF-8")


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
                stand_in = home / STAND_IN
                stand_in.parent.mkdir(parents=True)
                write_stand_in(stand_in)
                outdated_after = home / "outdated-after.json"
                write_outdated_after(outdated_after)
                gate = home / "upgrade-gate"
                environment = {
                    **os.environ,
                    "CFFIXED_USER_HOME": str(home),
                    "MPM_APP_BINARY": str(stand_in),
                    "FAKE_MPM_OUTDATED": str(FIXTURE),
                    "FAKE_MPM_OUTDATED_AFTER": str(outdated_after),
                    "FAKE_MPM_MANAGERS": str(MANAGERS_FIXTURE),
                    "FAKE_MPM_UPGRADE_REPORT": str(UPGRADE_REPORT),
                    "FAKE_MPM_UPGRADED": str(home / "upgraded"),
                    "FAKE_MPM_GATE": str(gate),
                    "SNAPSHOT_APP_ICON": str(APP_ICON),
                    "SNAPSHOT_ON_SCREEN": "1" if photographed else "0",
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
                    gate.touch()
                if not photographed:
                    continue
                if desktop.differs(frame, target, None):
                    shutil.copyfile(frame, target)
                    print(f"{target.name}: updated")
                else:
                    print(f"{target.name}: kept, the photograph differs by noise only")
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
