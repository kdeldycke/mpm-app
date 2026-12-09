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

import json
import os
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
"""Width of a frame, in points: the card draws its desktop 30rem wide. The
height is the minimum: the frame grows to hold the panel whole, whose footer a
fixed height cut mid-row."""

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


APP = ROOT / "dist" / "mpm.app" / "Contents" / "MacOS" / "mpm-app"
"""The executable the capture launches, as `tools/package.sh` built it."""

STAND_IN_DIR = ROOT / "dist" / "stand-in"
"""Folder the stand-in `mpm` lives in, which outlives the launched app."""


def launch_app() -> None:
    """Launch the app against the sample packages, as the panel renders do.

    A runner has no package manager, so the real `mpm` reports hundreds of errors
    and the panel shows an error state that no other picture of the app carries.
    The panel renders solve this with a stand-in `mpm` that serves the recorded
    packages of `bar-plugin/docs/outdated-sample.json`; the same stand-in and the
    same layout preferences are given to the launched app, so every picture of
    the app shows one machine. `MPM_APP_BINARY` is how the app finds its `mpm`,
    which a plain `open` cannot hand it.

    :raises RuntimeError: When the app is neither running nor launchable.
    """
    if app_running():
        print("mpm.app is already running")
        return
    if not APP.is_file():
        msg = f"{APP} is missing: build it with tools/package.sh first"
        raise RuntimeError(msg)
    sys.path.insert(0, str(ROOT / "tools"))
    try:
        import panel_screenshots_update  # noqa: PLC0415
    finally:
        sys.path.remove(str(ROOT / "tools"))
    version = json.loads((ROOT / "vendor" / "mpm.json").read_text(encoding="UTF-8"))
    STAND_IN_DIR.mkdir(parents=True, exist_ok=True)
    stand_in = STAND_IN_DIR / "mpm"
    stand_in.write_text(
        panel_screenshots_update.STAND_IN_MPM.replace("@VERSION@", version["version"]),
        encoding="UTF-8",
    )
    stand_in.chmod(0o755)
    environment = {
        **os.environ,
        "MPM_APP_BINARY": str(stand_in),
        "FAKE_MPM_OUTDATED": str(panel_screenshots_update.FIXTURE),
    }
    subprocess.Popen(
        [str(APP), *panel_screenshots_update.PREFERENCES],
        env=environment,
        start_new_session=True,
    )
    # The item draws a box in a circle while the first check runs, and the box
    # alone once it settles: the frame wants the settled one.
    deadline = time.monotonic() + 25
    while not app_running():
        if time.monotonic() > deadline:
            msg = "the app did not come up"
            raise RuntimeError(msg)
        time.sleep(0.5)
    time.sleep(10.0)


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
    # The picture paints the desktop far slower than it is set: a fresh display
    # stays black for several seconds, and the first frame photographed it that
    # way twice. The next display inherits the picture once painted.
    time.sleep(8.0)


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
    return panel_bounds()


def panel_bounds() -> dict[str, float] | None:
    """Read where the panel sits.

    :return: The panel's bounds, or `None` when no window of the app is up.
    """
    script = """
tell application "System Events"
  tell process "mpm-app"
    if (count of windows) is 0 then return "none"
    set p to position of window 1
    set s to size of window 1
    return (item 1 of p as string) & "," & (item 2 of p as string) & "," & \
      (item 1 of s as string) & "," & (item 2 of s as string)
  end tell
end tell
"""
    read = subprocess.run(
        ["osascript", "-e", script], check=False, capture_output=True, text=True
    )
    if read.returncode != 0 or read.stdout.strip() == "none":
        return None
    try:
        x, y, width, height = (float(part) for part in read.stdout.split(","))
    except ValueError:
        return None
    return {"x": x, "y": y, "width": width, "height": height}


