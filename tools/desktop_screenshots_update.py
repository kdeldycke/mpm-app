#!/usr/bin/env python3
"""Photograph the panel of mpm.app open on the desktop, for the documentation.

Writes `docs/assets/desktop-{light,dark}.png`: the top-right corner of the main
display, menu bar, status item, panel and wallpaper together, at the size the
landing page of https://mpm.run/ draws it. Every pixel comes from the app or
from the system: the panel is opened with `AXPress`, the accessibility action
that reaches a SwiftUI `MenuBarExtra(.window)` where a mouse event and System
Events' `click` do not. Each frame has a touchscreen twin,
`docs/assets/desktop-touch-{light,dark}.png`, taken from the same open panel with
the rows of a finger and the touch area of each small control drawn over it (see
`show_touch_targets`).

The status item only exists while the app runs. Build the bundle with
`tools/package.sh` first: the script launches it against the stand-in `mpm` of
`tools/panel_screenshots_update.py`, unless a copy of the app already runs (see
`launch_app`).

The menu bar follows the system appearance, so the script switches it through
System Events, raises a fresh display per frame (a bar already up keeps the
appearance it started with), and measures the two frames: a bar that never
repainted reads as bright in both, and that is an error rather than a pair of
pictures. A frame that came back at one pixel per point is refused too, since
every other capture of the page is at 2x. So is a frame whose panel does not
hang from its icon: see `under_icon`.

A wallpaper is set first, since a runner has none: a black desktop behind the
panel says nothing about the app.

The frames are taken where they read the same from run to run, so a pull request
of new pictures carries a change of the app, not of the capture. The footer of
the panel formats how long ago the last check ran: the first frame waits until
that age reads `2 minutes ago` (see `FOOTER_AGE`). A new frame then replaces the
committed picture only when one of its color samples moved by more than `NOISE`.
The system icons right of the status item of the app stay out of that
comparison: they move by a pixel from run to run.

Usage: ``tools/desktop_screenshots_update.py``
"""

from __future__ import annotations

import json
import os
import shutil
import struct
import subprocess
import sys
import time
import zlib
from contextlib import contextmanager
from ctypes import CDLL, Structure, c_double, c_uint32
from pathlib import Path

TYPE_CHECKING = False
if TYPE_CHECKING:
    from collections.abc import Generator

ROOT = Path(__file__).resolve().parent.parent

ASSETS = ROOT / "docs" / "assets"
"""Folder of the pictures, beside the renders of the panel."""

PICTURE_STEM = "desktop"
"""Name of the pictures: the landing page names them the same."""

TOUCH_STEM = f"{PICTURE_STEM}-touch"
"""Name of the touchscreen twins of the pictures."""

BUNDLE_ID = "run.mpm.app"
"""Domain of the user defaults of the app: the bundle identifier that
`tools/package.sh` gives it."""

TOUCH_TARGETS = "showsTouchTargets"
"""User default of the app that draws the touch area of each small control over
it, and that decides the height of the rows of the panel:
`PrefKey.showsTouchTargets` of the app."""

TOUCH_SETTLE = 1.0
"""Seconds the app takes to redraw the panel after the user default changes."""

CAPTURE = (480, 420)
"""Width of a frame, in points: the card draws its desktop 30rem wide. The
height is the minimum: the frame grows to hold the panel whole, whose footer a
fixed height cut mid-row."""

BAR_HEIGHT = 24
"""Height of the menu bar, in points, which the two frames are measured on."""

EDGE_SLACK = 12
"""Largest distance between an edge of the panel and the same edge of its icon, in
points. The app leaves a panel that macOS put a few points off, and the panel of
another icon is off by the width of an icon or more."""

SETTLE = 3.0
"""Seconds an appearance switch takes to land before a display is raised, which
then draws its bar in the new appearance."""

