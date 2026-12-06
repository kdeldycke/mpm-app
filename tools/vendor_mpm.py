#!/usr/bin/env python3
"""Download and verify the mpm binaries pinned in ``vendor/mpm.json``.

Idempotent: already-downloaded binaries whose checksum matches are left
untouched, so this script is safe to run on every build.

Produces in ``vendor/bin/``:

- ``mpm-arm64.bin`` and ``mpm-x64.bin``: the released Nuitka onefile binaries,
  verified against the manifest checksums.
- ``mpm``: a copy of the binary matching the host architecture, used by
  development builds (``swift run``) through ``MPMBinary``'s walk-up lookup.
"""

from __future__ import annotations

import hashlib
import json
import platform
import shutil
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = ROOT / "vendor" / "mpm.json"
BIN_DIR = ROOT / "vendor" / "bin"


def sha256(path: Path) -> str:
    """Stream-hash a file."""
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def download(url: str, target: Path) -> None:
    """Fetch a URL to a temporary file, then move it in place."""
    temporary = target.with_suffix(".download")
    print(f"Downloading {url}")
    with urllib.request.urlopen(url) as response, temporary.open("wb") as handle:
        shutil.copyfileobj(response, handle)
    temporary.replace(target)


def host_arch() -> str:
    """Map the host machine to the manifest's architecture keys."""
    return "arm64" if platform.machine() == "arm64" else "x64"


def main() -> int:
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    version = manifest["version"]
    repository = manifest["repository"]
    BIN_DIR.mkdir(parents=True, exist_ok=True)

    for arch, info in sorted(manifest["binaries"].items()):
        asset = info["asset"]
        expected = info["sha256"]
        target = BIN_DIR / f"mpm-{arch}.bin"

        if target.exists() and sha256(target) == expected:
            print(f"{target.name}: up to date.")
        else:
            # Accept a pre-downloaded release asset dropped next to the target.
            asset_path = BIN_DIR / asset
            if asset_path.exists() and sha256(asset_path) == expected:
                asset_path.replace(target)
                print(f"{target.name}: installed from {asset}.")
            else:
                url = f"https://github.com/{repository}/releases/download/v{version}/{asset}"
                download(url, target)
                actual = sha256(target)
                if actual != expected:
                    target.unlink()
                    print(
                        f"{target.name}: checksum mismatch "
                        f"(expected {expected}, got {actual}).",
                        file=sys.stderr,
                    )
                    return 1
                print(f"{target.name}: downloaded and verified.")
        target.chmod(0o755)

    # Convenience copy for the host architecture, used by development runs.
    host_binary = BIN_DIR / f"mpm-{host_arch()}.bin"
    host_copy = BIN_DIR / "mpm"
    shutil.copy2(host_binary, host_copy)
    host_copy.chmod(0o755)
    print(f"mpm: copy of {host_binary.name} for this machine.")

    print(f"Vendored mpm {version} ready in {BIN_DIR}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
