#!/usr/bin/env python3
# <xbar.title>Meta Package Manager</xbar.title>
# XXX The version stays at 9.0.0, above every 8.x release of Meta Package Manager,
# which shipped the plugin until 8.3.1: the plugin is legacy, and mpm.app replaces it.
# <xbar.version>9.0.0</xbar.version>
# <xbar.author>Kevin Deldycke</xbar.author>
# <xbar.author.github>kdeldycke</xbar.author.github>
# <xbar.desc>List outdated packages and manage upgrades.</xbar.desc>
# <xbar.dependencies>python,mpm</xbar.dependencies>
# <xbar.image>https://raw.githubusercontent.com/kdeldycke/mpm-app/refs/heads/main/docs/assets/xbar-grouped-table-rendering-light.png</xbar.image>
# <xbar.abouturl>https://mpm.run/app/bar-plugin/</xbar.abouturl>
# XXX SwiftBar requires quotes around a default value. Xbar accepts them and removes
# them. Without the quotes, SwiftBar ignores the variable and never shows it in its
# settings UI.
# <xbar.var>boolean(VAR_GROUP_BY_MANAGER="true"): Group each manager's packages into a section of its own.</xbar.var>  # noqa: E501
# <xbar.var>boolean(VAR_ALIGN_COLUMNS="true"): Centers versions around the arrow and aligns names in a monospaced font.</xbar.var>  # noqa: E501
# <xbar.var>number(VAR_MAX_VERSION_WIDTH="18"): Widest a version renders in a menu line, in characters. Longer ones are shortened with an ellipsis.</xbar.var>  # noqa: E501
# <xbar.var>string(VAR_MPM_OPTIONS=""): Extra options for every mpm call the plugin makes, placed before the subcommand.</xbar.var>  # noqa: E501
# XXX The font options are for SwiftBar only: Xbar cuts a default value at its first
# `=` character. See: https://github.com/matryer/xbar/issues/832
# <swiftbar.var>string(VAR_DEFAULT_FONT=""): Font parameters for regular text.</swiftbar.var>  # noqa: E501
# <swiftbar.var>string(VAR_MONOSPACE_FONT="font=Menlo size=12"): Font parameters for monospace text. Used for table rendering and error messages.</swiftbar.var>  # noqa: E501
# XXX SwiftBar alone hides a plugin that produces no output, so this variable is for
# SwiftBar only too.
# <swiftbar.var>boolean(VAR_ALWAYS_VISIBLE="true"): Keep the menu bar icon while no package is outdated and no manager reports an error.</swiftbar.var>  # noqa: E501
#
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
"""SwiftBar and Xbar plugin for Meta Package Manager (the {command}`mpm` CLI).

Set the update cycle to several hours. One notice a day is enough, and each
check uses many resources. A short cycle can also use up the GitHub API quota
that Homebrew needs.

The plugin reads the outdated packages from `mpm --table-format json outdated`
and draws the menu itself. It uses the Python standard library only, so the
`python3` of the system runs it.

Both hosts give the plugin options to the script as environment variables:

- [Xbar passes them](https://xbarapp.com/docs/2021/03/14/variables-in-xbar.html)
  from its settings UI to the script.

- SwiftBar does the same since `2.1.0` added support for `xbar.var`
  ([swiftbar/SwiftBar#472](https://github.com/swiftbar/SwiftBar/pull/472)).
"""

from __future__ import annotations

import argparse
import contextlib
import json
import os
import re
import sys
import unicodedata
from configparser import RawConfigParser
from functools import cached_property
from io import StringIO
from operator import attrgetter, methodcaller
from pathlib import Path
from shlex import shlex
from shutil import which
from subprocess import run
from textwrap import dedent
from typing import NamedTuple
from urllib.parse import quote

TYPE_CHECKING = False
if TYPE_CHECKING:
    from collections.abc import Generator


SWIFTBAR_MIN_VERSION = (2, 1, 0)
"""SwiftBar `2.1.0` fixes a bug with multiple parameters in a font string.

The fix first went out in a test build labelled `2.1.2`. No release used that
number: the public releases numbered it `2.1.0`. A floor at `2.1.2` would
exclude every SwiftBar release.

See [swiftbar/SwiftBar#445](https://github.com/swiftbar/SwiftBar/issues/445).
"""

MPM_MIN_VERSION = (6, 4, 0)
"""`mpm` `6.4.0` is the first release whose `outdated` takes `--table-format json`.

The plugin draws the menu from that JSON payload. An older `mpm` named the
option `--output-format`. The GNOME Shell extension in `gnome-shell/` reads the
same payload and needs the same release.
"""

SHELL_ENV_MIN_VERSION = (8, 0, 0)
"""First `mpm` release accepting `--shell-env`, which the plugin passes to it.

Both hosts start this plugin outside a terminal. SwiftBar runs it through
`$SHELL -l -c`, a login shell that reads `.zprofile` and skips `.zshrc`, and Xbar
runs it with no shell at all, on the `PATH` of the desktop session. The option
makes `mpm` adopt the environment of an interactive login shell before it looks
for managers, so the menu lists what a terminal would. An older `mpm` gets no
such option: it would reject it as unknown, which is worse than the narrow
`PATH`.

The GNOME Shell extension carries the same gate in its `mpm.js`, and
`gnome-shell/tests/test_gnome_extension.py` holds the two equal.
"""

PURL_ACTION_MIN_VERSION = (8, 0, 0)
"""First `mpm` release whose own menu actions named their package with a pURL.

From that release on, the upgrade actions of the menu name their package with
{func}`manager_purl`. An older `mpm` gets the bare package ID.
"""

ISOLATED_PATH_MIN_VERSION = (8, 3, 0)
"""First `mpm` release that needs Python `3.11`, the first Python with `-P`.

See {attr}`MPMPlugin.action_cli`.
"""

INSTALL_ARGV = ("uv", "tool", "install", "--upgrade", "meta-package-manager")
"""Install command offered when no runnable `mpm` is found.

A global [`uv tool`](https://docs.astral.sh/uv/concepts/tools/) install is the
first method on the [installation page](https://mpm.run/install/). It puts
`mpm` on the `PATH` of every shell. A `pip install` puts it in one
interpreter, which may not be the one that runs this plugin. `--upgrade` also
covers an `mpm` that is too old, so the command needs no version specifier:
the latest release always satisfies {data}`MPM_MIN_VERSION`. Xbar also breaks
a quoted `>=` specifier
([matryer/xbar#831](https://github.com/matryer/xbar/issues/831)).

The GNOME Shell extension offers the same command in its own menu for a missing
`mpm`, and `gnome-shell/tests/test_gnome_extension.py` holds the two equal.
"""

