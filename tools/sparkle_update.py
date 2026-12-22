#!/usr/bin/env python3
"""Install the release before a version of mpm.app, and update it to that version.

The copy reads the live update feed, checks the EdDSA signature of the image
with the public key it carries, and replaces itself, as each installed copy
does. This script answers the windows of Sparkle like a user, through System
Events. The `update` job of `.github/workflows/update-test.yaml` runs it on a
macOS runner, after each release.

Usage: ``tools/sparkle_update.py <version> [<previous version>]``

The previous version defaults to the highest release older than `<version>`.
`gh` reads the releases, with the token of `GH_TOKEN`.
"""

from __future__ import annotations

import itertools
import os
import plistlib
import re
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

TYPE_CHECKING = False
if TYPE_CHECKING:
    from typing import NoReturn

APP = Path("/Applications/mpm.app")
"""Where the previous release is installed, and where Sparkle replaces it."""

EXECUTABLE = APP / "Contents" / "MacOS" / "mpm-app"

REPOSITORY = "kdeldycke/mpm-app"

RELEASE_TAG = re.compile(r"^v(\d+)\.(\d+)\.(\d+)$")

USER_AGENT = "mpm-update-test Sparkle"
"""Cloudflare refuses the default User-Agent of urllib, and serves that of Sparkle."""

FEED_TIMEOUT = 1800
"""Seconds to wait for the feed to list the version.

The docs workflow deploys the feed once the cask pull request lands.
"""

BUTTONS = """
on run argv
  tell application "System Events"
    set procs to every application process whose bundle identifier is (item 1 of argv)
    if (count of procs) is 0 then return "<no process>"
    set out to ""
    repeat with w in (windows of (item 1 of procs))
      set windowName to ""
      try
        set windowName to (name of w) as text
      end try
      repeat with e in (get entire contents of w)
        try
          if (role of e) is "AXButton" then
            set out to out & windowName & tab & ((name of e) as text) & linefeed
          end if
        end try
      end repeat
    end repeat
    return out
  end tell
end run
"""
"""One `window<TAB>button` line per button of each window of the app."""

PRESS = """
on run argv
  set wanted to item 2 of argv
  tell application "System Events"
    set procs to every application process whose bundle identifier is (item 1 of argv)
    if (count of procs) is 0 then return "<no process>"
    repeat with w in (windows of (item 1 of procs))
      repeat with e in (get entire contents of w)
        try
          if (role of e) is "AXButton" and ((name of e) as text) is wanted then
            perform action "AXPress" of e
            return "pressed"
          end if
        end try
      end repeat
    end repeat
  end tell
  return "<not found>"
end run
"""

STATUS_ITEM = """
on run argv
  tell application "System Events"
    set procs to every application process whose bundle identifier is (item 1 of argv)
    if (count of procs) is 0 then return "<no process>"
    set pressed to 0
    set theBars to (get menu bars of (item 1 of procs))
    repeat with theItem in (get UI elements of (item -1 of theBars))
      try
        perform action "AXPress" of theItem
        set pressed to pressed + 1
      end try
    end repeat
    set report to ((count of theBars) as text) & " menu bars, "
    return report & (pressed as text) & " status item presses"
  end tell
end run
"""
"""`AXPress` on the status item opens the `MenuBarExtra` panel.

A synthetic click does not open it.
"""

UPDATE_ROW_NAMES = ("Update mpm.app", "Update…")
"""Names of the update row of the panel, newest first.

From `0.4.0`, the update draws like the row of an outdated package, with the
accessibility name `Update mpm.app`. Older releases show an `Update…` button.
The release under test is the release before, so both names occur.
"""

SHOTS = itertools.count(1)


def version_key(version: str) -> tuple[int, ...]:
    """Compare versions like `1.2.3` by their numbers."""
    return tuple(int(part) for part in version.split("."))


