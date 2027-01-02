#!/usr/bin/env python3
"""Photograph the notifications of mpm.app, for the documentation.

Writes `docs/assets/notification-{name}-{light,dark}.png`, which the settings page and
the tutorial show: one pair per text of `NOTIFICATIONS`.

The app writes and posts each notification itself. `tools/panel_snapshot.swift` runs
the store of the app against the stand-in `mpm` of
`tools/panel_screenshots_update.py`, up to the event that the app notifies, like the
end of a check. Notification Center then draws the card with the icon of the app, over
the wallpaper of the desktop pictures, and `screencapture` photographs it.

A hosted runner shows no notification as it comes: see `prepare_notification_center`,
and `beside` of the display helper in `bar-plugin/docs/bar_screenshots_update.py`. The
script changes settings of the Mac and covers a part of its screen, so it refuses to
run anywhere but there.

macOS posts notifications of its own on a runner. A frame holds the one of the app
alone, in two listings of the screen and in two frames in a row (see
`photograph_card`). Otherwise the script closes them all and starts again. A new frame
replaces the committed picture only when one of its color samples moved by more than
`NOISE`, as in the desktop capture.

Build the bundle with `tools/package.sh` first: a card takes the icon of a bundle.

Usage: ``tools/notification_screenshots_update.py``
"""

from __future__ import annotations

import getpass
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import NamedTuple

import desktop_screenshots_update as desktop
import panel_screenshots_update as panel

PICTURE_STEM = "notification"
"""Start of the name of each picture: the name of its notification follows."""

MARGIN = 16
"""Width of the wallpaper that a frame holds around the card, in points: the distance
that macOS keeps between a card and the edge of the screen, or the menu bar."""

ICON_COLUMNS = (18, 42)
"""The columns of a card that its icon fills, in points from the left edge of the card.

The icon starts at 14 points and is 32 points wide. Its rounded corners show the card, so
these columns leave them out."""

ATTEMPTS = 3
"""How many times a notification is posted before its picture fails."""

ALERT_STYLE = 2
"""The `AlertType` of a managed app whose notifications stay on the screen until they are
closed. With 1, they leave after 5 seconds."""

NOTIFICATION_CENTER = "com.apple.notificationcenterui.agent"
"""The launch agent of the process that draws the notifications.

The image of the runner unloads it, and keeps it out of each later login:
https://github.com/actions/runner-images/blob/3d8475659fdb1dd8d916b36210cc758e3907ef73/images/macos/scripts/build/configure-system.sh#L26-L27
"""

NOTIFICATION_CENTER_PLIST = Path(
    "/System/Library/LaunchAgents/com.apple.notificationcenterui.plist"
)

MANAGED_PREFERENCES = Path("/Library/Managed Preferences")
"""Where macOS keeps the settings of the configuration profiles: the ones of the device,
and one folder per user."""

SETTINGS_DOMAIN = "com.apple.notificationsettings"
"""The domain of the *Notifications* payload of a configuration profile."""

BUNDLE = desktop.ROOT / "dist" / "notifications" / "mpm.app"
"""The bundle that posts: the program of `tools/panel_snapshot.swift`, under the ID, the
name and the icon of the app."""

CARD_MARK = "\x1e"
"""What ends each card in the answer of `CARDS`."""

TEXT_MARK = "\x1f"
"""What starts each text of a card in the answer of `CARDS`."""

CARDS = """
on run argv
  set cardMark to character id 30
  set textMark to character id 31
  set report to ""
  with timeout of 60 seconds
    tell application "System Events"
      if not (exists process "NotificationCenter") then return report
      repeat with theWindow in (get every window of process "NotificationCenter")
        repeat with theElement in (get entire contents of theWindow)
          try
            if ((subrole of theElement) as text) starts with "AXNotificationCenter" then
              if (count of argv) is 1 then
                repeat with theAction in (get every action of theElement)
                  if ((name of theAction) as text) starts with "Name:Close" then
                    perform theAction
                    return "closed"
                  end if
                end repeat
              end if
              set {theLeft, theTop} to position of theElement
              set {theWidth, theHeight} to size of theElement
              set report to report & theLeft & "," & theTop & "," & theWidth & "," & theHeight
              repeat with thePart in (get entire contents of theElement)
                try
                  if ((role of thePart) as text) is "AXStaticText" then
                    set report to report & textMark & ((value of thePart) as text)
                  end if
                end try
              end repeat
              set report to report & cardMark
            end if
          end try
        end repeat
      end repeat
    end tell
  end timeout
  return report
end run
"""
"""AppleScript that lists the notifications on the screen: the place and the size of each,
then its texts. With an argument, it closes the first one instead.

Notification Center draws all of them in one window, which covers the screen, so only
accessibility tells their place. `get` reads each list before its loop: without it, every
property read fails, and the `try` hides the failure."""


