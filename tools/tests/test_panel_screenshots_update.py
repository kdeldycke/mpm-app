"""Tests of the stand-in `mpm` that `panel_screenshots_update` writes.

The renders of the Settings and the desktop capture run the app against this
stand-in, so it must answer each call that the app makes. The tests run it under
`sh`, from a synthetic `vendor/mpm.json`.
"""

from __future__ import annotations

import json
import os
import stat
import subprocess

import pytest
from panel_screenshots_update import write_stand_in

TYPE_CHECKING = False
if TYPE_CHECKING:
    from collections.abc import Mapping, Sequence
    from pathlib import Path

VERSION = "1.2.3"
"""Version of mpm in the synthetic `vendor/mpm.json`."""


@pytest.fixture
def stand_in(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    """Write the stand-in from a `vendor/mpm.json` that pins `VERSION`."""
    root = tmp_path / "root"
    manifest = root / "vendor" / "mpm.json"
    manifest.parent.mkdir(parents=True)
    manifest.write_text(json.dumps({"version": VERSION}), encoding="UTF-8")
    monkeypatch.setattr("panel_screenshots_update.ROOT", root)
    script = tmp_path / "mpm"
    write_stand_in(script)
    return script


@pytest.fixture
def listings(tmp_path: Path) -> dict[str, Path]:
    """Write a different listing for each of the `outdated` and `managers` commands."""
    paths = {
        "outdated": tmp_path / "outdated.json",
        "managers": tmp_path / "managers.json",
    }
    paths["outdated"].write_text('{"apple": "1.2.3"}\n', encoding="UTF-8")
    paths["managers"].write_text('{"pear": "4.5.6"}\n', encoding="UTF-8")
    return paths


def run(
    script: Path,
    arguments: Sequence[str],
    environment: Mapping[str, str] | None = None,
) -> subprocess.CompletedProcess[str]:
    """Run the stand-in under `sh`, with `environment` added to the variables."""
    return subprocess.run(
        ["sh", str(script), *arguments],
        capture_output=True,
        check=False,
        encoding="UTF-8",
        env={**os.environ, **(environment or {})},
        text=True,
    )


def test_write_stand_in_writes_an_executable_script(stand_in: Path) -> None:
    """Write a shell script that its owner, its group and the others can run."""
    assert stat.S_IMODE(stand_in.stat().st_mode) == 0o755
    assert stand_in.read_text(encoding="UTF-8").startswith("#!/bin/sh\n")


@pytest.mark.parametrize(
    "arguments", [("--version",), ("--no-color", "--version")], ids=["alone", "last"]
)
def test_stand_in_answers_version(stand_in: Path, arguments: tuple[str, ...]) -> None:
    """Answer `--version` with the version of `vendor/mpm.json`."""
    result = run(stand_in, arguments)
    assert (result.returncode, result.stdout) == (0, f"mpm, version {VERSION}\n")


@pytest.mark.parametrize(
    ("arguments", "command"),
    [
        (("outdated",), "outdated"),
        (("--output-format", "json", "outdated"), "outdated"),
        (("managers",), "managers"),
        (("--output-format", "json", "managers"), "managers"),
    ],
    ids=["outdated", "outdated with options", "managers", "managers with options"],
)
def test_stand_in_prints_the_listing_of_its_command(
    stand_in: Path, listings: dict[str, Path], arguments: tuple[str, ...], command: str
) -> None:
    """Print the file of `FAKE_MPM_OUTDATED` or of `FAKE_MPM_MANAGERS`."""
    result = run(
        stand_in,
        arguments,
        {
            "FAKE_MPM_OUTDATED": str(listings["outdated"]),
            "FAKE_MPM_MANAGERS": str(listings["managers"]),
        },
    )
    assert result.returncode == 0
    assert result.stdout == listings[command].read_text(encoding="UTF-8")


def test_stand_in_syncs(stand_in: Path) -> None:
    """Accept `sync`, and print nothing."""
    result = run(stand_in, ("sync",))
    assert (result.returncode, result.stdout, result.stderr) == (0, "", "")


def test_stand_in_exports_an_empty_configuration(
    stand_in: Path, tmp_path: Path
) -> None:
    """Export an empty configuration, and log the file under the scratch home."""
    home = tmp_path / "home"
    result = run(stand_in, ("--export-config",), {"CFFIXED_USER_HOME": str(home)})
    assert (result.returncode, result.stdout) == (0, "{}\n")
    folder = home / "Library" / "Application Support" / "mpm"
    assert (
        f"debug: Parsing {folder}/config.toml with TOML" in result.stderr.splitlines()
    )


@pytest.mark.parametrize(
    "arguments",
    [(), ("bake",), ("outdated", "bake")],
    ids=["no command", "unknown command", "unknown last argument"],
)
def test_stand_in_refuses_an_unknown_command(
    stand_in: Path, arguments: tuple[str, ...]
) -> None:
    """Exit with 2 on a command that the app does not call."""
    result = run(stand_in, arguments)
    assert result.returncode == 2
    assert (
        result.stderr == f"stand-in mpm: unsupported command: {' '.join(arguments)}\n"
    )
