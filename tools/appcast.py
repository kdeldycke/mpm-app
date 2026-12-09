#!/usr/bin/env python3
"""Add a release of mpm.app to its update feed, or check the feed against a release.

`docs/appcast.xml` is the Sparkle feed that every copy of the app reads from
https://mpm.run/app/appcast.xml. Each release gets one item: the URL, size and
EdDSA signature of its disk image, its two versions, the oldest macOS it runs
on, and its changelog section.

The `bump-cask` job of `.github/workflows/release-app.yaml` runs `add`, with the
private key in `SPARKLE_ED_PRIVATE_KEY`. The `verify-release` job then runs
`verify` on the published image and the `Info.plist` of the app it holds, which
checks the item the way a copy of the app does before it installs an update.

The private key is what `generate_keys -x` of Sparkle exports: the base64 of a
32-byte Ed25519 seed. Sparkle signs with the Ed25519 of RFC 8032, whose
signatures depend on the key and the data alone, so `cryptography` writes the
same bytes as `sign_update` of Sparkle.

Usage:
    ``tools/appcast.py add <version> <build> <mpm-<version>.dmg> <notes.md> [<feed>]``
    ``tools/appcast.py verify <version> <mpm-<version>.dmg> <Info.plist> [<feed>]``
"""

from __future__ import annotations

import base64
import email.utils
import os
import plistlib
import re
import sys
import xml.etree.ElementTree as ET
from datetime import UTC, datetime
from pathlib import Path

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import (
    Ed25519PrivateKey,
    Ed25519PublicKey,
)

FEED_PATH = Path(__file__).resolve().parent.parent / "docs" / "appcast.xml"

IMAGE_URL = "https://github.com/kdeldycke/mpm-app/releases/download/v{version}/mpm-{version}.dmg"
"""The disk image of a release: the cask points at the same URL."""

MINIMUM_SYSTEM_VERSION = "14.0"
"""The `LSMinimumSystemVersion` of `tools/package.sh`: `verify` checks they match."""

KEY_VARIABLE = "SPARKLE_ED_PRIVATE_KEY"

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)

HEADER = (
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    "<!-- Sparkle update feed of mpm.app, served at "
    "https://mpm.run/app/appcast.xml. -->\n"
)
"""The lines above the root, which the parser drops and `write_feed` puts back."""


def sparkle(name: str) -> str:
    """Return the qualified name of a tag or an attribute of the Sparkle namespace."""
    return f"{{{SPARKLE}}}{name}"


def read_feed(path: Path) -> ET.Element:
    root = ET.fromstring(path.read_text(encoding="UTF-8"))
    if root.find("channel") is None:
        raise SystemExit(f"{path} has no channel.")
    return root


def write_feed(path: Path, root: ET.Element) -> None:
    ET.indent(root, space="  ")
    path.write_text(
        HEADER + ET.tostring(root, encoding="unicode") + "\n", encoding="UTF-8"
    )


def find_item(channel: ET.Element, version: str) -> ET.Element | None:
    """Return the item of `version`, or `None`. Two such items are an error."""
    items = [
        item
        for item in channel.findall("item")
        if item.findtext(sparkle("shortVersionString")) == version
    ]
    if len(items) > 1:
        raise SystemExit(f"The feed holds {len(items)} items for {version}.")
    return items[0] if items else None


