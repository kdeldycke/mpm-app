"""Tests of `terminal_screenshots_update` that need no screen and no Terminal."""

from __future__ import annotations

import subprocess
import time
from types import SimpleNamespace

import pytest
from terminal_screenshots_update import PREFERENCES, capture, restart_app

TYPE_CHECKING = False
if TYPE_CHECKING:
    from pathlib import Path


def test_restart_app_quits_each_copy_that_it_waits_for(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Quit each copy of the app that `app_running` finds, then launch the capture.

    A copy outside `dist/`, like one in `/Applications`, also runs with other
    preferences. When the quit misses it, `restart_app` waits 20 seconds and
    fails.
    """
    calls: list[list[str]] = []

    def run(command: list[str], **_: object) -> subprocess.CompletedProcess[bytes]:
        calls.append(command)
        # No process matches once the quit ran.
        return subprocess.CompletedProcess(command, 1)

    shell = SimpleNamespace(run=run)
    monkeypatch.setattr("desktop_screenshots_update.subprocess", shell)
    monkeypatch.setattr("terminal_screenshots_update.subprocess", shell)
    launched: list[tuple[str, ...]] = []
    monkeypatch.setattr("desktop_screenshots_update.launch_app", launched.append)
    restart_app()
    quit_command, probe = calls
    assert quit_command[:2] == ["pkill", "-f"]
    assert probe[:2] == ["pgrep", "-f"]
    assert quit_command[2:] == probe[2:]
    assert launched == [PREFERENCES]


def test_capture_runs_one_upgrade_in_each_appearance(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    """Press the row of a fresh app in each appearance, then photograph its window.

    mpm prints in the palette of the appearance at the press. A window that
    printed in the light appearance shows black text on the dark background. A
    press on the app of the appearance before can find no panel to open.
    """
    events: list[tuple[str, object]] = []
    windows: list[dict] = []
    shots: list[str] = []

    def press(appearance: str = "") -> str:
        events.append(("press", appearance))
        windows.append({"id": len(windows) + 1, "bounds": {"Width": 640}})
        return "pressed"

    def run(command: list[str], **_: object) -> subprocess.CompletedProcess[bytes]:
        shots.append(command[3])
        return subprocess.CompletedProcess(command, 0)

    monkeypatch.setattr(
        "desktop_screenshots_update.set_appearance",
        lambda dark: events.append(("appearance", dark)),
    )
    monkeypatch.setattr("desktop_screenshots_update.display_size", lambda: (100, 100))
    monkeypatch.setattr("desktop_screenshots_update.photograph", lambda *_: None)
    monkeypatch.setattr("desktop_screenshots_update.DIAGNOSTICS", tmp_path)
    monkeypatch.setattr("terminal_screenshots_update.press_row", press)
    monkeypatch.setattr(
        "terminal_screenshots_update.restart_app",
        lambda: events.append(("restart", None)),
    )
    monkeypatch.setattr(
        "terminal_screenshots_update.terminal_windows", lambda _: list(windows)
    )
    monkeypatch.setattr(
        "terminal_screenshots_update.subprocess", SimpleNamespace(run=run)
    )
    monkeypatch.setattr(
        "terminal_screenshots_update.time",
        SimpleNamespace(sleep=lambda _: None, monotonic=time.monotonic),
    )
    frames, points = capture(tmp_path / "lister")
    assert events == [
        ("appearance", False),
        ("restart", None),
        ("press", "light"),
        ("appearance", True),
        ("restart", None),
        ("press", "dark"),
    ]
    assert shots == ["-l1", "-l2"]
    assert sorted(frames) == ["dark", "light"]
    assert points == pytest.approx(640)
