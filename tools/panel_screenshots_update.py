#!/usr/bin/env python3
"""Render the Settings of mpm.app into the pictures of the docs.

Writes `docs/assets/settings-{light,dark}.png`, which the settings page of the
documentation shows.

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

The renderer also draws the `PanelView`, which no picture of the docs shows. To
look at a change of the panel without a privacy prompt, set `RENDERS` to
`(("panel", "panel", PREFERENCES),)` and `ASSETS` to a scratch folder, then call
`main`.

Locally, run it with the `SDKROOT` that the Swift build of this machine needs.

Usage: ``tools/panel_screenshots_update.py``
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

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

SETTINGS_STEM = "settings"
"""Name of the pictures of the Settings, which show the default values."""

RENDERS = (("settings", SETTINGS_STEM, ()),)
"""The view each picture draws, its name, and the user defaults it runs with."""

STAND_IN = Path("Applications", "mpm.app", "Contents", "Resources", "mpm-arm64.bin")
"""Where the stand-in `mpm` sits in each scratch home.

That is where a copy of the app in `~/Applications` keeps its `mpm`. The Settings
write the path from `~`, so the picture reads the same from run to run.
"""

STAND_IN_MPM = """#!/bin/sh
# Stand-in mpm: answers the calls the app makes, from captured outputs.
last=""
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
  esac
  last="$arg"
done
case "$last" in
  sync) exit 0 ;;
  outdated) exec cat "$FAKE_MPM_OUTDATED" ;;
  managers) exec cat "$FAKE_MPM_MANAGERS" ;;
esac
echo "stand-in mpm: unsupported command: $*" >&2
exit 2
"""


def write_stand_in(path: Path) -> None:
    """Write the stand-in `mpm`, which answers with the release of `vendor/mpm.json`.

    :param path: Where to write the executable script.
    """
    version = json.loads((ROOT / "vendor" / "mpm.json").read_text(encoding="UTF-8"))
    path.write_text(
        STAND_IN_MPM.replace("@VERSION@", version["version"]), encoding="UTF-8"
    )
    path.chmod(0o755)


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


def main() -> int:
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        binary = build(work)
        for view, stem, preferences in RENDERS:
            for appearance in ("light", "dark"):
                home = work / f"home-{view}-{appearance}"
                stand_in = home / STAND_IN
                stand_in.parent.mkdir(parents=True)
                write_stand_in(stand_in)
                environment = {
                    **os.environ,
                    "CFFIXED_USER_HOME": str(home),
                    "MPM_APP_BINARY": str(stand_in),
                    "FAKE_MPM_OUTDATED": str(FIXTURE),
                    "FAKE_MPM_MANAGERS": str(MANAGERS_FIXTURE),
                    "SNAPSHOT_APP_ICON": str(APP_ICON),
                }
                target = ASSETS / f"{stem}-{appearance}.png"
                subprocess.run(
                    (str(binary), str(target), appearance, view, *preferences),
                    env=environment,
                    check=True,
                    timeout=180,
                )
    return 0


if __name__ == "__main__":
    sys.exit(main())
