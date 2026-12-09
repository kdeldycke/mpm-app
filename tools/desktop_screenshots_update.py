#!/usr/bin/env python3
"""Photograph the panel of mpm.app open on the desktop, for the documentation.

Writes `docs/assets/desktop-{light,dark}.png`: the top-right corner of the main
display, menu bar, status item, panel and wallpaper together, at the size the
landing page of https://mpm.run/ draws it. Every pixel comes from the app or
from the system: the panel is opened with `AXPress`, the accessibility action
the probe of run 48116738217 proved reaches a SwiftUI `MenuBarExtra(.window)`
where a mouse event and System Events' `click` do not.

The app has to run: its status item only exists while the process does. Build
the bundle with `tools/package.sh`, `open` it, and let it settle before running
this script, which exits with `mpm.app is not running` otherwise.

The menu bar follows the system appearance, so the script switches it through
System Events, raises a fresh display per frame (a bar already up keeps the
appearance it started with), and measures the two frames: a bar that never
repainted reads as bright in both, and that is an error rather than a pair of
pictures. A frame that came back at one pixel per point is refused too, since
every other capture of the page is at 2x.

A wallpaper is set first, since a runner has none: a black desktop behind the
panel says nothing about the app.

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

SETTLE = 3.0
"""Seconds the preference daemon and the Dock take to come back before a display
is raised, which then draws its bar in the new appearance."""

WALLPAPER = ROOT / "assets" / "wallpaper.png"
"""Ground of the frames, the same gradient the landing page draws around the
capture: a runner has no wallpaper of its own, and a black desktop behind the
panel says nothing about the app."""

DIAGNOSTICS = ROOT / "dist" / "desktop-diagnostics"
"""Folder of the full-screen evidence frames, uploaded by the workflow whether
the gates pass or not, since a closed panel has to be seen to be diagnosed."""

BAR_PLUGIN_DOCS = ROOT / "bar-plugin" / "docs"
"""Folder of the capture tool of the bar plugin, which holds the display helper."""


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
    """Switch the system appearance.

    The supported switch is the one System Events offers, which asks the
    appearance preferences directly. A runner that grants no automation to
    `osascript` refuses it, and the preference is then written by hand, with
    `cfprefsd` restarted since it caches that write for every other process.

    Either way, the caller raises a display afterwards: a bar already up keeps
    the appearance it started with, and restarting `SystemUIServer` does not
    bring it back on macOS 26.

    :param dark: Whether to switch to the dark appearance.
    """
    wanted = "true" if dark else "false"
    script = (
        'tell application "System Events" to tell appearance preferences '
        f"to set dark mode to {wanted}"
    )
    switched = subprocess.run(
        ["osascript", "-e", script], check=False, capture_output=True
    )
    if switched.returncode == 0:
        time.sleep(SETTLE)
        return
    print(f"System Events refused the switch: {switched.stderr.decode().strip()}")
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
    # The preference daemon answers every other process from its cache, so the
    # write lands only once it restarts. `Dock` follows the appearance and is
    # restarted with it, so the bar and the desktop agree.
    for process in ("cfprefsd", "Dock"):
        subprocess.run(["killall", process], check=False, stderr=subprocess.DEVNULL)
    time.sleep(SETTLE)


def set_wallpaper() -> None:
    """Put the ground of the frames on the display, in both appearances.

    A wallpaper set through System Events lands on every desktop of the session,
    which is what a display raised afterwards picks up.
    """
    script = (
        'tell application "System Events" to tell every desktop to set picture to '
        f'"{WALLPAPER}"'
    )
    done = subprocess.run(["osascript", "-e", script], check=False, capture_output=True)
    if done.returncode != 0:
        print(f"System Events refused the wallpaper: {done.stderr.decode().strip()}")


def display_helper():
    """Load the capture tool of the bar plugin, for its virtual display.

    It already raises the 2x display a runner lacks, which is the only way a
    capture here comes back at the resolution the landing page needs.

    :return: The loaded module.
    """
    sys.path.insert(0, str(BAR_PLUGIN_DOCS))
    try:
        import bar_screenshots_update  # noqa: PLC0415
    finally:
        sys.path.remove(str(BAR_PLUGIN_DOCS))
    return bar_screenshots_update


def open_panel() -> dict[str, float] | None:
    """Open the panel with `AXPress`, and report where it landed.

    The probe of run 48116738217 measured which presses reach a SwiftUI
    `MenuBarExtra(.window)` on a runner: `AXPress` opens the panel, while a
    `CGEvent` mouse click and System Events' `click` leave the desktop bare.
    System Events enumerates the item by its role, since a `MenuBarExtra` reports
    one on a runner where no other item does.

    The app's own menu bar is enumerated rather than the system's, so only the
    mpm item is pressed, and the panel's bounds are read back afterwards: on a
    runner with few status items the panel may hang at the left of the bar, far
    from the corner a hand-written rect would guess.

    :return: The panel's bounds, or `None` when no window of the app appeared.
    :raises RuntimeError: When the press itself is refused.
    """
    press = """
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
    pressed = subprocess.run(
        ["osascript", "-e", press], check=False, capture_output=True
    )
    if pressed.returncode != 0:
        msg = f"AXPress was refused: {pressed.stderr.decode().strip()}"
        raise RuntimeError(msg)
    time.sleep(1.0)
    bounds = """
tell application "System Events"
  tell process "mpm-app"
    set theCount to count of windows
    if theCount is 0 then return "none"
    set p to position of window 1
    set s to size of window 1
    return (item 1 of p as string) & "," & (item 2 of p as string) & "," & \
      (item 1 of s as string) & "," & (item 2 of s as string)
  end tell
end tell
"""
    read = subprocess.run(
        ["osascript", "-e", bounds], check=False, capture_output=True, text=True
    )
    if read.returncode != 0 or read.stdout.strip() == "none":
        if read.returncode != 0:
            print(f"  bounds refused: {read.stderr.strip()}")
        return None
    try:
        x, y, width, height = (float(part) for part in read.stdout.split(","))
    except ValueError:
        print(f"  bounds unreadable: {read.stdout.strip()!r}")
        return None
    return {"x": x, "y": y, "width": width, "height": height}


