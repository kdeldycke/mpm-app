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

from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import re
import subprocess
import sys
from collections import Counter
from itertools import product
from pathlib import Path
from typing import ClassVar, cast

import bar_plugin
import pytest
from bar_plugin import (
    DARK_MENU_NEW_COLOR,
    LIGHT_MENU_NEW_COLOR,
    LIGHT_MENU_OLD_COLOR,
    MAX_VERSION_WIDTH,
    VERSION_ELLIPSIS,
    VERSION_PREFIX_COLOR,
    MPMPlugin,
    common_prefix_length,
    elide_versions,
)
from click_extra import COLOR_ENVVARS, args_cleanup, strip_ansi
from extra_platforms import is_any_windows
from extra_platforms.pytest import unless_macos

TYPE_CHECKING = False
if TYPE_CHECKING:
    from click_extra.envvar import TEnvVars

PROJECT_ROOT = Path(__file__).parents[1]
"""The `bar-plugin` folder, root of the plugin, its docs and its tests."""

VERSION_DIFF_CORPUS = (
    PROJECT_ROOT.parent
    / "Tests"
    / "MPMKitTests"
    / "Fixtures"
    / "version-diff-cases.json"
)
"""`mpm`'s corpus of version pairs, shared with the Swift port of the app."""


def _plugin_with_mpm(
    args: tuple[str, ...] = ("/somewhere/mpm",),
    version: tuple[int, ...] | None = (9, 9, 9),
    release: str = "9.9.9",
) -> MPMPlugin:
    """A plugin whose best `mpm` is set, so no test probes the system for one.

    A `cached_property` reads back from the instance dictionary.
    """
    plugin = MPMPlugin()
    plugin.__dict__["best_mpm"] = bar_plugin.Candidate(
        args, True, True, version, None, release
    )
    return plugin


def _fake_run(stdout: str = "{}", returncode: int = 0, stderr: str = "", calls=None):
    """A stand-in for `subprocess.run` that answers every `mpm` call the same way."""

    def fake_run(args, **kwargs):
        if calls is not None:
            calls.append(tuple(args))
        return subprocess.CompletedProcess(
            args, returncode, stdout=stdout, stderr=stderr
        )

    return fake_run


@pytest.mark.parametrize(
    ("param_string", "results"),
    (
        ("font=Menlo", "font=Menlo"),
        ("font=Menlo size=12", "font=Menlo size=12"),
        ("      font=Menlo      ", "font=Menlo"),
        ("      font   =   Menlo      ", "font=Menlo"),
        ("      font   =   Menlo  Menlo    ", "font=Menlo"),
        ("", ""),
        ("        ", ""),
        ("  font=      ", ""),
        ("  font      ", ""),
        ("   = foo ", ""),
        ("=", ""),
        ("==", ""),
        ("   =  =    ", ""),
        ("random=", ""),
        ("RANDOM=", ""),
        ("Font=", ""),
        ("font=Menlo font=Menlo", "font=Menlo"),
        ("size=10 size=20", "size=20"),
        ("font='Comic Sans MS'", "font='Comic Sans MS'"),
        ('font="Comic Sans MS"', 'font="Comic Sans MS"'),
    ),
)
def test_normalize_params(param_string, results):
    assert MPMPlugin.normalize_params(param_string) == results


def test_check_mpm_missing_binary():
    """A probe whose binary does not exist reports the error rather than raising."""
    candidate = MPMPlugin().check_mpm(("/nonexistent/mpm-binary",))
    assert candidate.runnable is False
    assert candidate.up_to_date is False
    assert candidate.version is None
    assert candidate.release is None
    assert isinstance(candidate.error, FileNotFoundError)


def test_ranked_mpm_orders_candidates(monkeypatch):
    """Candidates rank on runnability, freshness and version only.

    Their other fields play no part: two failed probes carry exceptions, which do not
    compare, and a runnable probe with no version sits beside one with a version.
    """
    candidates = {
        ("a",): bar_plugin.Candidate(("a",), error=FileNotFoundError("a")),
        ("b",): bar_plugin.Candidate(("b",), error=FileNotFoundError("b")),
        ("c",): bar_plugin.Candidate(("c",), runnable=True),
        ("d",): bar_plugin.Candidate(("d",), runnable=True, version=(4, 0, 0)),
        ("e",): bar_plugin.Candidate(
            ("e",), runnable=True, up_to_date=True, version=(9, 0, 0)
        ),
    }
    plugin = MPMPlugin()
    monkeypatch.setattr(plugin, "search_mpm", lambda: iter(candidates))
    monkeypatch.setattr(plugin, "check_mpm", candidates.__getitem__)

    assert [candidate.args for candidate in plugin.ranked_mpm] == [
        ("e",),
        ("d",),
        ("c",),
        ("a",),
        ("b",),
    ]
    assert plugin.best_mpm.args == ("e",)


@pytest.mark.parametrize(
    ("printed", "up_to_date"),
    (
        ("mpm, version 8.0.0.dev0+abc1234", True),
        # The first release whose `outdated` takes `--table-format json`.
        ("mpm, version 6.4.0", True),
        ("mpm, version 6.3.9", False),
    ),
)
def test_check_mpm_keeps_the_release_suffix(printed, up_to_date):
    """Both readings of one string: the tuple compares, the release is verbatim.

    Spawned through the running interpreter rather than a shell, so the probe
    is the same on Windows. `check_mpm` appends its own `--no-color
    --version`, which the script ignores.
    """
    candidate = MPMPlugin().check_mpm((sys.executable, "-c", f'print("{printed}")'))
    assert candidate.runnable is True
    assert candidate.up_to_date is up_to_date
    release = printed.rsplit(" ", 1)[1]
    assert candidate.release == release
    assert candidate.version == tuple(int(part) for part in release.split(".")[:3])
    assert not candidate.error


def test_search_mpm_stops_at_home(monkeypatch, tmp_path):
    """The venv walk stops at Home.

    A lockfile sitting in a shared parent above it is then never mistaken for the
    plugin's own project.
    """
    home = tmp_path / "home"
    project = home / "project"
    project.mkdir(parents=True)
    (project / "uv.lock").touch()
    (tmp_path / "uv.lock").touch()

    monkeypatch.setattr(bar_plugin, "__file__", str(project / "bar_plugin.py"))
    monkeypatch.setattr(bar_plugin.Path, "home", classmethod(lambda cls: home))

    candidates = list(MPMPlugin().search_mpm())

    def uv_candidate(folder):
        return ("uv", "run", "--frozen", "--project", str(folder), "mpm")

    assert uv_candidate(project) in candidates
    assert uv_candidate(tmp_path) not in candidates


