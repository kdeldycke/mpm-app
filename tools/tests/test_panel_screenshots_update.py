"""Tests of `panel_screenshots_update` that need no Swift build.

The renders of the Settings and of the panel, and the desktop capture, run the
app against a stand-in `mpm`, so it must answer each call that the app makes. The
tests run it under `sh`, from a synthetic `vendor/mpm.json`. The other tests check
the list of the pictures, and the packages that the stand-in reports.
"""

from __future__ import annotations

import json
import os
import re
import stat
import subprocess
from pathlib import Path

import pytest
from panel_screenshots_update import (
    ASSETS,
    BANNER_RENDER,
    CONFIGURATION_ERROR,
    FAILED,
    FAILED_REPORT,
    FIXTURE,
    MANAGERS_FIXTURE,
    OUTCOMES_REPORT,
    POINTER_RENDERS,
    RENDERS,
    ROOT,
    TOUCH_TARGETS,
    UPGRADE_REPORT,
    UPGRADE_TRANSCRIPTS,
    UPGRADED,
    upgrade_answers,
    write_stand_in,
)

TYPE_CHECKING = False
if TYPE_CHECKING:
    from collections.abc import Mapping, Sequence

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


@pytest.fixture
def upgrade_environment(tmp_path: Path, listings: dict[str, Path]) -> dict[str, str]:
    """Name the listings, the report, the marker and the gate of an upgrade.

    Only the report and the later listing exist.
    """
    report = tmp_path / "report.json"
    report.write_text('{"orchard": {"packages": []}}\n', encoding="UTF-8")
    after = tmp_path / "outdated-after.json"
    after.write_text('{"apple": "1.2.4"}\n', encoding="UTF-8")
    return {
        "FAKE_MPM_OUTDATED": str(listings["outdated"]),
        "FAKE_MPM_MANAGERS": str(listings["managers"]),
        "FAKE_MPM_OUTDATED_AFTER": str(after),
        "FAKE_MPM_UPGRADE_REPORT": str(report),
        "FAKE_MPM_UPGRADED": str(tmp_path / "upgraded"),
        "FAKE_MPM_GATE": str(tmp_path / "gate"),
    }


UPGRADE = ("--table-format", "json", "--no-color", "--npm", "upgrade", "typescript")
"""The arguments of the upgrade of a package from the panel."""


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
        (("managers", "--view", "supported"), "managers"),
    ],
    ids=[
        "outdated",
        "outdated with options",
        "managers",
        "managers with options",
        "managers with a view",
    ],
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


def test_stand_in_fails_to_list_the_managers(
    stand_in: Path, listings: dict[str, Path]
) -> None:
    """Print `FAKE_MPM_MANAGERS_ERROR` as an error in place of the managers.

    The variable changes no other answer.
    """
    environment = {
        "FAKE_MPM_OUTDATED": str(listings["outdated"]),
        "FAKE_MPM_MANAGERS": str(listings["managers"]),
        "FAKE_MPM_MANAGERS_ERROR": CONFIGURATION_ERROR,
    }
    result = run(stand_in, ("managers", "--view", "supported"), environment)
    assert (result.returncode, result.stdout) == (2, "")
    assert result.stderr == CONFIGURATION_ERROR
    outdated = run(stand_in, ("outdated",), environment)
    assert (outdated.returncode, outdated.stdout) == (0, '{"apple": "1.2.3"}\n')


def test_stand_in_fails_a_check_once_its_gate_is_open(
    stand_in: Path, upgrade_environment: dict[str, str]
) -> None:
    """List the packages, then print `FAKE_MPM_OUTDATED_ERROR` as an error."""
    environment = {
        **upgrade_environment,
        "FAKE_MPM_OUTDATED_ERROR": CONFIGURATION_ERROR,
    }
    first = run(stand_in, ("outdated",), environment)
    assert (first.returncode, first.stdout) == (0, '{"apple": "1.2.3"}\n')
    Path(environment["FAKE_MPM_GATE"]).touch()
    second = run(stand_in, ("outdated",), environment)
    assert (second.returncode, second.stdout) == (2, "")
    assert second.stderr == CONFIGURATION_ERROR