def previous_release(tags: list[str], version: str) -> str | None:
    """Return the highest release older than `version`, among tags like `v1.2.3`."""
    older = [
        tag[1:]
        for tag in tags
        if RELEASE_TAG.match(tag) and version_key(tag[1:]) < version_key(version)
    ]
    return max(older, key=version_key, default=None)


def feed_lists(feed: str, version: str) -> bool:
    """Whether the feed holds an item of `version`."""
    return f"<sparkle:shortVersionString>{version}</sparkle:shortVersionString>" in feed


def evidence() -> Path:
    folder = Path(os.environ.get("RUNNER_TEMP", tempfile.gettempdir())) / "evidence"
    folder.mkdir(parents=True, exist_ok=True)
    return folder


def summary(line: str) -> None:
    print(line, flush=True)
    if path := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(path, "a", encoding="UTF-8") as handle:
            handle.write(f"{line}\n")


def screenshot(label: str) -> None:
    path = evidence() / f"{next(SHOTS):02d}-{label}.png"
    subprocess.run(["screencapture", "-x", str(path)], check=False)


def osascript(script: str, *arguments: str) -> str:
    done = subprocess.run(
        ["osascript", "-e", script, *arguments],
        capture_output=True,
        text=True,
        encoding="UTF-8",
        check=False,
    )
    if done.returncode != 0:
        return f"<osascript failed: {done.stderr.strip()}>"
    return done.stdout.strip()


def fail(message: str) -> NoReturn:
    print(f"::error::{message}", flush=True)
    screenshot("failure")
    sys.exit(1)


def wait_for(predicate, timeout: float, interval: float = 2.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if result := predicate():
            return result
        time.sleep(interval)
    return None


def release_tags() -> list[str]:
    done = subprocess.run(
        [
            "gh",
            "release",
            "list",
            "--repo",
            REPOSITORY,
            "--limit",
            "100",
            "--json",
            "tagName",
            "--jq",
            ".[].tagName",
        ],
        capture_output=True,
        text=True,
        encoding="UTF-8",
        check=True,
    )
    return done.stdout.split()


def install(version: str) -> None:
    """Copy the app of the published disk image of `version` into `/Applications`."""
    with tempfile.TemporaryDirectory() as folder:
        subprocess.run(
            ["gh", "release", "download", f"v{version}", "--repo", REPOSITORY]
            + ["--pattern", f"mpm-{version}.dmg", "--dir", folder],
            check=True,
        )
        mount = Path(folder) / "mount"
        mount.mkdir()
        subprocess.run(
            ["hdiutil", "attach", "-readonly", "-nobrowse", "-mountpoint", str(mount)]
            + [str(Path(folder) / f"mpm-{version}.dmg")],
            check=True,
            stdout=subprocess.DEVNULL,
        )
        try:
            subprocess.run(["ditto", str(mount / "mpm.app"), str(APP)], check=True)
        finally:
            subprocess.run(
                ["hdiutil", "detach", str(mount)],
                check=False,
                stdout=subprocess.DEVNULL,
            )


def info() -> dict:
    try:
        with (APP / "Contents" / "Info.plist").open("rb") as handle:
            return plistlib.load(handle)
    except (OSError, plistlib.InvalidFileException):
        return {}


def fetch(url: str) -> str:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=30) as answer:
        return answer.read().decode("UTF-8")


def app_pids() -> set[int]:
    found = subprocess.run(
        ["pgrep", "-f", str(EXECUTABLE)],
        capture_output=True,
        text=True,
        encoding="UTF-8",
        check=False,
    )
    return {int(pid) for pid in found.stdout.split()}


def has_button(bundle_id: str, name: str) -> bool:
    return f"\t{name}\n" in osascript(BUTTONS, bundle_id) + "\n"