@pytest.mark.skipif(is_any_windows(), reason="A symlink needs privileges on Windows.")
def test_search_mpm_resolves_a_symlinked_plugin(monkeypatch, tmp_path):
    """The venv walk follows the symlink both hosts are installed through.

    A bar app imports this file from its own plugin folder, so an unresolved
    `__file__` walks that folder and finds nothing, leaving the plugin to drive
    whichever other `mpm` the system answers with.
    """
    home = tmp_path / "home"
    project = home / "project"
    plugin_dir = project / "bar-plugin"
    plugin_dir.mkdir(parents=True)
    (project / "uv.lock").touch()
    target = plugin_dir / "bar_plugin.py"
    target.touch()

    plugin_folder = home / ".swiftbar"
    plugin_folder.mkdir()
    link = plugin_folder / "meta_package_manager.7h.py"
    link.symlink_to(target)

    monkeypatch.setattr(bar_plugin, "__file__", str(link))
    monkeypatch.setattr(bar_plugin.Path, "home", classmethod(lambda cls: home))

    candidates = list(MPMPlugin().search_mpm())

    assert ("uv", "run", "--frozen", "--project", str(project), "mpm") in candidates


def _pin_plugin_env(
    monkeypatch, align_columns: bool, os_appearance: str | None = None
) -> None:
    """Pin the plugin environment variables so host values never leak in.

    `os_appearance` sets SwiftBar's `OS_APPEARANCE` variable when provided; it
    is deleted otherwise, so the host appearance never reaches the renderer.
    """
    monkeypatch.setenv("VAR_ALIGN_COLUMNS", str(align_columns))
    for var in (
        "NO_COLOR",
        "SWIFTBAR",
        "VAR_DEFAULT_FONT",
        "VAR_ALWAYS_VISIBLE",
        "VAR_MAX_VERSION_WIDTH",
        "VAR_MONOSPACE_FONT",
        "VAR_MPM_OPTIONS",
        "VAR_GROUP_BY_MANAGER",
    ):
        monkeypatch.delenv(var, raising=False)
    if os_appearance is None:
        monkeypatch.delenv("OS_APPEARANCE", raising=False)
    else:
        monkeypatch.setenv("OS_APPEARANCE", os_appearance)


def _outdated_fixture(errors: list[str] | None = None) -> dict:
    """Deterministic outdated data in the shape of `mpm --table-format json outdated`.

    Version pairs share a common prefix so all three diff segments (gray
    prefix, red installed suffix, green latest suffix) are exercised. The
    second package carries no upgrade CLI, like a manager without a
    single-package upgrade command.
    """
    return {
        "fakemanager": {
            "id": "fakemanager",
            "name": "Fake Manager",
            "packages": [
                {
                    "id": "pkg-one",
                    "name": "pkg-one",
                    "installed_version": "8.2.1",
                    "latest_version": "8.3.0",
                    "upgrade_cli": "shell=/bin/fake param1=upgrade param2=pkg-one",
                },
                {
                    "id": "another-long-package",
                    "name": "another-long-package",
                    "installed_version": "2.0.0",
                    "latest_version": "2.0.1",
                    "upgrade_cli": None,
                },
            ],
            "errors": errors or [],
            "upgrade_all_cli": "shell=/bin/fake param1=upgrade param2=--all",
        },
    }


def _version_diff_cases() -> list:
    return json.loads(VERSION_DIFF_CORPUS.read_text(encoding="UTF-8"))


@pytest.mark.parametrize("case", _version_diff_cases(), ids=lambda case: case["id"])
def test_common_prefix_length_matches_mpm(case):
    """The split point matches every pair of `mpm`'s corpus."""
    common = common_prefix_length(case["installed"], case["latest"])
    assert case["installed"][:common] == case["prefix"]
    assert case["installed"][common:] == case["oldSuffix"]
    assert case["latest"][common:] == case["newSuffix"]


@pytest.mark.parametrize(
    ("variable", "options", "colored"),
    (
        (None, "", True),
        ("1", "", False),
        (None, "--no-color", False),
    ),
)
def test_print_honors_a_color_opt_out(monkeypatch, capsys, variable, options, colored):
    """`NO_COLOR` or a `--no-color` mpm option strips the colors of the menu.

    The colors are on otherwise, although both hosts read the plugin through a
    pipe.
    """
    _pin_plugin_env(monkeypatch, align_columns=True)
    if variable is not None:
        monkeypatch.setenv("NO_COLOR", variable)
    monkeypatch.setenv("VAR_MPM_OPTIONS", options)
    monkeypatch.setattr(bar_plugin, "run", _fake_run(json.dumps(_outdated_fixture())))

    _plugin_with_mpm().print_menu()

    output = capsys.readouterr().out
    assert "pkg-one" in output
    assert ("\x1b[" in output) is colored


@pytest.mark.parametrize("align_columns", (True, False))
@pytest.mark.parametrize(
    ("os_appearance", "present", "absent"),
    (
        # No OS_APPEARANCE (dark-agnostic consumer like Xbar): keep the system
        # red/green (SGR 31/32); no palette override leaks in.
        (None, ("\x1b[31m", "\x1b[32m"), (f"\x1b[38;5;{DARK_MENU_NEW_COLOR}m",)),
        # Light menu: both suffixes darkened; no system red/green survives.
        (
            "Light",
            (
                f"\x1b[38;5;{LIGHT_MENU_OLD_COLOR}m",
                f"\x1b[38;5;{LIGHT_MENU_NEW_COLOR}m",
            ),
            ("\x1b[31m", "\x1b[32m"),
        ),
        # Dark menu: green brightened, red kept as the system red.
        (
            "Dark",
            (f"\x1b[38;5;{DARK_MENU_NEW_COLOR}m", "\x1b[31m"),
            ("\x1b[32m",),
        ),
    ),
)
def test_render_version_diff_colors_by_appearance(
    monkeypatch, align_columns, os_appearance, present, absent
):
    """Package lines carry the version-diff colors with `ansi=true`.

    The colors match the appearance. The prefix gray is constant and non-package lines
    stay free of escape codes.
    """
    _pin_plugin_env(monkeypatch, align_columns, os_appearance=os_appearance)
    output = MPMPlugin().render(_outdated_fixture())

    package_lines = [line for line in output.splitlines() if "ansi=true" in line]
    # 2 packages, each rendered twice (terminal and alternate menu entries).
    assert len(package_lines) == 4
    for line in package_lines:
        assert f"\x1b[38;5;{VERSION_PREFIX_COLOR}m" in line
        assert "\x1b[0m" in line
        for code in present:
            assert code in line
        for code in absent:
            assert code not in line

    for line in output.splitlines():
        if "ansi=true" not in line:
            assert "\x1b[" not in line


