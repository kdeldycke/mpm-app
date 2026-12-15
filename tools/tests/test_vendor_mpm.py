"""Tests of `vendor_mpm`, which downloads and checks the pinned mpm binaries.

In each test, the manifest and the folder of the binaries are synthetic, and a
stand-in for `download` writes the binary. No test reaches the network or
writes to `vendor/`.
"""

from __future__ import annotations

import hashlib
import json
import stat
from dataclasses import dataclass, field

import pytest
from vendor_mpm import MANIFEST_PATH, download, main, sha256

TYPE_CHECKING = False
if TYPE_CHECKING:
    from pathlib import Path

PAYLOAD = b"apples and pears\n" * 1000
"""Content of the synthetic binary."""

ASSET = "orchard-1.2.3-macos-arm64.bin"
"""Name of the release asset in the synthetic manifest."""

URL = (
    "https://github.com/example/orchard/releases/download/v1.2.3/"
    "orchard-1.2.3-macos-arm64.bin"
)
"""Where the synthetic manifest says the binary is published."""


@dataclass
class FakeDownload:
    """A stand-in for `download` that writes `payload` and records each URL."""

    payload: bytes = PAYLOAD
    """The bytes that each download writes."""

    urls: list[str] = field(default_factory=list)
    """The URL of each download, in order."""

    def __call__(self, url: str, target: Path) -> None:
        """Write `payload` to `target`, and record `url`."""
        self.urls.append(url)
        target.write_bytes(self.payload)


@pytest.fixture(autouse=True)
def bin_dir(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    """Point the tool at a synthetic manifest and an empty folder of binaries."""
    manifest = tmp_path / "mpm.json"
    manifest.write_text(
        json.dumps({
            "binaries": {
                "arm64": {"asset": ASSET, "sha256": hashlib.sha256(PAYLOAD).hexdigest()}
            },
            "repository": "example/orchard",
            "version": "1.2.3",
        }),
        encoding="UTF-8",
    )
    folder = tmp_path / "bin"
    monkeypatch.setattr("vendor_mpm.MANIFEST_PATH", manifest)
    monkeypatch.setattr("vendor_mpm.BIN_DIR", folder)
    return folder


@pytest.fixture(autouse=True)
def fake_download(monkeypatch: pytest.MonkeyPatch) -> FakeDownload:
    """Replace `download` with a `FakeDownload`."""
    fake = FakeDownload()
    monkeypatch.setattr("vendor_mpm.download", fake)
    return fake


@pytest.mark.parametrize(
    "size", [0, 1, 1024 * 1024, 1024 * 1024 + 1, 3 * 1024 * 1024 + 5]
)
def test_sha256(tmp_path: Path, size: int) -> None:
    """Hash a file in chunks of 1 MiB to the digest of its whole content."""
    data = (bytes(range(251)) * (size // 251 + 1))[:size]
    path = tmp_path / "data.bin"
    path.write_bytes(data)
    assert sha256(path) == hashlib.sha256(data).hexdigest()


def test_download_moves_the_file_in_place(tmp_path: Path) -> None:
    """Fetch a URL into the target, and leave no partial file beside it."""
    source = tmp_path / "source.bin"
    source.write_bytes(PAYLOAD)
    target = tmp_path / "bin" / "mpm-arm64.bin"
    target.parent.mkdir()
    download(source.as_uri(), target)
    assert target.read_bytes() == PAYLOAD
    assert [path.name for path in target.parent.iterdir()] == ["mpm-arm64.bin"]


def test_main_downloads_a_missing_binary(
    bin_dir: Path, fake_download: FakeDownload, capsys: pytest.CaptureFixture[str]
) -> None:
    """Download the binary, check it, and copy it to `mpm`, both executable."""
    assert main() == 0
    assert fake_download.urls == [URL]
    assert sorted(path.name for path in bin_dir.iterdir()) == ["mpm", "mpm-arm64.bin"]
    for path in bin_dir.iterdir():
        assert path.read_bytes() == PAYLOAD
        assert stat.S_IMODE(path.stat().st_mode) == 0o755
    assert "mpm-arm64.bin: downloaded and verified." in capsys.readouterr().out


def test_main_twice_downloads_once(
    bin_dir: Path, fake_download: FakeDownload, capsys: pytest.CaptureFixture[str]
) -> None:
    """Keep a binary that matches its checksum when the tool runs again."""
    assert main() == 0
    capsys.readouterr()
    assert main() == 0
    assert fake_download.urls == [URL]
    assert "mpm-arm64.bin: up to date." in capsys.readouterr().out
    assert (bin_dir / "mpm").read_bytes() == PAYLOAD


def test_main_installs_a_downloaded_asset(
    bin_dir: Path, fake_download: FakeDownload, capsys: pytest.CaptureFixture[str]
) -> None:
    """Move a release asset that matches its checksum into place, with no download."""
    bin_dir.mkdir()
    (bin_dir / ASSET).write_bytes(PAYLOAD)
    assert main() == 0
    assert fake_download.urls == []
    assert sorted(path.name for path in bin_dir.iterdir()) == ["mpm", "mpm-arm64.bin"]
    assert f"mpm-arm64.bin: installed from {ASSET}." in capsys.readouterr().out


@pytest.mark.parametrize("name", ["mpm-arm64.bin", ASSET], ids=["binary", "asset"])
def test_main_downloads_over_a_stale_file(
    bin_dir: Path, fake_download: FakeDownload, name: str
) -> None:
    """Download the binary when the file in place does not match the checksum."""
    bin_dir.mkdir()
    (bin_dir / name).write_bytes(b"rotten apples\n")
    assert main() == 0
    assert fake_download.urls == [URL]
    assert (bin_dir / "mpm-arm64.bin").read_bytes() == PAYLOAD


def test_main_refuses_a_download_that_does_not_match(
    bin_dir: Path, fake_download: FakeDownload, capsys: pytest.CaptureFixture[str]
) -> None:
    """Exit with 1, and delete the download, when its checksum does not match."""
    fake_download.payload = b"rotten apples\n"
    assert main() == 1
    assert list(bin_dir.iterdir()) == []
    expected = hashlib.sha256(PAYLOAD).hexdigest()
    actual = hashlib.sha256(b"rotten apples\n").hexdigest()
    message = f"mpm-arm64.bin: checksum mismatch (expected {expected}, got {actual}).\n"
    assert capsys.readouterr().err == message


def test_manifest_pins_assets_of_its_version() -> None:
    """`vendor/mpm.json` pins the Apple silicon binary that `main` copies to `mpm`.

    Each asset carries the version of the manifest in its name, since the tool
    fetches it from the release of that version.
    """
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="UTF-8"))
    assert "arm64" in manifest["binaries"]
    for info in manifest["binaries"].values():
        assert manifest["version"] in info["asset"]
        assert len(bytes.fromhex(info["sha256"])) == 32
