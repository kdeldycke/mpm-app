#!/usr/bin/env python3
"""Point the Homebrew cask at one release of mpm.app.

Writes the version of the release, the URL of its disk image and the SHA-256 of
that image into `Casks/mpm.rb`. The image is named after the version, as
`mpm-<version>.dmg`, so the URL it rewrites is the versioned one. The
`bump-cask` job of `.github/workflows/release-app.yaml` runs it after the
release published the image: the checksum exists only once CI built it.

Usage: ``tools/bump_cask.py <version> <path to mpm-<version>.dmg> [<path to cask>]``
"""

from __future__ import annotations

import hashlib
import re
import sys
from pathlib import Path

CASK_PATH = Path(__file__).resolve().parent.parent / "Casks" / "mpm.rb"

IMAGE_URL = "https://github.com/kdeldycke/mpm-app/releases/download/v#{version}/mpm-#{version}.dmg"

VERSION_LINE = re.compile(r'^(  version )"[^"]*"$', re.MULTILINE)
URL_LINE = re.compile(r'^(  url )"[^"]*"$', re.MULTILINE)
CHECKSUM_LINE = re.compile(r'^(  sha256 )(?::no_check|"[0-9a-f]{64}")$', re.MULTILINE)


def main() -> int:
    version = sys.argv[1]
    image = Path(sys.argv[2])
    cask_path = Path(sys.argv[3]) if len(sys.argv) > 3 else CASK_PATH

    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        print(f"{version!r} is not the version of a release.", file=sys.stderr)
        return 1
    digest = hashlib.sha256(image.read_bytes()).hexdigest()

    cask = cask_path.read_text(encoding="UTF-8")
    cask, versions = VERSION_LINE.subn(rf'\g<1>"{version}"', cask)
    cask, urls = URL_LINE.subn(rf'\g<1>"{IMAGE_URL}"', cask)
    cask, checksums = CHECKSUM_LINE.subn(rf'\g<1>"{digest}"', cask)
    if (versions, urls, checksums) != (1, 1, 1):
        print(
            f"{cask_path} has no single version, url and sha256 line.", file=sys.stderr
        )
        return 1

    cask_path.write_text(cask, encoding="UTF-8")
    print(f"{cask_path.name}: version {version}, sha256 {digest}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