@pytest.mark.parametrize(
    ("old", "new", "expected"),
    (
        # Homebrew's `version,revision` cask pair, the 50-character row that
        # blanked its own target version in a real menu.
        pytest.param(
            "1.49585.0,41ad1dff5275eedc8af25989f59f33c5efe14063",
            "1.52386.4,5078b3dcabffbffb717315a5f9a0e552c9ca54d6",
            ("1.49585.0,41ad1df…", "1.52386.4,5078b3d…"),
            id="cask-revision-pair",
        ),
        # A Neovim plugin pinned by commit: 40 characters diverging at the first.
        pytest.param(
            "016802de402556da54c36bd7359b441266b01cdd",
            "5cb0114e6242625db56dd6440e945ed1ece10bc7",
            ("016802de402556da5…", "5cb0114e6242625db…"),
            id="commit-sha",
        ),
        # A Julia build triple, where the platform tail is the shared noise.
        pytest.param(
            "1.10.11+0.aarch64.apple.darwin14",
            "1.12.6+0.aarch64.apple.darwin14",
            ("1.10.11+0.aarch64…", "1.12.6+0.aarch64.…"),
            id="build-triple",
        ),
        # Both sides over the cap. They must come back cut the same way, or the
        # column stops lining up, one side head-elided beside one tail-cut.
        pytest.param(
            "5.0.0~beta1-0ubuntu7",
            "5.0.2-0ubuntu1~26.04.1",
            ("5.0.0~beta1-0ubun…", "5.0.2-0ubuntu1~26…"),
            id="both-sides-capped",
        ),
        # A separator-free pair long enough to fill the budget on its own, whose
        # divergence sits past the cap: the tail is what has to show.
        pytest.param(
            "a" * 20 + "X1",
            "a" * 20 + "X2",
            ("…" + "a" * 15 + "X1", "…" + "a" * 15 + "X2"),
            id="no-separator-late-divergence",
        ),
        # A rebuild differing only in its last character. Cutting the tail would
        # render both sides alike, so the shared head is what gives way.
        pytest.param(
            "2.6.0-2.suse1699.10",
            "2.6.0-2.suse1699.11",
            ("2.6.0-2.suse16….10", "2.6.0-2.suse16….11"),
            id="late-divergence",
        ),
        # The longest version a person reads in the survey, and a plain pair:
        # both sit under the cap and come back untouched.
        pytest.param(
            "152.0.7977.82-1.1",
            "152.0.7977.82-1.2",
            ("152.0.7977.82-1.1", "152.0.7977.82-1.2"),
            id="longest-untouched",
        ),
        pytest.param("0.12.11", "0.12.13", ("0.12.11", "0.12.13"), id="plain-semver"),
    ),
)
def test_elide_versions(old, new, expected):
    """A capped pair stays within the cap, and stays distinguishable."""
    elided = elide_versions(old, new, MAX_VERSION_WIDTH)
    assert elided == expected
    assert max(len(version) for version in elided) <= MAX_VERSION_WIDTH
    assert elided[0] != elided[1]


def test_elide_versions_keeps_the_diff_boundary():
    """The `…` lands where the gray prefix hands over to the colored suffix.

    The elision and {func}`bar_plugin.diff_versions` then agree on one split point.
    """
    old, new = elide_versions("1.0.0+build.20260101", "1.0.0+build.20260102", 16)
    assert (old, new) == ("1.0.0+….20260101", "1.0.0+….20260102")
    # The whole diverging token survives on both sides, so the eye lands on the
    # one character that differs.
    assert old.endswith(".20260101")
    assert new.endswith(".20260102")


@pytest.mark.parametrize("swiftbar", (True, False))
def test_render_caps_version_cells(monkeypatch, swiftbar):
    """An over-long version is elided in the menu line.

    SwiftBar alone gets the tooltip holding what was dropped.
    """
    _pin_plugin_env(monkeypatch, align_columns=True)
    if swiftbar:
        monkeypatch.setenv("SWIFTBAR", "1")
    full_old = "1.49585.0,41ad1dff5275eedc8af25989f59f33c5efe14063"
    full_new = "1.52386.4,5078b3dcabffbffb717315a5f9a0e552c9ca54d6"
    fixture = _outdated_fixture()
    fixture["fakemanager"]["packages"][0]["installed_version"] = full_old
    fixture["fakemanager"]["packages"][0]["latest_version"] = full_new

    output = MPMPlugin().render(fixture)

    lines = [line for line in strip_ansi(output).splitlines() if "ansi=true" in line]
    assert lines
    # Widest package name of the fixture, its spacer, two capped version cells
    # and the arrow between them. The `--` nesting a row in its manager's
    # section is host syntax, not rendered text.
    widest = len("another-long-package") + 2 + MAX_VERSION_WIDTH + 3 + MAX_VERSION_WIDTH
    for line in lines:
        label = line.split(" | ")[0].removeprefix("--")
        assert full_old not in label
        assert len(label) <= widest
    capped = [line for line in lines if VERSION_ELLIPSIS in line.split(" | ")[0]]
    # The capped package, rendered as a terminal entry and an alternate one.
    assert len(capped) == 2
    for line in capped:
        assert ("1.49585.0,41ad1df…" in line) and ("1.52386.4,5078b3d…" in line)
        expected_tooltip = f'tooltip="{full_old} → {full_new}"'
        assert (expected_tooltip in line) is swiftbar
    # The pair already under the cap carries no tooltip.
    for line in set(lines) - set(capped):
        assert "tooltip=" not in line


