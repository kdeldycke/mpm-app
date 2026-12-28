#!/usr/bin/env python3
"""Photograph Terminal running an upgrade that the panel of mpm.app started.

Writes `docs/assets/terminal-upgrade-{light,dark}.png`, which the tutorial shows.

The app runs as `tools/desktop_screenshots_update.py` runs it, against the
stand-in `mpm`, with `-upgradeInTerminal YES`: a click on a package row then
opens Terminal on the `.command` script of the app, and the stand-in prints the
transcript of a real upgrade there. In each appearance, the script presses the
row of `ROW` with `AXPress`, waits for the Terminal window, then photographs
that window alone with `screencapture -l`, at the size of its profile, on the
2x display of the desktop capture: see `capture`. The window keeps that size:
a resize after the output leaves it empty.

Terminal takes its *Basic* profile, whose colors follow the system appearance,
where *Clear Dark*, the default that Terminal sets up, stays dark in both: see
`initialize_terminal` and `PROFILES_VERSION`. A local run gives the previous
profile back, and quits Terminal only when it was not running before.

A new frame replaces the committed picture only when one of its color samples
moved by more than `NOISE`, as in the desktop capture.

Build the bundle with `tools/package.sh` first. A copy of the app that already
runs is quit, since it runs with other preferences.

Usage: ``tools/terminal_screenshots_update.py``
"""

from __future__ import annotations

import json
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import desktop_screenshots_update as desktop
import panel_screenshots_update as panel

PICTURE_STEM = "terminal-upgrade"
"""Name of the pictures: the tutorial names them the same."""

PREFERENCES = (*panel.UPGRADING, "-upgradeInTerminal", "YES")
"""The layout of the panel in the pictures of the upgrade, which shows the row of
`ROW`, and the setting that makes a click on that row run the upgrade in
Terminal."""

ROW = panel.UPGRADED[1]
"""The package whose row the script presses: `tools/upgrade-sample.json` names it."""

PROFILE_KEYS = ("Default Window Settings", "Startup Window Settings")
"""The keys of `com.apple.Terminal` that name the profile of a new window."""

PROFILE = "Basic"
"""The profile of Terminal whose colors follow the system appearance: the only
one that sets no background color of its own."""

PROFILES_VERSION = ("DefaultProfilesVersion", 2)
"""The key that marks the move to the default profiles of macOS 26, and its value.

A launch that finds no such key sets *Clear Dark* as the default. The first
launch of Terminal does not write the key, so the second one makes the move,
over a *Basic* written between the two.
"""

SAVED_STATE = (
    Path.home()
    / "Library"
    / "Saved Application State"
    / "com.apple.Terminal.savedState"
)
"""The windows that Terminal would restore at its next launch."""

PRESS_ROW = """
on run argv
  set wanted to item 1 of argv
  set report to ""
  tell application "System Events"
    tell process "mpm-app"
      repeat with w in windows
        repeat with e in (get entire contents of w)
          try
            if (role of e) is "AXButton" then
              set theName to ""
              set theDescription to ""
              set theHelp to ""
              try
                set theName to (name of e) as text
              end try
              try
                set theDescription to (description of e) as text
              end try
              try
                set theHelp to (help of e) as text
              end try
              set matched to theName starts with wanted
              if theDescription starts with wanted then set matched to true
              if theHelp contains ("upgrade " & wanted) then set matched to true
              if matched then
                perform action "AXPress" of e
                return "pressed " & theName & " | " & theDescription
              end if
              set report to report & theName & " | " & theDescription
              set report to report & " | " & theHelp & linefeed
            end if
          end try
        end repeat
      end repeat
    end tell
  end tell
  return "<not found> among:" & linefeed & report
end run
"""
"""AppleScript that presses the first button of the panel for the package of its
argument: one whose name or description starts with the package, or whose help
holds the command that upgrades it. Without a match, it lists each button."""