@pytest.mark.parametrize(
    ("variables", "code"),
    [({}, 0), ({"FAKE_MPM_UPGRADE_EXIT": "1"}, 1)],
    ids=["success", "failure"],
)
def test_stand_in_reports_an_upgrade_then_lists_the_packages_left(
    stand_in: Path,
    upgrade_environment: dict[str, str],
    variables: dict[str, str],
    code: int,
) -> None:
    """Report an upgrade once its gate is open, then list the packages left.

    The listing comes from `FAKE_MPM_OUTDATED_AFTER` in place of `FAKE_MPM_OUTDATED`,
    and the exit code of the upgrade from `FAKE_MPM_UPGRADE_EXIT`.
    """
    environment = {**upgrade_environment, **variables}
    before = run(stand_in, ("outdated",), environment)
    assert before.stdout == '{"apple": "1.2.3"}\n'
    Path(environment["FAKE_MPM_GATE"]).touch()
    result = run(stand_in, UPGRADE, environment)
    assert (result.returncode, result.stdout) == (
        code,
        '{"orchard": {"packages": []}}\n',
    )
    after = run(stand_in, ("outdated",), environment)
    assert after.stdout == '{"apple": "1.2.4"}\n'


@pytest.mark.parametrize(
    ("variables", "arguments", "answer", "upgraded"),
    [
        ({}, UPGRADE, '{"orchard": {"packages": []}}\n', True),
        ({}, ("managers", "--view", "supported"), '{"pear": "4.5.6"}\n', False),
        ({"FAKE_MPM_CHECK_WAITS": "1"}, ("outdated",), '{"apple": "1.2.3"}\n', False),
    ],
    ids=["upgrade", "managers", "check"],
)
def test_stand_in_holds_its_answer_until_its_gate_opens(
    stand_in: Path,
    upgrade_environment: dict[str, str],
    variables: dict[str, str],
    arguments: tuple[str, ...],
    answer: str,
    upgraded: bool,
) -> None:
    """Answer only once the file of `FAKE_MPM_GATE` exists.

    A check waits only with `FAKE_MPM_CHECK_WAITS`. An upgrade leaves its marker with
    its answer, and no other call leaves one.
    """
    process = subprocess.Popen(
        ["sh", str(stand_in), *arguments],
        stdout=subprocess.PIPE,
        encoding="UTF-8",
        env={**os.environ, **upgrade_environment, **variables},
        text=True,
    )
    try:
        with pytest.raises(subprocess.TimeoutExpired):
            process.wait(timeout=1)
        assert not Path(upgrade_environment["FAKE_MPM_UPGRADED"]).exists()
        Path(upgrade_environment["FAKE_MPM_GATE"]).touch()
        stdout, _ = process.communicate(timeout=10)
    finally:
        process.kill()
    assert (process.returncode, stdout) == (0, answer)
    assert Path(upgrade_environment["FAKE_MPM_UPGRADED"]).exists() == upgraded