@pytest.mark.parametrize(
    ("value", "capped"),
    (("0", False), ("1", False), ("24", True), ("not-a-number", True)),
)
def test_render_version_cap_is_configurable(monkeypatch, value, capped):
    """`VAR_MAX_VERSION_WIDTH` overrides the cap.

    A width leaving no room for the ellipsis turns it off, and a value that is not a
    number falls back to the default.
    """
    _pin_plugin_env(monkeypatch, align_columns=True)
    monkeypatch.setenv("VAR_MAX_VERSION_WIDTH", value)
    fixture = _outdated_fixture()
    fixture["fakemanager"]["packages"][0]["installed_version"] = "1.0." + "a" * 30
    fixture["fakemanager"]["packages"][0]["latest_version"] = "1.0." + "b" * 30

    output = strip_ansi(MPMPlugin().render(fixture))
    assert (VERSION_ELLIPSIS in output) is capped


def test_render_table_alignment_survives_ansi(monkeypatch):
    """Column alignment is computed on visible widths, not raw string lengths."""
    _pin_plugin_env(monkeypatch, align_columns=True)
    output = MPMPlugin().render(_outdated_fixture())

    arrow_lines = [line for line in strip_ansi(output).splitlines() if "→" in line]
    assert len(arrow_lines) == 4
    assert len({line.index("→") for line in arrow_lines}) == 1
    assert len({line.index(" | ") for line in arrow_lines}) == 1


def test_render_elides_long_payload_versions(monkeypatch):
    """A version pair past the cap is elided, each token within the cap."""
    _pin_plugin_env(monkeypatch, align_columns=True)
    payload = _outdated_fixture()
    payload["fakemanager"]["packages"][0] |= {
        "installed_version": "1:4.16.0-2+really2.41.3-3ubuntu2",
        "latest_version": "1:4.16.0-2+really2.41.3-3ubuntu2.2",
    }

    rendered = strip_ansi(MPMPlugin().render(payload))

    elided = [token for token in rendered.split() if VERSION_ELLIPSIS in token]
    assert elided
    for token in elided:
        assert len(token) <= MAX_VERSION_WIDTH


def test_render_reads_an_unknown_installed_version(monkeypatch):
    """A `null` installed version, which `mpm` reports when it cannot read one."""
    _pin_plugin_env(monkeypatch, align_columns=True)
    payload = _outdated_fixture()
    payload["fakemanager"]["packages"][0]["installed_version"] = None

    rendered = strip_ansi(MPMPlugin().render(payload))

    assert "? → 8.3.0" in rendered


def test_render_sanitizes_error_lines(monkeypatch):
    """ANSI codes from a manager's output are stripped from error lines.

    Error lines are marked `ansi=false`, which would render the codes as raw text.
    """
    _pin_plugin_env(monkeypatch, align_columns=True)
    output = MPMPlugin().render(
        _outdated_fixture(errors=["\x1b[31mboom\x1b[0m went wrong"]),
    )

    error_lines = [line for line in output.splitlines() if "boom" in line]
    assert error_lines
    for line in error_lines:
        assert "ansi=false" in line
        assert "\x1b[" not in line


@pytest.mark.parametrize(
    ("is_swiftbar", "group_by_manager", "align_columns", "outdated", "expected"),
    (
        # Xbar renders neither parameter, so the count stays in the label.
        (False, False, True, True, "fakemanager - 2 packages | font=Menlo size=12"),
        (False, True, True, True, "fakemanager - 2 packages | font=Menlo size=12"),
        (False, False, False, True, "2 outdated Fake Manager packages |"),
        # SwiftBar moves the count to a native badge.
        (True, False, True, True, "fakemanager | font=Menlo size=12 badge=2"),
        (True, False, False, True, "Fake Manager | badge=2"),
        # And folds the section into an accordion once the grouped layout gave
        # it the children to fold.
        (True, True, True, True, "fakemanager | font=Menlo size=12 badge=2 fold=true"),
        # A zero count earns no badge, the section being proof enough that the
        # manager was queried.
        (True, False, True, False, "fakemanager | font=Menlo size=12"),
        (True, True, True, False, "fakemanager | font=Menlo size=12 fold=true"),
    ),
)
def test_render_section_header(
    monkeypatch, is_swiftbar, group_by_manager, align_columns, outdated, expected
):
    """The section header carries a count badge and a toggle on SwiftBar.

    The badge is actionable and the toggle an accordion. Everywhere else, the header
    carries the labelled count.
    """
    _pin_plugin_env(monkeypatch, align_columns=align_columns)
    monkeypatch.setenv("VAR_GROUP_BY_MANAGER", str(group_by_manager))
    if is_swiftbar:
        monkeypatch.setenv("SWIFTBAR", "1")

    data = _outdated_fixture()
    if not outdated:
        data["fakemanager"]["packages"] = []

    # The menu bar line, a separator, the invitation and the section separator
    # precede the header.
    assert MPMPlugin().render(data).splitlines()[4] == expected


@pytest.mark.parametrize(
    ("hide", "errors", "renders"),
    (
        # Nothing to report, but the icon is kept by default.
        (False, [], True),
        (True, [], False),
        # An error is a report of its own: hiding it would bury a broken manager.
        (True, ["boom"], True),
    ),
)
def test_render_hides_when_up_to_date(monkeypatch, hide, errors, renders):
    """An empty rendering is produced only when asked and with nothing to say.

    An empty rendering is what makes the host drop the menu bar icon.
    """
    _pin_plugin_env(monkeypatch, align_columns=True)
    monkeypatch.setenv("VAR_ALWAYS_VISIBLE", str(not hide))

    output = MPMPlugin().render({
        "fakemanager": {
            "id": "fakemanager",
            "name": "Fake Manager",
            "packages": [],
            "errors": errors,
        },
    })

    # Whitespace would not do: the host keys the icon on a strictly empty output.
    assert bool(output) is renders


@pytest.mark.parametrize(
    ("stdout", "hide", "prints", "reports_error"),
    (
        # A run that prints no JSON fails, whatever the user asked to hide.
        ("", False, True, True),
        ("", True, True, True),
        ("not JSON", False, True, True),
        # An empty report shows the up-to-date icon, unless the user asked to
        # hide it: producing nothing at all is what makes the host hide the
        # plugin, so not even the About footer may slip out.
        ("{}", False, True, False),
        ("{}", True, False, False),
    ),
)
def test_plugin_empty_report(monkeypatch, capsys, stdout, hide, prints, reports_error):
    """An `mpm` printing no JSON is a failure to report, an empty one is not."""
    monkeypatch.delenv("SWIFTBAR", raising=False)
    monkeypatch.setenv("VAR_ALWAYS_VISIBLE", str(not hide))
    monkeypatch.setattr(bar_plugin, "run", _fake_run(stdout))

    _plugin_with_mpm().print_menu()

    out = capsys.readouterr().out
    assert ("❗️" in out) is reports_error
    assert bool(out) is prints


