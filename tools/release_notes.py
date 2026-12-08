#!/usr/bin/env python3
"""Print the GitHub release notes of one version, from its section of the changelog.

The notes are the entries of the section, then a link to the changes the release
covers: the layout of the notes repomatic writes for its own releases. repomatic
renders them with a note that the version is on PyPI as soon as `[project] name`
is set, and this app is not on PyPI, so the release workflow calls this script
instead. The admonitions of the section stay out of the notes.

Usage: ``tools/release_notes.py <version>``
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

CHANGELOG = Path(__file__).resolve().parent.parent / "changelog.md"

HEADING = re.compile(
    r"^## \[`(?P<version>[^`]+)` \((?P<date>[^)]+)\)\]\((?P<url>[^)]+)\)$",
    re.MULTILINE,
)
"""Heading of a section, like ``## [`0.1.0` (2026-12-08)](https://…/commits/v0.1.0)``."""


def release_notes(changelog: str, version: str) -> str | None:
    """Return the notes of `version`, or `None` when no section carries it."""
    headings = list(HEADING.finditer(changelog))
    for index, heading in enumerate(headings):
        if heading["version"] != version:
            continue
        end = headings[index + 1].start() if index + 1 < len(headings) else None
        body = changelog[heading.end() : end]
        entries = "\n".join(
            line for line in body.splitlines() if not line.startswith(">")
        ).strip()
        url = heading["url"]
        # The last segment of the link names the tags it compares, or the tag of
        # a first release, whose link lists the commits it holds.
        tag_range = url.rstrip("/").rsplit("/", 1)[-1]
        return f"{entries}\n\n**Full changelog**: [`{tag_range}`]({url})"
    return None


def main() -> int:
    version = sys.argv[1]
    notes = release_notes(CHANGELOG.read_text(encoding="UTF-8"), version)
    if notes is None:
        print(f"{CHANGELOG.name} has no section for {version}.", file=sys.stderr)
        return 1
    print(notes)
    return 0


if __name__ == "__main__":
    sys.exit(main())