QUIT_TERMINAL = """
tell application "System Events"
  tell process "Terminal"
    set frontmost to true
    click menu item "Quit Terminal" of menu 1 of menu bar item "Terminal" of menu bar 1
  end tell
end tell
return "quit through the menu"
"""
"""AppleScript that quits Terminal through its menu, as a user does: System
Events needs Accessibility only, where a `quit` sent to Terminal needs the
Automation grant of Terminal."""

WINDOWS_SOURCE = """
import CoreGraphics
import Foundation

// Prints the windows of Terminal on screen, front to back, as JSON.
let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
let windows =
    CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
let rows: [[String: Any]] = windows.compactMap { window in
    guard window[kCGWindowOwnerName as String] as? String == "Terminal",
        window[kCGWindowLayer as String] as? Int == 0
    else {
        return nil
    }
    return [
        "id": window[kCGWindowNumber as String] ?? 0,
        "bounds": window[kCGWindowBounds as String] ?? [:],
    ]
}
let data = try JSONSerialization.data(withJSONObject: rows)
print(String(decoding: data, as: UTF8.self))
"""
"""A lister of the windows of Terminal: `screencapture -l` takes a window number,
which only CoreGraphics gives."""


def terminal_running() -> bool:
    """Tell whether Terminal runs.

    :return: Whether a process named `Terminal` exists.
    """
    found = subprocess.run(
        ["pgrep", "-x", "Terminal"], check=False, capture_output=True
    )
    return found.returncode == 0


def read_profiles() -> dict[str, str | None]:
    """Read the profiles that Terminal opens new windows with.

    :return: The value of each key of `PROFILE_KEYS`, or `None` when unset.
    """
    profiles = {}
    for key in PROFILE_KEYS:
        read = subprocess.run(
            ["defaults", "read", "com.apple.Terminal", key],
            check=False,
            capture_output=True,
            text=True,
        )
        profiles[key] = read.stdout.strip() if read.returncode == 0 else None
    return profiles


def write_profiles(profiles: dict[str, str | None]) -> None:
    """Set the profiles that Terminal opens new windows with.

    :param profiles: The value of each key, or `None` to delete it.
    """
    for key, value in profiles.items():
        if value is None:
            subprocess.run(
                ["defaults", "delete", "com.apple.Terminal", key],
                check=False,
                stderr=subprocess.DEVNULL,
            )
        else:
            subprocess.run(
                ["defaults", "write", "com.apple.Terminal", key, "-string", value],
                check=True,
            )


def terminal_settings() -> dict:
    """Read the preferences of Terminal.

    :return: The `com.apple.Terminal` domain, empty when it does not exist.
    """
    exported = subprocess.run(
        ["defaults", "export", "com.apple.Terminal", "-"],
        check=False,
        capture_output=True,
    )
    if exported.returncode != 0:
        return {}
    return plistlib.loads(exported.stdout)


def initialize_terminal() -> None:
    """Let Terminal write the preferences of its first launch, then quit it.

    At its first launch, Terminal writes its profiles and makes *Clear Dark*
    the default, over a default written before: the profile goes in after that
    launch. Terminal quits through its menu, so it ends its setup, and a
    Terminal that does not quit within 20 seconds is killed. Window restoration
    is off, so the next launch opens no window but the one of the upgrade.
    Terminal that has run once is left alone.

    :raises RuntimeError: When Terminal writes no profile within 30 seconds.
    """
    if terminal_settings().get("Window Settings"):
        return
    subprocess.run(
        [
            "defaults",
            "write",
            "com.apple.Terminal",
            "NSQuitAlwaysKeepsWindows",
            "-bool",
            "false",
        ],
        check=True,
    )
    subprocess.run(["open", "-a", "Terminal"], check=True)
    deadline = time.monotonic() + 30
    while not terminal_settings().get("Window Settings"):
        if time.monotonic() > deadline:
            msg = "Terminal wrote no profile within 30 seconds of its first launch"
            raise RuntimeError(msg)
        time.sleep(1.0)
    time.sleep(2.0)
    # A quit through the menu lets Terminal end its setup: after a `killall`,
    # the next launch runs it again, and *Clear Dark* comes back.
    quit_menu = subprocess.run(
        ["osascript", "-e", QUIT_TERMINAL], check=False, capture_output=True, text=True
    )
    print(f"quit: {quit_menu.stdout.strip() or quit_menu.stderr.strip()}", flush=True)
    deadline = time.monotonic() + 20
    while terminal_running():
        if time.monotonic() > deadline:
            print("Terminal did not quit through its menu: killing it", flush=True)
            subprocess.run(["killall", "Terminal"], check=False)
            break
        time.sleep(0.5)
    shutil.rmtree(SAVED_STATE, ignore_errors=True)