@pytest.mark.parametrize(
    ("returncode", "stderr", "reports_error"),
    (
        # A `--verbosity INFO` from VAR_MPM_OPTIONS logs a successful run.
        (0, "info: Selected managers: platform defaults.\n", False),
        (2, "critical: No manager selected.\n", True),
    ),
)
def test_plugin_failure_reads_the_exit_code(
    monkeypatch, capsys, returncode, stderr, reports_error
):
    """A refresh fails on the exit code of `mpm`, whatever it wrote to `<stderr>`.

    A log line never hides the package list.
    """
    monkeypatch.delenv("SWIFTBAR", raising=False)
    monkeypatch.setenv("VAR_ALWAYS_VISIBLE", "true")
    listing = "\U0001f4e6✓ | dropdown=false"
    monkeypatch.setattr(
        bar_plugin, "run", _fake_run("{}", returncode=returncode, stderr=stderr)
    )

    _plugin_with_mpm().print_menu()

    out = capsys.readouterr().out
    assert ("❗️" in out) is reports_error
    assert (listing in out) is not reports_error
    assert (stderr.strip() in out) is reports_error


def test_plugin_options_reach_every_call(monkeypatch):
    """`VAR_MPM_OPTIONS` lands between the plugin options and the subcommand.

    It does so on the sync and outdated calls, keeps its case, and never reaches the
    version probe.
    """
    _pin_plugin_env(monkeypatch, align_columns=True)
    monkeypatch.setenv("VAR_MPM_OPTIONS", "--verbosity INFO --no-cpan")
    calls: list[tuple[str, ...]] = []
    monkeypatch.setattr(bar_plugin, "run", _fake_run(calls=calls))
    plugin = _plugin_with_mpm()

    plugin.print_menu()
    assert [args[-1] for args in calls] == ["sync", "outdated"]
    for args, subcommand in zip(calls, ("sync", "outdated")):
        cut = args.index(subcommand)
        assert args[cut - 3 : cut] == ("--verbosity", "INFO", "--no-cpan")
        # The plugin's own verbosity comes first, so the user's wins in click.
        assert args.index("--verbosity") < cut - 3
    # The JSON payload the menu is drawn from.
    outdated_call = calls[1]
    json_option = outdated_call.index("--table-format")
    assert outdated_call[json_option + 1] == "json"
    assert json_option < outdated_call.index("--no-cpan")

    calls.clear()
    plugin.check_mpm(("/somewhere/mpm",))
    assert calls == [("/somewhere/mpm", "--no-color", "--version")]


@pytest.mark.parametrize(
    ("version", "passes"),
    [
        pytest.param((7, 9, 9), False, id="older"),
        pytest.param((8, 0, 0), True, id="gate"),
        pytest.param((9, 1, 0), True, id="newer"),
        pytest.param(None, False, id="unknown"),
    ],
)
def test_plugin_shell_env_follows_the_mpm_version(monkeypatch, version, passes):
    """`--shell-env` reaches the sync and outdated calls of an `mpm` that has it.

    It goes right after the command and ahead of `VAR_MPM_OPTIONS`, and never reaches an
    older one.
    """
    _pin_plugin_env(monkeypatch, align_columns=True)
    monkeypatch.setenv("VAR_MPM_OPTIONS", "--no-shell-env")
    calls: list[tuple[str, ...]] = []
    monkeypatch.setattr(bar_plugin, "run", _fake_run(calls=calls))

    _plugin_with_mpm(version=version).print_menu()
    assert [args[-1] for args in calls] == ["sync", "outdated"]
    for args in calls:
        assert (args[1] == "--shell-env") is passes
        assert args.count("--shell-env") == int(passes)
        # The user's opt-out lands after the plugin's own option.
        assert args.index("--no-shell-env") > args.index("--verbosity")


def test_action_cli_carries_the_options(monkeypatch):
    """The upgrade commands of the menu carry the options of the `mpm` calls."""
    _pin_plugin_env(monkeypatch, align_columns=True)
    monkeypatch.setenv("VAR_MPM_OPTIONS", "--dry-run")
    action_cli = _plugin_with_mpm().action_cli
    assert action_cli[1] == "--shell-env"
    assert action_cli[-1] == "--dry-run"


def test_action_cli_resolves_the_program(monkeypatch):
    """A bare program name becomes an absolute path.

    A host starts an action with the `launchd` `PATH` alone, which a bare `uv` or
    `python3` is not on.
    """
    _pin_plugin_env(monkeypatch, align_columns=True)
    program = Path(sys.executable).name
    monkeypatch.setenv("PATH", str(Path(sys.executable).parent))
    action_cli = _plugin_with_mpm(args=(program, "--frozen")).action_cli
    assert Path(action_cli[0]).is_absolute()
    assert Path(action_cli[0]).name == program
    assert action_cli[1] == "--frozen"


@pytest.mark.parametrize(
    ("version", "isolated"),
    (((8, 3, 0), True), ((8, 2, 9), False)),
)
def test_action_cli_isolates_a_module_run(monkeypatch, version, isolated):
    """`-P` reaches a `python -m` action of an `mpm` that needs Python 3.11 only."""
    _pin_plugin_env(monkeypatch, align_columns=True)
    plugin = _plugin_with_mpm(
        args=(sys.executable, "-m", "meta_package_manager"), version=version
    )
    assert (plugin.action_cli[1] == "-P") is isolated
    assert plugin.action_cli[1 + isolated : 3 + isolated] == (
        "-m",
        "meta_package_manager",
    )


def test_action_cli_ignores_the_spawn_directory(monkeypatch, tmp_path):
    """A menu action imports the installed `mpm`, wherever it is spawned from.

    `-m` prepends the working directory to `sys.path`, so an action started
    from a source checkout would import that tree, with the dependencies the
    installed version pinned.
    """
    _pin_plugin_env(monkeypatch, align_columns=True)
    decoy = tmp_path / "meta_package_manager"
    decoy.mkdir()
    (decoy / "__init__.py").write_text(
        'raise SystemExit("decoy imported")',
        encoding="UTF-8",
    )
    plugin = _plugin_with_mpm(
        args=(sys.executable, "-m", "meta_package_manager"), version=(8, 3, 1)
    )

    process = subprocess.run(
        (*plugin.action_cli, "--version"),
        capture_output=True,
        cwd=tmp_path,
        encoding="UTF-8",
        check=False,
    )

    assert "decoy imported" not in process.stderr
    assert process.returncode == 0
    assert "mpm, version" in process.stdout