@pytest.mark.parametrize(
    ("environment", "palette"),
    [
        ({}, "dark"),
        ({"CLICK_EXTRA_THEME": "auto", "CLITHEME": "light"}, "light"),
        ({"CLICK_EXTRA_THEME": "auto", "CLITHEME": "light:daltonized"}, "light"),
        ({"CLICK_EXTRA_THEME": "auto", "CLITHEME": "dark"}, "dark"),
        ({"CLICK_EXTRA_THEME": "light"}, "light"),
        ({"CLICK_EXTRA_THEME": "dark", "CLITHEME": "light"}, "dark"),
        ({"CLITHEME": "light"}, "dark"),
    ],
    ids=[
        "default",
        "auto-light",
        "auto-light-variant",
        "auto-dark",
        "light",
        "dark-wins",
        "no-auto",
    ],
)
def test_stand_in_prints_the_transcript_of_an_upgrade_in_terminal(
    stand_in: Path, environment: dict[str, str], palette: str
) -> None:
    """Print the transcript of the palette that click-extra would pick.

    Terminal runs that upgrade without the environment of the app, so the
    transcripts sit beside the script.
    """
    result = run(
        stand_in,
        ("--cooldown", "best-effort", "--npm", "upgrade", "typescript"),
        {"CLICK_EXTRA_THEME": "", "CLITHEME": "", **environment},
    )
    assert (result.returncode, result.stdout) == (0, UPGRADE_TRANSCRIPTS[palette])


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


@pytest.mark.parametrize(
    ("view", "preferences"),
    POINTER_RENDERS,
    ids=[view for view, _ in POINTER_RENDERS],
)
def test_each_picture_has_a_touch_twin(view: str, preferences: tuple[str, ...]) -> None:
    """Render each picture a second time, with the touch areas drawn over it."""
    assert (view, view, preferences) in RENDERS
    assert (view, f"{view}-touch", (*preferences, *TOUCH_TARGETS)) in RENDERS


@pytest.mark.parametrize("view", [view for view, _ in POINTER_RENDERS])
def test_a_page_shows_each_state(view: str) -> None:
    """Show each state on a page of the app, with one picture per tab."""
    pictures = {
        f"{view}{twin}-{appearance}.png"
        for twin in ("", "-touch")
        for appearance in ("light", "dark")
    }
    assert pictures <= {path.name for path in ASSETS.glob("*.png")}
    pages = [
        path.read_text(encoding="UTF-8") for path in (ROOT / "docs/app").glob("*.md")
    ]
    assert any(
        pictures <= set(re.findall(r"\.\./assets/([\w-]+\.png)", page))
        for page in pages
    )


def test_the_banner_shows_the_pictures_of_the_plain_panel() -> None:
    """Keep the names that the stylesheet of the banner loads."""
    stylesheet = (ASSETS / "app-banner.css").read_text(encoding="UTF-8")
    stem = BANNER_RENDER[1]
    assert set(re.findall(r'url\("([^"]+\.png)"\)', stylesheet)) == {
        f"{stem}-light.png",
        f"{stem}-dark.png",
    }
    assert BANNER_RENDER in RENDERS


def packages(listing: dict[str, dict]) -> set[tuple[str, str]]:
    """Name each package of a listing or of a report, with its manager."""
    return {
        (manager_id, package["id"])
        for manager_id, manager in listing.items()
        for package in manager["packages"]
    }


@pytest.mark.parametrize(
    ("view", "reported"),
    [("panel-upgrade-done", {UPGRADED}), ("panel-upgrade-unchanged", set())],
)
def test_upgrade_answers_take_the_upgraded_package_off_the_list(
    view: str, reported: set[tuple[str, str]]
) -> None:
    """Take the package off the list, also when the upgrade had nothing to change."""
    answers = upgrade_answers(view)
    assert packages(answers["FAKE_MPM_UPGRADE_REPORT"]) == reported
    assert packages(answers["FAKE_MPM_OUTDATED_AFTER"]) == (
        packages(answers["FAKE_MPM_OUTDATED"]) - {UPGRADED}
    )


def test_upgrade_answers_keep_the_package_of_a_failed_upgrade() -> None:
    """Report the package as still outdated, with an error, and keep it on the list."""
    answers = upgrade_answers("panel-upgrade-failed")
    report = answers["FAKE_MPM_UPGRADE_REPORT"]
    assert packages(report) == {FAILED}
    assert [package["status"] for package in report[FAILED[0]]["packages"]] == [
        "still outdated"
    ]
    assert len(report[FAILED[0]]["errors"]) == 1
    assert FAILED in packages(answers["FAKE_MPM_OUTDATED"])
    assert answers["FAKE_MPM_OUTDATED_AFTER"] == answers["FAKE_MPM_OUTDATED"]