class Notification(NamedTuple):
    """A notification of the app, and the event that it follows."""

    name: str
    """The name of its picture, after `PICTURE_STEM`."""

    switch: str
    """The user default of its switch in the Settings. The other switches stay off, so
    that no other notification comes with it."""

    event: str
    """The event of `NotifiedEvent` in `tools/panel_snapshot.swift`."""

    target: str = ""
    """What the upgrade upgrades, in the words of `upgradedTarget` there."""

    preferences: tuple[str, ...] = ()
    """The other user defaults that the app runs with."""


NOTIFICATIONS = (
    Notification("new-package", "notifyNewOutdated", "check"),
    Notification("new-packages", "notifyNewOutdated", "check"),
    Notification("new-packages-many", "notifyNewOutdated", "check"),
    Notification("check-failed", "notifyFailedCheck", "check"),
    Notification(
        "check-blocked",
        "notifyFailedCheck",
        "check",
        preferences=("-managerPolicy", "blockAll"),
    ),
    Notification("manager-failed", "notifyFailedCheck", "check"),
    Notification("managers-failed", "notifyFailedCheck", "check"),
    Notification(
        "upgrade-done",
        "notifyFinishedUpgrade",
        "upgrade",
        target="/".join(panel.UPGRADED),
    ),
    Notification(
        "upgrade-outcomes", "notifyFinishedUpgrade", "upgrade", target="everything"
    ),
    Notification(
        "upgrade-unchanged",
        "notifyFinishedUpgrade",
        "upgrade",
        target=panel.UPGRADED[0],
    ),
    Notification(
        "upgrade-unchanged-error", "notifyFinishedUpgrade", "upgrade", target="cask"
    ),
    Notification(
        "upgrade-failed",
        "notifyFinishedUpgrade",
        "upgrade",
        target="/".join(panel.FAILED),
    ),
    Notification("update", "notifyAppUpdate", "update"),
)
"""The notifications of the pictures, in the order of the switches of the Settings: one per
text that the builders of `NotificationText` give.

Two texts have no picture. The bundled mpm reports each upgrade, so none ends without a
report. A package with no installed version only lacks the version before its arrow."""


class Card(NamedTuple):
    """A notification on the screen, as accessibility reads it, in points."""

    left: float
    top: float
    width: float
    height: float
    texts: tuple[str, ...]
    """Its title, then its body."""


def run(*command: str, check: bool = True) -> None:
    """Print a command, then run it.

    :param command: The command and its arguments.
    :param check: Whether a failure stops the script.
    """
    print("$", *command, flush=True)
    subprocess.run(command, check=check)


def prepare_notification_center(work: Path) -> None:
    """Have macOS show the notifications of the app, and keep them on the screen.

    - The image of the runner unloads Notification Center: load it again.
    - macOS asks the user before an app can post, and nobody answers on a runner. A
      managed preference, like a configuration profile installs, answers in advance.
      It also keeps the notifications on the screen.

    The image also turns the transparency of the interface off. It stays off, like in
    the desktop pictures: macOS shades the top of the wallpaper under a transparent menu
    bar, and the shade can come up in the middle of the capture.

    :param work: The folder to stage the managed preference in.
    :raises RuntimeError: When Notification Center does not come back.
    """
    agent = f"gui/{os.getuid()}"
    run("launchctl", "enable", f"{agent}/{NOTIFICATION_CENTER}")
    # Fails on an agent that is already loaded.
    run("launchctl", "bootstrap", agent, str(NOTIFICATION_CENTER_PLIST), check=False)
    settings = {
        "AlertType": ALERT_STYLE,
        "BadgesEnabled": True,
        "BundleIdentifier": desktop.BUNDLE_ID,
        "CriticalAlertEnabled": False,
        "NotificationsEnabled": True,
        "ShowInLockScreen": True,
        "ShowInNotificationCenter": True,
        "SoundsEnabled": True,
    }
    staged = work / f"{SETTINGS_DOMAIN}.plist"
    staged.write_bytes(plistlib.dumps({"NotificationSettings": [settings]}))
    for folder in (MANAGED_PREFERENCES, MANAGED_PREFERENCES / getpass.getuser()):
        run("sudo", "mkdir", "-p", str(folder))
        run("sudo", "install", "-m", "0644", str(staged), str(folder / staged.name))
    # Each of these processes keeps the settings that it read at its start.
    run("sudo", "killall", "cfprefsd")
    for process in ("usernoted", "NotificationCenter"):
        run("killall", process, check=False)
    deadline = time.monotonic() + 30
    while subprocess.run(
        ["pgrep", "-x", "NotificationCenter"], check=False, capture_output=True
    ).returncode:
        if time.monotonic() > deadline:
            msg = "Notification Center did not come back"
            raise RuntimeError(msg)
        time.sleep(0.5)
    time.sleep(2.0)