@pytest.mark.parametrize(
    ("version", "target"),
    (
        ((9, 9, 9), "pkg:npm/%40babel/core"),
        # An `mpm` older than the first release whose own actions named a
        # pURL gets the bare package ID.
        ((7, 9, 9), "@babel/core"),
    ),
)
def test_actions_tie_each_upgrade_to_its_manager(monkeypatch, version, target):
    """An upgrade command names its package with a pURL of the section manager.

    `mpm` then upgrades it without first looking for it in the installed packages.
    """
    _pin_plugin_env(monkeypatch, align_columns=True)
    data = _plugin_with_mpm(version=version).add_upgrade_cli({
        "npm": {"packages": [{"id": "@babel/core"}]},
    })
    upgrade_cli = data["npm"]["packages"][0]["upgrade_cli"]
    assert [param.partition("=")[2] for param in upgrade_cli.split(" ")[-3:]] == [
        "--npm",
        "upgrade",
        target,
    ]
    upgrade_all_cli = data["npm"]["upgrade_all_cli"]
    assert [param.partition("=")[2] for param in upgrade_all_cli.split(" ")[-3:]] == [
        "--npm",
        "upgrade",
        "--all",
    ]


@pytest.mark.parametrize(
    ("swiftbar", "host"),
    (
        (False, "Xbar"),
        (True, "SwiftBar"),
    ),
)
def test_plugin_about_footer(monkeypatch, capsys, swiftbar, host):
    """The footer names both halves of the install and the CLI behind them."""
    if swiftbar:
        monkeypatch.setenv("SWIFTBAR", "true")
        monkeypatch.setenv("SWIFTBAR_VERSION", "2.1.0")
    else:
        monkeypatch.delenv("SWIFTBAR", raising=False)
    monkeypatch.setenv("VAR_ALWAYS_VISIBLE", "true")
    monkeypatch.setattr(bar_plugin, "run", _fake_run())

    plugin = _plugin_with_mpm(release="9.9.9.dev0+abc1234")
    plugin.print_menu()

    out = capsys.readouterr().out
    assert f"--Meta Package Manager ({host} plugin) {plugin.plugin_version}" in out
    # The release as printed, suffix included: the numeric tuple beside it
    # would report this development build as a plain 9.9.9.
    assert "--mpm 9.9.9.dev0+abc1234" in out
    assert "--/somewhere/mpm" in out
    assert f"href={bar_plugin.PLUGIN_DOCS_URL}" in out


@pytest.mark.parametrize(
    ("swiftbar_version", "runnable", "stdout"),
    (
        pytest.param("2.1.0", True, json.dumps(_outdated_fixture()), id="packages"),
        pytest.param("2.1.0", True, "not JSON", id="mpm-fails"),
        pytest.param("2.1.0", False, "{}", id="mpm-missing"),
        pytest.param("2.0.0", True, "{}", id="host-too-old"),
    ),
)
def test_plugin_invitation_opens_every_menu(
    monkeypatch, capsys, swiftbar_version, runnable, stdout
):
    """The first row of each menu invites to switch to mpm.app, error menus too."""
    _pin_plugin_env(monkeypatch, align_columns=True)
    monkeypatch.setenv("SWIFTBAR", "true")
    monkeypatch.setenv("SWIFTBAR_VERSION", swiftbar_version)
    monkeypatch.setenv("VAR_ALWAYS_VISIBLE", "true")
    monkeypatch.setattr(bar_plugin, "run", _fake_run(stdout))
    plugin = _plugin_with_mpm()
    if not runnable:
        plugin.__dict__["best_mpm"] = bar_plugin.Candidate(
            ("/somewhere/mpm",), False, False, None, "mpm not found", ""
        )

    plugin.print_menu()

    lines = capsys.readouterr().out.splitlines()
    first_row = lines[lines.index("---") + 1]
    assert first_row.startswith(
        f"{bar_plugin.APP_INVITATION} | href={bar_plugin.APP_URL}"
    )
    assert sum(bar_plugin.APP_INVITATION in line for line in lines) == 1


def _capture_driver():
    """Load `docs/bar_screenshots_update.py` by path, `docs` being no package."""
    spec = importlib.util.spec_from_file_location(
        "bar_screenshots_update",
        PROJECT_ROOT / "docs" / "bar_screenshots_update.py",
    )
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_captures_are_referenced_by_the_docs():
    """Each capture is shown on the plugin's page, and none is an orphan.

    The twin of the GNOME extension's check, with the same scale rule: a
    capture shown through an image directive carries the reciprocal of the
    display scale, or it renders at twice the size of everything else, while a
    card sizes its image to the card and needs none.
    """
    driver = _capture_driver()
    page = (PROJECT_ROOT.parent / "docs" / "app" / "bar-plugin.md").read_text(
        encoding="UTF-8"
    )
    produced = {path for shot in driver.SHOTS for path in shot.paths}
    for path in produced:
        assert f"assets/{path.name}" in page, path.name
    images = re.findall(
        r"^```\{image\} \.\./assets/(?:swiftbar|xbar)-", page, re.MULTILINE
    )
    assert page.count(f":scale: {100 // driver.DISPLAY_SCALE}") == len(images)
    # The same globs the capture workflow stages, so a committed file the driver
    # no longer produces is reported here rather than lingering.
    assets = PROJECT_ROOT.parent / "docs" / "assets"
    committed = set(assets.glob("swiftbar-*.png")) | set(assets.glob("xbar-*.png"))
    assert committed <= produced


def test_capture_workflow_downloads_each_host():
    """The workflow downloads the release zip that the driver looks for, per host."""
    driver = _capture_driver()
    workflow = (
        PROJECT_ROOT.parent / ".github" / "workflows" / "bar-plugin-screenshots.yaml"
    ).read_text(encoding="UTF-8")
    folder = re.escape('"${RUNNER_TEMP}/hosts"')
    for host in (driver.SWIFTBAR, driver.XBAR):
        command = (
            rf"gh release download v\S+ --repo {re.escape(host.repo)}"
            rf" --pattern '{re.escape(host.archive)}' --dir {folder}"
        )
        assert re.search(command, workflow), host.name
    assert re.search(rf"--hosts {folder}", workflow)