def build_lister(folder: Path) -> Path:
    """Compile the window lister of `WINDOWS_SOURCE`.

    :param folder: Where to put the source and the program.
    :return: The program.
    """
    source = folder / "windows.swift"
    source.write_text(WINDOWS_SOURCE, encoding="UTF-8")
    program = folder / "windows"
    subprocess.run(["swiftc", "-O", str(source), "-o", str(program)], check=True)
    return program


def terminal_windows(lister: Path) -> list[dict]:
    """List the windows of Terminal on screen, front to back.

    :param lister: The program of `build_lister`.
    :return: The number and the bounds of each window.
    """
    listed = subprocess.run([str(lister)], check=True, capture_output=True, text=True)
    return json.loads(listed.stdout)


def restart_app() -> None:
    """Quit the app, then launch it with `PREFERENCES`.

    :raises RuntimeError: When the app does not quit or does not come up.
    """
    subprocess.run(["pkill", "-f", desktop.APP_PROCESS], check=False)
    deadline = time.monotonic() + 20
    while desktop.app_running():
        if time.monotonic() > deadline:
            msg = "the running copy of the app did not quit"
            raise RuntimeError(msg)
        time.sleep(0.5)
    desktop.launch_app(PREFERENCES)


def press_row(appearance: str) -> str:
    """Open the panel, and press the row of `ROW`.

    :param appearance: The appearance of the press, which names the evidence.
    :return: What the press script answered.
    :raises RuntimeError: When the panel did not open.
    """
    bounds = desktop.open_panel()
    width, height = desktop.display_size()
    # Evidence: the panel before the press.
    desktop.photograph(
        desktop.DIAGNOSTICS / f"{PICTURE_STEM}-{appearance}-panel-screen.png",
        f"0,0,{width},{height}",
    )
    if bounds is None:
        msg = "the panel did not open"
        raise RuntimeError(msg)
    print(f"panel at {bounds}", flush=True)
    pressed = subprocess.run(
        ["osascript", "-e", PRESS_ROW, ROW], check=False, capture_output=True, text=True
    )
    return pressed.stdout.strip() or pressed.stderr.strip()


def brightness(path: Path, region: tuple[int, int, int, int]) -> float:
    """Average the brightness of one rectangle of a picture.

    :param path: The picture.
    :param region: The rectangle, as pixel `x0, y0, x1, y1`.
    :return: The mean brightness, from 0 to 255.
    """
    rows = desktop.png_rows(path)
    return desktop.block_mean(path, rows, desktop.png_channels(path), region)


def open_upgrade(lister: Path, appearance: str) -> dict:
    """Press the row of `ROW`, then wait for the Terminal window of its upgrade.

    :param lister: The program of `build_lister`.
    :param appearance: The appearance of the press, which names the evidence.
    :return: The number and the bounds of the new window.
    :raises RuntimeError: When no window opens within a minute of the press.
    """
    before = {window["id"] for window in terminal_windows(lister)}
    print(f"{appearance}: press: {press_row(appearance)}", flush=True)
    deadline = time.monotonic() + 60
    new: list[dict] = []
    while not new:
        if time.monotonic() > deadline:
            msg = (
                f"{appearance}: no Terminal window opened within a minute of the press"
            )
            raise RuntimeError(msg)
        time.sleep(1.0)
        new = [
            window for window in terminal_windows(lister) if window["id"] not in before
        ]
    return new[0]