INSTALL_DOCS_URL = "https://mpm.run/install/"
"""Installation page, offered beside {data}`INSTALL_ARGV`.

`uv` may be missing too, and it is not the only method: a distribution
package, Homebrew or a standalone binary also install `mpm`.
"""

APP_INVITATION = "🆕 Switch to mpm.app, the app that replaces this plugin"
"""Label of the first row of every menu, which links to {data}`APP_URL`.

The emoji shows in both hosts, like the 🆙 of the upgrade rows. A badge would
need SwiftBar, and the badge shows only counts that ask for an action. A
background color would need the ANSI codes of SwiftBar, which paint behind the
letters only.
"""

APP_URL = "https://github.com/kdeldycke/mpm-app"
"""Repository of mpm.app, which {data}`APP_INVITATION` links to.

Its readme shows the app, its features and how to install it. A copy of this
plugin keeps the link it was installed with, and the address of a repository
outlasts the paths of a documentation site.
"""

PLUGIN_DOCS_URL = "https://mpm.run/app/bar-plugin/"
"""Documentation of this plugin, linked from the About submenu.

This is the same address as the one in the `<xbar.abouturl>` header. The host
shows that header in its plugin browser only, and never in the menu.
"""

MPM_TIMEOUT = 60
"""Maximum duration in seconds for one `mpm` call.

Passed as `--timeout` to every `mpm` call. The `mpm` defaults are set for
interactive use and are too long for a background menu bar refresh: 120
seconds for a read-only query, and 500 seconds for an operation that changes
state, like `sync`. With this limit, a hung package manager fails the refresh
after one minute, and it does not block the menu bar for several minutes.
"""

VERSION_REGEX = re.compile(
    r"""
    .+                      # Any string
    \                       # A space
    version                 # The "version" string
    \                       # A space
    [^\.]*?                 # Any minimal (non-greedy) string without a dot
    (?P<release>
      (?P<version>[0-9]+(?:\.[0-9]+)+) # Version composed of numbers and dots
      [^\s\x1b]*            # Any suffix, stopping short of an ANSI escape
    )
    .*?                     # Any trailing string (ANSI codes, etc.)
    $                       # End of the string
    """,
    re.VERBOSE | re.MULTILINE,
)
"""Both readings of the version that `mpm --version` prints, with or without
ANSI colors.

`version` is the numeric part, and `release` is the whole token. A development
build reports `8.0.0.dev0+40ce0879`, and its suffix identifies the build.
"""

MAX_VERSION_WIDTH = 18
"""Maximum width of a version in a menu line, in characters.

A macOS menu cannot scroll sideways and a menu item is one line high, so a row
wider than the menu loses its end. SwiftBar keeps the AppKit default paragraph
style `.byWordWrapping`, which moves the last token to a second line that the
item does not draw. That token is the new version, so one package with a long
version hides the column that the menu shows. The limit also helps the other
rows, because the table aligns on the widest cell of the column.

The value `18` comes from a survey of 1087 version strings: 578 from the
fixtures and the manager docstrings of `mpm`, and 509 from the inventory of one
macOS system. The two groups are far apart. A version that a person reads is 17
characters long at most (`152.0.7977.82-1.1`, a Homebrew cask). A machine
identifier starts at 26 characters: a Julia build triple, a commit SHA of 40
characters, and Homebrew's 50-character `version,revision` pair. `18` is the
smallest limit that keeps all of the first group. In the fixtures, the Linux
package managers reach 22 characters (`2.7+git1722+daf2f52-r0`, an OpenWrt
package). This plugin never sees them, because SwiftBar and Xbar run on macOS
only.

Set the `VAR_MAX_VERSION_WIDTH` environment variable to change this value. See
{attr}`MPMPlugin.max_version_width`.
"""

VERSION_ELLIPSIS = "…"
"""Marker for the characters that {data}`MAX_VERSION_WIDTH` removes.

It is one character wide in a monospace font, so the table loses one column.
`...` would lose three.
"""

VERSION_PREFIX_COLOR = 245
"""Index in the xterm-256 palette for the unchanged prefix of a version.

The table of the `mpm` CLI keeps the default `bright_black` (SGR `90`), and a
terminal changes that color to match its own theme. SwiftBar always maps SGR
`90` to the fixed `NSColor.darkGray`, which is hard to see on a dark menu. Its
support of 256 colors renders the palette index `245` as a mid-gray
(`#8a8a8a`) that does not depend on the theme and is readable in both
appearances. Xbar removes the ANSI codes that it does not render, so this
choice has no effect there.
"""

LIGHT_MENU_OLD_COLOR = 124
"""Palette index for the red suffix of the old version on a light menu.

`#af0000`, with a contrast ratio of `6.5:1` on the cream material. See
{attr}`MPMPlugin.menu_diff_colors` for the reason for this value.
"""

LIGHT_MENU_NEW_COLOR = 23
"""Palette index for the green suffix of the new version on a light menu.

`#006600`, with a contrast ratio of `6.3:1` on the cream material. See
{attr}`MPMPlugin.menu_diff_colors`.
"""

DARK_MENU_NEW_COLOR = 46
"""Palette index for the green suffix of the new version on a dark menu.

`#00ff00`. It raises the worst contrast from `4.0:1`, the value of the adaptive
`NSColor.systemGreen`, to `5.8:1` when a bright wallpaper shows through the
translucent menu. The red suffix of the old version keeps `systemRed`. It is
already the most readable red in the xterm-256 palette: a pure `#ff0000` has a
lower ratio, and a brighter red looks orange. See
{attr}`MPMPlugin.menu_diff_colors`.
"""

NAMED_COLORS = {"red": 31, "green": 32, "bright_black": 90}
"""SGR codes of the color names that {func}`style` accepts."""

ANSI_ESCAPE = re.compile(r"\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\))")
"""An ANSI control sequence (CSI) or operating system command (OSC)."""

COLUMN_ALIGNMENTS = ("left", "left", "right", "center", "left")
"""Alignment of the cells of a package row: name, spacer, old, arrow, new.

The arrow is centered, so the user follows one vertical line down the column,
and the versions grow away from it on both sides.
"""


def strip_ansi(text: str) -> str:
    """Remove the ANSI escape sequences of `text`."""
    return ANSI_ESCAPE.sub("", text)


def display_width(text: str) -> int:
    """Number of columns that `text` takes in a monospace font.

    The ANSI codes take none. An East Asian wide or full-width character takes
    two columns, and a combining mark none.
    """
    width = 0
    for character in strip_ansi(text):
        if unicodedata.combining(character):
            continue
        width += 2 if unicodedata.east_asian_width(character) in ("W", "F") else 1
    return width