def add(version: str, build: str, image: Path, notes: Path, feed: Path) -> int:
    """Sign the image and write its item, over an earlier item of its version."""
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        print(f"{version!r} is not the version of a release.", file=sys.stderr)
        return 1
    if not re.fullmatch(r"[0-9]+", build):
        print(f"{build!r} is not a build number.", file=sys.stderr)
        return 1
    try:
        seed = base64.b64decode(os.environ.get(KEY_VARIABLE, "").strip(), validate=True)
    except ValueError:
        seed = b""
    if len(seed) != 32:
        print(
            f"{KEY_VARIABLE} holds no base64 Ed25519 seed of 32 bytes.", file=sys.stderr
        )
        return 1
    data = image.read_bytes()
    signature = base64.b64encode(
        Ed25519PrivateKey.from_private_bytes(seed).sign(data)
    ).decode()

    root = read_feed(feed)
    channel = root.find("channel")
    assert channel is not None
    earlier = find_item(channel, version)
    # A re-run of the release keeps the date of the first one.
    published = earlier.findtext("pubDate") if earlier is not None else None
    if not published:
        published = email.utils.format_datetime(
            datetime.now(UTC).replace(microsecond=0)
        )

    item = ET.Element("item")
    ET.SubElement(item, "title").text = version
    ET.SubElement(item, "pubDate").text = published
    ET.SubElement(item, sparkle("version")).text = build
    ET.SubElement(item, sparkle("shortVersionString")).text = version
    ET.SubElement(item, sparkle("minimumSystemVersion")).text = MINIMUM_SYSTEM_VERSION
    ET.SubElement(
        item, "description", {sparkle("format"): "markdown"}
    ).text = notes.read_text(encoding="UTF-8").strip()
    ET.SubElement(
        item,
        "enclosure",
        {
            "url": IMAGE_URL.format(version=version),
            "length": str(len(data)),
            "type": "application/octet-stream",
            sparkle("edSignature"): signature,
        },
    )

    children = list(channel)
    if earlier is not None:
        position = children.index(earlier)
        channel.remove(earlier)
    else:
        # Newest first, after the elements of the channel itself.
        items = channel.findall("item")
        position = children.index(items[0]) if items else len(children)
    channel.insert(position, item)
    write_feed(feed, root)
    print(f"{feed.name}: {version}, build {build}, signature {signature}")
    return 0


def verify(version: str, image: Path, info_plist: Path, feed: Path) -> int:
    """Check the item of `version` against the image and the `Info.plist` of its app."""
    channel = read_feed(feed).find("channel")
    assert channel is not None
    item = find_item(channel, version)
    if item is None:
        print(f"{feed.name} holds no item for {version}.", file=sys.stderr)
        return 1
    enclosure = item.find("enclosure")
    if enclosure is None:
        print(f"The item of {version} has no enclosure.", file=sys.stderr)
        return 1
    info = plistlib.loads(info_plist.read_bytes())
    data = image.read_bytes()

    expected = {
        "URL": (enclosure.get("url"), IMAGE_URL.format(version=version)),
        "length": (enclosure.get("length"), str(len(data))),
        "build": (item.findtext(sparkle("version")), info.get("CFBundleVersion")),
        "version": (
            item.findtext(sparkle("shortVersionString")),
            info.get("CFBundleShortVersionString"),
        ),
        "minimum macOS": (
            item.findtext(sparkle("minimumSystemVersion")),
            info.get("LSMinimumSystemVersion"),
        ),
    }
    failures = [
        f"{name}: the feed has {found!r}, the release {wanted!r}"
        for name, (found, wanted) in expected.items()
        if found != wanted
    ]

    signature = enclosure.get(sparkle("edSignature")) or ""
    try:
        public_key = Ed25519PublicKey.from_public_bytes(
            base64.b64decode(info.get("SUPublicEDKey", ""), validate=True)
        )
        public_key.verify(base64.b64decode(signature, validate=True), data)
    except (InvalidSignature, ValueError):
        failures.append(
            "signature: the public key of the app does not verify the image"
        )

    if failures:
        for failure in failures:
            print(f"{feed.name}, item of {version}: {failure}.", file=sys.stderr)
        return 1
    print(f"{feed.name}: the item of {version} matches the image and the app it holds.")
    return 0


def main() -> int:
    arguments = sys.argv[1:]
    if len(arguments) in (5, 6) and arguments[0] == "add":
        feed = Path(arguments[5]) if len(arguments) == 6 else FEED_PATH
        return add(
            arguments[1], arguments[2], Path(arguments[3]), Path(arguments[4]), feed
        )
    if len(arguments) in (4, 5) and arguments[0] == "verify":
        feed = Path(arguments[4]) if len(arguments) == 5 else FEED_PATH
        return verify(arguments[1], Path(arguments[2]), Path(arguments[3]), feed)
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
