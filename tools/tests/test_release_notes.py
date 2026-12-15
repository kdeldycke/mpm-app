"""Tests of `release_notes`, which turns one section of the changelog into notes."""

from __future__ import annotations

import sys

import pytest
from release_notes import CHANGELOG, HEADING, main, release_notes

TYPE_CHECKING = False
if TYPE_CHECKING:
    from pathlib import Path

CHANGELOG_TEXT = """\
# Changelog

## [`1.3.0.dev0` (unreleased)](https://example.com/orchard/compare/v1.2.3...main)

> [!WARNING]
> This version is **not released yet**.

- Pick the pears.

## [`1.2.3` (2031-05-04)](https://example.com/orchard/compare/v1.2.2...v1.2.3)

> [!NOTE]
> `1.2.3` is in the orchard.

- Pick the apples.
- Wash the cherries.

## [`1.0.0` (2031-01-02)](https://example.com/orchard/commits/v1.0.0)

- Plant the first tree.
"""
"""A changelog with an unreleased section, a release, and a first release."""


@pytest.mark.parametrize(
    ("version", "notes"),
    [
        (
            "1.2.3",
            (
                "- Pick the apples.\n"
                "- Wash the cherries.\n"
                "\n"
                "**Full changelog**: [`v1.2.2...v1.2.3`]"
                "(https://example.com/orchard/compare/v1.2.2...v1.2.3)"
            ),
        ),
        (
            "1.0.0",
            (
                "- Plant the first tree.\n"
                "\n"
                "**Full changelog**: [`v1.0.0`]"
                "(https://example.com/orchard/commits/v1.0.0)"
            ),
        ),
        (
            "1.3.0.dev0",
            (
                "- Pick the pears.\n"
                "\n"
                "**Full changelog**: [`v1.2.3...main`]"
                "(https://example.com/orchard/compare/v1.2.3...main)"
            ),
        ),
    ],
    ids=["release", "first release", "unreleased"],
)
def test_release_notes(version: str, notes: str) -> None:
    """Keep the entries of the section, drop its admonition, and link its changes."""
    assert release_notes(CHANGELOG_TEXT, version) == notes


@pytest.mark.parametrize("version", ["9.9.9", "1.2", "v1.2.3", ""])
def test_release_notes_of_a_missing_version(version: str) -> None:
    """Return `None` when no heading carries the version exactly."""
    assert release_notes(CHANGELOG_TEXT, version) is None


def test_main_prints_the_notes(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    """Print the notes of the version that the command line names."""
    changelog = tmp_path / "changelog.md"
    changelog.write_text(CHANGELOG_TEXT, encoding="UTF-8")
    monkeypatch.setattr("release_notes.CHANGELOG", changelog)
    monkeypatch.setattr(sys, "argv", ["release_notes.py", "1.0.0"])
    assert main() == 0
    assert capsys.readouterr().out == f"{release_notes(CHANGELOG_TEXT, '1.0.0')}\n"


def test_main_refuses_a_missing_version(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    """Exit with 1 when the changelog has no section for the version."""
    changelog = tmp_path / "changelog.md"
    changelog.write_text(CHANGELOG_TEXT, encoding="UTF-8")
    monkeypatch.setattr("release_notes.CHANGELOG", changelog)
    monkeypatch.setattr(sys, "argv", ["release_notes.py", "9.9.9"])
    assert main() == 1
    assert capsys.readouterr().err == "changelog.md has no section for 9.9.9.\n"


def test_each_heading_of_the_changelog_matches() -> None:
    """Each section heading of `changelog.md` matches `HEADING`.

    A heading that does not match adds its section to the notes of the section
    above it.
    """
    lines = CHANGELOG.read_text(encoding="UTF-8").splitlines()
    headings = [line for line in lines if line.startswith("## ")]
    assert headings
    assert [line for line in headings if not HEADING.fullmatch(line)] == []