def photograph(path: Path, rect: str) -> None:
    """Photograph a rectangle of the screen into a picture.

    :param path: Where to write the picture.
    :param rect: The rectangle to photograph, as `x,y,width,height` in points.
    :raises RuntimeError: When the screen cannot be photographed.
    """
    try:
        subprocess.run(
            ["screencapture", "-x", "-o", "-R", rect, str(path)], check=True
        )
    except subprocess.CalledProcessError as exc:
        msg = (
            f"screencapture refused {rect}: the process needs the Screen Recording "
            "grant, which a runner holds and a terminal does not"
        )
        raise RuntimeError(msg) from exc


def png_rows(path: Path, rows: int) -> list[bytes]:
    """Decode the top rows of a PNG into RGB samples.

    `screencapture` writes an 8-bit PNG, indexed or not, without interlacing,
    which is the whole of what this reader takes.

    :param path: The picture to read.
    :param rows: How many rows to decode from the top.
    :return: One `bytes` of RGB samples per decoded row.
    :raises RuntimeError: When the picture is in a form this reader lacks.
    """
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        msg = f"{path.name} is not a PNG"
        raise RuntimeError(msg)
    header = None
    palette = b""
    payload = bytearray()
    offset = 8
    while offset < len(data):
        length, tag = struct.unpack(">I4s", data[offset : offset + 8])
        chunk = data[offset + 8 : offset + 8 + length]
        offset += 12 + length
        if tag == b"IHDR":
            header = struct.unpack(">IIBBBBB", chunk)
        elif tag == b"PLTE":
            palette = chunk
        elif tag == b"IDAT":
            payload.extend(chunk)
        elif tag == b"IEND":
            break
    if header is None:
        msg = f"{path.name} carries no header"
        raise RuntimeError(msg)
    width, height, depth, colour, _, _, interlace = header
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}.get(colour)
    if depth != 8 or channels is None or interlace != 0:
        msg = f"{path.name} reads depth {depth}, colour {colour}, interlace {interlace}"
        raise RuntimeError(msg)

    raw = zlib.decompress(bytes(payload))
    stride = width * channels
    previous = bytearray(stride)
    decoded = []
    for row in range(min(rows, height)):
        start = row * (stride + 1)
        kind = raw[start]
        line = bytearray(raw[start + 1 : start + 1 + stride])
        if kind == 1:
            for index in range(channels, stride):
                line[index] = (line[index] + line[index - channels]) & 0xFF
        elif kind == 2:
            for index in range(stride):
                line[index] = (line[index] + previous[index]) & 0xFF
        elif kind == 3:
            for index in range(stride):
                left = line[index - channels] if index >= channels else 0
                line[index] = (line[index] + ((left + previous[index]) >> 1)) & 0xFF
        elif kind == 4:
            for index in range(stride):
                left = line[index - channels] if index >= channels else 0
                up = previous[index]
                corner = previous[index - channels] if index >= channels else 0
                estimate = left + up - corner
                to_left = abs(estimate - left)
                to_up = abs(estimate - up)
                to_corner = abs(estimate - corner)
                if to_left <= to_up and to_left <= to_corner:
                    nearest = left
                elif to_up <= to_corner:
                    nearest = up
                else:
                    nearest = corner
                line[index] = (line[index] + nearest) & 0xFF
        elif kind != 0:
            msg = f"{path.name} uses filter {kind}"
            raise RuntimeError(msg)
        if colour == 3:
            expanded = bytearray()
            for index in line:
                expanded.extend(palette[index * 3 : index * 3 + 3])
            line = expanded
        decoded.append(bytes(line))
        previous = line
    return decoded


def png_channels(path: Path) -> int:
    """Read how many samples a decoded row of a picture holds per pixel.

    :param path: The picture to read.
    :return: The channel count of its pixels, 3 for an indexed picture.
    :raises RuntimeError: When the picture is in a form this reader lacks.
    """
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        msg = f"{path.name} is not a PNG"
        raise RuntimeError(msg)
    _, _, _, colour = struct.unpack(">IIBB", data[16:26])
    if colour == 3:
        return 3
    channels = {0: 1, 2: 3, 4: 2, 6: 4}.get(colour)
    if channels is None:
        msg = f"{path.name} reads colour type {colour}"
        raise RuntimeError(msg)
    return channels


