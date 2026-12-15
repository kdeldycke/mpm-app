"""Shared setup of the tests of the Python tools in `tools/`.

`python3 tools/{name}.py` puts `tools/` first on `sys.path`, and each tool
imports its siblings from there. The tests import the tools the same way.
"""

from __future__ import annotations

import sys
from pathlib import Path

TOOLS = Path(__file__).resolve().parent.parent
"""Folder of the tools under test."""

sys.path.insert(0, str(TOOLS))
