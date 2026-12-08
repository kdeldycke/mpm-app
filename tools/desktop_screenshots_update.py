#!/usr/bin/env python3
"""Photograph the menu bar of mpm.app, status item and all, for the documentation.

Writes `docs/assets/desktop-{light,dark}.png`: the top-right corner of the main
display, menu bar and wallpaper included, at the size the landing page of
https://mpm.run/ draws it. The page hangs the panel of
`tools/panel_screenshots_update.py` under the status item, so the two pictures
show one desktop, and every pixel of both comes from the app or from the system.

The app has to run: its status item only exists while the process does. Build
the bundle with `tools/package.sh`, `open` it, and let it settle before running
this script, which exits with `mpm.app is not running` otherwise. The panel
cannot be opened for the photograph, since SwiftUI ignores a synthetic click on
the status item, which is why the page composes the two pictures.

The menu bar follows the system appearance, so the script switches
`AppleInterfaceStyle` and restarts `SystemUIServer` between the two frames.

Usage: ``tools/desktop_screenshots_update.py``
"""

from __future__ import annotations

import subprocess
import sys
import time
from ctypes import CDLL, Structure, c_double, c_uint32
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

ASSETS = ROOT / "docs" / "assets"
"""Folder of the pictures, beside the renders of the panel."""

PICTURE_STEM = "desktop"
"""Name of the pictures: the landing page names them the same."""

CAPTURE = (480, 420)
"""Width and height of a frame, in points: the card draws its desktop 30rem wide,
and the panel hanging under the bar takes 420 points of height."""

SETTLE = 2.0
"""Seconds the menu bar takes to repaint after an appearance switch."""


class CGPoint(Structure):
    """A point of a CoreGraphics rectangle."""

    _fields_ = [("x", c_double), ("y", c_double)]


class CGSize(Structure):
    """The size of a CoreGraphics rectangle."""

    _fields_ = [("width", c_double), ("height", c_double)]


class CGRect(Structure):
    """The rectangle CoreGraphics answers a display bounds with."""

    _fields_ = [("origin", CGPoint), ("size", CGSize)]


def display_size() -> tuple[int, int]:
    """Return the main display's size in points.

    `system_profiler` lists no display on a runner, the framebuffer having no
    screen behind it, so the size comes from CoreGraphics, which answers from the
    framebuffer alone.

    :return: The width and height CoreGraphics reports for the main display.
    """
    cg = CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
    cg.CGMainDisplayID.restype = c_uint32
    cg.CGDisplayBounds.restype = CGRect
    cg.CGDisplayBounds.argtypes = [c_uint32]
    bounds = cg.CGDisplayBounds(cg.CGMainDisplayID())
    return int(bounds.size.width), int(bounds.size.height)


def app_running() -> bool:
    """Tell whether the bundle of `tools/package.sh` runs.

    :return: Whether a process of the app's executable is alive.
    """
    return (
        subprocess.run(
            ["pgrep", "-f", "mpm.app/Contents/MacOS/mpm-app"],
            capture_output=True,
            check=False,
        ).returncode
        == 0
    )


def set_appearance(dark: bool) -> None:
    """Switch the system appearance, and repaint the menu bar.

    :param dark: Whether to switch to the dark appearance.
    """
    if dark:
        subprocess.run(
            ["defaults", "write", "-g", "AppleInterfaceStyle", "Dark"], check=True
        )
    else:
        # `delete` fails on a domain that never carried the key, which is the
        # light appearance already: the call is allowed to fail.
        subprocess.run(
            ["defaults", "delete", "-g", "AppleInterfaceStyle"],
            check=False,
            stderr=subprocess.DEVNULL,
        )
    # The menu bar is drawn by SystemUIServer, which reads the preference when it
    # starts: it repaints only when restarted.
    subprocess.run(["killall", "SystemUIServer"], check=False)
    time.sleep(SETTLE)


def photograph(path: Path, width: int) -> None:
    """Capture the top-right corner of the display into one picture.

    :param path: Where to write the picture.
    :param width: Width of the main display, in points.
    """
    left = width - CAPTURE[0]
    rect = f"{left},0,{CAPTURE[0]},{CAPTURE[1]}"
    try:
        subprocess.run(
            ["screencapture", "-x", "-o", "-t", "png", "-R", rect, str(path)],
            check=True,
        )
    except subprocess.CalledProcessError as exc:
        msg = (
            f"screencapture refused {rect}: the process needs the Screen Recording "
            "grant, which a runner holds and a terminal does not"
        )
        raise RuntimeError(msg) from exc
    print(f"{path.relative_to(ROOT)}: {CAPTURE[0]}x{CAPTURE[1]} points at {rect}")


def main() -> int:
    """Photograph the menu bar in both appearances.

    :return: Process exit code.
    """
    if not app_running():
        print("mpm.app is not running: build it with tools/package.sh and open it")
        return 1

    width, _ = display_size()
    ASSETS.mkdir(parents=True, exist_ok=True)
    for dark, appearance in ((False, "light"), (True, "dark")):
        set_appearance(dark)
        photograph(ASSETS / f"{PICTURE_STEM}-{appearance}.png", width)
    # Leave the runner as it was found, so a later capture starts light.
    set_appearance(dark=False)
    return 0


if __name__ == "__main__":
    sys.exit(main())