WALLPAPER = ASSETS / "wallpaper.png"
"""Ground of the frames, the same gradient the landing page draws around the
capture: a runner has no wallpaper of its own, and a black desktop behind the
panel says nothing about the app."""

DIAGNOSTICS = ROOT / "dist" / "desktop-diagnostics"
"""Folder of the full-screen evidence frames, uploaded by the workflow whether
the gates pass or not, since a closed panel has to be seen to be diagnosed."""

APP = ROOT / "dist" / "mpm.app" / "Contents" / "MacOS" / "mpm-app"
"""The executable the capture launches, as `tools/package.sh` built it."""

APP_PROCESS = "mpm.app/Contents/MacOS/mpm-app"
"""What the command line of a running copy of the app holds, wherever its bundle
sits: the pattern that `pgrep -f` and `pkill -f` match."""

UPDATE_CHECKS_OFF = ("-SUEnableAutomaticChecks", "NO")
"""Launch arguments that keep Sparkle from checking for updates.

`tools/package.sh` turns the automatic checks on, and gives the bundle the build
number 1. A check then finds the last release of the feed newer, and Sparkle
opens its update alert on the desktop that the frames show. Sparkle reads its
settings from the user defaults before the `Info.plist` of the bundle, and a
launch argument is a user default."""

STAND_IN_DIR = ROOT / "dist" / "stand-in"
"""Folder the stand-in `mpm` lives in, which outlives the launched app."""

BAR_PLUGIN_DOCS = ROOT / "bar-plugin" / "docs"
"""Folder of the capture tool of the bar plugin, which holds the display helper."""

FOOTER_AGE = (90.0, 150.0)
"""Ages of the last check, in seconds, that the footer reads as `2 minutes ago`.

`Date.RelativeFormatStyle` rounds an age to the nearest minute, so `1 minute ago`
holds for 30 seconds only, less than the two frames take together. The first
frame waits for the window to open, and a frame outside it fails the run: its
footer would read another age."""

NOISE = 16
"""Largest change of a color sample, out of 255, that keeps the committed picture.

In two captures of the same state, no sample moved by more than 1, all over the
frame. One changed digit of the footer moves samples by more than 100."""

REFERENCE_DATE = 978_307_200
"""Unix time of 2001-01-01, from which Foundation counts the dates it encodes."""

SNAPSHOT = Path.home() / "Library" / "Application Support" / "mpm-app" / "snapshot.json"
"""Cache the app writes after each check: its `generatedAt` is the date the footer
formats."""

PRESS = """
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
"""AppleScript that sends `AXPress` to the items of the app's own menu bars.

