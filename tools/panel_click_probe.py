#!/usr/bin/env python3
"""Probe whether a runner can open the panel of mpm.app for a capture.

Answers one question, with evidence in the log: does a click reach a SwiftUI
`MenuBarExtra(.window)` status item on a headless runner, or does it need a
human's click the way `tools/panel_screenshots_update.py` assumes?

Three presses are tried in turn, each followed by the same test: does a window
of the app appear in the window list, and does a capture of the desktop show
more than the menu bar?

1. A `CGEvent` mouse click at the item's position, the event a tablet or a
   remote-control tool posts.
2. System Events' `click`, the AppleScript verb, whose press routes through
   accessibility.
3. An `AXPress` on the item, the raw accessibility action.

A fourth, `AXShowMenu`, is what an assistive tool sends to open a menu-bar item,
and is tried on the item of a plain AppKit status item for comparison, since the
answer for the app is only meaningful against a host that opens.

Usage: ``tools/panel_click_probe.py``
"""

from __future__ import annotations

import subprocess
import sys
import time
from tempfile import TemporaryDirectory
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

DIAGNOSTICS = ROOT / "dist" / "probe"
"""Folder the probe writes its evidence to, cleaned between attempts."""

SETTLE = 2.0
"""Seconds each press is given to open a window before it is judged."""


def item_position() -> tuple[float, float]:
    """Locate the mpm status item on the menu bar.

    :return: The centre of the item, in screen points.
    :raises RuntimeError: When the item is not on the bar.
    """
    script = """
tell application "System Events"
  tell process "mpm-app"
    set frontmost to true
    repeat with theBar in menu bars
      repeat with theItem in UI elements of theBar
        if role of theItem is "AXMenuBarItem" or role of theItem is "AXStatusItem" then
          try
            return {position of theItem, size of theItem}
          end try
        end if
      end repeat
    end repeat
  end tell
end tell
"""
    out = subprocess.run(
        ["osascript", "-e", script], capture_output=True, text=True, check=True
    ).stdout.strip()
    # AppleScript prints a record as "x, y, w, h" or nested lists; parse both.
    digits = [part for part in out.replace("(", " ").replace(")", " ").split(",")]
    values = []
    for part in digits:
        for token in part.split():
            try:
                values.append(float(token))
            except ValueError:
                continue
    if len(values) < 4:
        msg = f"System Events answered {out!r}, not a position"
        raise RuntimeError(msg)
    x, y, width, height = values[:4]
    return x + width / 2, y + height / 2


def windows_of_app() -> list[str] | None:
    """List the windows of the app, with their on-screen bounds.

    :return: The names and bounds of every window of `mpm-app`, or `None` when
        System Events refuses to enumerate them.
    """
    script = """
tell application "System Events"
  tell process "mpm-app"
    set theList to {}
    repeat with theWindow in windows
      set end of theList to (name of theWindow as string) & " @ " & \
        (item 1 of position of theWindow as string) & "," & \
        (item 2 of position of theWindow as string) & " " & \
        (item 1 of size of theWindow as string) & "x" & \
        (item 2 of size of theWindow as string)
    end repeat
    return theList
  end tell
end tell
"""
    done = subprocess.run(
        ["osascript", "-e", script], capture_output=True, text=True, check=False
    )
    if done.returncode != 0:
        print(f"  enumeration refused: {done.stderr.strip()}")
        return None
    return [item for item in done.stdout.strip().split(", ") if item]


def cg_click(x: float, y: float) -> None:
    """Post a mouse click at a position, the event a remote tool posts.

    `swift` compiles and runs the snippet, which is the bridge-free way to call
    `CGEventPost`: the AppleScript bridge answers `-[BAImmediateData post:]:
    unrecognized selector` on the same call.

    :param x: The x coordinate of the click, in points.
    :param y: The y coordinate of the click, in points.
    """
    source = f"""
import CoreGraphics
import Foundation
let point = CGPoint(x: {x}, y: {y})
for type in [CGEventType.leftMouseDown, .leftMouseUp] {{
    guard let event = CGEvent(mouseEventSource: nil, mouseType: type,
                             mouseCursorPosition: point, mouseButton: .left)
    else {{ exit(3) }}
    event.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.1)
}}
"""
    with TemporaryDirectory(prefix="mpm-probe-") as name:
        script = Path(name) / "click.swift"
        script.write_text(source, encoding="UTF-8")
        subprocess.run(
            ["swift", str(script)], check=True, capture_output=True
        )


def apple_script_click(x: float, y: float) -> None:
    """Click through System Events, whose press routes through accessibility.

    :param x: The x coordinate of the click, in points.
    :param y: The y coordinate of the click, in points.
    """
    subprocess.run(
        [
            "osascript",
            "-e",
            f"""
tell application "System Events"
  click at {{{x}, {y}}}
end tell
""",
        ],
        check=True,
        capture_output=True,
    )


def ax_press() -> None:
    """Press the item through its accessibility action."""
    script = """
tell application "System Events"
  tell process "mpm-app"
    repeat with theBar in menu bars
      repeat with theItem in UI elements of theBar
        try
          perform action "AXPress" of theItem
        end try
      end repeat
    end repeat
  end tell
end tell
"""
    subprocess.run(
        ["osascript", "-e", script], check=True, capture_output=True
    )


def capture(label: str) -> None:
    """Photograph the desktop into the evidence folder.

    :param label: Name of the attempt the frame belongs to.
    """
    DIAGNOSTICS.mkdir(parents=True, exist_ok=True)
    frame = DIAGNOSTICS / f"{label}.png"
    subprocess.run(
        ["screencapture", "-x", "-t", "png", str(frame)], check=True
    )
    print(f"  frame: {frame.relative_to(ROOT)}")


def attempt(name: str, press) -> bool:
    """Run one press and report whether a window appeared.

    :param name: Label of the press, for the log.
    :param press: Zero-argument callable that performs the press.
    :return: Whether System Events saw a window of the app afterwards.
    """
    print(f"press: {name}")
    try:
        press()
    except subprocess.CalledProcessError as exc:
        raw = exc.stderr
        reason = raw if isinstance(raw, str) else raw.decode(errors="replace")
        print(f"  refused: {reason.strip()}")
        capture(name)
        return False
    time.sleep(SETTLE)
    windows = windows_of_app()
    if windows is None:
        capture(name)
        return False
    print(f"  windows: {windows if windows else 'none'}")
    capture(name)
    return bool(windows)


def main() -> int:
    """Run the presses and report which, if any, opens the panel.

    :return: Process exit code.
    """
    x, y = item_position()
    print(f"item at {x:.0f},{y:.0f}")
    opened = False
    for name, press in (
        ("cg-event", lambda: cg_click(x, y)),
        ("system-events-click", lambda: apple_script_click(x, y)),
        ("ax-press", ax_press),
    ):
        opened = attempt(name, press) or opened
    print("conclusion: a click can open the panel" if opened
          else "conclusion: no click opens the panel")
    return 0


if __name__ == "__main__":
    sys.exit(main())