def style(text: str, fg: str | int) -> str:
    """Color `text` with a named color, or an index of the xterm-256 palette.

    The escape codes are the ones that `click_extra.style` writes, and like it,
    the function wraps an empty text too.
    """
    code = f"38;5;{fg}" if isinstance(fg, int) else NAMED_COLORS[fg]
    return f"\x1b[{code}m{text}\x1b[0m"


def common_prefix_length(old: str, new: str) -> int:
    """Length of the leading run `old` and `new` share, snapped to a token boundary.

    The split point snaps back to the nearest separator so a divergence landing
    inside a token takes the whole token with it, plus the separator before it.
    It does not snap when the divergence already sits on a boundary, one version
    being the other plus a whole new token: `14ubuntu6` and `14ubuntu6.1` share
    `14ubuntu6`, where walking back would swallow the tokens that did match.

    Both {func}`diff_versions` and {func}`elide_versions` anchor on this one
    boundary, so the gray-to-red transition and the `…` a capped cell shows
    always land in the same place. The function is a copy of the one in `mpm`'s
    `version.py`, and the test suite runs `mpm`'s corpus of version pairs against
    it.
    """
    common = 0
    for a, b in zip(old, new):
        if a != b:
            break
        common += 1

    diverges_mid_token = (
        old[common : common + 1].isalnum() or new[common : common + 1].isalnum()
    )
    if not common or common >= max(len(old), len(new)) or not diverges_mid_token:
        return common

    snap = common
    # Walk back past the partial alnum token.
    while snap > 0 and old[snap - 1].isalnum():
        snap -= 1
    # Walk back past the separator itself.
    while snap > 0 and not old[snap - 1].isalnum():
        snap -= 1
    return snap


def diff_versions(
    old: str,
    new: str,
    prefix_fg: str | int = "bright_black",
    old_fg: str | int = "red",
    new_fg: str | int = "green",
) -> tuple[str, str]:
    """Color the common prefix gray, the old suffix red, the new suffix green.

    The split point is {func}`common_prefix_length`. `prefix_fg`, `old_fg` and
    `new_fg` override the three colors, as a name or an xterm-256 palette index.
    """
    common = common_prefix_length(old, new)
    prefix = style(old[:common], fg=prefix_fg) if common else ""
    return (
        prefix + style(old[common:], fg=old_fg) if old else "",
        prefix + style(new[common:], fg=new_fg) if new else "",
    )


def elide_versions(old: str, new: str, width: int) -> tuple[str, str]:
    """Shorten a pair of versions to `width` characters, and keep them different.

    The function removes the end of each version first. The end holds the part
    that nobody reads: a commit SHA, a platform triple, or Homebrew's
    `version,revision` pair. That method does not work for a
    rebuild whose last characters are the only difference
    (`2.6.0-2.suse1699.10` against its `.11`), because the two results would be
    the same string with an arrow between them. The function then removes the
    common start instead. It puts the `…` at the boundary that
    {func}`common_prefix_length` reports, so the marker sits between the gray
    prefix and the colored suffix.

    The function makes this choice for the pair, and not for each version on
    its own. With a choice per version, one run rendered `5.0.0~beta1-0ubuntu7`
    as `….0~beta1-0ubuntu7` next to `5.0.2-0ubuntu1~26…`, which had kept its
    start. The column did not line up, and one side alone lost its `5.0`.
    """
    if max(len(old), len(new)) <= width:
        return old, new

    budget = width - len(VERSION_ELLIPSIS)
    cut_tail = tuple(
        version if len(version) <= width else version[:budget] + VERSION_ELLIPSIS
        for version in (old, new)
    )
    if cut_tail[0] != cut_tail[1]:
        return cut_tail[0], cut_tail[1]

    # Removing the end made the two versions equal, so remove the common start.
    common = common_prefix_length(old, new)
    elided = []
    for version in (old, new):
        suffix = version[common:]
        head = budget - len(suffix)
        if head > 0:
            elided.append(version[:head] + VERSION_ELLIPSIS + suffix)
        else:
            # No part of the common start fits. This happens when one
            # version fills the whole budget and has no separator to cut on.
            # Keep the end, where the two versions are different.
            elided.append(VERSION_ELLIPSIS + version[-budget:])
    return elided[0], elided[1]


def purl_quote(text: str) -> str:
    """Percent-encode one pURL segment, a `/` included, keeping `:` as is."""
    return quote(text, safe="").replace("%3A", ":")


def manager_purl(manager_id: str, package_id: str) -> str:
    """Render the pURL that ties `package_id` to `manager_id`, its type.

    Everything before the last slash of the ID is the namespace. The whole ID
    stays the name when the split would leave an empty segment, like an absolute
    path or a URL, which a pURL parser would not read back. The name of a `git`
    pURL is a repository path, which keeps its slashes. The function renders
    what `manager_purl()` of `mpm`'s `package.py` renders.
    """
    namespace, _, name = package_id.rpartition("/")
    if not namespace or not name or "" in namespace.split("/"):
        namespace, name = "", package_id
    segments = namespace.split("/") if namespace else []
    segments += name.split("/") if manager_id == "git" else [name]
    return f"pkg:{manager_id}/{'/'.join(map(purl_quote, segments))}"