def close_panel() -> None:
    """Close the panel, so the next `AXPress` opens it rather than closing it.

    `AXPress` toggles, so the same press that opens the panel closes it. Escape
    was tried first and reached the frontmost process instead, leaving the panel
    open for the second frame's press to toggle closed. The bounds are read back:
    a panel still up is reported, which is the failure it causes.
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
    subprocess.run(["osascript", "-e", press], check=False, capture_output=True)
    time.sleep(0.5)
    if panel_bounds() is not None:
        print("the panel did not close after the second press")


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


def block_mean(
    path: Path, rows: list[bytes], channels: int, region: tuple[int, int, int, int]
) -> float:
    """Average one rectangle of a decoded frame.

    :param path: The picture the rows came from, named in errors.
    :param rows: The decoded rows of the whole frame.
    :param channels: Samples per pixel of the rows.
    :param region: The rectangle, as pixel `x0, y0, x1, y1`.
    :return: The mean brightness of the rectangle, from 0 to 255.
    """
    x0, y0, x1, y1 = region
    if y1 > len(rows) or x1 * channels > len(rows[0]):
        msg = f"{path.name} does not cover the panel block {region}"
        raise RuntimeError(msg)
    total = 0
    count = 0
    for y in range(y0, y1):
        line = rows[y]
        for x in range(x0, x1):
            total += sum(line[x * channels : x * channels + channels]) // channels
            count += 1
    return total / count


def frame_metrics(
    path: Path,
    scale: float,
    bounds: dict[str, float] | None,
    rect_left: float,
) -> tuple[float, float, float]:
    """Measure the three gates of a frame: the bar, the panel, the wallpaper.

    The panel is measured over its own reported bounds, not row-wise across the
    frame: a row of the capture mixes the panel with whatever flanks it, and on
    a bare desktop that mix lands in the wallpaper's brightness window and the
    gate misses a panel that is plainly there. The wallpaper is measured beside
    the panel, so a frame whose ground never landed is caught by its own gate.

    :param path: The picture to measure.
    :param scale: Pixels of the picture per point of the screen.
    :param bounds: The panel's screen bounds, or `None` when none appeared.
    :param rect_left: The x origin of the captured rectangle, in points.
    :return: The bar's brightness, the panel block's mean, and the wallpaper
        block's mean; the latter two are `-1` when their block is absent.
    """
    channels = png_channels(path)
    bar_rows = max(1, int(BAR_HEIGHT * scale))
    frame_height = struct.unpack(">I", path.read_bytes()[20:24])[0]
    strip = png_rows(path, frame_height)
    total = 0
    count = 0
    for line in strip[:bar_rows]:
        for index in range(0, len(line), channels):
            total += sum(line[index : index + channels]) // channels
            count += 1
    brightness = total / count

    if bounds is None:
        return brightness, -1.0, -1.0
    px = (bounds["x"] - rect_left) * scale
    py = bounds["y"] * scale
    pw = bounds["width"] * scale
    ph = bounds["height"] * scale
    # The middle half of the panel: clear of its header and its foot.
    panel = block_mean(
        path,
        strip,
        channels,
        (
            int(px + pw * 0.25),
            int(py + ph * 0.25),
            int(px + pw * 0.75),
            int(py + ph * 0.75),
        ),
    )
    # The wallpaper around the panel: a strip left of it when the capture holds
    # one, and rows below it otherwise.
    wx = int((bounds["x"] - 40 - rect_left) * scale)
    wallpaper = -1.0
    if wx > 0:
        wallpaper = block_mean(
            path,
            strip,
            channels,
            (wx, int(py + ph * 0.25), wx + 10, int(py + ph * 0.75)),
        )
    else:
        below = int((bounds["y"] + bounds["height"] + 20) * scale)
        if below + 40 < frame_height:
            wallpaper = block_mean(
                path,
                strip,
                channels,
                (int(px), below, int(px + pw), below + 40),
            )
    return brightness, panel, wallpaper


def main() -> int:
    """Photograph the panel open on the desktop, in both appearances.

    :return: Process exit code.
    """
    try:
        launch_app()
    except RuntimeError as exc:
        print(exc)
        return 1

    helper = display_helper()
    ASSETS.mkdir(parents=True, exist_ok=True)
    pictures = {}
    metrics: dict[str, dict[str, float]] = {}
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
            # Tall enough to hold the panel whole, with wallpaper below it.
            wanted = bounds["y"] + bounds["height"] + 10 if bounds else CAPTURE[1]
            bottom = min(height, max(CAPTURE[1], wanted))
            rect = f"{left:.0f},{top:.0f},{right - left:.0f},{bottom - top:.0f}"
            photograph(DIAGNOSTICS / f"{appearance}.png", full)
            photograph(pictures[appearance], rect)
            # `AXPress` toggles: the next frame starts from a closed panel.
            close_panel()
        header = struct.unpack(">II", pictures[appearance].read_bytes()[16:24])
        scale = header[1] / CAPTURE[1]
        brightness, panel, wallpaper = frame_metrics(
            pictures[appearance], scale, bounds, left
        )
        metrics[appearance] = {
            "bar": brightness,
            "panel": panel,
            "wallpaper": wallpaper,
        }
        name = pictures[appearance].relative_to(ROOT)
        print(
            f"{name}: {header[0]}x{header[1]}, bar at {brightness:.0f}, "
            f"panel {panel:.0f}, wallpaper {wallpaper:.0f}"
        )
    # Leave the runner as it was found, so a later capture starts light.
    set_appearance(dark=False)

    # The switch is the part that fails silently: a bar that never repainted
    # gives two bright frames, and nothing in the pictures says so.
    # A repaint takes the bar from about 220 to about 40, so a pair that differs by
    # a rounding error is a bar that never switched.
    if metrics["light"]["bar"] - metrics["dark"]["bar"] < 30:
        print(
            "the menu bar did not repaint: it reads "
            f"{metrics['light']['bar']:.0f} in the light appearance and "
            f"{metrics['dark']['bar']:.0f} in the dark one"
        )
        return 1
    # Every other capture of the page is at 2x, so a 1x frame has no place there.
    if scale < 2:
        print(f"the capture came back at {scale:g}x, not 2x: raise a 2x display first")
        return 1
    # The panel itself: the light one reads about 240 over its block, the dark
    # one about 25, and a frame without it carries the wallpaper there instead.
    for appearance, (low, high) in (("light", (220, 256)), ("dark", (0, 100))):
        panel = metrics[appearance]["panel"]
        if not low <= panel <= high:
            print(
                f"the panel did not open in the {appearance} frame: its block "
                f"reads {panel:.0f}, and {low} to {high} is the panel's range"
            )
            return 1
    # The ground: the gradient reads 180 to 230 beside the panel, and a desktop
    # whose picture never landed reads near 0.
    for appearance, (low, high) in (("light", (150, 240)), ("dark", (150, 240))):
        wallpaper = metrics[appearance]["wallpaper"]
        if wallpaper >= 0 and not low <= wallpaper <= high:
            print(
                f"the wallpaper did not land in the {appearance} frame: it "
                f"reads {wallpaper:.0f} beside the panel"
            )
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())