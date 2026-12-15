"""Tests of `appcast`, which signs a release into the Sparkle feed and checks it.

Each test signs with an Ed25519 key that it generates, handed to `add` the way
Sparkle exports it: the base64 of the 32-byte seed. The feed, the image and the
`Info.plist` are synthetic files in a scratch folder.
"""

from __future__ import annotations

import base64
import plistlib
import re
import sys
import xml.etree.ElementTree as ET
from datetime import UTC, datetime
from pathlib import Path
from types import SimpleNamespace

import pytest
from appcast import (
    FEED_PATH,
    HEADER,
    IMAGE_URL,
    KEY_VARIABLE,
    MINIMUM_SYSTEM_VERSION,
    add,
    find_item,
    main,
    read_feed,
    sparkle,
    verify,
    write_feed,
)
from bump_cask import IMAGE_URL as CASK_IMAGE_URL
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.serialization import (
    Encoding,
    NoEncryption,
    PrivateFormat,
    PublicFormat,
)

TOOLS = Path(__file__).resolve().parents[1]
"""Folder of the tools under test."""

FEED = """\
<?xml version="1.0" encoding="UTF-8"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
  <channel>
    <title>Orchard</title>
  </channel>
</rss>
"""
"""A feed with no item yet."""

IMAGE = b"apples, pears and cherries\n" * 64
"""Content of the synthetic disk image."""

NOTES = "\n- Pick the apples.\n- Wash the cherries.\n\n"
"""Release notes, with the blank lines that `add` strips."""

FIRST_CLOCK = datetime(2031, 5, 4, 10, 30, 15, 250_000, tzinfo=UTC)
"""The time of the first run of `add`."""

FIRST_DATE = "Sun, 04 May 2031 10:30:15 +0000"
"""`FIRST_CLOCK` as the `pubDate` of an item: RFC 2822, to the second."""

LATER_CLOCK = datetime(2031, 5, 5, 8, 0, 0, tzinfo=UTC)
"""The time of a later run of `add`."""

OTHER_PUBLIC_KEY = base64.b64encode(
    Ed25519PrivateKey
    .from_private_bytes(bytes(range(32)))
    .public_key()
    .public_bytes(Encoding.Raw, PublicFormat.Raw)
).decode()
"""The public key of another key pair, in the form of `SUPublicEDKey`."""


def set_clock(monkeypatch: pytest.MonkeyPatch, instant: datetime) -> None:
    """Stop the clock of `add` at `instant`."""
    monkeypatch.setattr("appcast.datetime", SimpleNamespace(now=lambda _zone: instant))


@pytest.fixture(autouse=True)
def first_clock(monkeypatch: pytest.MonkeyPatch) -> None:
    """Stop the clock of `add` at `FIRST_CLOCK`."""
    set_clock(monkeypatch, FIRST_CLOCK)


