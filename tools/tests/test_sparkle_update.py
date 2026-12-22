"""Tests of `sparkle_update`, which updates the previous release to a version."""

from __future__ import annotations

import pytest
from sparkle_update import feed_lists, previous_release

TAGS = ["v0.1.0", "v0.10.0", "v0.2.0", "v0.9.1", "v1.0.0", "nightly", "v0.3.0rc1"]


@pytest.mark.parametrize(
    ("version", "expected"),
    [
        # The numbers compare, not the text: 0.10.0 comes after 0.9.1.
        ("0.10.1", "0.10.0"),
        ("0.10.0", "0.9.1"),
        ("1.0.0", "0.10.0"),
        ("0.2.0", "0.1.0"),
        # The version itself is not a previous release, and the first one has none.
        ("0.1.0", None),
    ],
)
def test_previous_release(version: str, expected: str | None) -> None:
    assert previous_release(TAGS, version) == expected


FEED = """\
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <item>
      <title>0.3.0</title>
      <sparkle:version>98</sparkle:version>
      <sparkle:shortVersionString>0.3.0</sparkle:shortVersionString>
    </item>
  </channel>
</rss>
"""


@pytest.mark.parametrize(
    ("version", "expected"),
    [
        ("0.3.0", True),
        ("0.3.1", False),
        # A build number is not a version of the feed.
        ("98", False),
    ],
)
def test_feed_lists(version: str, expected: bool) -> None:
    assert feed_lists(FEED, version) is expected
