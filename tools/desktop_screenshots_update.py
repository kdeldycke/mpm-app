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
`AppleInterfaceStyle`, restarts the processes that draw the bar, and measures the
two frames it got: a bar that never repainted reads as bright in both, and that
is an error rather than a pair of pictures.

`monitorscale` gives the frames their resolution: `screencapture` returns one
pixel per point on a display that announces no backing scale, which is what a
runner has.

Usage: ``tools/desktop_screenshots_update.py``
"""

from __future__ import annotations

import struct
import subprocess
import sys
import time
import zlib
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

BAR_HEIGHT = 24
"""Height of the menu bar, in points, which the two frames are measured on."""

SETTLE = 5.0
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
    # The bar is drawn by SystemUIServer, and macOS 26 hands it to WindowManager
    # too: each reads the preference when it starts, so the bar repaints only
    # once both are restarted. A process that is not running fails the kill.
    for process in ("SystemUIServer", "WindowManager"):
        subprocess.run(["killall", process], check=False, stderr=subprocess.DEVNULL)
    time.sleep(SETTLE)


def capture_region(rect: str) -> bytes:
    """Photograph a rectangle of the screen into a bitmap.

    `screencapture` writes an indexed PNG, which nothing here can read back, so
    the rectangle is asked for in the uncompressed form and converted below.

    :param rect: The rectangle to photograph, as `x,y,width,height` in points.
    :return: The bytes of a bottom-up bitmap.
    :raises RuntimeError: When the screen cannot be photographed.
    """
    raw = ASSETS / f".{PICTURE_STEM}.bmp"
    try:
        subprocess.run(
            ["screencapture", "-x", "-o", "-t", "bmp", "-R", rect, str(raw)],
            check=True,
        )
        return raw.read_bytes()
    except subprocess.CalledProcessError as exc:
        msg = (
            f"screencapture refused {rect}: the process needs the Screen Recording "
            "grant, which a runner holds and a terminal does not"
        )
        raise RuntimeError(msg) from exc
    finally:
        raw.unlink(missing_ok=True)


def bitmap_rows(bitmap: bytes) -> tuple[int, int, int, int, bytes]:
    """Split a bitmap into the parts its rows are read with.

    :param bitmap: The bytes of a bitmap.
    :return: The first byte of the pixels, the width, the height, the depth in
        bytes, and the padding of a row.
    :raises RuntimeError: When the bytes are not a bitmap.
    """
    if bitmap[:2] != b"BM":
        msg = "the capture is not a bitmap"
        raise RuntimeError(msg)
    start = struct.unpack("<I", bitmap[10:14])[0]
    width, height = struct.unpack("<ii", bitmap[18:26])
    depth = struct.unpack("<H", bitmap[28:30])[0] // 8
    stride = (abs(width) * depth + 3) // 4 * 4
    return start, width, height, depth, stride


def bar_brightness(bitmap: bytes, scale: float) -> float:
    """Measure how bright the menu bar of a capture is.

    :param bitmap: The bytes of the capture.
    :param scale: Pixels of the capture per point of the screen.
    :return: Mean brightness of the bar's pixels, from 0 to 255.
    """
    start, _width, height, depth, stride = bitmap_rows(bitmap)
    rows = max(1, int(BAR_HEIGHT * scale))
    # A bitmap stores its rows bottom-up, so the menu bar closes the file.
    first = start + (abs(height) - rows) * stride
    total = 0
    count = 0
    for offset in range(first, first + rows * stride, depth):
        blue, green, red = bitmap[offset : offset + 3]
        total += (red + green + blue) // 3
        count += 1
    return total / count


def write_png(bitmap: bytes, path: Path) -> None:
    """Write a bitmap as the PNG the documentation publishes.

    :param bitmap: The bytes of the capture.
    :param path: Where to write the picture.
    """
    start, width, height, depth, stride = bitmap_rows(bitmap)
    body = bytearray()
    # Bitmap rows run bottom-up; a PNG starts at the top, and each of its rows
    # carries a filter byte, which zero leaves the samples as they are.
    for row in range(abs(height) - 1, -1, -1):
        body.append(0)
        line = start + row * stride
        for column in range(abs(width)):
            blue, green, red = bitmap[line + column * depth : line + column * depth + 3]
            body.extend((red, green, blue))

    def chunk(tag: bytes, payload: bytes) -> bytes:
        return (
            struct.pack(">I", len(payload))
            + tag
            + payload
            + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)
        )

    path.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, abs(height), 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(bytes(body), 9))
        + chunk(b"IEND", b"")
    )


def main() -> int:
    """Photograph the menu bar in both appearances.

    :return: Process exit code.
    """
    if not app_running():
        print("mpm.app is not running: build it with tools/package.sh and open it")
        return 1

    width, _height = display_size()
    scale = 1.0
    ASSETS.mkdir(parents=True, exist_ok=True)
    rect = f"{width - CAPTURE[0]},0,{CAPTURE[0]},{CAPTURE[1]}"
    pictures = {}
    brightness = {}
    for dark, appearance in ((False, "light"), (True, "dark")):
        set_appearance(dark)
        bitmap = capture_region(rect)
        scale = struct.unpack("<ii", bitmap[18:26])[1] / CAPTURE[1]
        brightness[appearance] = bar_brightness(bitmap, scale)
        pictures[appearance] = ASSETS / f"{PICTURE_STEM}-{appearance}.png"
        write_png(bitmap, pictures[appearance])
        name = pictures[appearance].relative_to(ROOT)
        print(f"{name}: bar at {brightness[appearance]:.0f}")
    # Leave the runner as it was found, so a later capture starts light.
    set_appearance(dark=False)

    # The switch is the part that fails silently: a bar that never repainted
    # gives two bright frames, and nothing in the pictures says so.
    if not brightness["light"] > brightness["dark"]:
        print(
            "the menu bar did not repaint: it reads "
            f"{brightness['light']:.0f} in the light appearance and "
            f"{brightness['dark']:.0f} in the dark one"
        )
        return 1
    # A frame is published at twice the points of the card, like every other
    # capture of the landing page.
    if scale < 2:
        print(f"the capture came back at {scale:g}x, not 2x: raise a 2x display first")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())