@pytest.fixture(autouse=True)
def no_default_feed(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    """Point the default feed at a missing file.

    A test that loses its feed argument then fails, and `docs/appcast.xml` stays
    as it is.
    """
    monkeypatch.setattr("appcast.FEED_PATH", tmp_path / "missing.xml")


@pytest.fixture
def key(monkeypatch: pytest.MonkeyPatch) -> Ed25519PrivateKey:
    """Generate a key, and put its seed in the variable that `add` reads."""
    private_key = Ed25519PrivateKey.generate()
    seed = private_key.private_bytes(Encoding.Raw, PrivateFormat.Raw, NoEncryption())
    monkeypatch.setenv(KEY_VARIABLE, base64.b64encode(seed).decode())
    return private_key


@pytest.fixture
def feed(tmp_path: Path) -> Path:
    """Write a feed with no item."""
    path = tmp_path / "appcast.xml"
    path.write_text(FEED, encoding="UTF-8")
    return path


@pytest.fixture
def image(tmp_path: Path) -> Path:
    """Write the disk image of a release."""
    path = tmp_path / "orchard-1.2.3.dmg"
    path.write_bytes(IMAGE)
    return path


@pytest.fixture
def notes(tmp_path: Path) -> Path:
    """Write the release notes of a release."""
    path = tmp_path / "notes.md"
    path.write_text(NOTES, encoding="UTF-8")
    return path


def info_plist(
    path: Path, key: Ed25519PrivateKey, changes: dict[str, str] | None = None
) -> Path:
    """Write the `Info.plist` of the app of release `1.2.3`, build 42.

    :param path: Where to write the file.
    :param key: The key pair whose public key the app carries.
    :param changes: Values that replace those of the release.
    :return: The path of the file.
    """
    public = key.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
    info = {
        "CFBundleShortVersionString": "1.2.3",
        "CFBundleVersion": "42",
        "LSMinimumSystemVersion": MINIMUM_SYSTEM_VERSION,
        "SUPublicEDKey": base64.b64encode(public).decode(),
        **(changes or {}),
    }
    path.write_bytes(plistlib.dumps(info))
    return path


def items(path: Path) -> list[ET.Element]:
    """Return the items of the feed at `path`, in order."""
    channel = read_feed(path).find("channel")
    assert channel is not None
    return channel.findall("item")


def failures(err: str) -> list[str]:
    """Return the name of each check that `verify` reported as failed."""
    return re.findall(r"^appcast\.xml, item of 1\.2\.3: ([^:]+):", err, re.MULTILINE)


def test_add_writes_a_signed_item(
    feed: Path,
    image: Path,
    notes: Path,
    key: Ed25519PrivateKey,
    capsys: pytest.CaptureFixture[str],
) -> None:
    """Write the item of a release, with an image signature that its key verifies."""
    assert add("1.2.3", "42", image, notes, feed) == 0
    assert feed.read_text(encoding="UTF-8").startswith(HEADER)
    (item,) = items(feed)
    assert item.findtext("title") == "1.2.3"
    assert item.findtext("pubDate") == FIRST_DATE
    assert item.findtext(sparkle("version")) == "42"
    assert item.findtext(sparkle("shortVersionString")) == "1.2.3"
    assert item.findtext(sparkle("minimumSystemVersion")) == MINIMUM_SYSTEM_VERSION
    description = item.find("description")
    assert description is not None
    assert description.get(sparkle("format")) == "markdown"
    assert description.text == NOTES.strip()
    enclosure = item.find("enclosure")
    assert enclosure is not None
    assert enclosure.get("url") == IMAGE_URL.format(version="1.2.3")
    assert enclosure.get("length") == str(len(IMAGE))
    assert enclosure.get("type") == "application/octet-stream"
    signature = enclosure.get(sparkle("edSignature")) or ""
    # The public key raises `InvalidSignature` on a signature that does not match.
    key.public_key().verify(base64.b64decode(signature, validate=True), IMAGE)
    message = f"appcast.xml: 1.2.3, build 42, signature {signature}\n"
    assert capsys.readouterr().out == message


def test_add_takes_a_seed_with_a_line_break(
    feed: Path,
    image: Path,
    notes: Path,
    key: Ed25519PrivateKey,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Strip the blanks around the seed, like the line break of a pasted secret."""
    seed = key.private_bytes(Encoding.Raw, PrivateFormat.Raw, NoEncryption())
    monkeypatch.setenv(KEY_VARIABLE, f" {base64.b64encode(seed).decode()}\n")
    assert add("1.2.3", "42", image, notes, feed) == 0


def test_add_puts_the_newest_item_first(
    feed: Path, image: Path, notes: Path, key: Ed25519PrivateKey
) -> None:
    """Put a new item first, after the elements of the channel itself."""
    assert add("1.2.3", "42", image, notes, feed) == 0
    assert add("1.2.4", "43", image, notes, feed) == 0
    channel = read_feed(feed).find("channel")
    assert channel is not None
    assert [child.tag for child in channel] == ["title", "item", "item"]
    assert [item.findtext("title") for item in items(feed)] == ["1.2.4", "1.2.3"]


def test_add_again_keeps_the_feed(
    feed: Path,
    image: Path,
    notes: Path,
    key: Ed25519PrivateKey,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Leave the feed byte for byte as it was when a release runs again."""
    assert add("1.2.3", "42", image, notes, feed) == 0
    first = feed.read_bytes()
    set_clock(monkeypatch, LATER_CLOCK)
    assert add("1.2.3", "42", image, notes, feed) == 0
    assert feed.read_bytes() == first


def test_add_replaces_the_item_of_its_version_in_place(
    feed: Path,
    image: Path,
    notes: Path,
    key: Ed25519PrivateKey,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Write a new build over the item of its version, at its place and date."""
    for version, build in (("1.2.2", "41"), ("1.2.3", "42"), ("1.2.4", "43")):
        assert add(version, build, image, notes, feed) == 0
    set_clock(monkeypatch, LATER_CLOCK)
    image.write_bytes(IMAGE + b"plums\n")
    assert add("1.2.3", "44", image, notes, feed) == 0
    assert [
        (
            item.findtext("title"),
            item.findtext(sparkle("version")),
            item.findtext("pubDate"),
        )
        for item in items(feed)
    ] == [
        ("1.2.4", "43", FIRST_DATE),
        ("1.2.3", "44", FIRST_DATE),
        ("1.2.2", "41", FIRST_DATE),
    ]
    enclosure = items(feed)[1].find("enclosure")
    assert enclosure is not None
    assert enclosure.get("length") == str(len(IMAGE) + len(b"plums\n"))


@pytest.mark.parametrize(
    ("version", "build", "message"),
    [
        ("1.2", "42", "'1.2' is not the version of a release."),
        ("v1.2.3", "42", "'v1.2.3' is not the version of a release."),
        ("1.2.3", "4a", "'4a' is not a build number."),
        ("1.2.3", "", "'' is not a build number."),
    ],
    ids=["short version", "tag", "build not a number", "no build"],
)
def test_add_refuses_a_version_or_a_build(
    feed: Path,
    image: Path,
    notes: Path,
    key: Ed25519PrivateKey,
    capsys: pytest.CaptureFixture[str],
    version: str,
    build: str,
    message: str,
) -> None:
    """Exit with 1 on a malformed version or build, and keep the feed."""
    assert add(version, build, image, notes, feed) == 1
    assert capsys.readouterr().err == f"{message}\n"
    assert feed.read_text(encoding="UTF-8") == FEED


@pytest.mark.parametrize(
    "value",
    [
        None,
        "",
        "not base64!",
        base64.b64encode(bytes(31)).decode(),
        base64.b64encode(bytes(64)).decode(),
    ],
    ids=["unset", "empty", "not base64", "31 bytes", "64 bytes"],
)
def test_add_refuses_a_key_that_is_no_seed(
    feed: Path,
    image: Path,
    notes: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    value: str | None,
) -> None:
    """Exit with 1 unless the variable holds 32 bytes in base64, and keep the feed."""
    if value is None:
        monkeypatch.delenv(KEY_VARIABLE, raising=False)
    else:
        monkeypatch.setenv(KEY_VARIABLE, value)
    assert add("1.2.3", "42", image, notes, feed) == 1
    message = f"{KEY_VARIABLE} holds no base64 Ed25519 seed of 32 bytes.\n"
    assert capsys.readouterr().err == message
    assert feed.read_text(encoding="UTF-8") == FEED


def test_verify_accepts_the_item_of_add(
    feed: Path,
    image: Path,
    notes: Path,
    key: Ed25519PrivateKey,
    tmp_path: Path,
    capsys: pytest.CaptureFixture[str],
) -> None:
    """Accept the item that `add` wrote for the image and the app of the release."""
    assert add("1.2.3", "42", image, notes, feed) == 0
    capsys.readouterr()
    plist = info_plist(tmp_path / "Info.plist", key)
    assert verify("1.2.3", image, plist, feed) == 0
    message = "appcast.xml: the item of 1.2.3 matches the image and the app it holds.\n"
    assert capsys.readouterr().out == message


@pytest.mark.parametrize(
    ("attribute", "value", "failure"),
    [
        ("url", "https://example.com/orchard-1.2.3.dmg", "URL"),
        ("length", "7", "length"),
        (sparkle("edSignature"), "", "signature"),
    ],
    ids=["url", "length", "no signature"],
)
def test_verify_reports_a_mismatch_of_the_feed(
    feed: Path,
    image: Path,
    notes: Path,
    key: Ed25519PrivateKey,
    tmp_path: Path,
    capsys: pytest.CaptureFixture[str],
    attribute: str,
    value: str,
    failure: str,
) -> None:
    """Report an enclosure that does not match the release, and nothing else."""
    assert add("1.2.3", "42", image, notes, feed) == 0
    root = read_feed(feed)
    enclosure = root.find("channel/item/enclosure")
    assert enclosure is not None
    enclosure.set(attribute, value)
    write_feed(feed, root)
    capsys.readouterr()
    assert verify("1.2.3", image, info_plist(tmp_path / "Info.plist", key), feed) == 1
    assert failures(capsys.readouterr().err) == [failure]


@pytest.mark.parametrize(
    ("field", "value", "failure"),
    [
        ("CFBundleVersion", "43", "build"),
        ("CFBundleShortVersionString", "1.2.4", "version"),
        ("LSMinimumSystemVersion", "15.0", "minimum macOS"),
        ("SUPublicEDKey", OTHER_PUBLIC_KEY, "signature"),
        ("SUPublicEDKey", "not base64!", "signature"),
    ],
    ids=["build", "version", "minimum macOS", "other key", "key not base64"],
)
def test_verify_reports_a_mismatch_of_the_app(
    feed: Path,
    image: Path,
    notes: Path,
    key: Ed25519PrivateKey,
    tmp_path: Path,
    capsys: pytest.CaptureFixture[str],
    field: str,
    value: str,
    failure: str,
) -> None:
    """Report an `Info.plist` that does not match the item, and nothing else."""
    assert add("1.2.3", "42", image, notes, feed) == 0
    capsys.readouterr()
    plist = info_plist(tmp_path / "Info.plist", key, {field: value})
    assert verify("1.2.3", image, plist, feed) == 1
    assert failures(capsys.readouterr().err) == [failure]


def test_verify_reports_a_changed_image(
    feed: Path,
    image: Path,
    notes: Path,
    key: Ed25519PrivateKey,
    tmp_path: Path,
    capsys: pytest.CaptureFixture[str],
) -> None:
    """Report an image of the same length whose bytes changed after `add`."""
    assert add("1.2.3", "42", image, notes, feed) == 0
    capsys.readouterr()
    image.write_bytes(IMAGE.replace(b"apples", b"lemons"))
    assert verify("1.2.3", image, info_plist(tmp_path / "Info.plist", key), feed) == 1
    assert failures(capsys.readouterr().err) == ["signature"]


def test_verify_refuses_a_feed_without_the_item(
    feed: Path,
    image: Path,
    key: Ed25519PrivateKey,
    tmp_path: Path,
    capsys: pytest.CaptureFixture[str],
) -> None:
    """Exit with 1 when the feed holds no item for the version."""
    assert verify("1.2.3", image, info_plist(tmp_path / "Info.plist", key), feed) == 1
    assert capsys.readouterr().err == "appcast.xml holds no item for 1.2.3.\n"


def test_verify_refuses_an_item_without_an_enclosure(
    feed: Path,
    image: Path,
    notes: Path,
    key: Ed25519PrivateKey,
    tmp_path: Path,
    capsys: pytest.CaptureFixture[str],
) -> None:
    """Exit with 1 when the item of the version has no enclosure."""
    assert add("1.2.3", "42", image, notes, feed) == 0
    root = read_feed(feed)
    item = root.find("channel/item")
    enclosure = root.find("channel/item/enclosure")
    assert item is not None
    assert enclosure is not None
    item.remove(enclosure)
    write_feed(feed, root)
    capsys.readouterr()
    assert verify("1.2.3", image, info_plist(tmp_path / "Info.plist", key), feed) == 1
    assert capsys.readouterr().err == "The item of 1.2.3 has no enclosure.\n"


def test_read_feed_refuses_a_feed_without_a_channel(tmp_path: Path) -> None:
    """Stop on a feed that has no channel."""
    path = tmp_path / "appcast.xml"
    path.write_text('<rss version="2.0"/>\n', encoding="UTF-8")
    with pytest.raises(SystemExit, match="has no channel"):
        read_feed(path)


def test_find_item() -> None:
    """Return the item of a version, or `None` when the channel has none."""
    channel = ET.Element("channel")
    for version in ("1.2.3", "1.2.4"):
        item = ET.SubElement(channel, "item")
        ET.SubElement(item, sparkle("shortVersionString")).text = version
    assert find_item(channel, "1.2.4") is channel[1]
    assert find_item(channel, "1.2.5") is None


def test_find_item_refuses_two_items_of_one_version() -> None:
    """Stop on a channel with two items of the same version."""
    channel = ET.Element("channel")
    for _ in range(2):
        item = ET.SubElement(channel, "item")
        ET.SubElement(item, sparkle("shortVersionString")).text = "1.2.3"
    message = re.escape("The feed holds 2 items for 1.2.3.")
    with pytest.raises(SystemExit, match=message):
        find_item(channel, "1.2.3")


@pytest.mark.parametrize(
    "explicit", [True, False], ids=["feed argument", "default feed"]
)
def test_main_adds_then_verifies(
    feed: Path,
    image: Path,
    notes: Path,
    key: Ed25519PrivateKey,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    explicit: bool,
) -> None:
    """Run `add`, then `verify`, from the command line."""
    extra = [str(feed)] if explicit else []
    if not explicit:
        monkeypatch.setattr("appcast.FEED_PATH", feed)
    plist = info_plist(tmp_path / "Info.plist", key)
    arguments = ["add", "1.2.3", "42", str(image), str(notes), *extra]
    monkeypatch.setattr(sys, "argv", ["appcast.py", *arguments])
    assert main() == 0
    arguments = ["verify", "1.2.3", str(image), str(plist), *extra]
    monkeypatch.setattr(sys, "argv", ["appcast.py", *arguments])
    assert main() == 0


@pytest.mark.parametrize(
    "arguments",
    [
        [],
        ["add", "1.2.3", "42", "orchard.dmg"],
        ["verify", "1.2.3", "orchard.dmg"],
        ["remove", "1.2.3", "orchard.dmg", "Info.plist"],
    ],
    ids=["nothing", "add too short", "verify too short", "unknown command"],
)
def test_main_prints_the_usage(
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    arguments: list[str],
) -> None:
    """Exit with 2 and print the usage on a command line that it does not take."""
    monkeypatch.setattr(sys, "argv", ["appcast.py", *arguments])
    assert main() == 2
    assert "Usage:" in capsys.readouterr().err


def test_read_feed_parses_the_published_feed() -> None:
    """`docs/appcast.xml` has a channel, and at most one item per version."""
    channel = read_feed(FEED_PATH).find("channel")
    assert channel is not None
    for item in channel.findall("item"):
        version = item.findtext(sparkle("shortVersionString")) or ""
        assert find_item(channel, version) is item


def test_image_url_is_the_one_of_the_cask() -> None:
    """The feed and the cask point at the same disk image."""
    version = "1.2.3"
    assert IMAGE_URL.format(version=version) == CASK_IMAGE_URL.replace(
        "#{version}", version
    )


def test_minimum_system_version_is_the_one_of_the_app() -> None:
    """`tools/package.sh` writes `MINIMUM_SYSTEM_VERSION` into the `Info.plist`."""
    script = (TOOLS / "package.sh").read_text(encoding="UTF-8")
    pattern = r"<key>LSMinimumSystemVersion</key>\s*<string>([^<]*)</string>"
    assert re.findall(pattern, script) == [MINIMUM_SYSTEM_VERSION]
