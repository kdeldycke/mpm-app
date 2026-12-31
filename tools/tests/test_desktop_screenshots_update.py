"""Tests of the PNG reader and of the frame gates of `desktop_screenshots_update`.

The helpers below write tiny PNG files with `zlib` and `struct`. They filter
each row the way a PNG encoder does, so the reader has real filters to undo. No
test needs a screen, `screencapture` or AppleScript.
"""

from __future__ import annotations

import json
import re
import struct
import subprocess
import zlib
from contextlib import nullcontext
from pathlib import Path
from types import SimpleNamespace

import pytest
from desktop_screenshots_update import (
    BAR_HEIGHT,
    BUNDLE_ID,
    EDGE_SLACK,
    FOOTER_AGE,
    NOISE,
    REFERENCE_DATE,
    ROOT,
    TOUCH_TARGETS,
    bar_after,
    block_mean,
    capture_rect,
    check_age,
    describe,
    differs,
    frame_metrics,
    grew,
    launch_app,
    main,
    panel_bounds,
    pixel_brightness,
    png_channels,
    png_rows,
    png_size,
    pointer_panel,
    show_touch_targets,
    status_item_bounds,
    under_icon,
    wait_for_footer_age,
)

TYPE_CHECKING = False
if TYPE_CHECKING:
    from collections.abc import Sequence

SIGNATURE = b"\x89PNG\r\n\x1a\n"
"""The eight bytes that open every PNG file."""

CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
"""Samples per stored pixel of each PNG colour type, at a depth of 8 bits."""

FRUIT_COLORS = (
    (200, 30, 40),
    (250, 220, 50),
    (90, 160, 60),
    (120, 60, 150),
)
"""The colors of a cherry, a lemon, a lime and a plum."""

PALETTE = bytes(sample for color in FRUIT_COLORS for sample in color) + bytes(
    sample for level in range(len(FRUIT_COLORS), 256) for sample in (level,) * 3
)
"""A palette of 256 entries: the fruits, then a gray for each other index.

Each index names a color, so a wrong index decodes to a gray, and the row keeps
its length.
"""

INDEXES = (
    (0, 1, 2, 3),
    (1, 2, 3, 0),
    (2, 3, 0, 1),
    (3, 0, 1, 2),
)
"""Palette indexes of a picture of 4 by 4 pixels: each row shifts the fruits by one."""

FRUIT_GRID = [[FRUIT_COLORS[index] for index in line] for line in INDEXES]
"""The colors that `INDEXES` name, row by row."""

INDEXED_STREAM = b"".join((
    bytes((0, 0, 1, 2, 3)),
    bytes((2, 1, 1, 1, 253)),
    bytes((3, 2, 1, 253, 1)),
    bytes((4, 1, 253, 1, 1)),
))
"""The rows of `INDEXES` as a PNG stores them, filtered by hand.

Each row starts with its filter: None, Up, Average, then Paeth. The filters
work on the palette indexes: each row after the first predicts its samples from
the indexes of the row above, not from the colors that they name.
"""

BAR_TOP = (230, 220, 210)
"""Color of the upper half of the menu bar, of brightness 220."""

BAR_BOTTOM = (190, 200, 210)
"""Color of the lower half of the menu bar, of brightness 200."""

GROUND = (170, 190, 210)
"""Color of the wallpaper, of brightness 190."""

PANEL_EDGE = (90, 100, 110)
"""Color of the outer quarter of the panel on each side, of brightness 100."""

PANEL_MIDDLE = (235, 240, 245)
"""Color of the middle half of the panel, of brightness 240."""

LEFT = 1000
"""Left edge of the captured rectangle on the screen, in points."""

NOW = 2_000_000_000.0
"""The Unix time that the stopped clock of the tests reads."""

SCREEN = (1600, 1200)
"""Size of the screen of a runner, in points."""

ICON = {"x": 1305.0, "y": 0.0, "width": 57.0, "height": 30.0}
"""Bounds of the status item on that screen."""

PANEL = {"x": 950.0, "y": 32.0, "width": 412.0, "height": 363.0}
"""Bounds of the panel under that item, whose right edge it takes."""

TOUCH_PANEL = {**PANEL, "height": 561.0}
"""Bounds of the same panel, with the rows of a finger."""


def chunks_to_png(*chunks: tuple[bytes, bytes]) -> bytes:
    """Frame chunks into the bytes of a PNG file, and close it with `IEND`."""
    framed = b"".join(
        struct.pack(">I", len(data))
        + tag
        + data
        + struct.pack(">I", zlib.crc32(tag + data))
        for tag, data in (*chunks, (b"IEND", b""))
    )
    return SIGNATURE + framed


