"""Tests of `extension_asset`, which names the extension zip and decides its release."""

from __future__ import annotations

import zipfile

import pytest
from extension_asset import asset_name, files, first_release_with

TYPE_CHECKING = False
if TYPE_CHECKING:
    from pathlib import Path


def test_asset_name() -> None:
    assert asset_name("8.4.1") == "mpm-gnome-shell-extension-8.4.1.zip"


RELEASES = [
    ("v0.5.0", ["mpm-0.5.0.dmg"]),
    ("v0.4.0", ["mpm-0.4.0.dmg", "mpm-gnome-shell-extension-8.4.2.zip"]),
    ("v0.3.2", ["mpm-0.3.2.dmg", "mpm-gnome-shell-extension-8.4.1.zip"]),
    ("v0.3.1", ["mpm-0.3.1.dmg", "mpm-gnome-shell-extension-8.4.1.zip"]),
    ("v0.3.0", ["mpm-0.3.0.dmg", "mpm-gnome-shell-extension.zip"]),
]


@pytest.mark.parametrize(
    ("name", "expected"),
    [
        # The oldest release of a version, among those that carry it.
        ("mpm-gnome-shell-extension-8.4.1.zip", "v0.3.1"),
        ("mpm-gnome-shell-extension-8.4.2.zip", "v0.4.0"),
        # A version no release ships yet.
        ("mpm-gnome-shell-extension-8.5.0.zip", None),
    ],
)
def test_first_release_with(name: str, expected: str | None) -> None:
    assert first_release_with(RELEASES, name) == expected


def write_zip(path: Path, entries: dict[str, bytes]) -> Path:
    with zipfile.ZipFile(path, "w") as archive:
        for name, content in entries.items():
            archive.writestr(name, content)
    return path


def test_files_leave_out_the_compiled_schemas(tmp_path: Path) -> None:
    older = write_zip(
        tmp_path / "older.zip",
        {"metadata.json": b"{}", "schemas/gschemas.compiled": b"GVariant 2.80"},
    )
    newer = write_zip(
        tmp_path / "newer.zip",
        {"metadata.json": b"{}", "schemas/gschemas.compiled": b"GVariant 2.84"},
    )
    assert files(older) == files(newer)


def test_files_tell_a_changed_file(tmp_path: Path) -> None:
    older = write_zip(
        tmp_path / "older.zip", {"license": b"GNU GENERAL PUBLIC LICENSE"}
    )
    newer = write_zip(tmp_path / "newer.zip", {"license": b"GNU AFFERO GENERAL PUBLIC"})
    assert files(older) != files(newer)
