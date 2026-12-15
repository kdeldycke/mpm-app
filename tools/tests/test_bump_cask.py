"""Tests of `bump_cask`, which points the Homebrew cask at one release."""

from __future__ import annotations

import hashlib
import sys

import pytest
from bump_cask import CASK_PATH, CHECKSUM_LINE, IMAGE_URL, URL_LINE, VERSION_LINE, main

TYPE_CHECKING = False
if TYPE_CHECKING:
    import re
    from pathlib import Path

IMAGE = b"apples, pears and cherries\n"
"""Content of the synthetic disk image."""

OLD_URL = "https://example.com/orchard-1.0.0.dmg"
"""URL of the image of the earlier release in the synthetic cask."""


@pytest.fixture(autouse=True)
def no_default_cask(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    """Point the default cask at a missing file.

    A test that loses its cask argument then fails, and `Casks/mpm.rb` stays as
    it is.
    """
    monkeypatch.setattr("bump_cask.CASK_PATH", tmp_path / "missing.rb")


def cask(version: str, checksum: str, url: str) -> str:
    """Return a synthetic cask that carries these three values.

    :param version: The version, without its quotes.
    :param checksum: The value of the `sha256` line, quotes included.
    :param url: The URL of the image, without its quotes.
    """
    return (
        'cask "orchard" do\n'
        f'  version "{version}"\n'
        f"  sha256 {checksum}\n"
        "\n"
        f'  url "{url}"\n'
        '  name "Orchard"\n'
        "\n"
        "  livecheck do\n"
        "    url :url\n"
        "  end\n"
        "end\n"
    )


@pytest.mark.parametrize(
    "checksum",
    [":no_check", f'"{hashlib.sha256(b"plums").hexdigest()}"'],
    ids=["no check", "earlier checksum"],
)
@pytest.mark.parametrize(
    "explicit", [True, False], ids=["cask argument", "default cask"]
)
def test_main_rewrites_the_cask(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    checksum: str,
    explicit: bool,
) -> None:
    """Write the version, the versioned URL and the SHA-256 of the image."""
    image = tmp_path / "orchard-1.2.3.dmg"
    image.write_bytes(IMAGE)
    digest = hashlib.sha256(IMAGE).hexdigest()
    target = tmp_path / "orchard.rb"
    target.write_text(cask("1.0.0", checksum, OLD_URL), encoding="UTF-8")
    arguments = ["bump_cask.py", "1.2.3", str(image)]
    if explicit:
        arguments.append(str(target))
    else:
        monkeypatch.setattr("bump_cask.CASK_PATH", target)
    monkeypatch.setattr(sys, "argv", arguments)
    assert main() == 0
    assert target.read_text(encoding="UTF-8") == cask("1.2.3", f'"{digest}"', IMAGE_URL)
    assert capsys.readouterr().out == f"orchard.rb: version 1.2.3, sha256 {digest}\n"


@pytest.mark.parametrize("version", ["1.2", "v1.2.3", "1.2.3.dev0", "1.2.3 "])
def test_main_refuses_a_version(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    version: str,
) -> None:
    """Exit with 1 on a version that is not that of a release, and keep the cask."""
    target = tmp_path / "orchard.rb"
    target.write_text(cask("1.0.0", ":no_check", OLD_URL), encoding="UTF-8")
    image = tmp_path / "orchard.dmg"
    image.write_bytes(IMAGE)
    monkeypatch.setattr(sys, "argv", ["bump_cask.py", version, str(image), str(target)])
    assert main() == 1
    assert capsys.readouterr().err == f"{version!r} is not the version of a release.\n"
    assert target.read_text(encoding="UTF-8") == cask("1.0.0", ":no_check", OLD_URL)


@pytest.mark.parametrize(
    "text",
    [
        cask("1.0.0", ":no_check", OLD_URL).replace("  sha256 :no_check\n", ""),
        cask("1.0.0", ":no_check", OLD_URL).replace(
            '  version "1.0.0"\n', '  version "1.0.0"\n  version "1.0.1"\n'
        ),
        cask("1.0.0", ":no_check", OLD_URL).replace(f'  url "{OLD_URL}"\n', ""),
    ],
    ids=["no sha256", "two versions", "no url"],
)
def test_main_refuses_a_cask_without_one_of_each_line(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    text: str,
) -> None:
    """Exit with 1 unless the cask has exactly one line of each kind, and keep it."""
    target = tmp_path / "orchard.rb"
    target.write_text(text, encoding="UTF-8")
    image = tmp_path / "orchard.dmg"
    image.write_bytes(IMAGE)
    monkeypatch.setattr(sys, "argv", ["bump_cask.py", "1.2.3", str(image), str(target)])
    assert main() == 1
    assert capsys.readouterr().err == f"{target} has no version, url and sha256 line.\n"
    assert target.read_text(encoding="UTF-8") == text


@pytest.mark.parametrize(
    "line", [VERSION_LINE, URL_LINE, CHECKSUM_LINE], ids=["version", "url", "sha256"]
)
def test_each_line_matches_once_in_the_cask(line: re.Pattern[str]) -> None:
    """Each line that the tool rewrites is in `Casks/mpm.rb` exactly once."""
    assert len(line.findall(CASK_PATH.read_text(encoding="UTF-8"))) == 1


def test_the_cask_points_at_the_versioned_image() -> None:
    """`Casks/mpm.rb` already carries the URL that the tool writes."""
    assert f'  url "{IMAGE_URL}"' in CASK_PATH.read_text(encoding="UTF-8").splitlines()