def ihdr(
    width: int, height: int, colour: int, depth: int = 8, interlace: int = 0
) -> tuple[bytes, bytes]:
    """Return the `IHDR` chunk of a picture."""
    return b"IHDR", struct.pack(
        ">IIBBBBB", width, height, depth, colour, 0, 0, interlace
    )


def predict(kind: int, left: int, up: int, corner: int) -> int:
    """Return the prediction that one PNG filter makes for a sample."""
    if kind == 0:
        return 0
    if kind == 1:
        return left
    if kind == 2:
        return up
    if kind == 3:
        return (left + up) // 2
    estimate = left + up - corner
    to_left = abs(estimate - left)
    to_up = abs(estimate - up)
    to_corner = abs(estimate - corner)
    if to_left <= to_up and to_left <= to_corner:
        return left
    if to_up <= to_corner:
        return up
    return corner


def filter_rows(rows: Sequence[bytes], filters: Sequence[int], channels: int) -> bytes:
    """Filter rows of stored samples the way a PNG encoder does before it compresses.

    :param rows: The stored samples of each row: palette indexes for an indexed
        picture.
    :param filters: The filter of each row.
    :param channels: Samples per stored pixel.
    :return: Each row, after the byte that names its filter.
    """
    stream = bytearray()
    above = bytes(len(rows[0]))
    for row, kind in zip(rows, filters, strict=True):
        stream.append(kind)
        for index, sample in enumerate(row):
            left = row[index - channels] if index >= channels else 0
            corner = above[index - channels] if index >= channels else 0
            stream.append((sample - predict(kind, left, above[index], corner)) & 0xFF)
        above = row
    return bytes(stream)