def align_rows(rows: list[tuple[str, ...]]) -> list[str]:
    """Put a set of package rows into aligned columns.

    The columns follow {data}`COLUMN_ALIGNMENTS`, with one space between two
    cells and no space at the end of a line. Widths are measured with
    {func}`display_width`, so the ANSI codes of the version diff do not shift a
    column. This is the `aligned` table format of `click_extra`.
    """
    if not rows:
        return []
    widths = [
        max(display_width(str(row[column])) for row in rows)
        for column in range(len(COLUMN_ALIGNMENTS))
    ]
    lines = []
    for row in rows:
        cells = []
        for cell, width, alignment in zip(map(str, row), widths, COLUMN_ALIGNMENTS):
            padding = width - display_width(cell)
            if alignment == "right":
                cells.append(" " * padding + cell)
            elif alignment == "center":
                cells.append(
                    " " * (padding // 2) + cell + " " * (padding - padding // 2)
                )
            else:
                cells.append(cell + " " * padding)
        lines.append(" ".join(cells).rstrip())
    return lines


class Candidate(NamedTuple):
    """One way to run `mpm` found on the system, and the result of its version probe.

    `version` is the tuple that the code compares with {data}`MPM_MIN_VERSION`,
    and `release` is the token as printed. The `probeMpm()` function of the
    GNOME Shell extension returns the same fields.
    """

    args: tuple[str, ...]
    runnable: bool = False
    up_to_date: bool = False
    version: tuple[int, ...] | None = None
    error: str | Exception | None = None
    release: str | None = None

    @property
    def rank(self) -> tuple[bool, bool, tuple[int, ...]]:
        """Sort key of {attr}`MPMPlugin.ranked_mpm`.

        Runnable first, then up to date, then the highest version.

        `error` and `release` are not part of the key. Python cannot compare two
        exceptions, and it cannot compare a missing version with a found one.
        Either case would make the sort raise an error.
        """
        return self.runnable, self.up_to_date, self.version or ()


class MPMPlugin:
    """Finds the `mpm` CLI on the system, calls it, and draws the menu.

    The output must follow both the
    [Xbar dialect](https://github.com/matryer/xbar-plugins/blob/main/CONTRIBUTING.md#plugin-api)
    and the
    [SwiftBar dialect](https://github.com/swiftbar/SwiftBar#plugin-api).
    """

    @staticmethod
    def getenv_str(var: str, default: str | None = None) -> str | None:
        """Read an environment variable.

        All environment variables are strings. This method always returns a
        lowercase string.
        """
        value = os.environ.get(var, None)
        if value is None:
            return default
        return str(value).lower()

    @staticmethod
    def getenv_bool(var: str, default: bool = False) -> bool:
        """Read an environment variable as a boolean.

        Uses
        [`configparser.RawConfigParser.BOOLEAN_STATES`](https://github.com/python/cpython/blob/3c298e2e385fc6f462abaada2fd680deb1a2b58e/Lib/configparser.py#L596-L597)
        to convert the string.
        """
        value = MPMPlugin.getenv_str(var)
        if value is None:
            return default
        return RawConfigParser.BOOLEAN_STATES[value]

    @staticmethod
    def getenv_int(var: str, default: int) -> int:
        """Read an environment variable as an integer.

        Returns the default when the value is not a number. A typo in a plugin
        setting then changes the layout, and the menu still works.
        """
        value = MPMPlugin.getenv_str(var)
        if value is None:
            return default
        try:
            return int(value)
        except ValueError:
            return default

    @staticmethod
    def normalize_params(font_string: str, valid_ids: set[str] | None = None) -> str:
        """Parse a string of parameters and return a normalized string.

        The input is a space-separated list of parameters. Each parameter is a
        key/value pair separated by an equal sign.

        The method keeps the parameters named in `valid_ids` and ignores the
        others. By default it keeps `color`, `font` and `size`.

        One parameter can occur more than once. The method keeps the last value.

        Both hosts document the available parameters:

        - [SwiftBar](https://github.com/swiftbar/SwiftBar?tab=readme-ov-file#parameters)
        - [Xbar](https://github.com/matryer/xbar-plugins/blob/main/CONTRIBUTING.md#parameters)
        """
        if not valid_ids:
            valid_ids = {"color", "font", "size"}
        params = {}

        # shlex returns `=` as a separate token, so a value is the token after it.
        key = None
        after_separator = False
        for token in shlex(font_string):
            if token == "=":
                after_separator = True
            elif after_separator:
                if key and key in valid_ids:
                    params[key] = token
                after_separator = False
                key = None
            else:
                key = token

        return " ".join(f"{k}={v}" for k, v in params.items())

    @staticmethod
    def str_to_version(version_string: str | None) -> tuple[int, ...]:
        """Convert a version string into a tuple of integers."""
        if not version_string:
            return ()
        return tuple(map(int, version_string.strip().split(".")))

    @staticmethod
    def version_to_str(version_tuple: tuple[int, ...] | None) -> str:
        """Convert a tuple of integers into a version string."""
        if not version_tuple:
            return "None"
        return ".".join(map(str, version_tuple))

    @cached_property
    def align_columns(self) -> bool:
        """Center each version pair around its arrow, and align the package names.

        The rows use a fixed-width font, so every padding space has the same
        width. See {data}`COLUMN_ALIGNMENTS` for the reason to align on the
        arrow.
        """
        return self.getenv_bool("VAR_ALIGN_COLUMNS", True)

    @cached_property
    def group_by_manager(self) -> bool:
        """Give each manager its own section, in place of one flat list.

        Each host draws that section in its own way: Xbar opens a sub-menu, and
        SwiftBar folds an accordion into the same menu. The name of this option
        describes the grouping itself, and not the way one host draws it.

        The value comes from the `VAR_GROUP_BY_MANAGER` environment variable.
        """
        return self.getenv_bool("VAR_GROUP_BY_MANAGER", True)

    @cached_property
    def fold_sections(self) -> bool:
        """Render the manager sections as inline accordions instead of sub-menus.

        SwiftBar `2.1.0` renders an item with `fold=true` and its
        `--`-prefixed children as one collapsible section. A click on the
        header expands the section in place. It does not open a sub-menu and it
        does not close the menu. The expanded state stays after a refresh
        ([swiftbar/SwiftBar#480](https://github.com/swiftbar/SwiftBar/pull/480)).

        This option needs {attr}`group_by_manager`, which provides the children
        to fold. Xbar has no equivalent parameter and ignores it, so its
        grouped layout keeps the sub-menus.
        """
        return self.group_by_manager and self.is_swiftbar

    @cached_property
    def own_panel_per_manager(self) -> bool:
        """`True` when the packages of each manager have a panel of their own.

        This is true for Xbar's grouped layout only, where a
        `--`-prefixed row opens a sub-menu. SwiftBar folds the same rows into
        the same menu, and the flat layout stays in one menu too. In those
        cases every package is in one continuous column.
        """
        return self.group_by_manager and not self.fold_sections

    @cached_property
    def max_version_width(self) -> int:
        """Widest a version renders, in characters, before the plugin shortens it.

        The value comes from the `VAR_MAX_VERSION_WIDTH` environment variable,
        and its default is {data}`MAX_VERSION_WIDTH`. A value lower than `2`
        leaves no space for the ellipsis and for one character of content, so
        the code reads it as no limit.
        """
        width = self.getenv_int("VAR_MAX_VERSION_WIDTH", MAX_VERSION_WIDTH)
        return width if width > 1 else 0

    @cached_property
    def menu_diff_colors(self) -> dict[str, int]:
        """Colors of the version-diff suffixes, adapted to the menu appearance.

        SwiftBar maps the default SGR `31` and `32` suffixes of
        {func}`diff_versions` to the adaptive colors `NSColor.systemRed` and
        `NSColor.systemGreen`. It also puts the menu appearance in the
        `OS_APPEARANCE` environment variable. On the translucent "Liquid Glass"
        menus of recent macOS releases, these system colors have too little
        contrast with the material. The method replaces them for each
        appearance:

        - On a **light** menu, both suffixes are too pale. The measured
          contrast of the green is `1.9:1`. The method uses the darker
          {data}`LIGHT_MENU_OLD_COLOR` and {data}`LIGHT_MENU_NEW_COLOR`.
        - On a **dark** menu above a bright wallpaper, the contrast of the green
          falls to `4.0:1`. The method uses the brighter
          {data}`DARK_MENU_NEW_COLOR`, and keeps `systemRed` for the red. That
          red is already the most readable red in the palette.

        The result is a set of keyword arguments for {func}`diff_versions`. The
        method returns an empty mapping when the variable is not set, for a
        host like Xbar that removes these codes. The system colors then stay in
        force.
        """
        appearance = self.getenv_str("OS_APPEARANCE")
        if appearance == "light":
            return {"old_fg": LIGHT_MENU_OLD_COLOR, "new_fg": LIGHT_MENU_NEW_COLOR}
        if appearance == "dark":
            return {"new_fg": DARK_MENU_NEW_COLOR}
        return {}

    @cached_property
    def use_color(self) -> bool:
        """Whether the printed menu keeps the colors of the version diff.

        The colors stay on by default. Both hosts read the plugin through a pipe,
        and a terminal test has no meaning for their dialect, which sets the
        rendering of ANSI codes line by line with `ansi=true` and `ansi=false`.
        An explicit opt-out still applies: a non-empty `NO_COLOR` variable
        ([no-color.org](https://no-color.org)), or `--no-color` in
        `VAR_MPM_OPTIONS`.
        """
        if os.environ.get("NO_COLOR"):
            return False
        return "--no-color" not in self.mpm_options

    @cached_property
    def plugin_version(self) -> str:
        """Version that this script reports to its host.

        Read from the `<xbar.version>` header. That header is the only place
        where the number is written: both hosts parse it from the source. A
        constant beside it would be a second copy, and the two could become
        different.
        """
        try:
            source = Path(__file__).read_text(encoding="UTF-8")
        except OSError:
            return "unknown"
        match = re.search(r"<xbar\.version>(?P<version>[^<]+)</xbar\.version>", source)
        return match.group("version") if match else "unknown"

    @cached_property
    def mpm_options(self) -> tuple[str, ...]:
        """Options added to every `mpm` call.

        They go after the options of the plugin and before the subcommand. A
        single-value option that occurs twice, like `--verbosity`, then takes
        the value from the user.

        The version probe does not use them. A mistyped option then makes
        `sync` fail with mpm's own usage error, which the menu shows.
        Without this, the same typo would look like a missing `mpm`. The
        upgrade actions of the menu use these options too, through
        {attr}`action_cli`.

        The value comes from `VAR_MPM_OPTIONS`, read without {meth}`getenv_str`
        because that method lowercases it. A `--verbosity INFO` level and a
        path in `--config` must keep their case. The GNOME Shell extension's
        `mpm-options` setting is the equivalent option.
        """
        lexer = shlex(os.environ.get("VAR_MPM_OPTIONS", ""), posix=True)
        # Same setting as `shlex.split()`: tokens break on whitespace only, so
        # `--config=/a/b` and `1:2` each stay one argument.
        lexer.whitespace_split = True
        return tuple(lexer)

    @cached_property
    def always_visible(self) -> bool:
        """Keep the menu bar icon when there is nothing to report.

        SwiftBar hides a plugin that produces no output. To make the icon
        disappear, {meth}`render` returns an empty menu when this option is off
        and no manager reports a package or an error, and {meth}`print_menu`
        then prints nothing at all.

        Xbar does not hide a plugin, so the variable is declared for SwiftBar
        only.

        The value comes from the `VAR_ALWAYS_VISIBLE` environment variable. The
        name matches the `always-visible` setting of the GNOME Shell extension.
        """
        return self.getenv_bool("VAR_ALWAYS_VISIBLE", True)

    @cached_property
    def default_font(self) -> str:
        """Font, size and color of the regular text of the menu."""
        return self.normalize_params(
            self.getenv_str("VAR_DEFAULT_FONT", ""),  # type: ignore
        )

    @cached_property
    def monospace_font(self) -> str:
        """Font, size and color of the monospace text of the menu."""
        return self.normalize_params(
            self.getenv_str("VAR_MONOSPACE_FONT", "font=Menlo size=12"),  # type: ignore
        )

    @cached_property
    def error_font(self) -> str:
        """Error font: the monospace font, in red.

        It sets no size of its own. The menu gives a row the height of the
        largest font in it, and both hosts put the extra space under the text
        instead of dividing it between the rows. With `size=10`, an error line
        had 15 pixels of space below it, and every other row had 9.
        """
        return self.normalize_params(f"{self.monospace_font} color=red")

    @cached_property
    def is_swiftbar(self) -> bool:
        """`True` when the host is SwiftBar, which sets the `SWIFTBAR` variable."""
        return self.getenv_bool("SWIFTBAR")

    @staticmethod
    def search_venv(folder: Path) -> tuple[str, ...] | None:
        """Return the command that runs `mpm` from the project in `folder`, or `None`.

        A folder is a project when it holds a lockfile. The command is the one
        that the project's tool provides to run a program inside the environment
        it manages. The result never starts with an environment
        assignment: {meth}`check_mpm` runs the command without a shell, and a
        shell-less call would read the assignment as the program name. The
        other candidates of {meth}`search_mpm` cover a folder with no
        lockfile.
        """
        if (folder / "uv.lock").is_file():
            # `--frozen` and `--project` point at the folder that holds the
            # lockfile. A bare `uv run` would use the working directory of the
            # process instead, and would lock that other project again at each
            # start, with the uv configuration of the user included.
            return ("uv", "run", "--frozen", "--project", str(folder), "mpm")

        if (folder / "poetry.lock").is_file():
            return ("poetry", "run", "--directory", str(folder), "mpm")

        return None

    def search_mpm(self) -> Generator[tuple[str, ...], None, None]:
        """Yield each command that can run `mpm`.

        The method covers every context of a system where `mpm` may be
        installed.

        {attr}`ranked_mpm` keeps the order of these candidates.

        The commands from a virtual environment come first: the walk up the
        parent folders of this file finds the project that holds it. A checkout
        of the repository of this plugin is one, whose `uv.lock` pins the `mpm`
        its tests drive. Both hosts put a symlink to this file in their own
        plugin folder, which is why the code below resolves the path first. An
        unresolved path would walk that plugin folder, find nothing, and leave
        the plugin with another `mpm` from the system.

        The other candidates are for a plugin installed in the host alone: a
        system-wide installation, then the module under an interpreter.
        {meth}`check_mpm` runs each candidate before the ranking, so none of
        them is accepted without a test.
        """
        for folder in Path(__file__).resolve().parents:
            # Stop at the home folder. It is not a project of the user, and
            # neither is any folder above it. Without this stop, the walk goes
            # up to `/` and searches every shared parent folder, where an
            # unrelated lockfile can be.
            if folder == Path.home():
                break

            venv_cli = self.search_venv(folder)
            if not venv_cli:
                continue

            yield venv_cli

        mpm_bin = which("mpm")
        if mpm_bin:
            yield (mpm_bin,)

        seen = set()
        for py_path in (sys.executable, which("python3")):
            if not py_path:
                continue
            # The deduplication uses the path as written, not the path it
            # points to. An interpreter in a virtual environment is a symlink
            # to the interpreter it was built from, and that second one cannot
            # see the packages of the environment. Two names for one
            # interpreter cost one extra probe here. A resolved key would
            # remove one environment that holds `mpm`.
            normalized = os.path.normcase(py_path)
            if normalized in seen:
                continue
            seen.add(normalized)
            yield (py_path, "-m", "meta_package_manager")

    def check_mpm(self, mpm_cli_args: tuple[str, ...]) -> Candidate:
        """Run the version probe of one command and read the result.

        `--no-color` keeps the output parseable when Click detects a terminal.
        A command with a missing program is a candidate like the others, and
        its error is the exception.
        """
        try:
            process = run(
                (*mpm_cli_args, "--no-color", "--version"),
                capture_output=True,
                encoding="utf-8",
                check=False,
            )
        except FileNotFoundError as ex:
            return Candidate(mpm_cli_args, error=ex)
        if process.returncode or process.stderr:
            return Candidate(mpm_cli_args, error=process.stderr)

        match = VERSION_REGEX.search(process.stdout)
        if not match:
            return Candidate(mpm_cli_args, runnable=True, error=process.stderr)
        version = self.str_to_version(match.group("version"))
        return Candidate(
            mpm_cli_args,
            runnable=True,
            up_to_date=version >= MPM_MIN_VERSION,
            version=version,
            error=process.stderr,
            release=match.group("release"),
        )

    @cached_property
    def ranked_mpm(self) -> list[Candidate]:
        """Every `mpm` found on the system, best candidate first.

        Sorted on {attr}`Candidate.rank`. Two candidates with the same rank
        keep the order that {meth}`search_mpm` gave them.
        """
        return sorted(
            map(self.check_mpm, self.search_mpm()),
            key=attrgetter("rank"),
            reverse=True,
        )

    @cached_property
    def best_mpm(self) -> Candidate:
        return self.ranked_mpm[0]

    @property
    def shell_env_options(self) -> tuple[str, ...]:
        """`--shell-env` for an `mpm` that accepts it, nothing for an older one.

        Goes right after the `mpm` command and ahead of {attr}`mpm_options`, so
        a `--no-shell-env` typed into `VAR_MPM_OPTIONS` wins.
        """
        version = self.best_mpm.version
        if version and version >= SHELL_ENV_MIN_VERSION:
            return ("--shell-env",)
        return ()

    @cached_property
    def action_cli(self) -> tuple[str, ...]:
        """Absolute `mpm` command that the actions of the menu run.

        A host starts an action with the `launchd` `PATH` alone, which cannot
        find a bare program name like the `uv` of a project candidate, so the
        program of {attr}`best_mpm` is resolved to its absolute path first. The
        options are those of the `outdated` call, {attr}`shell_env_options`
        then {attr}`mpm_options`: a click follows the same settings as the run
        that rendered the menu.

        `-P` keeps the folder that an action starts from out of `sys.path`.
        Without it, `python -m` puts that folder first, and an action started
        from a source checkout would import that tree, with the dependencies of
        the installed version. Python `3.11` added `-P`, so the command gets it
        from an `mpm` at {data}`ISOLATED_PATH_MIN_VERSION` or later.
        """
        best = self.best_mpm
        args = list(best.args)
        program = which(args[0])
        if program:
            args[0] = program
        module_run = args[1:3] == ["-m", "meta_package_manager"]
        if module_run and (best.version or ()) >= ISOLATED_PATH_MIN_VERSION:
            args.insert(1, "-P")
        return (*args, *self.shell_env_options, *self.mpm_options)

    @staticmethod
    def render_cli(cmd_args: tuple[str | Path, ...]) -> str:
        """Return a command in the SwiftBar and Xbar plugin format.

        The result is a string with this schema:

        ```{code-block}

        shell=cmd_args[0] param1=cmd_args[1] param2=cmd_args[2] ...
        ```
        """
        plugin_params = []
        for index, param_value in enumerate(map(str, cmd_args)):
            param_id = "shell" if index == 0 else f"param{index}"
            plugin_params.append(f"{param_id}={param_value}")
        return " ".join(plugin_params)

    @staticmethod
    def pp(label: str, *args: str | None) -> None:
        """Print one menu line in the SwiftBar and Xbar dialect.

        The first argument is the label of the menu line. A pipe separates it
        from the other parameters, and a space separates those parameters from
        each other.

        The method prints nothing when the label is empty. A `None` parameter
        renders nothing, so a package with no upgrade command still gets a menu
        line with its label alone.
        """
        if label.strip():
            print(
                # The label is not stripped, to keep the alignment of the
                # characters in a table and in a Python traceback.
                label,
                "|",
                *(arg.strip() for arg in args if arg and arg.strip()),
                sep=" ",
            )

    def print_cli_item(self, *args) -> None:
        """Print two menu entries for one command:

        - one that opens a visible terminal, so the user can follow the
          execution
        - one that runs with no terminal, which the user reaches with the
          `Option` key
        """
        self.pp(*args, "terminal=true")
        self.pp(*args, "terminal=false", "alternate=true")

    def print_upgrade_all_item(self, manager: dict, submenu: str = "") -> None:
        """Print the menu entry that upgrades every outdated package of one manager."""
        if manager.get("upgrade_all_cli"):
            if self.group_by_manager:
                print("-----")
            self.print_cli_item(
                f"{submenu}🆙 Upgrade all {manager['id']} packages",
                manager["upgrade_all_cli"],
                self.default_font,
                "refresh=true",
            )

    def print_invitation(self) -> None:
        """Open the menu on {data}`APP_INVITATION`, its first row.

        mpm.app replaces this plugin, so every menu that renders opens on the
        invitation, error menus included: the app bundles its own `mpm`, which
        also answers an `mpm` that is missing or too old.
        """
        print("---")
        self.pp(APP_INVITATION, f"href={APP_URL}", self.default_font)

    def print_error_header(self) -> None:
        """Print the menu header of a blocking error."""
        self.pp("❗️", "dropdown=false")
        self.print_invitation()
        print("---")

    def print_error(self, message: str | Exception, submenu: str = "") -> None:
        """Print an error message, with one menu line per line of text.

        The lines use a red, fixed-width font, which keeps the layout of a
        traceback or of an exception. The message is dedented and its empty
        lines are removed, to keep the block compact.

        The message is converted to a string, so the caller can pass an
        exception object.
        """
        for line in map(methodcaller("rstrip"), dedent(str(message)).splitlines()):
            if line:
                self.pp(
                    f"{submenu}{line}",
                    self.error_font,
                    "trim=false",
                    "ansi=false",
                    "emojize=false",
                    "symbolize=false" if self.is_swiftbar else "",
                )

    def add_upgrade_cli(self, outdated_data: dict) -> dict:
        """Add the upgrade commands of the menu actions to the `outdated` payload.

        Every menu action is one {attr}`action_cli` call limited to the manager
        of the section (`mpm --brew upgrade wget`). It is never the native
        command of that manager. A click that goes through `mpm` follows the
        same settings as the run that rendered the menu: the configuration file
        on the system, and with it the release-age cooldown, the manager
        selection, the sudo policy and the per-manager overrides. A native
        command ignores all of them, and would upgrade a package that `mpm`
        would have stopped.

        The command passes only the manager selector, the operation and the
        package. From {data}`PURL_ACTION_MIN_VERSION` on, the package is a pURL
        ({func}`manager_purl`), which names the section's manager. `mpm` then
        upgrades the package without a search in the installed packages. That
        search misses the packages that a manager reports as outdated but not as
        installed.

        Each manager with outdated packages gets both actions: the JSON payload
        does not say which operations a manager supports. `mpm` refuses an
        operation that the manager does not support, with an error in the
        terminal that the action opens.

        ```{todo}
        Give each action only to the managers that support it, once `mpm`
        reports the operations of a manager in its JSON output.
        ```
        """
        purls = (self.best_mpm.version or ()) >= PURL_ACTION_MIN_VERSION
        for manager_id, manager_data in outdated_data.items():
            if not manager_data.get("packages"):
                continue
            selector = f"--{manager_id}"
            manager_data["upgrade_all_cli"] = self.render_cli(
                (*self.action_cli, selector, "upgrade", "--all"),
            )
            for package in manager_data["packages"]:
                target = (
                    manager_purl(manager_id, package["id"]) if purls else package["id"]
                )
                package["upgrade_cli"] = self.render_cli(
                    (*self.action_cli, selector, "upgrade", target),
                )
        return outdated_data

    def package_rows(self, manager: dict) -> list[tuple[tuple[str, ...], str, str]]:
        """Return one row of cells for each outdated package.

        Each result holds the cells, the command that the row runs, and the
        tooltip with the full versions that the width limit removed.
        """
        rows: list[tuple[tuple[str, ...], str, str]] = []
        for package in manager["packages"]:
            # The payload holds `null` for a version that `mpm` cannot read.
            full_old = str(package["installed_version"] or "?")
            full_new = str(package["latest_version"])
            old, new = (
                elide_versions(full_old, full_new, self.max_version_width)
                if self.max_version_width
                else (full_old, full_new)
            )
            installed, latest = diff_versions(
                old,
                new,
                prefix_fg=VERSION_PREFIX_COLOR,
                **self.menu_diff_colors,
            )
            # The empty cell is a spacer. In the aligned layout it widens the
            # gap between the longest name and its version from one space to
            # two. In the joined layout it gives the same double space.
            label = package.get("name") or package.get("id")
            rows.append((
                (label, "", installed, "→", latest),
                package.get("upgrade_cli"),
                self.version_tooltip(full_old, full_new, (old, new)),
            ))
        return rows

    def version_tooltip(self, old: str, new: str, elided: tuple[str, str]) -> str:
        """Return the full version pair for a menu item whose cells were shortened.

        SwiftBar shows a `tooltip` when the pointer is above the item, so the
        user can still read the characters that {attr}`max_version_width`
        removed. The SwiftBar parser reads a quoted value as one piece, so the
        spaces around the arrow are safe. Xbar has no such parameter and would
        render the text as part of the label, so the method returns an empty
        string for Xbar.
        """
        if not self.is_swiftbar or (old, new) == elided:
            return ""
        return f'tooltip="{old} → {new}"'

    def align_managers(
        self, rows_by_manager: dict[str, list[tuple[tuple[str, ...], str, str]]]
    ) -> dict[str, list[str]]:
        """Align the rows of every manager, in one table or in one table per manager.

        One table serves the layouts where the managers share a column: the
        flat layout and the SwiftBar accordion. A table sized for one manager
        aligns its own arrows, but those arrows then do not line up with the
        section above. In a menu that the user reads in one pass, that looks
        like a mistake.

        One table per manager serves the layouts where each manager has a panel
        of its own. There, a width taken from all the managers would pad every
        short sub-menu to the longest package name in the report.
        """
        if self.own_panel_per_manager:
            return {
                manager_id: align_rows([cells for cells, *_ in rows])
                for manager_id, rows in rows_by_manager.items()
            }
        lines = align_rows([
            cells for rows in rows_by_manager.values() for cells, *_ in rows
        ])
        aligned, start = {}, 0
        for manager_id, rows in rows_by_manager.items():
            aligned[manager_id] = lines[start : start + len(rows)]
            start += len(rows)
        return aligned

    def _render(self, outdated_data: dict) -> None:
        """Print the whole menu in the bar plugin dialect.

        The version columns use the ANSI colors that {func}`diff_versions`
        produces: a gray common prefix ({data}`VERSION_PREFIX_COLOR`), a red
        suffix for the old version and a green suffix for the new one.
        {attr}`menu_diff_colors` changes the two suffixes to match the
        appearance of the menu. The table stays aligned with these escape
        codes, because {func}`align_rows` measures a cell without them. The
        package lines of the menu ask for these colors with the `ansi=true`
        parameter.
        """
        managers = outdated_data.values()
        font = self.monospace_font if self.align_columns else self.default_font

        total_outdated = sum(len(m["packages"]) for m in managers)
        total_errors = sum(len(m.get("errors", [])) for m in managers)

        # The host hides the plugin when the plugin produces no output, so the
        # rendering stops before its first line. Errors keep the icon visible:
        # they are the report, and removing them would hide a broken manager.
        if not self.always_visible and not total_outdated and not total_errors:
            return

        self.pp(
            (f"🎁↑{total_outdated}" if total_outdated else "📦✓")
            + (f" ⚠️{total_errors}" if total_errors else ""),
            "dropdown=false",
        )
        self.print_invitation()

        submenu = "--" if self.group_by_manager else ""

        rows_by_manager = {
            manager["id"]: self.package_rows(manager) for manager in managers
        }
        aligned = self.align_managers(rows_by_manager) if self.align_columns else {}

        for manager in managers:
            package_count = len(manager["packages"])
            plural = "s" if package_count > 1 else ""
            package_label = f"package{plural}"
            table = rows_by_manager[manager["id"]]

            # SwiftBar renders the count as a native badge on the section
            # header, so the label does not repeat it. A count of zero gets no
            # badge. The badge is large, so it must show a number that asks for
            # an action. The section itself already tells the user that the
            # plugin queried the manager.
            badge = ""
            if self.is_swiftbar and package_count:
                badge = f"badge={package_count}"

            if self.align_columns:
                header = (
                    manager["id"]
                    if self.is_swiftbar
                    else f"{manager['id']} - {package_count} {package_label}"
                )
                formatted_lines = aligned[manager["id"]]
            else:
                header = (
                    manager["name"]
                    if self.is_swiftbar
                    else f"{package_count} outdated {manager['name']} {package_label}"
                )
                formatted_lines = [" ".join(map(str, cells)) for cells, *_ in table]

            print("---")
            error = "⚠️ " if self.group_by_manager and manager.get("errors") else ""
            self.pp(
                f"{error}{header}",
                font,
                badge,
                "fold=true" if self.fold_sections else "",
            )

            # `ansi=true` renders the colors of the version diff. The default
            # is false in SwiftBar and true in Xbar, so it is always set here.
            for line, (_, upgrade_cli, tooltip) in zip(formatted_lines, table):
                self.print_cli_item(
                    f"{submenu}{line}",
                    upgrade_cli,
                    font,
                    "ansi=true",
                    tooltip,
                    "refresh=true",
                )

            self.print_upgrade_all_item(manager, submenu)

            for error_msg in manager.get("errors", []):
                print("-----" if self.group_by_manager else "---")
                # The error lines use `ansi=false`, so an ANSI code from a
                # manager's own output would reach the bar app as text.
                self.print_error(strip_ansi(error_msg), submenu)

    def render(self, outdated_data: dict) -> str:
        """Call {meth}`_render` and capture its `<stdout>` output.

        Every method on the `_render` path writes with a plain `print` call,
        and that includes {meth}`pp` and {meth}`print_error`. One redirection
        of `<stdout>` then captures the whole rendering.
        """
        capture = StringIO()
        with contextlib.redirect_stdout(capture):
            self._render(outdated_data)
        return capture.getvalue()

    def print_about(self) -> None:
        """Print the menu footer: the versions, in an *About* submenu.

        This script and `mpm` are installed and updated separately. A plugin
        file copied into the host's folder keeps its version while `mpm`
        changes, and no other part of the menu shows the difference. The `mpm`
        line reports the release as printed, with its suffix. The ranking
        compares the numeric part only.

        The versions share one collapsed row: three more visible rows would push
        the package list down for a user who opened the menu to read it.
        """
        host = "SwiftBar" if self.is_swiftbar else "Xbar"
        best = self.best_mpm
        print("---")
        self.pp("About", self.default_font)
        self.pp(
            f"--Meta Package Manager ({host} plugin) {self.plugin_version}",
            self.default_font,
        )
        self.pp(
            f"--mpm {best.release}" if best.runnable else "--mpm not found",
            self.default_font,
        )
        if best.runnable:
            self.pp(f"--{' '.join(best.args)}", self.monospace_font)
        self.pp("--Documentation", f"href={PLUGIN_DOCS_URL}", self.default_font)

    def print_menu(self) -> None:
        """Print the main menu."""
        # Xbar gives no version to its plugins, so only SwiftBar is checked.
        if self.is_swiftbar:
            swiftbar_version_str = self.getenv_str("SWIFTBAR_VERSION", "")
            swiftbar_version = self.str_to_version(swiftbar_version_str)
            if not swiftbar_version or swiftbar_version < SWIFTBAR_MIN_VERSION:
                self.print_error_header()
                self.print_error(
                    f"SwiftBar v{swiftbar_version_str} found, but "
                    f"v{self.version_to_str(SWIFTBAR_MIN_VERSION)} is required.",
                )
                return

        best = self.best_mpm
        if not best.runnable or not best.up_to_date:
            self.print_error_header()
            if best.error:
                self.print_error(best.error)
                print("---")
            action_msg = "Install" if not best.runnable else "Upgrade"
            min_version_str = self.version_to_str(MPM_MIN_VERSION)
            self.pp(
                f"{action_msg} mpm >= {min_version_str} with uv",
                f"shell={INSTALL_ARGV[0]}",
                *(
                    f"param{index}={arg}"
                    for index, arg in enumerate(INSTALL_ARGV[1:], start=1)
                ),
                self.error_font,
                "refresh=true",
                "terminal=true",
            )
            self.pp(
                "Open mpm installation instructions",
                f"href={INSTALL_DOCS_URL}",
                self.error_font,
            )
            self.print_about()
            return

        # Refresh the index of every manager first. A failure is not fatal.
        # `sync` reports its state through the per-manager trail, which prints
        # on any stream: uncaptured here, it would land in the host app's log
        # on every refresh, so the plugin turns it off rather than read it.
        run(
            (
                *best.args,
                *self.shell_env_options,
                "--verbosity",
                "ERROR",
                "--no-progress",
                "--timeout",
                str(MPM_TIMEOUT),
                *self.mpm_options,
                "sync",
            ),
            check=False,
        )

        # A manager's errors come back in the JSON payload, in its own section,
        # so only the CRITICAL logs are shown.
        process = run(
            (
                *best.args,
                *self.shell_env_options,
                "--verbosity",
                "CRITICAL",
                "--timeout",
                str(MPM_TIMEOUT),
                "--table-format",
                "json",
                *self.mpm_options,
                "outdated",
            ),
            capture_output=True,
            encoding="utf-8",
            check=False,
        )

        # The exit code is the test for a failed run. `<stderr>` alone is not
        # enough: a `--verbosity` option from `VAR_MPM_OPTIONS` replaces the
        # CRITICAL value above, so a successful run writes to `<stderr>` too.
        outdated_data = None
        if not process.returncode:
            with contextlib.suppress(ValueError):
                outdated_data = json.loads(process.stdout)
        if not isinstance(outdated_data, dict):
            self.print_error_header()
            self.print_error(
                process.stderr or "mpm printed no JSON list of outdated packages."
            )
            self.print_about()
            return

        menu = self.render(self.add_upgrade_cli(outdated_data))
        # An empty menu makes the host hide the plugin: not even the About
        # footer may follow it.
        if menu:
            # print() adds a line break, and the rendering already has one.
            print((menu if self.use_color else strip_ansi(menu)).rstrip())
            self.print_about()


if __name__ == "__main__":  # The test suite imports this module.
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--search-mpm",
        action="store_true",
        help="Find every mpm on the system and sort them, best candidate first.",
    )
    args = parser.parse_args()

    plugin = MPMPlugin()

    if args.search_mpm:
        for candidate in plugin.ranked_mpm:
            print(
                f"{' '.join(candidate.args)} | runnable: {candidate.runnable} | "
                f"up to date: {candidate.up_to_date} | version: {candidate.version} | "
                f"release: {candidate.release} | error: {candidate.error!r}"
            )

    else:
        plugin.print_menu()
