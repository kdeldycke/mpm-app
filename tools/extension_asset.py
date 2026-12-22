#!/usr/bin/env python3
"""Name the packed GNOME Shell extension after its version, and decide its release.

The zip is named `mpm-gnome-shell-extension-<version>.zip`, after the
`version-name` of `metadata.json`. The first release of mpm.app that ships a
version attaches it, and later releases leave it out while the version stays.
When an earlier release already carries that version, its zip must hold the
same files: an extension that changed under the same version fails the
release, until `metadata.json` raises it. The `pack-gnome-extension` job of
`.github/workflows/release-app.yaml` runs it, with `gh` reading the releases
through the token of `GH_TOKEN`.

Usage: ``tools/extension_asset.py <path to the packed zip>``

Prints `asset=<name>` and `attach=true` or `attach=false`, the lines that
`$GITHUB_OUTPUT` takes.
"""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

METADATA = (
    Path(__file__).resolve().parent.parent
    / "gnome-shell"
    / "mpm@kdeldycke.github.io"
    / "metadata.json"
)

REPOSITORY = "kdeldycke/mpm-app"

COMPILED_SCHEMAS = "schemas/gschemas.compiled"
"""Compiled from the schema the zip also holds, by the GLib of the runner.

Two GLib releases can compile the same schema to other bytes, so the comparison
leaves it out.
"""


def asset_name(version: str) -> str:
    """Name of the release asset of the extension at `version`."""
    return f"mpm-gnome-shell-extension-{version}.zip"


def first_release_with(releases: list[tuple[str, list[str]]], name: str) -> str | None:
    """Tag of the oldest release that carries the asset `name`.

    `releases` lists each tag with the names of its assets, newest first, as
    the GitHub API returns them.
    """
    tags = [tag for tag, assets in releases if name in assets]
    return tags[-1] if tags else None


def files(path: Path) -> dict[str, bytes]:
    """Contents of each file of the zip, but the compiled schemas."""
    with zipfile.ZipFile(path) as archive:
        return {
            name: archive.read(name)
            for name in archive.namelist()
            if not name.endswith("/") and name != COMPILED_SCHEMAS
        }


def releases() -> list[tuple[str, list[str]]]:
    done = subprocess.run(
        ["gh", "api", "--paginate", f"repos/{REPOSITORY}/releases"]
        + ["--jq", '.[] | [.tag_name, (.assets | map(.name) | join(","))] | @tsv'],
        capture_output=True,
        text=True,
        encoding="UTF-8",
        check=True,
    )
    rows = []
    for line in done.stdout.splitlines():
        tag, _, assets = line.partition("\t")
        rows.append((tag, assets.split(",") if assets else []))
    return rows


def main() -> int:
    packed = Path(sys.argv[1])
    version = json.loads(METADATA.read_text(encoding="UTF-8"))["version-name"]
    name = asset_name(version)
    tag = first_release_with(releases(), name)
    if tag:
        with tempfile.TemporaryDirectory() as folder:
            subprocess.run(
                ["gh", "release", "download", tag, "--repo", REPOSITORY]
                + ["--pattern", name, "--dir", folder],
                check=True,
            )
            if files(Path(folder) / name) != files(packed):
                print(
                    f"::error::The GNOME Shell extension changed since {tag}, which"
                    f" shipped its version {version}: raise `version-name` in"
                    " metadata.json."
                )
                return 1
        print(f"{tag} already ships {name} with the same files.", file=sys.stderr)
    print(f"asset={name}")
    print(f"attach={'false' if tag else 'true'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