The press toggles the panel: the same script opens it and closes it."""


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
    """Tell whether a copy of the app runs.

    :return: Whether a process matches `APP_PROCESS`.
    """
    return (
        subprocess.run(
            ["pgrep", "-f", APP_PROCESS], capture_output=True, check=False
        ).returncode
        == 0
    )


def launch_app(preferences: tuple[str, ...] | None = None) -> None:
    """Launch the app against the sample packages, as the renders of the Settings do.

    A runner has no package manager, so the real `mpm` reports hundreds of errors
    and the panel shows an error state that no other picture of the app carries.
    `tools/panel_screenshots_update.py` solves this with a stand-in `mpm` that
    serves the recorded packages of `bar-plugin/docs/outdated-sample.json`; the
    same stand-in and the same layout preferences are given to the launched app,
    so every picture of the app shows one machine. `MPM_APP_BINARY` is how the app
    finds its `mpm`, which a plain `open` cannot hand it.

    :param preferences: The user defaults the app runs with, as arguments.
        Defaults to the layout of the panel of the renders.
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
        import panel_screenshots_update
    finally:
        sys.path.remove(str(ROOT / "tools"))
    STAND_IN_DIR.mkdir(parents=True, exist_ok=True)
    stand_in = STAND_IN_DIR / "mpm"
    panel_screenshots_update.write_stand_in(stand_in)
    environment = {
        **os.environ,
        "MPM_APP_BINARY": str(stand_in),
        "FAKE_MPM_OUTDATED": str(panel_screenshots_update.FIXTURE),
    }
    if preferences is None:
        preferences = panel_screenshots_update.PREFERENCES
    subprocess.Popen(
        [str(APP), *preferences, *UPDATE_CHECKS_OFF],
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


def check_age() -> float:
    """Read how long ago the app finished its last check.

    :return: The age of the last check, in seconds.
    :raises RuntimeError: When the app has written no check yet.
    """
    try:
        stamp = json.loads(SNAPSHOT.read_text(encoding="UTF-8"))["generatedAt"]
        return time.time() - (float(stamp) + REFERENCE_DATE)
    except (OSError, ValueError, KeyError, TypeError) as exc:
        msg = f"{SNAPSHOT} holds no date of a check: {exc}"
        raise RuntimeError(msg) from exc


def wait_for_footer_age() -> float:
    """Wait until the last check is old enough for the window of `FOOTER_AGE`.

    :return: The age of the last check when the wait ends, in seconds.
    """
    age = check_age()
    if age < FOOTER_AGE[0]:
        time.sleep(FOOTER_AGE[0] - age + 1.0)
        age = check_age()
    return age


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
    # stays black for several seconds. The next display inherits the picture
    # once painted.
    time.sleep(8.0)


def display_helper():
    """Load the capture tool of the bar plugin, for its virtual display.

    It already raises the 2x display a runner lacks, which is the only way a
    capture here comes back at the resolution the landing page needs.

    :return: The loaded module.
    """
    sys.path.insert(0, str(BAR_PLUGIN_DOCS))
    try:
        import bar_screenshots_update
    finally:
        sys.path.remove(str(BAR_PLUGIN_DOCS))
    return bar_screenshots_update


def open_panel() -> dict[str, float] | None:
    """Open the panel with `AXPress`, and report where it landed.

    On a runner, `AXPress` opens the panel of a SwiftUI `MenuBarExtra(.window)`,
    while a `CGEvent` mouse click and System Events' `click` leave the desktop
    bare (run 48116738217).

    The app's own menu bar is enumerated rather than the system's, so only the
    mpm item is pressed, and the panel's bounds are read back afterwards: on a
    runner with few status items the panel may hang at the left of the bar, far
    from the corner a hand-written rect would guess.

    :return: The panel's bounds, or `None` when no window of the app appeared.
    :raises RuntimeError: When the press itself is refused.
    """
    pressed = subprocess.run(
        ["osascript", "-e", PRESS], check=False, capture_output=True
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


def status_item_bounds() -> dict[str, float] | None:
    """Read where the status item of the app sits in the menu bar.

    The app lists its items in its own menu bars, the ones `open_panel` presses,
    and the status item is the one that ends furthest right in the top bar.

    :return: The item's bounds, or `None` when no item reports them.
    """
    script = """
tell application "System Events"
  tell process "mpm-app"
    set found to ""
    repeat with theBar in menu bars
      repeat with theItem in UI elements of theBar
        try
          set p to position of theItem
          set s to size of theItem
          set found to found & (item 1 of p as string) & "," & \
            (item 2 of p as string) & "," & (item 1 of s as string) & "," & \
            (item 2 of s as string) & linefeed
        end try
      end repeat
    end repeat
    return found
  end tell
end tell
"""
    read = subprocess.run(
        ["osascript", "-e", script], check=False, capture_output=True, text=True
    )
    if read.returncode != 0:
        return None
    items = []
    for line in read.stdout.splitlines():
        try:
            x, y, width, height = (float(part) for part in line.split(","))
        except ValueError:
            continue
        if y < BAR_HEIGHT:
            items.append({"x": x, "y": y, "width": width, "height": height})
    if not items:
        return None
    return max(items, key=lambda item: item["x"] + item["width"])


def close_panel() -> None:
    """Close the panel, so the next `AXPress` opens it rather than closing it.

    `AXPress` toggles, so the same press that opens the panel closes it. Escape
    does not: it reaches the frontmost process, and the panel stays open for the
    next frame's press to close. The bounds are read back: a panel still up is
    reported, which is the failure it causes.
    """
    subprocess.run(["osascript", "-e", PRESS], check=False, capture_output=True)
    time.sleep(0.5)
    if panel_bounds() is not None:
        print("the panel did not close after the second press")


def under_icon(panel: dict[str, float] | None, item: dict[str, float] | None) -> bool:
    """Tell whether the panel hangs from its icon.

    Their left edges line up, or their right edges when the panel has no room on
    the right of the icon, as on the screen of a runner.

    :param panel: The panel's bounds, or `None` when no window of the app is up.
    :param item: The bounds of the status item, or `None` when no item reports them.
    :return: Whether one pair of edges lines up, to `EDGE_SLACK` points. Without
        both bounds, nothing tells that it does.
    """
    if panel is None or item is None:
        return False
    left = panel["x"] - item["x"]
    right = left + panel["width"] - item["width"]
    return min(abs(left), abs(right)) <= EDGE_SLACK


def grew(panel: dict[str, float] | None, touch_panel: dict[str, float] | None) -> bool:
    """Tell whether the panel took the rows of a finger, which make it taller.

    :param panel: The bounds of the panel of a click, or `None` without a window.
    :param touch_panel: The bounds of the same panel for a finger, or `None`.
    :return: Whether the second panel is the taller one.
    """
    if panel is None or touch_panel is None:
        return False
    return touch_panel["height"] > panel["height"]


def capture_rect(
    panel: dict[str, float] | None, width: int, height: int
) -> tuple[float, float, float, float]:
    """Return the rectangle of a frame that holds the panel whole.

    The left edge of the panel sets the one of the frame, with the menu bar above
    the panel and the wallpaper around it.

    :param panel: The panel's bounds, or `None` when no window of the app appeared.
    :param width: Width of the screen, in points.
    :param height: Height of the screen, in points.
    :return: The rectangle, as `x, y, width, height` in points.
    """
    left = float(width - CAPTURE[0])
    bottom = float(CAPTURE[1])
    if panel is not None:
        left = min(panel["x"] - 20, left)
        bottom = max(panel["y"] + panel["height"] + 10, bottom)
    left = max(0.0, left)
    return left, 0.0, min(CAPTURE[0], width - left), min(bottom, height)


def as_argument(rect: tuple[float, float, float, float]) -> str:
    """Write a rectangle the way `photograph` takes it.

    :param rect: The rectangle, as `x, y, width, height` in points.
    :return: The same rectangle, in whole points.
    """
    return ",".join(f"{side:.0f}" for side in rect)


def bar_after(
    item: dict[str, float] | None,
    rect: tuple[float, float, float, float],
    scale: float,
) -> tuple[int, int, int, int] | None:
    """Return the part of a frame that holds the system icons.

    :param item: The bounds of the status item, or `None` when no item reports them.
    :param rect: The rectangle of the frame: see `capture_rect`.
    :param scale: Pixels of the frame per point of the screen.
    :return: The menu bar from the right end of the item to the edge of the frame,
        as pixel `x0, y0, x1, y1`, or `None` without an item.
    """
    if item is None:
        return None
    left, _, width, _ = rect
    return (
        int((item["x"] + item["width"] - left) * scale),
        0,
        int(width * scale),
        int(BAR_HEIGHT * scale),
    )


def describe(bounds: dict[str, float] | None) -> str:
    """Write bounds for the log of a run.

    :param bounds: The bounds, or `None` when System Events gave none.
    :return: The bounds, as `at x,y widthxheight` in points.
    """
    if bounds is None:
        return "nowhere"
    return "at {x:.0f},{y:.0f} {width:.0f}x{height:.0f}".format_map(bounds)


def show_touch_targets(shown: bool | None) -> None:
    """Draw the open panel of the running app for a finger, or for the pointer.

    For a finger, the rows are taller and the touch areas show. Without the user
    default, the app decides by the way the panel opened, and it takes an
    opening with no click, like the one of `AXPress`, for a tap of a finger.

    The app redraws when another process writes its user defaults, so the panel
    stays open between the two frames, and both show one state of the app.

    :param shown: Whether to draw the panel for a finger, or `None` to delete the
        user default.
    """
    if shown is None:
        command = ["defaults", "delete", BUNDLE_ID, TOUCH_TARGETS]
    else:
        value = "YES" if shown else "NO"
        command = ["defaults", "write", BUNDLE_ID, TOUCH_TARGETS, "-bool", value]
    # A delete fails on a key that is not there, which leaves the same state.
    subprocess.run(command, check=shown is not None)
    time.sleep(TOUCH_SETTLE)


@contextmanager
def pointer_panel() -> Generator[None, None, None]:
    """Draw the panel for the pointer from its opening, whatever opens it.

    The user default is gone once the block ends, even on an error: left behind,
    it would keep the rows of an installed copy of the app small under a finger.
    """
    show_touch_targets(False)
    try:
        yield
    finally:
        show_touch_targets(None)


def photograph(path: Path, rect: str) -> None:
    """Photograph a rectangle of the screen into a picture.

    :param path: Where to write the picture.
    :param rect: The rectangle to photograph, as `x,y,width,height` in points.
    :raises RuntimeError: When the screen cannot be photographed.
    """
    try:
        subprocess.run(["screencapture", "-x", "-o", "-R", rect, str(path)], check=True)
    except subprocess.CalledProcessError as exc:
        msg = (
            f"screencapture refused {rect}: the process needs the Screen Recording "
            "grant, which a runner holds and a terminal does not"
        )
        raise RuntimeError(msg) from exc


def png_size(path: Path) -> tuple[int, int]:
    """Read the size a PNG declares in its header.

    :param path: The picture to read.
    :return: Its width and height, in pixels.
    """
    width, height = struct.unpack(">II", path.read_bytes()[16:24])
    return width, height


def png_rows(path: Path) -> list[bytes]:
    """Decode the rows of a PNG into their samples.

    `screencapture` writes an 8-bit PNG, indexed or not, without interlacing,
    which is the whole of what this reader takes. An indexed picture comes back
    as RGB samples, and any other with the samples it stores, alpha included.

    :param path: The picture to read.
    :return: One `bytes` of samples per row.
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
    for row in range(height):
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
        # The next row unfilters against this one as stored: palette indexes for
        # an indexed picture, not the colors they name.
        previous = line
        if colour == 3:
            expanded = bytearray()
            for index in line:
                expanded.extend(palette[index * 3 : index * 3 + 3])
            line = expanded
        decoded.append(bytes(line))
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


def pixel_brightness(line: bytes, x: int, channels: int) -> int:
    """Average the color samples of one pixel, its alpha sample left out.

    `screencapture` writes an alpha sample, always opaque: averaged in, it pulls
    every reading a quarter of the way to white.

    :param line: A decoded row.
    :param x: The pixel's column.
    :param channels: Samples per pixel of the row.
    :return: The pixel's brightness, from 0 to 255.
    """
    start = x * channels
    colors = 3 if channels >= 3 else 1
    return sum(line[start : start + colors]) // colors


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
            total += pixel_brightness(line, x, channels)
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
    strip = png_rows(path)
    frame_height = len(strip)
    total = 0
    count = 0
    for line in strip[:bar_rows]:
        for x in range(len(line) // channels):
            total += pixel_brightness(line, x, channels)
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


def differs(
    candidate: Path, committed: Path, ignored: tuple[int, int, int, int] | None
) -> bool:
    """Tell whether a new frame shows more than the noise of a capture.

    :param candidate: The new frame.
    :param committed: The picture it would replace.
    :param ignored: A rectangle left out of the comparison, as pixel
        `x0, y0, x1, y1`, or `None` to compare every pixel.
    :return: Whether a color sample outside `ignored` moved by more than
        `NOISE`, the two pictures differ in size, either one is gray, or the
        committed picture is missing.
    """
    if not committed.is_file():
        return True
    size = png_size(candidate)
    if png_size(committed) != size:
        return True
    width, height = size
    new_channels = png_channels(candidate)
    old_channels = png_channels(committed)
    # A gray picture holds fewer than the three color samples compared here.
    if min(new_channels, old_channels) < 3:
        return True
    new_rows = png_rows(candidate)
    old_rows = png_rows(committed)
    x0, y0, x1, y1 = ignored or (0, 0, 0, 0)
    for y in range(height):
        new = new_rows[y]
        old = old_rows[y]
        if new_channels == old_channels and new == old:
            continue
        for x in range(width):
            if x0 <= x < x1 and y0 <= y < y1:
                continue
            for sample in range(3):
                change = new[x * new_channels + sample] - old[x * old_channels + sample]
                if abs(change) > NOISE:
                    return True
    return False


def update(
    candidate: Path, picture: Path, ignored: tuple[int, int, int, int] | None
) -> None:
    """Replace a committed picture with its new frame, unless it differs by noise only.

    :param candidate: The new frame.
    :param picture: The committed picture.
    :param ignored: A rectangle left out of the comparison: see `differs`.
    """
    name = picture.relative_to(ROOT)
    if differs(candidate, picture, ignored):
        shutil.copyfile(candidate, picture)
        print(f"{name}: updated")
    else:
        print(f"{name}: kept, the new frame differs by noise only")


def main() -> int:
    """Photograph the panel open on the desktop, in both appearances.

    :return: Process exit code.
    """
    try:
        launch_app()
        check_age()
    except RuntimeError as exc:
        print(exc)
        return 1

    helper = display_helper()
    ASSETS.mkdir(parents=True, exist_ok=True)
    pictures = {}
    candidates = {}
    touch_pictures = {}
    touch_candidates = {}
    ignored: dict[str, tuple[int, int, int, int] | None] = {}
    touch_ignored: dict[str, tuple[int, int, int, int] | None] = {}
    panels: dict[str, dict[str, float] | None] = {}
    touch_panels: dict[str, dict[str, float] | None] = {}
    items: dict[str, dict[str, float] | None] = {}
    metrics: dict[str, dict[str, float]] = {}
    ages: list[float] = []
    scale = 1.0
    for dark, appearance in ((False, "light"), (True, "dark")):
        set_appearance(dark)
        pictures[appearance] = ASSETS / f"{PICTURE_STEM}-{appearance}.png"
        # The new frame lands beside the evidence. It replaces the committed
        # picture once every gate passed, and only if it shows more than noise.
        candidates[appearance] = DIAGNOSTICS / f"{PICTURE_STEM}-{appearance}.png"
        touch_pictures[appearance] = ASSETS / f"{TOUCH_STEM}-{appearance}.png"
        touch_candidates[appearance] = DIAGNOSTICS / f"{TOUCH_STEM}-{appearance}.png"
        # A fresh display per frame: its bar is drawn after the switch, where a
        # bar already up keeps the appearance it started with. The panel opens
        # after the display, so it hangs from the item that display drew.
        with helper.virtual_display(), pointer_panel():
            set_wallpaper()
            width, height = display_size()
            # Evidence for the gates: the whole screen, saved whatever happens.
            DIAGNOSTICS.mkdir(parents=True, exist_ok=True)
            full = f"0,0,{width},{height}"
            age = wait_for_footer_age()
            ages.append(age)
            print(f"{appearance}: last check {age:.0f} s old", flush=True)
            panel = panels[appearance] = open_panel()
            print(f"{appearance}: panel {describe(panel)}", flush=True)
            rect = capture_rect(panel, width, height)
            photograph(DIAGNOSTICS / f"{appearance}.png", full)
            photograph(candidates[appearance], as_argument(rect))
            show_touch_targets(True)
            # The rows of a finger make the panel taller: its twin takes a
            # rectangle of its own, which holds it whole too.
            touch_panel = touch_panels[appearance] = panel_bounds()
            print(f"{appearance}: panel of a finger {describe(touch_panel)}")
            touch_rect = capture_rect(touch_panel, width, height)
            photograph(touch_candidates[appearance], as_argument(touch_rect))
            ages.append(check_age())
            item = items[appearance] = status_item_bounds()
            print(f"{appearance}: icon {describe(item)}", flush=True)
            # `AXPress` toggles: the next frame starts from a closed panel.
            close_panel()
        frame_width, frame_height = png_size(candidates[appearance])
        # Pixels per point, read on the width: the height grows with the panel.
        scale = frame_width / round(rect[2])
        brightness, block, wallpaper = frame_metrics(
            candidates[appearance], scale, panel, rect[0]
        )
        metrics[appearance] = {
            "bar": brightness,
            "panel": block,
            "wallpaper": wallpaper,
        }
        ignored[appearance] = bar_after(item, rect, scale)
        touch_ignored[appearance] = bar_after(item, touch_rect, scale)
        name = candidates[appearance].relative_to(ROOT)
        print(
            f"{name}: {frame_width}x{frame_height}, bar at {brightness:.0f}, "
            f"panel {block:.0f}, wallpaper {wallpaper:.0f}"
        )
    # Leave the runner as it was found, so a later capture starts light.
    set_appearance(dark=False)

    # The switch is the part that fails silently: a bar that never repainted
    # gives two bright frames, and nothing in the pictures says so.
    # A repaint takes the bar from about 210 to about 40, so a pair that differs by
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
    # The panel itself: the light one reads about 240 over its block and the dark
    # one about 30. A frame without it carries the wallpaper there instead, which
    # reads about 205.
    for appearance, (low, high) in (("light", (220, 256)), ("dark", (0, 100))):
        block = metrics[appearance]["panel"]
        if not low <= block <= high:
            print(
                f"the panel did not open in the {appearance} frame: its block "
                f"reads {block:.0f}, and {low} to {high} is the panel's range"
            )
            return 1
    # The place of the panel: away from its icon, the frame shows a panel that no
    # click on the icon gives.
    for appearance, item in items.items():
        for bounds in (panels[appearance], touch_panels[appearance]):
            if not under_icon(bounds, item):
                print(
                    f"the panel does not hang from its icon in the {appearance} "
                    f"frame: panel {describe(bounds)}, icon {describe(item)}"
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
    # A frame outside the window reads another age in its footer, which the
    # comparison below would take for a change of the app.
    start, end = FOOTER_AGE
    if min(ages) < start or max(ages) >= end:
        print(
            f"the frames left the window of the footer: the last check was "
            f"{min(ages):.0f} to {max(ages):.0f} s old, and only {start:.0f} to "
            f"{end:.0f} s reads `2 minutes ago`. A check cached by an earlier "
            f"launch is older: remove {SNAPSHOT} before the app starts."
        )
        return 1
    for appearance, candidate in candidates.items():
        update(candidate, pictures[appearance], ignored[appearance])
    # A twin whose panel did not grow never got the rows of a finger, nor the
    # touch areas: it stays out, and the run fails once the frames are in place.
    failed = False
    for appearance, candidate in touch_candidates.items():
        if not grew(panels[appearance], touch_panels[appearance]):
            print(f"the rows of a finger did not show in the {appearance} frame")
            failed = True
            continue
        update(candidate, touch_pictures[appearance], touch_ignored[appearance])
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