def test_upgrade_answers_list_no_package_when_all_are_up_to_date() -> None:
    """Keep each manager of the listing, with no package and no error."""
    outdated = upgrade_answers("panel-up-to-date")["FAKE_MPM_OUTDATED"]
    assert outdated.keys() == json.loads(FIXTURE.read_text(encoding="UTF-8")).keys()
    assert [
        entry
        for manager in outdated.values()
        for entry in (*manager["packages"], *manager["errors"])
    ] == []


def test_upgrade_answers_list_what_the_upgrade_left_outdated() -> None:
    """List the packages that the report of every outcome leaves outdated."""
    answers = upgrade_answers("panel-upgrade-outcomes")
    left = {("brew", "banana-bread"), ("brew", "strawberry"), ("cask", "peach")}
    assert packages(answers["FAKE_MPM_OUTDATED_AFTER"]) == left
    assert packages(answers["FAKE_MPM_OUTDATED"]) == {
        *left,
        ("brew", "apple-tart"),
        ("brew", "apricot"),
    }


def test_outcomes_report_holds_each_outcome_that_the_app_knows() -> None:
    """Draw each outcome once: the console and the notifications name the same ones."""
    report = json.loads(OUTCOMES_REPORT.read_text(encoding="UTF-8"))
    drawn = [
        package["status"]
        for manager in report.values()
        for package in manager["packages"]
    ]
    console = (ROOT / "Sources" / "mpm-app" / "ConsoleView.swift").read_text(
        encoding="UTF-8"
    )
    marked = re.findall(r'^ +case "([^"]+)":$', console, flags=re.MULTILINE)
    notifications = (ROOT / "Sources" / "MPMKit" / "NotificationText.swift").read_text(
        encoding="UTF-8"
    )
    order = re.search(r"let outcomeOrder = \[([^]]+)\]", notifications)
    assert order is not None
    assert sorted(drawn) == sorted(marked)
    assert sorted(drawn) == sorted(re.findall(r'"([^"]+)"', order[1]))


def test_outcomes_report_sorts_the_packages_of_each_manager() -> None:
    """Keep the order of mpm, which sorts the packages of a manager by their IDs."""
    report = json.loads(OUTCOMES_REPORT.read_text(encoding="UTF-8"))
    for manager in report.values():
        ids = [package["id"] for package in manager["packages"]]
        assert ids == sorted(ids)


@pytest.mark.parametrize(
    "path", [FAILED_REPORT, UPGRADE_REPORT], ids=["failure", "success"]
)
def test_upgrade_reports_take_the_versions_of_the_listing(path: Path) -> None:
    """Move a package between the two versions that the panel shows on its row."""
    listing = json.loads(FIXTURE.read_text(encoding="UTF-8"))
    for manager_id, manager in json.loads(path.read_text(encoding="UTF-8")).items():
        listed = {
            package["id"]: (package["installed_version"], package["latest_version"])
            for package in listing[manager_id]["packages"]
        }
        for package in manager["packages"]:
            versions = (package["from_version"], package["to_version"])
            assert versions == listed[package["id"]]


@pytest.mark.parametrize(
    "path",
    [FAILED_REPORT, OUTCOMES_REPORT, UPGRADE_REPORT],
    ids=["failure", "everything", "one package"],
)
def test_upgrade_reports_name_the_managers_as_the_settings_do(path: Path) -> None:
    """Give each manager the name that mpm gives it, which the Settings list."""
    managers = json.loads(MANAGERS_FIXTURE.read_text(encoding="UTF-8"))
    for manager_id, manager in json.loads(path.read_text(encoding="UTF-8")).items():
        assert manager["name"] == managers[manager_id]["name"]