def write_png(
    path: Path,
    rows: Sequence[bytes],
    colour: int,
    filters: Sequence[int] | None = None,
    palette: bytes = b"",
) -> Path:
    """Write a picture of 8-bit samples.

    :param path: Where to write the picture.
    :param rows: The stored samples of each row.
    :param colour: The PNG colour type.
    :param filters: The filter of each row, or `None` for no filter.
    :param palette: The content of a `PLTE` chunk, or nothing for no chunk.
    :return: The path of the picture.
    """
    channels = CHANNELS[colour]
    stream = filter_rows(rows, filters or [0] * len(rows), channels)
    chunks = [ihdr(len(rows[0]) // channels, len(rows), colour)]
    if palette:
        chunks.append((b"PLTE", palette))
    chunks.append((b"IDAT", zlib.compress(stream)))
    path.write_bytes(chunks_to_png(*chunks))
    return path


def write_grid(
    path: Path, grid: Sequence[Sequence[tuple[int, ...]]], colour: int = 2
) -> Path:
    """Write a picture whose pixels hold the samples of `grid`, with no filter."""
    rows = [bytes(sample for pixel in line for sample in pixel) for line in grid]
    return write_png(path, rows, colour)


def with_alpha(
    grid: Sequence[Sequence[tuple[int, ...]]], alpha: int = 255
) -> list[list[tuple[int, ...]]]:
    """Add one alpha sample to each pixel of `grid`."""
    return [[(*pixel, alpha) for pixel in line] for line in grid]


def moved(
    grid: Sequence[Sequence[tuple[int, ...]]], x: int, y: int, sample: int, delta: int
) -> list[list[tuple[int, ...]]]:
    """Return a copy of `grid` in which one sample of one pixel moved by `delta`."""
    copy = [list(line) for line in grid]
    pixel = list(copy[y][x])
    pixel[sample] += delta
    copy[y][x] = tuple(pixel)
    return copy


def gradient(width: int, height: int, channels: int) -> list[bytes]:
    """Return rows of samples that change at each step, so that each filter has work."""
    return [
        bytes((x * 37 + y * 101 + 13) % 256 for x in range(width * channels))
        for y in range(height)
    ]


def pixels(row: bytes, channels: int) -> list[tuple[int, ...]]:
    """Split a decoded row into the samples of each pixel."""
    return [
        tuple(row[start : start + channels]) for start in range(0, len(row), channels)
    ]


def paint(
    path: Path,
    size: tuple[int, int],
    scale: int,
    areas: Sequence[tuple[tuple[int, int, int, int], tuple[int, int, int]]],
    colour: int,
) -> Path:
    """Paint rectangles of color into a picture, each one over the ones before it.

    `size` and the rectangles `x0, y0, x1, y1` are in points, and each point is
    `scale` pixels wide and high. Colour type 6 adds an opaque alpha sample.
    """
    width, height = size[0] * scale, size[1] * scale
    grid = [[(0, 0, 0)] * width for _ in range(height)]
    for (x0, y0, x1, y1), color in areas:
        for y in range(y0 * scale, y1 * scale):
            grid[y][x0 * scale : x1 * scale] = [color] * ((x1 - x0) * scale)
    return write_grid(path, grid if colour == 2 else with_alpha(grid), colour)


def test_png_size(tmp_path: Path) -> None:
    """Read the width and the height from the header."""
    picture = write_png(tmp_path / "plum.png", gradient(7, 3, 3), 2)
    assert png_size(picture) == (7, 3)


@pytest.mark.parametrize(
    ("colour", "channels"),
    [(0, 1), (2, 3), (3, 3), (4, 2), (6, 4)],
    ids=["gray", "rgb", "indexed", "gray+alpha", "rgba"],
)
def test_png_channels(tmp_path: Path, colour: int, channels: int) -> None:
    """Count the samples of a decoded pixel: 3 for an indexed picture."""
    picture = tmp_path / "plum.png"
    picture.write_bytes(chunks_to_png(ihdr(2, 2, colour)))
    assert png_channels(picture) == channels


@pytest.mark.parametrize(
    ("content", "message"),
    [
        (b"GIF89a" + bytes(26), "plum.png is not a PNG"),
        (chunks_to_png(ihdr(2, 2, 5)), "plum.png reads colour type 5"),
    ],
    ids=["not a PNG", "unknown colour type"],
)
def test_png_channels_refuses(tmp_path: Path, content: bytes, message: str) -> None:
    """Refuse a file that is not a PNG, and a colour type that PNG does not define."""
    picture = tmp_path / "plum.png"
    picture.write_bytes(content)
    with pytest.raises(RuntimeError, match=re.escape(message)):
        png_channels(picture)


@pytest.mark.parametrize(
    "colour", [0, 2, 4, 6], ids=["gray", "rgb", "gray+alpha", "rgba"]
)
@pytest.mark.parametrize(
    "filters",
    [
        (0, 0, 0, 0),
        (1, 1, 1, 1),
        (2, 2, 2, 2),
        (3, 3, 3, 3),
        (4, 4, 4, 4),
        (1, 2, 3, 4),
    ],
    ids=["none", "sub", "up", "average", "paeth", "mixed"],
)
def test_png_rows_undoes_each_filter(
    tmp_path: Path, colour: int, filters: tuple[int, ...]
) -> None:
    """Decode the stored samples of each row, alpha included, whatever its filter."""
    rows = gradient(5, 4, CHANNELS[colour])
    picture = write_png(tmp_path / "pear.png", rows, colour, filters)
    assert png_rows(picture) == rows


def test_filter_rows_agrees_with_the_hand_filtered_stream() -> None:
    """The encoder of these tests writes the stream that was filtered by hand."""
    rows = [bytes(line) for line in INDEXES]
    assert filter_rows(rows, (0, 2, 3, 4), 1) == INDEXED_STREAM


def test_png_rows_unfilters_palette_indexes(tmp_path: Path) -> None:
    """Decode an indexed picture whose rows use the Up, Average and Paeth filters.

    The filters of an indexed picture predict palette indexes. Each row must
    unfilter against the indexes of the row above, not against their colors.
    """
    picture = tmp_path / "fruits.png"
    picture.write_bytes(
        chunks_to_png(
            ihdr(4, 4, 3),
            (b"PLTE", PALETTE),
            (b"IDAT", zlib.compress(INDEXED_STREAM)),
        )
    )
    assert [pixels(row, 3) for row in png_rows(picture)] == FRUIT_GRID


@pytest.mark.parametrize("kind", [2, 3, 4], ids=["up", "average", "paeth"])
def test_png_rows_expands_filtered_indexes(tmp_path: Path, kind: int) -> None:
    """Decode an indexed picture whose rows after the first all use one filter."""
    rows = [bytes(line) for line in INDEXES]
    picture = write_png(
        tmp_path / "fruits.png", rows, 3, (0, kind, kind, kind), PALETTE
    )
    assert [pixels(row, 3) for row in png_rows(picture)] == FRUIT_GRID


def test_png_rows_joins_split_data(tmp_path: Path) -> None:
    """Join the data of several `IDAT` chunks, and skip a chunk that it does not use."""
    rows = gradient(3, 2, 3)
    stream = zlib.compress(filter_rows(rows, (1, 4), 3))
    picture = tmp_path / "pear.png"
    picture.write_bytes(
        chunks_to_png(
            ihdr(3, 2, 2),
            (b"tEXt", b"Title\x00Orchard"),
            (b"IDAT", stream[:5]),
            (b"IDAT", stream[5:]),
        )
    )
    assert png_rows(picture) == rows


@pytest.mark.parametrize(
    ("content", "message"),
    [
        (b"GIF89a" + bytes(26), "pear.png is not a PNG"),
        (
            chunks_to_png((b"IDAT", zlib.compress(b"\x00\x00"))),
            "pear.png carries no header",
        ),
        (chunks_to_png(ihdr(1, 1, 2, depth=16)), "pear.png reads depth 16, colour 2"),
        (chunks_to_png(ihdr(1, 1, 5)), "pear.png reads depth 8, colour 5"),
        (
            chunks_to_png(ihdr(1, 1, 2, interlace=1)),
            "pear.png reads depth 8, colour 2, interlace 1",
        ),
        (
            chunks_to_png(ihdr(1, 1, 0), (b"IDAT", zlib.compress(b"\x05\x00"))),
            "pear.png uses filter 5",
        ),
    ],
    ids=[
        "not a PNG",
        "no header",
        "16-bit samples",
        "unknown colour type",
        "interlaced",
        "unknown filter",
    ],
)
def test_png_rows_refuses(tmp_path: Path, content: bytes, message: str) -> None:
    """Refuse each form of PNG that the reader does not decode."""
    picture = tmp_path / "pear.png"
    picture.write_bytes(content)
    with pytest.raises(RuntimeError, match=re.escape(message)):
        png_rows(picture)


@pytest.mark.parametrize(
    ("line", "x", "channels", "brightness"),
    [
        (bytes((10, 20, 30, 100, 150, 200)), 1, 3, 150),
        (bytes((30, 60, 90, 255)), 0, 4, 60),
        (bytes((70, 140)), 1, 1, 140),
        (bytes((70, 255, 140, 255)), 1, 2, 140),
        (bytes((1, 1, 2)), 0, 3, 1),
    ],
    ids=["rgb", "rgba", "gray", "gray+alpha", "rounds down"],
)
def test_pixel_brightness(line: bytes, x: int, channels: int, brightness: int) -> None:
    """Average the color samples of a pixel, and leave its alpha sample out."""
    assert pixel_brightness(line, x, channels) == brightness


def test_block_mean() -> None:
    """Average the brightness of the pixels in a rectangle."""
    rows = [
        bytes((10, 10, 10, 20, 20, 20, 90, 90, 90)),
        bytes((30, 30, 30, 40, 40, 40, 90, 90, 90)),
        bytes((90,) * 9),
    ]
    mean = block_mean(Path("orchard.png"), rows, 3, (0, 0, 2, 2))
    assert mean == pytest.approx(25.0)


@pytest.mark.parametrize(
    "region", [(0, 0, 4, 2), (0, 0, 2, 4)], ids=["too wide", "too tall"]
)
def test_block_mean_refuses_a_block_out_of_the_frame(
    region: tuple[int, int, int, int],
) -> None:
    """Refuse a rectangle that reaches past the decoded rows."""
    rows = [bytes((90,) * 9)] * 3
    message = f"orchard.png does not cover the panel block {region}"
    with pytest.raises(RuntimeError, match=re.escape(message)):
        block_mean(Path("orchard.png"), rows, 3, region)


@pytest.mark.parametrize("colour", [2, 6], ids=["rgb", "rgba"])
@pytest.mark.parametrize("scale", [1, 2])
@pytest.mark.parametrize(
    ("height", "bounds", "metrics"),
    [
        (140, None, (210.0, -1.0, -1.0)),
        (
            140,
            {"x": 1060.0, "y": 30.0, "width": 40.0, "height": 40.0},
            (210.0, 240.0, 190.0),
        ),
        (
            80,
            {"x": 1020.0, "y": 30.0, "width": 40.0, "height": 40.0},
            (210.0, 240.0, 190.0),
        ),
        (
            140,
            {"x": 1010.0, "y": 30.0, "width": 40.0, "height": 40.0},
            (210.0, 240.0, -1.0),
        ),
    ],
    ids=["no panel", "wide ground", "ground of a frame", "no ground"],
)
def test_frame_metrics(
    tmp_path: Path,
    colour: int,
    scale: int,
    height: int,
    bounds: dict[str, float] | None,
    metrics: tuple[float, float, float],
) -> None:
    """Measure the bar, the middle half of the panel, and the ground.

    The bar is measured over its whole height. The ground is measured left of
    the panel, in the 20 points that `capture_rect` leaves there, and not at all
    when the frame starts closer to the panel.
    """
    width = 120
    half = BAR_HEIGHT // 2
    areas = [
        ((0, 0, width, half), BAR_TOP),
        ((0, half, width, BAR_HEIGHT), BAR_BOTTOM),
        ((0, BAR_HEIGHT, width, height), GROUND),
    ]
    if bounds is not None:
        x0 = int(bounds["x"]) - LEFT
        y0 = int(bounds["y"])
        x1 = x0 + int(bounds["width"])
        y1 = y0 + int(bounds["height"])
        dx = int(bounds["width"]) // 4
        dy = int(bounds["height"]) // 4
        areas.extend((
            ((x0, y0, x1, y1), PANEL_EDGE),
            ((x0 + dx, y0 + dy, x1 - dx, y1 - dy), PANEL_MIDDLE),
        ))
    picture = paint(tmp_path / "frame.png", (width, height), scale, areas, colour)
    assert frame_metrics(picture, scale, bounds, LEFT) == pytest.approx(metrics)


@pytest.mark.parametrize(
    ("panel", "item", "expected"),
    [
        (PANEL, ICON, True),
        ({**PANEL, "x": ICON["x"]}, ICON, True),
        ({**PANEL, "x": ICON["x"] + EDGE_SLACK}, ICON, True),
        ({**PANEL, "x": ICON["x"] + EDGE_SLACK + 1}, ICON, False),
        ({**PANEL, "x": 0.0}, ICON, False),
        ({**PANEL, "x": PANEL["x"] + 36}, ICON, False),
        (None, ICON, False),
        (PANEL, None, False),
    ],
    ids=[
        "right edges",
        "left edges",
        "a few points off",
        "past the slack",
        "left of the screen",
        "next icon",
        "no panel",
        "no icon",
    ],
)
def test_under_icon(
    panel: dict[str, float] | None, item: dict[str, float] | None, expected: bool
) -> None:
    """The panel hangs from its icon by its left edge or by its right one."""
    assert under_icon(panel, item) is expected


@pytest.mark.parametrize(
    ("panel", "touch_panel", "expected"),
    [
        (PANEL, TOUCH_PANEL, True),
        (PANEL, PANEL, False),
        (PANEL, None, False),
        (None, TOUCH_PANEL, False),
    ],
    ids=["taller", "same", "no twin", "no panel"],
)
def test_grew(
    panel: dict[str, float] | None,
    touch_panel: dict[str, float] | None,
    expected: bool,
) -> None:
    """The rows of a finger make the panel taller."""
    assert grew(panel, touch_panel) is expected


@pytest.mark.parametrize(
    ("panel", "rect"),
    [
        (PANEL, (930, 0, 480, 420)),
        (TOUCH_PANEL, (930, 0, 480, 603)),
        ({**PANEL, "x": 1188.0}, (1120, 0, 480, 420)),
        ({**PANEL, "x": 5.0}, (0, 0, 480, 420)),
        ({**PANEL, "height": 1160.0}, (930, 0, 480, 1200)),
        (None, (1120, 0, 480, 420)),
    ],
    ids=[
        "pointer",
        "finger",
        "right of the screen",
        "left of the screen",
        "bottom of the screen",
        "no panel",
    ],
)
def test_capture_rect(
    panel: dict[str, float] | None, rect: tuple[int, int, int, int]
) -> None:
    """Frame the panel whole, and grow with it, inside the screen."""
    assert capture_rect(panel, *SCREEN) == rect


def test_bar_after() -> None:
    """Leave out the menu bar from the end of the icon to the edge of the frame."""
    rect = capture_rect(PANEL, *SCREEN)
    assert bar_after(ICON, rect, 2) == (864, 0, 960, BAR_HEIGHT * 2)
    assert bar_after(None, rect, 2) is None


def test_describe() -> None:
    """Write bounds in whole points."""
    assert describe(PANEL) == "at 950,32 412x363"
    assert describe(None) == "nowhere"


def test_differs_without_a_committed_picture(tmp_path: Path) -> None:
    """A new frame differs from a picture that does not exist."""
    candidate = write_grid(tmp_path / "new.png", FRUIT_GRID)
    assert differs(candidate, tmp_path / "missing.png", None)


def test_differs_on_another_size(tmp_path: Path) -> None:
    """A new frame differs from a picture of another size."""
    candidate = write_grid(tmp_path / "new.png", FRUIT_GRID)
    committed = write_grid(tmp_path / "old.png", FRUIT_GRID[:3])
    assert differs(candidate, committed, None)


@pytest.mark.parametrize("colour", [0, 4], ids=["gray", "gray+alpha"])
@pytest.mark.parametrize("gray_side", ["candidate", "committed"])
def test_differs_on_a_gray_picture(tmp_path: Path, colour: int, gray_side: str) -> None:
    """A gray picture differs, since it holds no three color samples to compare."""
    alpha = () if colour == 0 else (255,)
    gray = write_grid(
        tmp_path / "gray.png",
        [[(level, *alpha) for level in (10, 20, 30, 40)] for _ in range(4)],
        colour,
    )
    color = write_grid(tmp_path / "color.png", FRUIT_GRID)
    if gray_side == "candidate":
        assert differs(gray, color, None)
    else:
        assert differs(color, gray, None)


@pytest.mark.parametrize(
    ("delta", "expected"),
    [
        (0, False),
        (NOISE, False),
        (-NOISE, False),
        (NOISE + 1, True),
        (-NOISE - 1, True),
    ],
    ids=["same", "noise up", "noise down", "past noise up", "past noise down"],
)
def test_differs_past_noise_only(tmp_path: Path, delta: int, expected: bool) -> None:
    """A new frame differs once a color sample moved by more than `NOISE`."""
    committed = write_grid(tmp_path / "old.png", FRUIT_GRID)
    candidate = write_grid(tmp_path / "new.png", moved(FRUIT_GRID, 2, 1, 1, delta))
    assert differs(candidate, committed, None) is expected


@pytest.mark.parametrize(
    ("x", "y", "expected"),
    [(1, 0, False), (2, 1, False), (0, 0, True), (3, 1, True), (2, 2, True)],
    ids=["inside", "last inside", "left of", "right of", "below"],
)
def test_differs_leaves_the_ignored_rectangle_out(
    tmp_path: Path, x: int, y: int, expected: bool
) -> None:
    """A change in the ignored rectangle `x0, y0, x1, y1` is no difference."""
    committed = write_grid(tmp_path / "old.png", FRUIT_GRID)
    candidate = write_grid(tmp_path / "new.png", moved(FRUIT_GRID, x, y, 2, -30))
    assert differs(candidate, committed, (1, 0, 3, 2)) is expected


def test_differs_leaves_alpha_out(tmp_path: Path) -> None:
    """A change of the alpha samples alone is no difference."""
    committed = write_grid(tmp_path / "old.png", with_alpha(FRUIT_GRID, 255), 6)
    candidate = write_grid(tmp_path / "new.png", with_alpha(FRUIT_GRID, 0), 6)
    assert not differs(candidate, committed, None)


@pytest.mark.parametrize("kind", ["rgba", "indexed"])
def test_differs_compares_colors_across_kinds(tmp_path: Path, kind: str) -> None:
    """An RGB frame does not differ from a picture of another kind with its colors.

    The indexed picture uses the Up, Average and Paeth filters.
    """
    candidate = write_grid(tmp_path / "new.png", FRUIT_GRID)
    committed = tmp_path / "old.png"
    if kind == "rgba":
        write_grid(committed, with_alpha(FRUIT_GRID), 6)
    else:
        committed.write_bytes(
            chunks_to_png(
                ihdr(4, 4, 3),
                (b"PLTE", PALETTE),
                (b"IDAT", zlib.compress(INDEXED_STREAM)),
            )
        )
    assert not differs(candidate, committed, None)


def test_launch_app_turns_update_checks_off(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """Launch the app with the automatic checks of Sparkle turned off.

    A check that finds a later release opens the update alert of Sparkle behind
    the panel.
    """
    app = tmp_path / "mpm-app"
    app.touch()
    running = iter((False, True))
    launched: list[list[str]] = []
    monkeypatch.setattr("desktop_screenshots_update.APP", app)
    monkeypatch.setattr("desktop_screenshots_update.STAND_IN_DIR", tmp_path / "bin")
    monkeypatch.setattr("desktop_screenshots_update.app_running", lambda: next(running))
    monkeypatch.setattr(
        "desktop_screenshots_update.subprocess",
        SimpleNamespace(Popen=lambda arguments, **_: launched.append(arguments)),
    )
    monkeypatch.setattr(
        "desktop_screenshots_update.time",
        SimpleNamespace(monotonic=lambda: 0.0, sleep=lambda _: None),
    )
    launch_app()
    (arguments,) = launched
    assert "-SUEnableAutomaticChecks" in arguments
    assert arguments[arguments.index("-SUEnableAutomaticChecks") + 1] == "NO"


@pytest.mark.parametrize(
    ("shown", "command", "check"),
    [
        (True, ["defaults", "write", BUNDLE_ID, TOUCH_TARGETS, "-bool", "YES"], True),
        (False, ["defaults", "write", BUNDLE_ID, TOUCH_TARGETS, "-bool", "NO"], True),
        (None, ["defaults", "delete", BUNDLE_ID, TOUCH_TARGETS], False),
    ],
    ids=["finger", "pointer", "remove"],
)
def test_show_touch_targets(
    monkeypatch: pytest.MonkeyPatch,
    shown: bool | None,
    command: list[str],
    check: bool,
) -> None:
    """Write the user default that draws the panel for a finger, or delete it.

    The delete of a key that is not there fails, and leaves the state wanted.
    """
    calls: list[tuple[list[str], dict[str, object]]] = []
    monkeypatch.setattr(
        "desktop_screenshots_update.subprocess",
        SimpleNamespace(
            run=lambda command, **options: calls.append((command, options))
        ),
    )
    monkeypatch.setattr(
        "desktop_screenshots_update.time", SimpleNamespace(sleep=lambda _: None)
    )
    show_touch_targets(shown)
    assert calls == [(command, {"check": check})]


def test_pointer_panel_removes_the_user_default(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Turn the user default off for the block, and delete it even on an error."""
    states: list[bool | None] = []
    monkeypatch.setattr("desktop_screenshots_update.show_touch_targets", states.append)

    def fail_with_the_panel_open() -> None:
        with pointer_panel():
            assert states == [False]
            raise RuntimeError("hail")

    with pytest.raises(RuntimeError, match="hail"):
        fail_with_the_panel_open()
    assert states == [False, None]


def test_touch_targets_name_the_key_of_the_app() -> None:
    """Write the key that the app reads, in the domain of the bundle that it builds."""
    keys = (ROOT / "Sources" / "mpm-app" / "MPMApp.swift").read_text(encoding="UTF-8")
    assert f'static let showsTouchTargets = "{TOUCH_TARGETS}"' in keys
    package = (ROOT / "tools" / "package.sh").read_text(encoding="UTF-8")
    assert f'BUNDLE_ID="${{BUNDLE_ID:-{BUNDLE_ID}}}"' in package


def test_check_age(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    """Read the age of the last check from the date that Foundation encoded."""
    snapshot = tmp_path / "snapshot.json"
    snapshot.write_text(
        json.dumps({"generatedAt": NOW - REFERENCE_DATE - 100.0}), encoding="UTF-8"
    )
    monkeypatch.setattr("desktop_screenshots_update.SNAPSHOT", snapshot)
    monkeypatch.setattr(
        "desktop_screenshots_update.time", SimpleNamespace(time=lambda: NOW)
    )
    assert check_age() == pytest.approx(100.0)


@pytest.mark.parametrize(
    "content",
    [None, "{", "{}", '{"generatedAt": "soon"}', '{"generatedAt": null}', "[]"],
    ids=["no file", "not JSON", "no date", "date not a number", "date null", "list"],
)
def test_check_age_refuses(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, content: str | None
) -> None:
    """Refuse a cache that holds no date of a check."""
    snapshot = tmp_path / "snapshot.json"
    if content is not None:
        snapshot.write_text(content, encoding="UTF-8")
    monkeypatch.setattr("desktop_screenshots_update.SNAPSHOT", snapshot)
    with pytest.raises(RuntimeError, match="holds no date of a check"):
        check_age()


@pytest.mark.parametrize(
    ("ages", "naps"),
    [((30.0, 91.0), [FOOTER_AGE[0] - 30.0 + 1.0]), ((100.0,), [])],
    ids=["too young", "in the window"],
)
def test_wait_for_footer_age(
    monkeypatch: pytest.MonkeyPatch, ages: tuple[float, ...], naps: list[float]
) -> None:
    """Sleep until the last check is one second past the start of the window."""
    readings = iter(ages)
    slept: list[float] = []
    monkeypatch.setattr("desktop_screenshots_update.check_age", lambda: next(readings))
    monkeypatch.setattr(
        "desktop_screenshots_update.time", SimpleNamespace(sleep=slept.append)
    )
    assert wait_for_footer_age() == ages[-1]
    assert slept == naps


def answer_osascript(
    monkeypatch: pytest.MonkeyPatch, returncode: int, stdout: str
) -> None:
    """Answer each `subprocess.run` of the tool with one result of `osascript`."""

    def run(
        command: Sequence[str], **_options: object
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.CompletedProcess(
            command, returncode, stdout=stdout, stderr=""
        )

    monkeypatch.setattr(
        "desktop_screenshots_update.subprocess", SimpleNamespace(run=run)
    )


@pytest.mark.parametrize(
    ("returncode", "stdout", "bounds"),
    [
        (
            0,
            "1060,30,400,520\n",
            {"x": 1060.0, "y": 30.0, "width": 400.0, "height": 520.0},
        ),
        (0, "none\n", None),
        (1, "", None),
        (0, "1060,30,400\n", None),
        (0, "1060,30,wide,520\n", None),
    ],
    ids=["open", "no window", "refused", "three values", "not a number"],
)
def test_panel_bounds(
    monkeypatch: pytest.MonkeyPatch,
    returncode: int,
    stdout: str,
    bounds: dict[str, float] | None,
) -> None:
    """Read the position and the size of the panel from System Events."""
    answer_osascript(monkeypatch, returncode, stdout)
    assert panel_bounds() == bounds


@pytest.mark.parametrize(
    ("returncode", "stdout", "bounds"),
    [
        (
            0,
            "1500,0,30,24\n1540,0,24,24\n1400,40,400,20\nnot a position\n",
            {"x": 1540.0, "y": 0.0, "width": 24.0, "height": 24.0},
        ),
        (0, "1400,40,400,20\n", None),
        (0, "", None),
        (1, "1540,0,24,24\n", None),
    ],
    ids=["rightmost in the bar", "below the bar", "no item", "refused"],
)
def test_status_item_bounds(
    monkeypatch: pytest.MonkeyPatch,
    returncode: int,
    stdout: str,
    bounds: dict[str, float] | None,
) -> None:
    """Pick the item of the menu bar that ends furthest right."""
    answer_osascript(monkeypatch, returncode, stdout)
    assert status_item_bounds() == bounds


def stand_in_desktop(
    monkeypatch: pytest.MonkeyPatch,
    root: Path,
    panel_x: float,
    touch_height: float,
    ground: tuple[int, int, int],
) -> list[bool | None]:
    """Stand in for the runner, on a screen of 400 by 300 points.

    The status item ends at 330 points. The panel is 80 by 60 points, and
    `touch_height` tall with the rows of a finger.

    :param root: Where the tool writes its pictures.
    :param panel_x: The left edge of the panel.
    :param touch_height: The height of the panel for a finger.
    :param ground: The color of the desktop around the panel.
    :return: The states that the user default of the touch areas goes through.
    """
    states: list[bool | None] = [None]
    appearance = {"dark": False}

    def set_appearance(dark: bool) -> None:
        appearance["dark"] = dark

    def bounds() -> dict[str, float]:
        # Without the user default, `AXPress` counts as a tap of a finger.
        height = 60.0 if states[-1] is False else touch_height
        return {"x": panel_x, "y": 30.0, "width": 80.0, "height": height}

    def photograph(path: Path, rect: str) -> None:
        x, y, width, height = (int(side) for side in rect.split(","))
        panel = bounds()
        x0 = int(panel["x"]) - x
        y1 = int(panel["y"] + panel["height"]) - y
        assert x0 >= 0
        assert x0 + 80 <= width
        assert y1 < height
        bar, body = BAR_TOP, PANEL_MIDDLE
        if appearance["dark"]:
            bar, body = (40, 40, 40), (30, 30, 30)
        areas = [
            ((0, 0, width, height), ground),
            ((0, 0, width, BAR_HEIGHT), bar),
            ((x0, 30 - y, x0 + 80, y1), body),
        ]
        paint(path, (width, height), 2, areas, 2)

    helper = SimpleNamespace(virtual_display=nullcontext)
    item = {"x": 300.0, "y": 0.0, "width": 30.0, "height": 24.0}
    for name, value in {
        "ASSETS": root / "assets",
        "CAPTURE": (120, 100),
        "DIAGNOSTICS": root / "diagnostics",
        "ROOT": root,
        "check_age": lambda: FOOTER_AGE[0],
        "close_panel": lambda: None,
        "display_helper": lambda: helper,
        "display_size": lambda: (400, 300),
        "launch_app": lambda: None,
        "open_panel": bounds,
        "panel_bounds": bounds,
        "photograph": photograph,
        "set_appearance": set_appearance,
        "set_wallpaper": lambda: None,
        "show_touch_targets": states.append,
        "status_item_bounds": lambda: item,
        "wait_for_footer_age": lambda: FOOTER_AGE[0],
    }.items():
        monkeypatch.setattr(f"desktop_screenshots_update.{name}", value)
    return states


@pytest.mark.parametrize(
    ("panel_x", "touch_height", "ground", "code", "sizes"),
    [
        (300.0, 120.0, GROUND, 0, {"desktop": (240, 200), "desktop-touch": (240, 320)}),
        (250.0, 120.0, GROUND, 0, {"desktop": (240, 200), "desktop-touch": (240, 320)}),
        (0.0, 120.0, GROUND, 1, {}),
        (300.0, 120.0, (0, 0, 0), 1, {}),
        (250.0, 60.0, GROUND, 1, {"desktop": (240, 200)}),
    ],
    ids=[
        "left edges",
        "right edges",
        "away from the icon",
        "no wallpaper",
        "no rows of a finger",
    ],
)
def test_main(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    panel_x: float,
    touch_height: float,
    ground: tuple[int, int, int],
    code: int,
    sizes: dict[str, tuple[int, int]],
) -> None:
    """Frame the panel of a click, then the taller one of a finger, both whole.

    A panel away from its icon gives no picture, and neither does a black desktop.
    A panel that does not grow under a finger gives no twin.
    """
    states = stand_in_desktop(monkeypatch, tmp_path, panel_x, touch_height, ground)
    assert main() == code
    assert {
        picture.name: png_size(picture) for picture in (tmp_path / "assets").iterdir()
    } == {
        f"{stem}-{appearance}.png": size
        for stem, size in sizes.items()
        for appearance in ("light", "dark")
    }
    assert states == [None, False, True, None, False, True, None]
