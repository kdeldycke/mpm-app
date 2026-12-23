"""Tests of `terminal_screenshots_update` that need no screen and no Terminal."""

from __future__ import annotations

import subprocess
from types import SimpleNamespace

from terminal_screenshots_update import PREFERENCES, restart_app

TYPE_CHECKING = False
if TYPE_CHECKING:
    import pytest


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