@pytest.mark.parametrize(
    ("pinned", "recorded", "error"),
    (
        pytest.param(None, "apples", None, id="recorded"),
        pytest.param("apples", None, None, id="pinned"),
        pytest.param(None, "pears", "digest is", id="recorded-mismatch"),
        pytest.param(None, None, "records no digest", id="unrecorded"),
        pytest.param("pears", "apples", "digest is", id="pinned-wins"),
    ),
)
def test_release_archive_checks_its_digest(
    monkeypatch, tmp_path, pinned, recorded, error
):
    """A release zip passes only with the digest pinned for it, or else recorded."""
    driver = _capture_driver()
    archive = tmp_path / "SwiftBar.v9.9.9.b1.zip"
    archive.write_bytes(b"apples")

    def sha256(content: str) -> str:
        return hashlib.sha256(content.encode()).hexdigest()

    # An older release whose zip matches the same glob, with another digest.
    pages = [
        [
            {"assets": [{"name": archive.name, "digest": None}]},
            {"assets": [{"name": "SwiftBar.v9.9.8.b0.zip", "digest": "sha256:0"}]},
        ]
    ]
    if recorded:
        pages[0][0]["assets"][0]["digest"] = f"sha256:{sha256(recorded)}"
    monkeypatch.setattr(driver, "HOSTS", tmp_path)
    monkeypatch.setattr(
        driver, "PINNED_DIGESTS", {archive.name: sha256(pinned)} if pinned else {}
    )
    monkeypatch.setattr(
        driver,
        "run",
        lambda argv, **_: subprocess.CompletedProcess(argv, 0, json.dumps(pages), ""),
    )
    if error:
        with pytest.raises(RuntimeError, match=error):
            driver.release_archive(driver.SWIFTBAR)
    else:
        assert driver.release_archive(driver.SWIFTBAR) == archive


def _invocation_matrix(*iterables):
    """Pre-compute a matrix of all possible options for invocation."""
    for args in product(*iterables):
        yield args_cleanup(args)


def _shell_invocation_matrix():
    """Pre-compute a matrix of all possible options used for shell invocation.

    See the list of shell supported by SwiftBar at:
    https://github.com/swiftbar/SwiftBar/commit/366695d594884fe141bc1752ab0f25d2c43334fa

    Returns
    -------
    ```{code-block} python
    (
        ("bash", "-c"),
        ("bash", "--login", "-c"),
        ("/bin/bash", "-c"),
        ("/bin/bash", "--login", "-c"),
        ("zsh", "-c"),
        ("zsh", "--login", "-c"),
        ("/bin/zsh", "-c"),
        ("/bin/zsh", "--login", "-c"),
        ("/usr/bin/env", "bash", "-c"),
        ("/usr/bin/env", "bash", "--login", "-c"),
        ("/usr/bin/env", "/bin/bash", "-c"),
        ("/usr/bin/env", "/bin/bash", "--login", "-c"),
        ("/usr/bin/env", "zsh", "-c"),
        ("/usr/bin/env", "zsh", "--login", "-c"),
        ("/usr/bin/env", "/bin/zsh", "-c"),
        ("/usr/bin/env", "/bin/zsh", "--login", "-c"),
        None,
    )
    ```
    """
    return list(
        _invocation_matrix(
            # Env prefixes.
            (None, "/usr/bin/env"),
            # Naked and full binary paths.
            ("bash", "/bin/bash", "zsh", "/bin/zsh"),
            # Options.
            ("-c", ("--login", "-c")),
        )
    ) + [None]


def _python_invocation_matrix():
    """Pre-compute a matrix of all possible options used for python invocation.

    Returns
    -------
    ```{code-block} python
    (
        ("python",),
        ("python3",),
        ("/usr/bin/env", "python"),
        ("/usr/bin/env", "python3"),
    )
    ```
    """
    return _invocation_matrix(
        # Env prefixes.
        (None, "/usr/bin/env"),
        # Binary paths
        ("python", "python3"),
    )


shell_args = pytest.mark.parametrize(
    "shell_args",
    tuple(
        pytest.param(p, id=" ".join(args_cleanup(p)))
        for p in _shell_invocation_matrix()
    ),
)


shell_python_args = pytest.mark.parametrize(
    "shell_args,python_args",
    tuple(
        pytest.param(s_args, p_args, id=" ".join(args_cleanup(s_args, p_args)))
        for s_args, p_args in product(
            _shell_invocation_matrix(), _python_invocation_matrix()
        )
    ),
)


def _subcmd_args(
    invoke_args: tuple[str, ...] | None, *subcmd_args: str
) -> tuple[str, ...]:
    """Clean up args, and join `subcmd_args` into a string after a `-c`.

    The join happens if `invoke_args` is defined and its last argument is `-c`.
    """
    raw_args: list[str] = []
    if invoke_args:
        raw_args.extend(invoke_args)
        if invoke_args[-1] == "-c":
            subcmd_args = (" ".join(subcmd_args),)
    raw_args.extend(subcmd_args)
    return args_cleanup(raw_args)