def frame_metrics(path: Path, scale: float) -> tuple[float, float]:
    """Measure the two regions the gates read: the bar and the panel.

    The bar must sit at the top, and the panel is the wide light block that opens
    below it: its share is the count of its pixels over the strip under the bar.

    :param path: The picture to measure.
    :param scale: Pixels of the picture per point of the screen.
    :return: The mean brightness of the bar, and the panel's share of the strip.
    """
    bar_rows = max(1, int(BAR_HEIGHT * scale))
    channels = png_channels(path)
    total = 0
    count = 0
    strip = png_rows(path, CAPTURE[1])
    for line in strip[:bar_rows]:
        for index in range(0, len(line), channels):
            total += sum(line[index : index + channels]) // channels
            count += 1
    brightness = total / count
    # The panel: its rows sit outside the wallpaper's brightness window. The
    # gradient reads 199 to 221 row-wise, the light panel 240 to 255, the dark
    # one 23 to 37, and a bare desktop reads 0 to 15. A panel row leaves the
    # window without falling into the desktop's range.
    panel_rows = 0
    for line in strip[bar_rows:]:
        pixels = len(line) // channels
        total = sum(
            sum(line[index * channels : index * channels + channels]) // channels
            for index in range(pixels)
        )
        mean = total / pixels
        if 16 <= mean < 96 or mean > 235:
            panel_rows += 1
    share = panel_rows / max(1, len(strip) - bar_rows)
    return brightness, share


def main() -> int:
    """Photograph the panel open on the desktop, in both appearances.

    :return: Process exit code.
    """
    if not app_running():
        print("mpm.app is not running: build it with tools/package.sh and open it")
        return 1

    helper = display_helper()
    ASSETS.mkdir(parents=True, exist_ok=True)
    pictures = {}
    metrics = {}
    scale = 1.0
    for dark, appearance in ((False, "light"), (True, "dark")):
        set_appearance(dark)
        pictures[appearance] = ASSETS / f"{PICTURE_STEM}-{appearance}.png"
        # A fresh display per frame: its bar is drawn after the switch, where a
        # bar already up keeps the appearance it started with. The panel opens
        # after the display, so it hangs from the item that display drew.
        with helper.virtual_display():
            set_wallpaper()
            width, height = display_size()
            # Evidence for the gates: the whole screen, saved whatever happens.
            DIAGNOSTICS.mkdir(parents=True, exist_ok=True)
            full = f"0,0,{width},{height}"
            bounds = open_panel()
            if bounds is None:
                print(f"{appearance}: no window of the app appeared")
                left = width - CAPTURE[0]
            else:
                print(
                    f"{appearance}: panel at {bounds['x']:.0f},{bounds['y']:.0f} "
                    f"{bounds['width']:.0f}x{bounds['height']:.0f}"
                )
                # Anchor the capture on the panel: its left edge in frame, with
                # the bar above and the wallpaper around it.
                left = max(0.0, min(bounds["x"] - 20, width - CAPTURE[0]))
            top = 0.0
            right = min(width, left + CAPTURE[0])
            bottom = min(height, top + CAPTURE[1])
            rect = f"{left:.0f},{top:.0f},{right - left:.0f},{bottom - top:.0f}"
            photograph(DIAGNOSTICS / f"{appearance}.png", full)
            photograph(pictures[appearance], rect)
        header = struct.unpack(">II", pictures[appearance].read_bytes()[16:24])
        scale = header[1] / CAPTURE[1]
        metrics[appearance] = frame_metrics(pictures[appearance], scale)
        name = pictures[appearance].relative_to(ROOT)
        print(
            f"{name}: {header[0]}x{header[1]}, bar at {metrics[appearance][0]:.0f}, "
            f"panel {metrics[appearance][1]:.0%}"
        )
    # Leave the runner as it was found, so a later capture starts light.
    set_appearance(dark=False)

    # The switch is the part that fails silently: a bar that never repainted
    # gives two bright frames, and nothing in the pictures says so.
    # A repaint takes the bar from about 220 to about 40, so a pair that differs by
    # a rounding error is a bar that never switched.
    if metrics["light"][0] - metrics["dark"][0] < 30:
        print(
            "the menu bar did not repaint: it reads "
            f"{metrics['light'][0]:.0f} in the light appearance and "
            f"{metrics['dark'][0]:.0f} in the dark one"
        )
        return 1
    # Every other capture of the page is at 2x, so a 1x frame has no place there.
    if scale < 2:
        print(f"the capture came back at {scale:g}x, not 2x: raise a 2x display first")
        return 1
    # A frame is only published when the panel is in it: a press that opened
    # nothing leaves the wallpaper from the bar down.
    for appearance, (brightness, share) in metrics.items():
        if share < 0.2:
            print(
                f"the panel did not open in the {appearance} frame: its ground "
                f"covers {share:.0%} of the strip under the bar"
            )
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())