def checked_feed(bundle_id: str) -> bool:
    """Whether Sparkle recorded a check of the feed in the settings of the app."""
    done = subprocess.run(
        ["defaults", "read", bundle_id, "SULastCheckTime"],
        capture_output=True,
        check=False,
    )
    return done.returncode == 0


def main() -> int:
    version = sys.argv[1]
    previous = (
        sys.argv[2] if len(sys.argv) > 2 else previous_release(release_tags(), version)
    )
    if not previous:
        fail(f"No release is older than {version}.")
    install(previous)
    installed = info()
    bundle_id = installed["CFBundleIdentifier"]
    if (holds := installed.get("CFBundleShortVersionString")) != previous:
        fail(f"/Applications/mpm.app holds {holds}, not {previous}.")
    summary(f"- Installed {previous} ({bundle_id}) from its published disk image.")

    feed_url = installed["SUFeedURL"]
    if not wait_for(lambda: feed_lists(fetch(feed_url), version), FEED_TIMEOUT, 30):
        fail(f"{feed_url} did not list {version} within {FEED_TIMEOUT} seconds.")
    print(f"{feed_url} lists {version}.", flush=True)

    subprocess.run(["open", str(APP)], check=True)
    first = wait_for(app_pids, 30, 0.5)
    if not first:
        fail(f"{previous} did not start.")

    # Sparkle opens its own alert when it finds the update right after the
    # launch. Past that, the panel of the app shows the update, and a press on
    # its update row brings the alert.
    route = None
    checked_at = None
    seen = None
    deadline = time.monotonic() + 180
    while route is None and time.monotonic() < deadline:
        buttons = osascript(BUTTONS, bundle_id)
        if buttons != seen:
            print(f"Buttons: {buttons!r}", flush=True)
            seen = buttons
        if "\tInstall Update\n" in buttons + "\n":
            route = "the alert that Sparkle opens at launch"
        elif checked_at is None:
            if checked_feed(bundle_id):
                checked_at = time.monotonic()
                print("Sparkle checked the feed.", flush=True)
        elif time.monotonic() - checked_at > 15:
            route = "the update row of the panel"
        time.sleep(2)
    screenshot("after-check")
    if route is None:
        fail("Sparkle showed no update within three minutes of the launch.")
    summary(f"- The update reached the user through {route}.")

    if route == "the update row of the panel":
        print(f"Status item: {osascript(STATUS_ITEM, bundle_id)}", flush=True)
        time.sleep(2)
        screenshot("panel")
        pressed = "<no name>"
        for name in UPDATE_ROW_NAMES:
            if (pressed := osascript(PRESS, bundle_id, name)) == "pressed":
                break
        if pressed != "pressed":
            fail(f"The update row of the panel: {pressed}")
        if not wait_for(lambda: has_button(bundle_id, "Install Update"), 30):
            fail("The update row of the panel brought no alert of Sparkle.")

    screenshot("alert")
    if (pressed := osascript(PRESS, bundle_id, "Install Update")) != "pressed":
        fail(f"Install Update: {pressed}")
    # The download, the EdDSA check of the image and its extraction come before
    # the Ready to Install window.
    if not wait_for(lambda: has_button(bundle_id, "Install and Relaunch"), 300):
        fail("Sparkle offered no Install and Relaunch within five minutes.")
    screenshot("ready")
    if (pressed := osascript(PRESS, bundle_id, "Install and Relaunch")) != "pressed":
        fail(f"Install and Relaunch: {pressed}")

    def relaunched() -> set[int] | None:
        pids = app_pids()
        current = info().get("CFBundleShortVersionString")
        return pids if current == version and pids and not pids & first else None

    second = wait_for(relaunched, 180)
    screenshot("relaunched")
    if not second:
        holds = info().get("CFBundleShortVersionString")
        fail(f"No relaunch of {version}: /Applications/mpm.app holds {holds}.")
    summary(
        f"- {previous} ran as process {sorted(first)},"
        f" and Sparkle relaunched {version} as {sorted(second)}."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