# The plugin suite drives mpm end-to-end and needs at least one live package
# manager on the host. The marker makes `-m "not integration"` skip it.
@pytest.mark.integration
@unless_macos
class TestBarPlugin:
    common_checklist: ClassVar[list] = [
        # Menubar line. Required.
        (r"(🎁↑\d+|📦✓)( ⚠️\d+)? \| dropdown=false$", True),
        # Submenus and sections marker. Required.
        (r"-{3,5}$", True),
        # Upgrade all line.
        # XXX Upgrade all line is not required, as it may be skipped in the
        # final rendering of the plugin if no outdated packages are found:
        #     📦✓ ⚠️1 | dropdown=false
        #     ---
        #     brew - 0 package | font=Menlo size=12
        #     ---
        #     cask - 0 package | font=Menlo size=12
        #     ...
        (
            (
                r"(--)?🆙 Upgrade all \S+ packages? \| shell=\S+( param\d+=\S+)+ "
                r"refresh=true terminal=(true|false alternate=true)$"
            ),
            False,
        ),
        # Error line. Optional.
        (
            (
                r"(--)?.+ \| font=[Mm]enlo size=12 color=red trim=false "
                r"ansi=false emojize=false( symbolize=false)?$"
            ),
            False,
        ),
        # Invitation to switch to mpm.app. Required: it opens any menu that
        # renders at all, and these runs all render one.
        (rf"{re.escape(bar_plugin.APP_INVITATION)} \| href=\S+( .+)?$", True),
        # About footer. Every one of its rows is required: the footer closes
        # any menu that renders at all.
        (r"About \|( .+)?$", True),
        (r"--Meta Package Manager \((SwiftBar|Xbar) plugin\) \S+ \|( .+)?$", True),
        (r"--mpm (\S+|not found) \|( .+)?$", True),
        # The resolved mpm command, the one About row carrying a path.
        (r"--[^|]+ \| font=[Mm]enlo size=12$", True),
        (r"--Documentation \| href=\S+( .+)?$", True),
    ]

    def _plugin_output_checks(self, checklist, extra_env: TEnvVars | None = None):
        """Run the plugin script and check its output against the checklist.

        The ambient color knobs (`NO_COLOR`, `LLM`, `TERM=dumb`, ...) are
        scrubbed from the subprocess environment so the run reflects a real
        bar app launch: exported by the developer shell or the CI runner,
        they would otherwise disable the version-diff colors of the menu.
        """
        env = {**os.environ, **(extra_env or {})}
        for var in (*COLOR_ENVVARS, "TERM"):
            env.pop(var, None)
        process = subprocess.run(
            bar_plugin.__file__,
            capture_output=True,
            encoding="utf-8",
            env=cast("subprocess._ENV", env),
            check=False,
        )

        assert not process.stderr
        assert process.returncode == 0

        checks = checklist + self.common_checklist

        match_counter = Counter()  # type: ignore[var-annotated]

        for line in process.stdout.splitlines():
            # The line is expected to match at least one regex.
            matches = False
            for index, (regex, _) in enumerate(checks):
                if re.match(regex, line):
                    matches = True
                    match_counter[index] += 1
                    break
            if not matches:
                print(process.stdout)
                msg = f"plugin output line {line!r} did not match any regex."
                raise Exception(msg)  # noqa: TRY002

        # Check all required regex did match at least once.
        for index, (regex, required) in enumerate(checks):
            if required and not match_counter[index]:
                print(process.stdout)
                msg = f"{regex!r} regex did not match any plugin output line."
                raise Exception(msg)  # noqa: TRY002

        # A package line declaring ansi=true must back it with actual escape
        # codes: the version-diff colors survive the pipe the host reads the
        # plugin through. Opportunistic, as the host may have no outdated
        # package to render.
        for line in process.stdout.splitlines():
            if "ansi=true" in line and "→" in line:
                assert "\x1b[" in line

    @pytest.mark.xdist_group(name="avoid_concurrent_plugin_runs")
    @pytest.mark.parametrize("group_by_manager", (True, False, None))
    @pytest.mark.parametrize("align_columns", (True, False, None))
    def test_rendering(self, group_by_manager, align_columns):
        extra_checks: list[tuple[str, bool]] = []
        # XXX Package upgrade line is not required, as it may be skipped in the
        # final rendering of the plugin if no outdated packages are found:
        #     📦✓ ⚠️1 | dropdown=false
        #     ---
        #     brew - 0 package | font=Menlo size=12
        #     ---
        #     cask - 0 package | font=Menlo size=12
        #     ...
        if align_columns is False:
            extra_checks.extend(
                (
                    # Package manager section header.
                    (r"(⚠️ )?\d+ outdated .+ packages?", True),
                    # Package upgrade line.
                    (
                        (
                            r"(--)?[\S ]+ \S+ → \S+ \| shell=\S+( param\d+=\S+)+ "
                            r"ansi=true refresh=true "
                            r"terminal=(true|false alternate=true)$"
                        ),
                        False,
                    ),
                ),
            )
        # Default case is VAR_ALIGN_COLUMNS=true.
        else:
            extra_checks.extend(
                (
                    # Package manager section header.
                    (r"(⚠️ )?\S+ - \d+ packages?\s+\| font=[Mm]enlo size=12", True),
                    # Package upgrade line.
                    (
                        (
                            r"(--)?[\S ]+\s+\S+ → \S+\s+\| shell=\S+( param\d+=\S+)+ "
                            r"font=[Mm]enlo size=12 ansi=true refresh=true "
                            r"terminal=(true|false alternate=true)?$"
                        ),
                        False,
                    ),
                ),
            )

        extra_env = {}
        if group_by_manager is not None:
            extra_env["VAR_GROUP_BY_MANAGER"] = str(group_by_manager)
        if align_columns is not None:
            extra_env["VAR_ALIGN_COLUMNS"] = str(align_columns)

        self._plugin_output_checks(extra_checks, extra_env=extra_env)

    @pytest.mark.xdist_group(name="avoid_concurrent_plugin_runs")
    @shell_args
    def test_plugin_shell_invocation(self, shell_args):
        """Test execution of plugin on different shells.

        Do not execute the complete search for outdated packages, just stop at searching
        for the mpm executable and extract its version.
        """
        process = subprocess.run(
            _subcmd_args(shell_args, bar_plugin.__file__, "--search-mpm"),
            capture_output=True,
            encoding="utf-8",
            check=False,
        )

        assert not process.stderr
        assert process.returncode == 0
        assert process.stdout
        for line in process.stdout.splitlines():
            assert re.match(
                r"^.+ \| runnable: \S+ \| up to date: \S+"
                r" \| version: .+ \| error: .*$",
                line,
            )

    @shell_python_args
    def test_python_shell_invocation(self, shell_args, python_args):
        """Every Python shell invocation is configured and fits the plugin."""
        process = subprocess.run(
            _subcmd_args(shell_args, *python_args, "--version"),
            capture_output=True,
            encoding="utf-8",
            check=False,
        )

        assert not process.stderr
        assert process.stdout
        assert process.returncode == 0

        # The numeric part only, to account for a pre-release like `3.12.0a4`.
        # The bar plugin itself must run on macOS system Python (3.9+), even though
        # mpm requires 3.11+. The check_mpm() runnability test catches the gap.
        python_version = process.stdout.split()[1]
        numbers = re.match(r"(\d+)\.(\d+)", python_version)
        assert numbers
        assert tuple(map(int, numbers.groups())) >= (3, 9), f"{python_version} >= 3.9"
