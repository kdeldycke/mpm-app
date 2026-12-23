# Copyright Kevin Deldycke <kevin@deldycke.com> and contributors.
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU Affero General Public License as published
# by the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU Affero General Public License for more details.
#
# You should have received a copy of the GNU Affero General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

"""Shared setup of the tests of the SwiftBar and Xbar plugin.

The `paths:` filters of `.github/workflows/tests-bar-plugin.yaml` start these
tests. So each file that they read outside `bar-plugin/` must match a pattern of
each filter. An audit hook records each file that the test process opens to
read. `reads_in_paths_filters` fails a test when a filter does not name one of
them. The hook does not see a folder that a test lists, or a file that a
program started by a test reads. Add those to the filters by hand.
"""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path

import pytest

TYPE_CHECKING = False
if TYPE_CHECKING:
    from collections.abc import Iterator
    from typing import Any

SUITE = Path(__file__).resolve().parent.parent
"""Folder of the plugin, its docs and its tests."""

ROOT = SUITE.parent
"""Root of the repository."""

WORKFLOW = ROOT / ".github" / "workflows" / "tests-bar-plugin.yaml"
"""Workflow that runs these tests."""

FILTERS = [
    [
        re.escape(pattern).replace(r"\*\*", ".*").replace(r"\*", "[^/]*")
        for pattern in re.findall(r"^ +- (.+)$", block, flags=re.MULTILINE)
    ]
    for block in re.findall(
        r"^ +paths:\n((?: +- .+\n)+)",
        WORKFLOW.read_text(encoding="UTF-8"),
        flags=re.MULTILINE,
    )
]
"""Each `paths:` filter of `WORKFLOW`, as regular expressions. In a pattern of
a filter, `**` matches any text, and `*` any text without a `/`."""

IGNORED = frozenset((".pytest_cache", ".venv", "__pycache__"))
"""Folders that hold caches and installed packages, which are no input of the
tests."""

opened: set[str] = set()
"""Each file that the test process opened to read since the last check."""


def record(event: str, args: tuple[Any, ...]) -> None:
    """Keep the absolute path of each file that the test process opens to read.

    :param event: Name of the audit event.
    :param args: Arguments of the event: the path, the mode and the flags of an
        `open` event.
    """
    if event != "open":
        return
    path, _, flags = args
    if isinstance(path, (str, bytes, os.PathLike)) and (
        flags & (os.O_WRONLY | os.O_RDWR) != os.O_WRONLY
    ):
        opened.add(os.path.abspath(os.fsdecode(path)))


def named(path: Path) -> bool:
    """Tell whether each filter of `WORKFLOW` names a file of the repository.

    :param path: Path of the file, from the root of the repository.
    :return: Whether a pattern of each filter matches the path.
    """
    return bool(FILTERS) and all(
        any(re.fullmatch(pattern, path.as_posix()) for pattern in patterns)
        for patterns in FILTERS
    )


sys.addaudithook(record)


@pytest.fixture(autouse=True)
def reads_in_paths_filters() -> Iterator[None]:
    """Fail the test when a filter does not name a file outside `SUITE` that it read.

    The first test also checks the files that the collection read.
    """
    yield
    missing = set()
    while opened:
        path = Path(opened.pop()).resolve()
        if not path.is_file() or not path.is_relative_to(ROOT):
            continue
        relative = path.relative_to(ROOT)
        if not (
            path.is_relative_to(SUITE)
            or IGNORED.intersection(relative.parts)
            or named(relative)
        ):
            missing.add(relative.as_posix())
    if missing:
        pytest.fail(
            f"Read outside {SUITE.name}/: {', '.join(sorted(missing))}. Add each"
            f" file to each paths: filter of {WORKFLOW.relative_to(ROOT)}.",
            pytrace=False,
        )
