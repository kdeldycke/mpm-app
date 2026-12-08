#!/usr/bin/env python3
"""Render the menu bar panel of mpm.app into the pictures of the documentation.

Writes `docs/assets/panel-grouped-table-rendering-{light,dark}.png`. The landing
page of https://mpm.run/ shows them from `/app/_static/`, where `docs/conf.py`
publishes them.

The panel cannot be photographed on a runner: opening it takes a real click on
the status item, and SwiftUI ignores a synthetic one. So this script compiles
`tools/panel_snapshot.swift` with the sources of the app into one module, and
runs it once per appearance. Each run hosts the real `PanelView` of a real
`AppStore` in an offscreen window, under a scratch home folder so the cache and
the preferences of an installed app stay untouched, against a stand-in `mpm`.
That stand-in serves `bar-plugin/docs/outdated-sample.json`, the packages of the
SwiftBar captures, so the two pictures of the landing page show one machine.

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

ASSETS = ROOT / "docs" / "assets"
"""Folder of the pictures, beside the captures of the bar plugin."""

FIXTURE = ROOT / "bar-plugin" / "docs" / "outdated-sample.json"
"""Outdated packages the stand-in `mpm` reports, the ones of the SwiftBar captures."""

PREFERENCES = (
    "-groupByManager",
    "YES",
    "-tableRendering",
    "YES",
    "-expandedManagers",
    "brew,mas",
)
"""Layout of the pictures: a group per manager, in columns, two of them unfolded.

The app reads these as arguments, like any user default.
"""

PICTURE_STEM = "panel-grouped-table-rendering"
"""Name of the pictures: it spells the layout like the plugin captures do."""

STAND_IN_MPM = """#!/bin/sh
# Stand-in mpm: answers the calls the panel makes, from a captured output.
last=""
for arg in "$@"; do
  case "$arg" in
    --version) echo "mpm, version @VERSION@"; exit 0 ;;
  esac
  last="$arg"
done
case "$last" in
  sync) exit 0 ;;
  outdated) exec cat "$FAKE_MPM_OUTDATED" ;;
esac
echo "stand-in mpm: unsupported command: $*" >&2
exit 2
"""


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
    version = json.loads((ROOT / "vendor" / "mpm.json").read_text(encoding="UTF-8"))
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        binary = build(work)
        stand_in = work / "mpm"
        stand_in.write_text(STAND_IN_MPM.replace("@VERSION@", version["version"]))
        stand_in.chmod(0o755)
        for appearance in ("light", "dark"):
            home = work / f"home-{appearance}"
            home.mkdir()
            environment = {
                **os.environ,
                "CFFIXED_USER_HOME": str(home),
                "MPM_APP_BINARY": str(stand_in),
                "FAKE_MPM_OUTDATED": str(FIXTURE),
            }
            target = ASSETS / f"{PICTURE_STEM}-{appearance}.png"
            subprocess.run(
                (str(binary), str(target), appearance, *PREFERENCES),
                env=environment,
                check=True,
                timeout=180,
            )
    return 0


if __name__ == "__main__":
    sys.exit(main())