def capture(lister: Path) -> tuple[dict[str, Path], float]:
    """Run one upgrade in Terminal in each appearance, and photograph its window.

    The `.command` script of the app asks mpm for the palette of the appearance
    at the press. A switch of the appearance changes the background of the
    window, not the colors that mpm asked for: the black of the light palette
    stays black on the dark background. So each appearance takes an upgrade of
    its own, from a fresh app: `AXPress` toggles the panel, so it would close,
    not open, a panel that the app still counts as open after the upgrade before.

    :param lister: The program of `build_lister`.
    :return: The new frame of each appearance, and the width of the window in
        points.
    :raises RuntimeError: When a step of the capture fails.
    """
    frames = {}
    points = 0.0
    for dark, appearance in ((False, "light"), (True, "dark")):
        desktop.set_appearance(dark)
        restart_app()
        window = open_upgrade(lister, appearance)
        window_id = window["id"]
        points = float(window["bounds"]["Width"])
        # The stand-in prints at once: the wait lets the script reach its last
        # line.
        time.sleep(3.0)
        width, height = desktop.display_size()
        desktop.photograph(
            desktop.DIAGNOSTICS / f"{PICTURE_STEM}-{appearance}-screen.png",
            f"0,0,{width},{height}",
        )
        frames[appearance] = desktop.DIAGNOSTICS / f"{PICTURE_STEM}-{appearance}.png"
        subprocess.run(
            ["screencapture", "-x", "-o", f"-l{window_id}", str(frames[appearance])],
            check=True,
        )
        bounds = [w["bounds"] for w in terminal_windows(lister) if w["id"] == window_id]
        print(f"{appearance}: window {window_id} at {bounds}", flush=True)
    return frames, points


def main() -> int:
    """Photograph an upgrade in Terminal, in both appearances.

    :return: Process exit code.
    """
    was_running = terminal_running()
    profiles = read_profiles()
    desktop.DIAGNOSTICS.mkdir(parents=True, exist_ok=True)
    try:
        if not was_running:
            initialize_terminal()
        write_profiles(dict.fromkeys(PROFILE_KEYS, PROFILE))
        key, version = PROFILES_VERSION
        if key not in terminal_settings():
            subprocess.run(
                ["defaults", "write", "com.apple.Terminal", key, "-int", str(version)],
                check=True,
            )
        with tempfile.TemporaryDirectory(prefix="mpm-terminal-") as name:
            lister = build_lister(Path(name))
            with desktop.display_helper().virtual_display():
                frames, points = capture(lister)
    except RuntimeError as exc:
        print(exc)
        return 1
    finally:
        desktop.set_appearance(dark=False)
        write_profiles(profiles)
        if not was_running:
            subprocess.run(["killall", "Terminal"], check=False)

    # Every other picture of the docs is at 2x.
    width, height = desktop.png_size(frames["light"])
    scale = width / points
    if round(scale) < 2:
        print(f"the window came back at {scale:.2f}x, not 2x")
        return 1
    # The empty lines below the output: about 255 in the light profile, and
    # about 30 in the dark one. Equal readings are a profile that ignores the
    # appearance.
    region = (width // 2, height * 3 // 4, width - 20, height - 10)
    light = brightness(frames["light"], region)
    dark = brightness(frames["dark"], region)
    print(f"background: {light:.0f} light, {dark:.0f} dark")
    if light < 200 or dark > 80:
        print(f"the {PROFILE} profile did not follow the appearance")
        return 1
    for appearance, frame in frames.items():
        desktop.update(frame, desktop.ASSETS / f"{PICTURE_STEM}-{appearance}.png", None)
    return 0


if __name__ == "__main__":
    sys.exit(main())