def assemble(program: Path, lsregister: str) -> Path:
    """Put the program in a bundle of the app, which macOS asks of a notification.

    The bundle keeps the `Info.plist` and the icon of the one that `tools/package.sh`
    built, so the card shows the icon of the app.

    :param program: The program of `panel.build`.
    :param lsregister: The tool that tells Launch Services about a bundle, where
        Notification Center looks for the icon.
    :return: The executable of the bundle.
    :raises RuntimeError: When the app is not built.
    """
    if not desktop.APP.is_file():
        msg = f"{desktop.APP} is missing: build it with tools/package.sh first"
        raise RuntimeError(msg)
    built = desktop.APP.parents[2]
    shutil.rmtree(BUNDLE, ignore_errors=True)
    for name in ("Contents/Info.plist", "Contents/Resources/mpm.icns"):
        (BUNDLE / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(built / name, BUNDLE / name)
    executable = BUNDLE / desktop.APP.relative_to(built)
    executable.parent.mkdir()
    shutil.copy2(program, executable)
    run("codesign", "--force", "--sign", "-", str(BUNDLE))
    run(lsregister, "-f", str(BUNDLE))
    return executable


def check_answers(name: str) -> dict[str, dict]:
    """Answer the two checks around a notification: the one at launch, and the next one.

    The next check lists the packages of `panel.FIXTURE`. A package is new, and a manager
    starts to fail, when the check at launch did not list it. So that check lacks what
    the notification tells.

    :param name: The name of the notification.
    :return: The listing of each check, by the variable of the stand-in `mpm` that names
        its file.
    """
    before = json.loads(panel.FIXTURE.read_text(encoding="UTF-8"))
    after = json.loads(panel.FIXTURE.read_text(encoding="UTF-8"))
    if name == "new-package":
        manager_id, package_id = panel.UPGRADED
        packages = before[manager_id]["packages"]
        before[manager_id]["packages"] = [
            package for package in packages if package["id"] != package_id
        ]
    elif name == "new-packages":
        before["brew"]["packages"] = []
    elif name == "new-packages-many":
        for manager in before.values():
            manager.update(packages=[], errors=[])
    else:
        # The app also notifies the managers that fail in the check at launch.
        for manager in before.values():
            manager["errors"] = []
    if name == "managers-failed":
        # The notification of several managers names them, without their errors.
        after["npm"]["errors"] = after["cask"]["errors"]
    return {"FAKE_MPM_OUTDATED": before, "FAKE_MPM_OUTDATED_AFTER": after}


def answers(notification: Notification) -> dict[str, dict]:
    """Answer the calls of the app up to the event of a notification.

    :param notification: The notification to post.
    :return: The listings and the report, by the variable of the stand-in `mpm` that names
        the file of each.
    """
    if notification.event != "upgrade":
        return check_answers(notification.name)
    if notification.name == "upgrade-unchanged-error":
        listing = json.loads(panel.FIXTURE.read_text(encoding="UTF-8"))
        report = {notification.target: {**listing[notification.target], "packages": []}}
        return {
            "FAKE_MPM_OUTDATED": listing,
            "FAKE_MPM_UPGRADE_REPORT": report,
            "FAKE_MPM_OUTDATED_AFTER": listing,
        }
    # The pictures of the panel show the other upgrades.
    return panel.upgrade_answers(f"panel-{notification.name}")


def post(notification: Notification, program: Path, home: Path) -> tuple[str, str]:
    """Run the app up to the event of a notification, which posts it.

    :param notification: The notification to post.
    :param program: The program of `assemble`.
    :param home: The scratch home folder to make.
    :return: The title and the body that Notification Center holds.
    :raises RuntimeError: When the app posts nothing.
    """
    environment = {
        **panel.prepare_home(home, answers(notification)),
        "FAKE_MPM_OUTDATED_ERROR": (
            panel.CONFIGURATION_ERROR if notification.name == "check-failed" else ""
        ),
        "FAKE_MPM_UPGRADE_EXIT": "1" if notification.name == "upgrade-failed" else "0",
        "SNAPSHOT_UPGRADES": notification.target,
    }
    gate = Path(environment["FAKE_MPM_GATE"])
    if notification.event == "check":
        # The gate opens between the two checks, and no upgrade runs: it also stands
        # for the marker that switches the listing.
        environment["FAKE_MPM_UPGRADED"] = str(gate)
    text = home / "notification.json"
    command = (
        str(program),
        str(text),
        "light",
        f"notification-{notification.event}",
        *(f"-{notification.switch}", "YES"),
        *notification.preferences,
    )
    try:
        subprocess.run(command, env=environment, check=True, timeout=120)
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
        msg = f"the app posted nothing: {exc}"
        raise RuntimeError(msg) from exc
    finally:
        # Lets a stand-in that still waits answer and exit.
        gate.touch()
    content = json.loads(text.read_text(encoding="UTF-8"))
    return content["title"], content["body"]


def ask_notification_center(*arguments: str) -> str:
    """Run `CARDS`.

    :param arguments: Its argument, if any.
    :return: What it answered.
    :raises RuntimeError: When System Events refuses.
    """
    asked = subprocess.run(
        ["osascript", "-e", CARDS, *arguments],
        check=False,
        capture_output=True,
        encoding="UTF-8",
    )
    if asked.returncode != 0:
        msg = f"System Events listed no notification: {asked.stderr.strip()}"
        raise RuntimeError(msg)
    return asked.stdout.removesuffix("\n")


def parse_cards(listing: str) -> list[Card]:
    """Read the answer of `CARDS`.

    :param listing: The answer.
    :return: The cards on the screen.
    """
    cards = []
    for line in listing.split(CARD_MARK):
        if line:
            bounds, *texts = line.split(TEXT_MARK)
            left, top, width, height = map(float, bounds.split(","))
            cards.append(Card(left, top, width, height, tuple(texts)))
    return cards


def close_cards() -> None:
    """Close each notification on the screen, also the ones of macOS.

    :raises RuntimeError: When one is still there after 30 seconds.
    """
    deadline = time.monotonic() + 30
    while cards := parse_cards(ask_notification_center()):
        if time.monotonic() > deadline:
            msg = f"a notification does not close: {cards[0]}"
            raise RuntimeError(msg)
        print(f"close {' | '.join(cards[0].texts)}", flush=True)
        ask_notification_center("close")
        time.sleep(1.0)


def photograph_card(text: tuple[str, ...], frame: Path, previous: Path) -> Card:
    """Photograph a notification, once it stands still and alone on the screen.

    A card slides in, and macOS can post a notification of its own at any time. So the
    frame counts when it shows the same as the one before it, between two listings that
    hold the same card alone.

    :param text: The title and the body of the notification.
    :param frame: Where to write the picture.
    :param previous: Where to keep the frame before it.
    :return: The card in the frame.
    :raises RuntimeError: When the notification does not get there within 30 seconds.
    """
    deadline = time.monotonic() + 30
    cards: list[Card] = []
    while time.monotonic() < deadline:
        listed = parse_cards(ask_notification_center())
        if listed == cards and [card.texts for card in cards] == [text]:
            card = cards[0]
            rect = (
                card.left - MARGIN,
                card.top - MARGIN,
                card.width + 2 * MARGIN,
                card.height + 2 * MARGIN,
            )
            desktop.photograph(frame, desktop.as_argument(rect))
            if (
                not desktop.differs(frame, previous, None)
                and parse_cards(ask_notification_center()) == cards
            ):
                return card
            shutil.copyfile(frame, previous)
        cards = listed
        time.sleep(0.5)
    msg = f"{text} is not alone and still on the screen: {cards}"
    raise RuntimeError(msg)


def check_frame(frame: Path, card: Card, dark: bool) -> None:
    """Refuse a frame at 1x, in the other appearance, over a bare desktop, or whose card
    lacks the icon of the app.

    :param frame: The picture of `photograph_card`.
    :param card: The card in it.
    :param dark: Whether the appearance is the dark one.
    :raises RuntimeError: When a measure is out of its range.
    """
    scale = desktop.png_size(frame)[0] / (card.width + 2 * MARGIN)
    # Every other picture of the docs is at 2x.
    if scale < 2:
        msg = f"the frame came back at {scale:.2f}x, not 2x"
        raise RuntimeError(msg)
    rows = desktop.png_rows(frame)
    channels = desktop.png_channels(frame)

    def brightness(left: float, top: float, right: float, bottom: float) -> float:
        region = (
            int(left * scale),
            int(top * scale),
            int(right * scale),
            int(bottom * scale),
        )
        return desktop.block_mean(frame, rows, channels, region)

    middle = MARGIN + card.height / 2
    # Between the left edge of the card and its icon: about 245 in the light
    # appearance, and 25 in the dark one.
    shade = brightness(MARGIN + 3, middle - 8, MARGIN + 9, middle + 8)
    # The gradient of the wallpaper reads 190 to 200 beside the card.
    ground = brightness(2, MARGIN, MARGIN - 4, MARGIN + card.height)
    # The icon holds a white box on a dark blue, which spreads over 190. Its place reads
    # one shade in a card that macOS drew without it.
    left, right = (MARGIN + column for column in ICON_COLUMNS)
    half = (right - left) / 2
    icon = [
        desktop.pixel_brightness(rows[y], x, channels)
        for y in range(int((middle - half) * scale), int((middle + half) * scale))
        for x in range(int(left * scale), int(right * scale))
    ]
    spread = max(icon) - min(icon)
    print(
        f"{frame.name}: card at {shade:.0f}, wallpaper at {ground:.0f},"
        f" icon over {spread}",
        flush=True,
    )
    if not (0 <= shade <= 130 if dark else 200 <= shade <= 255):
        msg = f"the card reads {shade:.0f}, which is not its appearance"
        raise RuntimeError(msg)
    if not 150 <= ground <= 240:
        msg = f"the wallpaper reads {ground:.0f} beside the card"
        raise RuntimeError(msg)
    if spread < 100:
        msg = f"the card shows no icon: its place spreads over {spread}"
        raise RuntimeError(msg)


def capture(
    notification: Notification, program: Path, work: Path, appearance: str
) -> bool:
    """Post a notification and photograph it, until a frame passes each gate.

    :param notification: The notification to post.
    :param program: The program of `assemble`.
    :param work: The folder of the scratch homes.
    :param appearance: The appearance of the system, which names the picture.
    :return: Whether the picture of the docs is up to date.
    """
    stem = f"{PICTURE_STEM}-{notification.name}-{appearance}"
    frame = desktop.DIAGNOSTICS / f"{stem}.png"
    for attempt in range(1, ATTEMPTS + 1):
        try:
            close_cards()
            text = post(notification, program, work / f"home-{stem}-{attempt}")
            card = photograph_card(text, frame, work / frame.name)
            check_frame(frame, card, dark=appearance == "dark")
        except RuntimeError as exc:
            print(f"{stem}: attempt {attempt}: {exc}", flush=True)
            # Evidence: the whole screen, with what stands in the way.
            width, height = desktop.display_size()
            desktop.photograph(
                desktop.DIAGNOSTICS / f"{stem}-{attempt}-screen.png",
                f"0,0,{width},{height}",
            )
        else:
            desktop.update(frame, desktop.ASSETS / frame.name, None)
            return True
    return False


def main() -> int:
    """Photograph each notification of `NOTIFICATIONS`, in both appearances.

    A failed picture leaves the committed one in place, and the others go on.

    :return: Process exit code: 1 when a picture failed.
    """
    if os.environ.get("GITHUB_ACTIONS") != "true":
        print("this capture changes settings of macOS: it runs on a hosted runner only")
        return 2
    helper = desktop.display_helper()
    desktop.DIAGNOSTICS.mkdir(parents=True, exist_ok=True)
    failed = []
    with tempfile.TemporaryDirectory(prefix="mpm-notifications-") as name:
        work = Path(name)
        # Notification Center knows an app by its bundle ID, which a copy that runs
        # shares with the program.
        desktop.quit_app()
        program = assemble(panel.build(work), helper.LSREGISTER)
        prepare_notification_center(work)
        helper.spend_consent_prompt()
        try:
            for dark, appearance in ((False, "light"), (True, "dark")):
                desktop.set_appearance(dark)
                with helper.virtual_display(beside=True):
                    desktop.set_wallpaper()
                    failed.extend(
                        f"{notification.name}-{appearance}"
                        for notification in NOTIFICATIONS
                        if not capture(notification, program, work, appearance)
                    )
                    close_cards()
        finally:
            desktop.set_appearance(dark=False)
    if failed:
        print(f"failed: {', '.join(failed)}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
