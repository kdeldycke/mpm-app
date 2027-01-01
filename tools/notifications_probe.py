"""TEMPORARY driver of `.github/workflows/notifications-probe.yaml`, deleted with it.

The workflow answers whether a hosted macOS runner shows the notification banners of
mpm.app, so that the docs can get one picture of each notification text. A banner
needs an authorization that the user of a Mac gives at a prompt of macOS, and a runner
has no user. So the first run measures, and the gates of the workflow assert on what
it measured:

- what `getNotificationSettings` reports for a bundle that never asked;
- what `requestAuthorization` answers when nobody answers the prompt, and when the
  driver presses *Allow* through Accessibility;
- whether a bundle that never asked can be authorized ahead: by a copy of the
  `com.apple.ncprefs` entry of an authorized bundle, or by a managed preference of
  `com.apple.notificationsettings`, the domain of the *Notifications* payload of a
  configuration profile;
- which services the TCC databases of the runner hold;
- whether each notification text shows a banner on screen, photographed with
  `screencapture`.

`build` compiles `tools/notifications_probe.swift` with the sources of the app, then
puts the program in one bundle per experiment, each with the icon of the app. The
bundle of the banners carries the bundle ID and the name of the app. Each other bundle
carries an ID of its own, so that no experiment starts from the state that another one
left.

`measure` writes the evidence files and asserts nothing. It posts notifications,
writes managed preferences and restarts `usernoted`, so it refuses to run outside
GitHub Actions.

Usage: ``python3 tools/notifications_probe.py build {build}``, then
``python3 tools/notifications_probe.py measure {build} {evidence}``.
"""

from __future__ import annotations

import os
import plistlib
import pwd
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
import traceback
from pathlib import Path
from typing import NamedTuple
from xml.parsers.expat import ExpatError

ROOT = Path(__file__).resolve().parent.parent

PROBE_SOURCE = ROOT / "tools" / "notifications_probe.swift"
"""The probe program, which becomes the `main.swift` of the build."""

ICON_SOURCE = ROOT / "docs" / "assets" / "app-icon-1024.png"
"""The picture that `tools/package.sh` packs into the icon of the app."""

ICON_SIZES = (
    (16, "icon_16x16"),
    (32, "icon_16x16@2x"),
    (32, "icon_32x32"),
    (64, "icon_32x32@2x"),
    (128, "icon_128x128"),
    (256, "icon_128x128@2x"),
    (256, "icon_256x256"),
    (512, "icon_256x256@2x"),
    (512, "icon_512x512"),
    (1024, "icon_512x512@2x"),
)
"""The images of the `.icns` file, as `tools/package.sh` packs them."""

EXECUTABLE = "notifications-probe"
"""The file name of the program, in the build folder and in each bundle."""

PROMPT_SETTLE = 4.0
"""Seconds between a request and the photograph of the prompt that it raises."""

CONTROL_TIMEOUT = 15
"""Seconds that a request waits for the answer that nobody gives."""

ANSWER_TIMEOUT = 40
"""Seconds that a request waits for the answer that the driver gives."""

READY_WAIT = 8.0
"""Seconds that the driver waits for a window to come on screen after a post."""

BANNER_SETTLE = 1.0
"""Seconds that a banner takes to slide in, after its window comes on screen."""

HOLD = 15
"""Seconds that a post watches the windows at most."""

ALLOW = ("Allow",)

DONT_ALLOW = ("Don't Allow", "Don\u2019t Allow")
"""macOS can write the apostrophe of a button as U+2019."""

OPTIONS = ("Options",)
"""The menu that holds *Allow* in the prompts of older macOS releases."""

NCPREFS = "com.apple.ncprefs"
"""The preferences domain where `usernoted` keeps the settings of each app."""

NOTIFICATION_CENTER = "com.apple.notificationcenterui.agent"
"""The launch agent of the process that draws the banners and the prompts.

The image of the runner unloads it, and keeps it out of each later login: see
`images/macos/scripts/build/configure-system.sh` of `actions/runner-images`, at
https://github.com/actions/runner-images/blob/3d8475659fdb1dd8d916b36210cc758e3907ef73/images/macos/scripts/build/configure-system.sh#L26-L27."""

NOTIFICATION_CENTER_PLIST = Path(
    "/System/Library/LaunchAgents/com.apple.notificationcenterui.plist"
)

BANNER = 1
"""The `AlertType` of a managed app whose notifications leave after 5 seconds."""

PERSISTENT = 2
"""The `AlertType` of a managed app whose notifications stay until they are closed."""

MANAGED_PREFERENCES = Path("/Library/Managed Preferences")

MANAGED_DOMAIN = "com.apple.notificationsettings"
"""The domain of the *Notifications* payload of a configuration profile."""

USER_TCC = Path.home() / "Library" / "Application Support" / "com.apple.TCC" / "TCC.db"

SYSTEM_TCC = Path("/Library/Application Support/com.apple.TCC/TCC.db")

USERNOTED_GROUP = (
    Path.home() / "Library" / "Group Containers" / "group.com.apple.usernoted"
)

USERNOTED_DB = USERNOTED_GROUP / "db2" / "db"

DND_DB = Path.home() / "Library" / "DoNotDisturb" / "DB"

LOG_PREDICATE = (
    'process == "usernoted" OR process == "NotificationCenter"'
    ' OR process == "notifications-probe" OR subsystem BEGINSWITH "com.apple.unc"'
)
"""The log lines of the notifications. The `log` process logs its own arguments, so
this text matches a line of `log` too."""

AX_DUMP = """
with timeout of 30 seconds
    set AppleScript's text item delimiters to ","
    set outText to ""
    tell application "System Events"
        set procs to (get every process whose name contains "Notification")
        repeat with proc in procs
            set procHead to "process " & ((name of proc) as text)
            set outText to outText & procHead & " pid=" & (unix id of proc) & linefeed
            repeat with win in (get every window of proc)
                try
                    set winHead to "window name=" & ((name of win) as text)
                    set winHead to winHead & " position=" & ((position of win) as text)
                    set winHead to winHead & " size=" & ((size of win) as text)
                    set outText to outText & winHead & linefeed
                end try
                try
                    repeat with elem in (get entire contents of win)
                        try
                            set elemText to "  " & ((role of elem) as text)
                            try
                                set elemSub to (subrole of elem) as text
                                set elemText to elemText & " subrole=" & elemSub
                            end try
                            try
                                set elemAt to (position of elem) as text
                                set elemText to elemText & " position=" & elemAt
                            end try
                            try
                                set elemBox to (size of elem) as text
                                set elemText to elemText & " size=" & elemBox
                            end try
                            try
                                set elemValue to (value of elem) as text
                                set elemText to elemText & " value=" & elemValue
                            end try
                            set elemLabel to (name of elem) as text
                            set elemText to elemText & " name=" & elemLabel
                            set elemNote to (description of elem) as text
                            set elemText to elemText & " description=" & elemNote
                            try
                                set acts to (name of every action of elem) as text
                                set elemText to elemText & " actions=" & acts
                            end try
                            set outText to outText & elemText & linefeed
                        end try
                    end repeat
                end try
            end repeat
        end repeat
    end tell
    return outText
end timeout
"""
"""Lists the windows of each process whose name holds `Notification`, with each element:
its place, its text and its actions.

`get` reads each list before the loop: without it, every property read fails, and the
`try` hides the failure. AppleScript compares text without case, so the probe itself
matches too: it has no window."""

AX_PRESS = """
on mentions(box, appName)
  tell application "System Events"
    try
      set parts to (get entire contents of box)
    on error
      return false
    end try
    repeat with part in parts
      try
        if ((value of part) as text) contains appName then return true
      end try
      try
        if ((title of part) as text) contains appName then return true
      end try
      try
        if ((description of part) as text) contains appName then return true
      end try
    end repeat
  end tell
  return false
end mentions

on nearby(elem, appName)
  tell application "System Events"
    set box to elem
    repeat 3 times
      try
        set box to value of attribute "AXParent" of box
        if ((role of box) as text) is "AXWindow" then return false
      on error
        return false
      end try
      if my mentions(box, appName) then return true
    end repeat
  end tell
  return false
end nearby

on run argv
  set appName to item 1 of argv
  set labels to rest of argv
  set spare to missing value
  set spareText to ""
  with timeout of 60 seconds
    tell application "System Events"
      set procs to (get every process whose name contains "Notification")
      repeat with proc in procs
        set procName to (name of proc) as text
        repeat with win in (get every window of proc)
          try
            set elems to (get entire contents of win)
          on error
            set elems to {}
          end try
          repeat with elem in elems
            set elemName to ""
            set elemNote to ""
            try
              set elemName to (name of elem) as text
            end try
            try
              set elemNote to (description of elem) as text
            end try
            if labels contains elemName or labels contains elemNote then
              set found to "role=" & ((role of elem) as text) & " name=" & elemName
              set found to found & " process=" & procName
              if my nearby(elem, appName) then
                perform action "AXPress" of elem
                return "pressed " & found & " beside=" & appName
              end if
              if spare is missing value then
                set spare to contents of elem
                set spareText to found
              end if
            end if
            try
              repeat with act in (get every action of elem)
                set actName to (name of act) as text
                repeat with wanted in labels
                  set wantedText to wanted as text
                  set isWanted to actName is wantedText
                  if actName starts with ("Name:" & wantedText & linefeed) then
                    set isWanted to true
                  end if
                  if isWanted and my mentions(elem, appName) then
                    perform act
                    return "performed action=" & actName & " process=" & procName
                  end if
                end repeat
              end repeat
            end try
          end repeat
        end repeat
      end repeat
      if spare is not missing value then
        perform action "AXPress" of spare
        return "pressed " & spareText & " beside=unknown"
      end if
    end tell
  end timeout
  return "not-found"
end run
"""
"""Presses the button of the prompt of an app, in the windows of each process whose
name holds `Notification`.

The first argument names the app, and the others are the labels of the button. An
element whose name or description is a label is pressed when the text of one of its
three nearest containers names the app, short of the window. A custom action, which
names itself `Name:{label}` and then a newline, is performed when the text of its own
element names the app. When no element names the app, the first element that carries
a label is pressed, as `beside=unknown`."""


class Bundle(NamedTuple):
    """One bundle of the probe: the program, under the bundle ID of one experiment."""

    stem: str
    """The folder of the bundle in the build, and the stem of its evidence files."""

    identifier: str
    """The bundle ID, under which Notification Center keeps the settings."""

    name: str
    """The `CFBundleName`, which the prompt of macOS shows.

    The press of a button looks for this name beside the button: no name holds
    another, so that a prompt left on screen never takes the press of another one.
    """


APP = Bundle("app", "run.mpm.app", "mpm")
"""The bundle ID and the name that `tools/package.sh` gives the app."""

CONTROL = Bundle("control", "run.mpm.app.probe-control", "Probe control")
"""Asks, and nobody answers. Once the request gives up, the driver presses
*Don't Allow*: the control of the press of `ANSWERED`."""

ANSWERED = Bundle("answered", "run.mpm.app.probe-answered", "Probe answered")
"""Asks, and the driver presses *Allow* through Accessibility."""

CLONED = Bundle("cloned", "run.mpm.app.probe-cloned", "Probe cloned")
"""Never asks: a copy of the `com.apple.ncprefs` entry of `ANSWERED` authorizes it,
or not."""

MANAGED = Bundle("managed", "run.mpm.app.probe-managed", "Probe managed")
"""Never asks: a managed preference of `com.apple.notificationsettings` authorizes it,
or not."""

BUNDLES = (APP, CONTROL, ANSWERED, CLONED, MANAGED)


class Folders(NamedTuple):
    """The folders of a measure."""

    build: Path
    """The folder of `build`: the program, and one bundle per experiment."""

    evidence: Path
    """The folder of the evidence files, which the workflow uploads."""


# Build.


def compile_probe(folder: Path) -> Path:
    """Compile the probe and the sources of the app into one program.

    The same two edits as `build()` of `tools/panel_screenshots_update.py`, on copies
    only: the `import MPMKit` lines go, and so does `@main`.

    :param folder: The build folder.
    :return: The program.
    """
    sources = folder / "src"
    shutil.rmtree(sources, ignore_errors=True)
    sources.mkdir(parents=True)
    for package in ("MPMKit", "mpm-app"):
        for path in sorted((ROOT / "Sources" / package).glob("*.swift")):
            text = path.read_text(encoding="UTF-8")
            text = re.sub(r"^import MPMKit\n", "", text, flags=re.MULTILINE)
            text = re.sub(r"^@main\n", "", text, flags=re.MULTILINE)
            (sources / f"{package}-{path.name}").write_text(text, encoding="UTF-8")
    shutil.copyfile(PROBE_SOURCE, sources / "main.swift")
    binary = folder / EXECUTABLE
    subprocess.run(
        (
            "swiftc",
            "-swift-version",
            "5",
            "-module-name",
            "NotificationsProbe",
            "-module-cache-path",
            str(folder / "module-cache"),
            "-o",
            str(binary),
            *map(str, sorted(sources.glob("*.swift"))),
        ),
        check=True,
    )
    return binary


def pack_icon(folder: Path) -> Path:
    """Pack the icon of the app, as `tools/package.sh` packs it.

    :param folder: The build folder.
    :return: The `.icns` file.
    """
    iconset = folder / "mpm.iconset"
    shutil.rmtree(iconset, ignore_errors=True)
    iconset.mkdir(parents=True)
    for size, name in ICON_SIZES:
        subprocess.run(
            (
                "sips",
                "-z",
                str(size),
                str(size),
                str(ICON_SOURCE),
                "--out",
                str(iconset / f"{name}.png"),
            ),
            check=True,
            stdout=subprocess.DEVNULL,
        )
    icon = folder / "mpm.icns"
    subprocess.run(
        ("iconutil", "--convert", "icns", str(iconset), "--output", str(icon)),
        check=True,
    )
    return icon


def app_path(build: Path, bundle: Bundle) -> Path:
    return build / bundle.stem / "mpm.app"


def assemble(build: Path, bundle: Bundle, binary: Path, icon: Path) -> Path:
    """Put the program in a bundle with the icon of the app, and sign it ad hoc.

    The `Info.plist` keeps the keys of `tools/package.sh` that macOS reads for a
    notification: the bundle ID, the name and the icon. `LSUIElement` keeps the
    program out of the Dock, like the app.

    :param build: The build folder.
    :param bundle: The bundle to assemble.
    :param binary: The program.
    :param icon: The `.icns` file.
    :return: The bundle.
    """
    app = app_path(build, bundle)
    shutil.rmtree(app, ignore_errors=True)
    (app / "Contents" / "MacOS").mkdir(parents=True)
    (app / "Contents" / "Resources").mkdir()
    shutil.copy2(binary, app / "Contents" / "MacOS" / EXECUTABLE)
    shutil.copyfile(icon, app / "Contents" / "Resources" / "mpm.icns")
    info = {
        "CFBundleExecutable": EXECUTABLE,
        "CFBundleIconFile": "mpm",
        "CFBundleIdentifier": bundle.identifier,
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": bundle.name,
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": "0.0.0",
        "CFBundleVersion": "1",
        "LSMinimumSystemVersion": "14.0",
        "LSUIElement": True,
    }
    (app / "Contents" / "Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(("codesign", "--force", "--sign", "-", str(app)), check=True)
    return app


def build(folder: Path) -> int:
    """Build the program, then one bundle per experiment.

    :param folder: The build folder.
    :return: Process exit code.
    """
    folder.mkdir(parents=True, exist_ok=True)
    binary = compile_probe(folder)
    icon = pack_icon(folder)
    for bundle in BUNDLES:
        app = assemble(folder, bundle, binary, icon)
        print(f"Built {app} as {bundle.identifier}")
    return 0


# Measure: helpers.


def desktop():
    """Load `tools/desktop_screenshots_update.py`, for its comparison of pictures."""
    sys.path.insert(0, str(ROOT / "tools"))
    try:
        import desktop_screenshots_update  # noqa: PLC0415
    finally:
        sys.path.remove(str(ROOT / "tools"))
    return desktop_screenshots_update


def bar():
    """Load `bar-plugin/docs/bar_screenshots_update.py`, for its display helper."""
    folder = ROOT / "bar-plugin" / "docs"
    sys.path.insert(0, str(folder))
    try:
        import bar_screenshots_update  # noqa: PLC0415
    finally:
        sys.path.remove(str(folder))
    return bar_screenshots_update


def run(argv: list[str], timeout: int = 120) -> subprocess.CompletedProcess[str]:
    """Run a command and capture its output, whatever its exit status.

    A failure is a measurement too: a command that cannot start or that times out
    returns `-1`, with the error as its output.
    """
    try:
        return subprocess.run(
            argv,
            capture_output=True,
            text=True,
            encoding="UTF-8",
            errors="replace",
            timeout=timeout,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        return subprocess.CompletedProcess(argv, -1, "", f"{exc}\n")


def write(folders: Folders, name: str, text: str) -> None:
    """Add `text` to the evidence file `name`, and print it in the log of the step."""
    with (folders.evidence / name).open("a", encoding="UTF-8") as sink:
        sink.write(text if text.endswith("\n") else text + "\n")
    print(f"--- {name}\n{text}", flush=True)


def record(
    folders: Folders, name: str, *commands: list[str], timeout: int = 120
) -> None:
    """Run each command, and add what it did to the evidence file `name`.

    Each command adds its command line, its output and its exit status.
    """
    for argv in commands:
        result = run(argv, timeout)
        output = f"{result.stdout}{result.stderr}exit={result.returncode}"
        write(folders, name, f"$ {shlex.join(argv)}\n{output}\n")


def probe_path(folders: Folders, bundle: Bundle | None) -> Path:
    """The program in `bundle`, or outside any bundle when `bundle` is `None`."""
    if bundle is None:
        return folders.build / EXECUTABLE
    return app_path(folders.build, bundle) / "Contents" / "MacOS" / EXECUTABLE


def probe(
    folders: Folders, bundle: Bundle | None, name: str, *args: str, timeout: int = 60
) -> None:
    """Run the probe once, and add what it printed to the evidence file `name`."""
    result = run([str(probe_path(folders, bundle)), *args], timeout)
    output = f"{result.stdout}{result.stderr}"
    write(folders, name, f"{output}exit={result.returncode}\n")


def windows(folders: Folders, name: str) -> None:
    """List the displays and the windows on screen, from the program alone.

    The program runs outside any bundle: it reads no setting of Notification Center.
    """
    probe(folders, None, name, "windows")


def shot(path: Path, rect: str | None = None) -> bool:
    """Photograph the screen, or a rectangle of it, as `x,y,width,height` in points."""
    argv = ["screencapture", "-x"]
    if rect:
        argv += ["-R", rect]
    result = run([*argv, str(path)])
    if result.returncode:
        print(f"screencapture failed for {path.name}: {result.stderr}", flush=True)
    return not result.returncode and path.is_file()


def osascript(source: str, *args: str) -> str:
    """Run an AppleScript from a file, and return what it printed or its error."""
    with tempfile.TemporaryDirectory(prefix="notifications-probe-") as name:
        script = Path(name) / "script.applescript"
        script.write_text(source, encoding="UTF-8")
        result = run(["osascript", str(script), *args], timeout=90)
    return f"{result.stdout}{result.stderr}exit={result.returncode}".strip()


def answer(folders: Folders, bundle: Bundle, labels: tuple[str, ...]) -> None:
    """Press the button of the prompt of `bundle` that carries one of `labels`.

    When no element carries the label, the press goes to the *Options* menu first.

    :param folders: The folders of the measure.
    :param bundle: The bundle whose prompt takes the press.
    :param labels: The labels of the button.
    """
    stem = bundle.stem
    result = osascript(AX_PRESS, bundle.name, *labels)
    lines = [f"press {labels!r}: {result}"]
    if result.startswith("not-found"):
        options = osascript(AX_PRESS, bundle.name, *OPTIONS)
        lines.append(f"press {OPTIONS!r}: {options}")
        if not options.startswith("not-found"):
            time.sleep(1.0)
            write(folders, f"{stem}-ax-options.txt", osascript(AX_DUMP))
            result = osascript(AX_PRESS, bundle.name, *labels)
            lines.append(f"press {labels!r} behind the options: {result}")
    write(folders, f"{stem}-press.txt", "\n".join(lines))


def wait(process: subprocess.Popen[bytes], timeout: float) -> None:
    try:
        process.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait()


def lines_of(folders: Folders, name: str, prefix: str) -> list[str]:
    """The lines of the evidence file `name` that start with `prefix`."""
    path = folders.evidence / name
    if not path.is_file():
        return []
    text = path.read_text(encoding="UTF-8")
    return [line for line in text.splitlines() if line.startswith(prefix)]


def first_line(folders: Folders, name: str, prefix: str) -> str:
    lines = lines_of(folders, name, prefix)
    return lines[0] if lines else ""


def last_line(folders: Folders, name: str, prefix: str) -> str:
    lines = lines_of(folders, name, prefix)
    return lines[-1] if lines else ""


def field(line: str, key: str) -> str:
    """The value of `key=value` in a line of the probe, or `-` when it has none."""
    match = re.search(rf"(?:^| ){re.escape(key)}=(\S*)", line)
    return match.group(1) if match else "-"


def authorized(folders: Folders, name: str) -> bool:
    """Whether the last settings in the evidence file `name` read `authorized`."""
    line = last_line(folders, name, "settings ")
    return field(line, "authorizationStatus") == "authorized"


def describe_value(value: object) -> str:
    if isinstance(value, bytes):
        try:
            return f"plist {plistlib.loads(value)!r}"
        except (ExpatError, ValueError):
            return f"<{len(value)} bytes>"
    if isinstance(value, int) and not isinstance(value, bool):
        return f"{value} ({value:#b})"
    return repr(value)


def describe_entry(entry: dict) -> str:
    pairs = (f"{key}={describe_value(value)}" for key, value in sorted(entry.items()))
    return "entry " + " ".join(pairs)


def apps_of(prefs: dict | None) -> list[dict]:
    if not isinstance(prefs, dict):
        return []
    return [entry for entry in prefs.get("apps", []) if isinstance(entry, dict)]


def export_ncprefs(folders: Folders, stem: str) -> dict | None:
    """Save `com.apple.ncprefs` as `{stem}.plist`, and describe it in `{stem}.txt`.

    The description holds the entries of the probe in full, and the first entries of
    other apps, which show the format of an entry that the probe did not write.

    :return: The preferences, or `None` when the domain cannot be read.
    """
    result = run(["defaults", "export", NCPREFS, "-"])
    if result.returncode:
        write(folders, f"{stem}.txt", f"defaults export failed: {result.stderr}")
        return None
    data = result.stdout.encode("UTF-8")
    (folders.evidence / f"{stem}.plist").write_bytes(data)
    try:
        prefs = plistlib.loads(data)
    except (ExpatError, ValueError) as exc:
        write(folders, f"{stem}.txt", f"the export is no plist: {exc}")
        return None
    lines = [
        f"{key} = {describe_value(value)}"
        for key, value in sorted(prefs.items())
        if key != "apps"
    ]
    apps = apps_of(prefs)
    ours = [app for app in apps if str(app.get("bundle-id", "")).startswith("run.mpm")]
    others = [app for app in apps if app not in ours]
    lines.append(f"apps count={len(apps)}")
    lines += [describe_entry(app) for app in ours]
    lines.append("first entries of other apps:")
    lines += [describe_entry(app) for app in others[:5]]
    write(folders, f"{stem}.txt", "\n".join(lines))
    return prefs


def group_settings(folders: Folders, name: str) -> None:
    """Record the files of the group container of `usernoted`.

    macOS can keep the settings of Notification Center there, and no longer in
    `com.apple.ncprefs`.
    """
    record(folders, name, ["ls", "-laR", str(USERNOTED_GROUP)])
    for path in sorted((USERNOTED_GROUP / "Library" / "Preferences").glob("*.plist")):
        record(folders, name, ["plutil", "-p", str(path)])


def restart_notification_daemons(folders: Folders, name: str) -> None:
    """Restart `usernoted` and Notification Center, which hold the settings in memory.

    The restart waits for Notification Center to come back.
    """
    record(folders, name, ["killall", "usernoted"], ["killall", "NotificationCenter"])
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        if not run(["pgrep", "-x", "NotificationCenter"]).returncode:
            break
        time.sleep(0.5)
    time.sleep(2.0)
    record(
        folders,
        name,
        ["pgrep", "-l", "-x", "NotificationCenter"],
        ["pgrep", "-l", "-x", "usernoted"],
    )


def clone_entry(folders: Folders, source: Bundle, target: Bundle, stem: str) -> None:
    """Copy the `com.apple.ncprefs` entry of `source` to `target`.

    The copy takes the bundle ID and the path of `target`, then the daemons that read
    the entry restart.
    """
    prefs = export_ncprefs(folders, f"{stem}-before")
    entry = next(
        (app for app in apps_of(prefs) if app.get("bundle-id") == source.identifier),
        None,
    )
    if prefs is None or entry is None:
        write(folders, f"{stem}.txt", f"no entry of {source.identifier} to copy")
        return
    clone = dict(entry)
    clone["bundle-id"] = target.identifier
    if "path" in clone:
        clone["path"] = str(app_path(folders.build, target))
    prefs["apps"] = [
        app for app in apps_of(prefs) if app.get("bundle-id") != target.identifier
    ]
    prefs["apps"].append(clone)
    staged = folders.evidence / f"{stem}-import.plist"
    staged.write_bytes(plistlib.dumps(prefs))
    write(
        folders, f"{stem}.txt", f"copy as {target.identifier}: {describe_entry(clone)}"
    )
    # `usernoted` stops first, so that it cannot write its own state over the import.
    record(
        folders,
        f"{stem}.txt",
        ["killall", "usernoted"],
        ["defaults", "import", NCPREFS, str(staged)],
    )
    restart_notification_daemons(folders, f"{stem}.txt")


def write_managed(
    folders: Folders, bundles: tuple[Bundle, ...], stem: str, style: int = BANNER
) -> None:
    """Write the *Notifications* payload that a profile would install for `bundles`.

    The payload goes to the device and to the user level of the managed preferences,
    then the daemons that read it restart.
    """
    payload = {
        "NotificationSettings": [
            {
                "AlertType": style,
                "BadgesEnabled": True,
                "BundleIdentifier": bundle.identifier,
                "CriticalAlertEnabled": False,
                "NotificationsEnabled": True,
                "ShowInLockScreen": True,
                "ShowInNotificationCenter": True,
                "SoundsEnabled": True,
            }
            for bundle in bundles
        ]
    }
    staged = folders.evidence / f"{stem}.plist"
    staged.write_bytes(plistlib.dumps(payload))
    user = pwd.getpwuid(os.getuid()).pw_name
    commands = []
    for target in (
        MANAGED_PREFERENCES / f"{MANAGED_DOMAIN}.plist",
        MANAGED_PREFERENCES / user / f"{MANAGED_DOMAIN}.plist",
    ):
        commands.extend((
            ["sudo", "mkdir", "-p", str(target.parent)],
            ["sudo", "install", "-m", "0644", str(staged), str(target)],
        ))
    commands.append(["sudo", "killall", "cfprefsd"])
    record(folders, f"{stem}.txt", *commands)
    restart_notification_daemons(folders, f"{stem}.txt")


def request(
    folders: Folders,
    bundle: Bundle,
    now: tuple[str, ...] | None,
    later: tuple[str, ...] | None,
) -> None:
    """Have `bundle` ask for the right to post, then photograph the prompt.

    :param folders: The folders of the measure.
    :param bundle: The bundle that asks.
    :param now: The labels of the button to press while the request waits, or `None`.
    :param later: The labels of the button to press once the request gave up, or
        `None`.
    """
    stem = bundle.stem
    timeout = ANSWER_TIMEOUT if now else CONTROL_TIMEOUT
    argv = [str(probe_path(folders, bundle)), "request", "--timeout", str(timeout)]
    output = folders.evidence / f"{stem}-request.txt"
    with output.open("w", encoding="UTF-8") as sink:
        process = subprocess.Popen(argv, stdout=sink, stderr=subprocess.STDOUT)
        time.sleep(PROMPT_SETTLE)
        shot(folders.evidence / f"{stem}-prompt.png")
        windows(folders, f"{stem}-windows.txt")
        write(folders, f"{stem}-ax.txt", osascript(AX_DUMP))
        if now:
            answer(folders, bundle, now)
        wait(process, timeout + 15)
    print(output.read_text(encoding="UTF-8"), flush=True)
    if later:
        answer(folders, bundle, later)
    time.sleep(2.0)
    probe(folders, bundle, f"{stem}-settings.txt", "settings", "--label", "end")
    export_ncprefs(folders, f"ncprefs-after-{stem}")
    windows(folders, f"{stem}-windows-end.txt")
    # Whether the prompt left the screen, before the next bundle asks.
    write(folders, f"{stem}-ax-end.txt", osascript(AX_DUMP))


def clamp(rect: str) -> str | None:
    """The rectangle `x,y,width,height` cut to the main display, or `None`.

    `None` stands for a rectangle that is not a rectangle, or that lies off the main
    display.
    """
    try:
        x, y, width, height = (int(part) for part in rect.strip().split(","))
    except ValueError:
        return None
    screen_width, screen_height = desktop().display_size()
    left, top = max(0, x), max(0, y)
    right, bottom = min(screen_width, x + width), min(screen_height, y + height)
    if right <= left or bottom <= top:
        return None
    return f"{left},{top},{right - left},{bottom - top}"


def fallback_rect() -> str:
    """The top right corner below the menu bar, where macOS shows a banner."""
    screen_width, _ = desktop().display_size()
    return f"{max(0, screen_width - 480)},24,{min(480, screen_width)},240"


def compare(first: Path, second: Path) -> str:
    """Compare two photographs of one rectangle, as the capture of the desktop does.

    :return: `differs` when a color sample moved by more than the noise of a capture,
        `same` when none did, `missing` when a photograph is missing.
    """
    if not (first.is_file() and second.is_file()):
        return "missing"
    try:
        return "differs" if desktop().differs(first, second, None) else "same"
    # A picture that cannot be read is a finding.
    except Exception as exc:  # noqa: BLE001
        return f"error-{type(exc).__name__}"


def capture(
    folders: Folders, bundle: Bundle, index: int, stem: str, dump: bool = False
) -> None:
    """Post the variant `index`, photograph its banner, then the rectangle once empty.

    The full screen comes first, and then the rectangle of the windows that came: a
    banner stays for about 5 seconds. Two photographs of the rectangle once the banner
    left are the control of the comparison: they read the same when nothing else
    moves there.

    :param dump: Whether to list the accessibility elements of the banner too, which
        say where its card sits in its window.
    """
    ready = folders.evidence / f"{stem}.ready"
    captured = folders.evidence / f"{stem}.captured"
    for marker in (ready, captured):
        marker.unlink(missing_ok=True)
    argv = [
        str(probe_path(folders, bundle)),
        "post",
        str(index),
        "--ready",
        str(ready),
        "--captured",
        str(captured),
        "--hold",
        str(HOLD),
    ]
    output = folders.evidence / f"{stem}-post.txt"
    with output.open("w", encoding="UTF-8") as sink:
        process = subprocess.Popen(argv, stdout=sink, stderr=subprocess.STDOUT)
        deadline = time.monotonic() + READY_WAIT
        while not ready.exists() and process.poll() is None:
            if time.monotonic() > deadline:
                break
            time.sleep(0.1)
        rect = clamp(ready.read_text(encoding="UTF-8")) if ready.exists() else None
        source = "window" if rect else "fallback"
        rect = rect or fallback_rect()
        time.sleep(BANNER_SETTLE)
        shot(folders.evidence / f"{stem}-screen.png")
        shot(folders.evidence / f"{stem}-banner.png", rect)
        if dump:
            write(folders, f"{stem}-ax.txt", osascript(AX_DUMP))
        captured.touch()
        wait(process, HOLD + 20)
    print(output.read_text(encoding="UTF-8"), flush=True)
    banner, after, idle = (
        folders.evidence / f"{stem}-{kind}.png" for kind in ("banner", "after", "idle")
    )
    shot(after, rect)
    time.sleep(0.5)
    shot(idle, rect)
    lines = (
        f"rect={rect}",
        f"rect-source={source}",
        f"banner-vs-after={compare(banner, after)}",
        f"after-vs-idle={compare(after, idle)}",
    )
    write(folders, f"{stem}-compare.txt", "\n".join(lines))


# Measure: the experiments, in their order.


def host_start(folders: Folders) -> None:
    record(
        folders,
        "host-start.txt",
        ["sw_vers"],
        ["csrutil", "status"],
        ["id"],
        ["pgrep", "-l", "-f", "NotificationCenter"],
        ["pgrep", "-l", "-f", "usernoted"],
        ["launchctl", "print", f"gui/{os.getuid()}/com.apple.usernoted"],
        ["defaults", "read", "com.apple.notificationcenterui"],
    )
    windows(folders, "windows-start.txt")
    export_ncprefs(folders, "ncprefs-start")
    group_settings(folders, "group-start.txt")
    rows = (
        "select service, client, client_type, auth_value, auth_reason"
        " from access order by service, client;"
    )
    # The columns of the table first: the rows still read if a column name moved.
    for database, prefix in ((USER_TCC, []), (SYSTEM_TCC, ["sudo"])):
        record(
            folders,
            "tcc.txt",
            [*prefix, "sqlite3", str(database), "pragma table_info(access);"],
            [*prefix, "sqlite3", str(database), rows],
        )


def register_bundles(folders: Folders) -> None:
    """Register each bundle with Launch Services, then record what each one says.

    Notification Center finds the icon and the name of a bundle ID in Launch Services.
    """
    lsregister = bar().LSREGISTER
    apps = [str(app_path(folders.build, bundle)) for bundle in BUNDLES]
    record(folders, "launchservices.txt", *([lsregister, "-f", app] for app in apps))
    dump = run([lsregister, "-dump"], timeout=300).stdout.splitlines()
    keep: set[int] = set()
    for number, line in enumerate(dump):
        if APP.identifier in line:
            keep.update(range(max(0, number - 25), min(len(dump), number + 25)))
    found = "\n".join(dump[number] for number in sorted(keep))
    write(folders, "launchservices.txt", found or "no record names the probe")
    for bundle, app in zip(BUNDLES, apps, strict=True):
        probe(folders, bundle, f"{bundle.stem}-bundle.txt", "bundle")
        argv = ["codesign", "--display", "--verbose=2", app]
        record(folders, f"{bundle.stem}-codesign.txt", argv)


def notification_center(folders: Folders) -> None:
    """Load the launch agent of Notification Center, which the runner has unloaded."""
    name = "notification-center.txt"
    domain = f"gui/{os.getuid()}"
    label = f"{domain}/{NOTIFICATION_CENTER}"
    record(
        folders,
        name,
        ["launchctl", "print-disabled", domain],
        ["launchctl", "print", label],
        ["launchctl", "enable", label],
        ["launchctl", "bootstrap", domain, str(NOTIFICATION_CENTER_PLIST)],
    )
    start = time.monotonic()
    while time.monotonic() - start < 30:
        if not run(["pgrep", "-x", "NotificationCenter"]).returncode:
            break
        time.sleep(0.2)
    write(folders, name, f"waited={time.monotonic() - start:.1f}")
    time.sleep(3.0)
    record(
        folders,
        name,
        ["pgrep", "-l", "-x", "NotificationCenter"],
        ["launchctl", "print", label],
        ["defaults", "read", "com.apple.universalaccess"],
    )
    windows(folders, "windows-notification-center.txt")
    write(folders, "notification-center-ax.txt", osascript(AX_DUMP))


def warm_up(folders: Folders) -> None:
    """Spend the consent sheet that the first `screencapture` of a runner raises."""
    bar().spend_consent_prompt()
    windows(folders, "windows-after-warm-up.txt")


def control(folders: Folders) -> None:
    request(folders, CONTROL, now=None, later=DONT_ALLOW)


def answered(folders: Folders) -> None:
    request(folders, ANSWERED, now=ALLOW, later=None)


def cloned(folders: Folders) -> None:
    probe(folders, CLONED, "cloned-settings.txt", "settings", "--label", "before")
    clone_entry(folders, ANSWERED, CLONED, "cloned-copy")
    probe(folders, CLONED, "cloned-settings.txt", "settings", "--label", "end")
    export_ncprefs(folders, "ncprefs-after-cloned")


def managed(folders: Folders) -> None:
    probe(folders, MANAGED, "managed-settings.txt", "settings", "--label", "before")
    write_managed(folders, (MANAGED,), "managed-write")
    probe(folders, MANAGED, "managed-settings.txt", "settings", "--label", "end")


def detector(folders: Folders) -> None:
    """The control of the watch of the windows: with nothing posted, no window comes."""
    probe(folders, APP, "detector-control.txt", "post", "none", "--hold", "6")


def authorize_app(folders: Folders) -> None:
    """Authorize the app through the first route that authorized its own bundle."""
    if authorized(folders, "managed-settings.txt"):
        route = "managed"
        write_managed(folders, (MANAGED, APP), "app-managed")
    elif authorized(folders, "cloned-settings.txt"):
        route = "cloned"
        clone_entry(folders, ANSWERED, APP, "app-copy")
    elif authorized(folders, "answered-settings.txt"):
        route = "answered"
        request(folders, APP, now=ALLOW, later=None)
    else:
        route = "none"
    write(folders, "app-route.txt", f"route={route}")
    # The first request is what gives an app its alerts: before it, an app that a
    # profile authorizes reads `alertSetting=notSupported`.
    argv = ("request", "--timeout", str(CONTROL_TIMEOUT))
    probe(folders, APP, "app-request.txt", *argv)
    probe(folders, APP, "app-settings.txt", "settings", "--label", "app")


def post_variants(folders: Folders) -> None:
    probe(folders, APP, "variants.txt", "variants")
    count = field(first_line(folders, "variants.txt", "variants count="), "count")
    total = int(count) if count.isdigit() else 0
    for index in range(1, total + 1):
        capture(folders, APP, index, f"variant-{index:02d}", dump=True)
        time.sleep(1.0)


def persistent(folders: Folders) -> None:
    """Post two variants again in the style that keeps a notification on screen."""
    if field(first_line(folders, "app-route.txt", "route="), "route") != "managed":
        write(folders, "persistent.txt", "skipped: no managed preference")
        return
    write_managed(folders, (MANAGED, APP), "persistent-write", PERSISTENT)
    probe(folders, APP, "persistent.txt", "settings", "--label", "persistent")
    for index in (1, 5):
        capture(folders, APP, index, f"persistent-variant-{index:02d}", dump=True)
        time.sleep(1.0)
    write_managed(folders, (MANAGED, APP), "persistent-undo")


def display_2x(folders: Folders) -> None:
    """Post the first variant again under the 2x display of the other captures.

    That display mirrors the screen of the runner, and macOS can hold the banners back
    while a screen is mirrored.
    """
    if not authorized(folders, "app-settings.txt"):
        write(folders, "display2x.txt", "skipped: the app is not authorized")
        return
    stem = "display2x-variant-01"
    with bar().virtual_display():
        windows(folders, "display2x-windows.txt")
        capture(folders, APP, 1, stem)
    banner = folders.evidence / f"{stem}-banner.png"
    rect = field(first_line(folders, f"{stem}-compare.txt", "rect="), "rect")
    size = desktop().png_size(banner) if banner.is_file() else None
    write(folders, "display2x.txt", f"rect={rect} banner-pixels={size}")


MIRROR = "CGConfigureDisplayMirrorOfDisplay(config, original, created)"
"""The call of the display helper that makes the screen of the runner a mirror."""

BESIDE = (
    "CGConfigureDisplayOrigin(config, created, 0, 0)"
    " ?: CGConfigureDisplayOrigin(config, original, (int32_t)width, 0)"
)
"""The call that puts the screen of the runner right of the new display instead."""


def beside(folders: Folders, prefix: str, indexes: tuple[int, ...]) -> None:
    """Post variants under the 2x display, with the screen of the runner beside it.

    No screen is mirrored then. Each appearance gets a display of its own, over the
    wallpaper of the docs, like the frames of the desktop.

    :param folders: The folders of the measure.
    :param prefix: The start of the name of each evidence file.
    :param indexes: The variants to post in each appearance.
    """
    report = f"{prefix}.txt"
    if not authorized(folders, "app-settings.txt"):
        write(folders, report, "skipped: the app is not authorized")
        return
    helper = bar()
    source = helper.VIRTUAL_DISPLAY_SOURCE
    if source.count(MIRROR) != 1:
        write(folders, report, "skipped: the helper has no such call")
        return
    helper.VIRTUAL_DISPLAY_SOURCE = source.replace(MIRROR, BESIDE)
    try:
        for dark, appearance in ((False, "light"), (True, "dark")):
            desktop().set_appearance(dark)
            with helper.virtual_display():
                desktop().set_wallpaper()
                windows(folders, f"{prefix}-windows-{appearance}.txt")
                for index in indexes:
                    stem = f"{prefix}-{appearance}-variant-{index:02d}"
                    capture(folders, APP, index, stem, dump=True)
                    banner = folders.evidence / f"{stem}-banner.png"
                    size = desktop().png_size(banner) if banner.is_file() else None
                    write(folders, report, f"{stem} banner-pixels={size}")
                    time.sleep(1.0)
    finally:
        helper.VIRTUAL_DISPLAY_SOURCE = source
        desktop().set_appearance(False)


def display_beside(folders: Folders) -> None:
    beside(folders, "beside", (1, 5))


def glass(folders: Folders) -> None:
    """Post again on the 2x display with the effects that the runner turns off.

    The image of the runner reduces the transparency and the motion of the interface,
    and a Mac of a user does not.
    """
    domain = "com.apple.universalaccess"
    record(
        folders,
        "glass-settings.txt",
        ["defaults", "write", domain, "reduceTransparency", "-bool", "false"],
        ["defaults", "write", domain, "reduceMotion", "-bool", "false"],
        ["killall", "cfprefsd"],
    )
    restart_notification_daemons(folders, "glass-settings.txt")
    record(folders, "glass-settings.txt", ["defaults", "read", domain])
    beside(folders, "glass", (1, 5, 10))


def host_end(folders: Folders) -> None:
    """Record the state that the experiments left.

    The reads that macOS can guard with a prompt come last.
    """
    export_ncprefs(folders, "ncprefs-end")
    group_settings(folders, "group-end.txt")
    windows(folders, "windows-end.txt")
    logs = ["log", "show", "--last", "30m", "--info", "--style", "compact"]
    record(
        folders,
        "notifications.log",
        [*logs, "--predicate", LOG_PREDICATE],
        timeout=300,
    )
    record(
        folders,
        "dnd.txt",
        ["cat", str(DND_DB / "Assertions.json")],
        ["cat", str(DND_DB / "ModeConfigurations.json")],
    )
    record(
        folders,
        "usernoted-db.txt",
        ["sqlite3", str(USERNOTED_DB), ".tables"],
        ["sqlite3", str(USERNOTED_DB), "select * from app;"],
    )


STEPS = (
    host_start,
    register_bundles,
    notification_center,
    warm_up,
    control,
    answered,
    cloned,
    managed,
    detector,
    authorize_app,
    post_variants,
    persistent,
    display_2x,
    display_beside,
    glass,
    host_end,
)


# Measure: the summary.


def bundle_row(folders: Folders, bundle: Bundle) -> str:
    """One row of the table of the bundles: the status before and at the end.

    Between the two, the answer to the request and the press of the driver.
    """
    stem = bundle.stem
    # A bundle that asks reads its settings before the request, in the evidence of the
    # request. A bundle that never asks reads them before its route.
    before = first_line(folders, f"{stem}-request.txt", "settings label=before")
    before = before or first_line(
        folders, f"{stem}-settings.txt", "settings label=before"
    )
    asked = first_line(folders, f"{stem}-request.txt", "request ")
    pressed = first_line(folders, f"{stem}-press.txt", "press ").partition(": ")[2]
    end = last_line(folders, f"{stem}-settings.txt", "settings ")
    cells = (
        stem,
        f"`{bundle.identifier}`",
        field(before, "authorizationStatus"),
        asked.removeprefix("request ") or "-",
        pressed or "-",
        field(end, "authorizationStatus"),
        field(end, "alertStyle"),
    )
    return "| " + " | ".join(cells) + " |"


def variant_row(folders: Folders, post: Path) -> str:
    """One row of the table of the posts: what came on screen, and what it shows."""
    stem = post.name.removesuffix("-post.txt")
    asked = first_line(folders, post.name, "post ")
    window = first_line(folders, post.name, "window ")
    delivered = first_line(folders, post.name, "delivered ")
    compared = f"{stem}-compare.txt"
    cells = (
        stem,
        field(asked, "slug"),
        field(asked, "asked"),
        field(delivered, "count"),
        f"{field(window, 'owner')} {field(window, 'bounds')}",
        field(first_line(folders, compared, "rect-source="), "rect-source"),
        field(first_line(folders, compared, "banner-vs-after="), "banner-vs-after"),
        field(first_line(folders, compared, "after-vs-idle="), "after-vs-idle"),
    )
    return "| " + " | ".join(cells) + " |"


def summary(folders: Folders) -> str:
    """The tables of the step summary: one row per bundle, then one per post."""
    route = field(first_line(folders, "app-route.txt", "route="), "route")
    posts = sorted(folders.evidence.glob("*variant-*-post.txt"))
    rows = lines_of(folders, "tcc.txt", "kTCCService")
    services = sorted({row.split("|")[0] for row in rows})
    named = ", ".join(service for service in services if "notif" in service.lower())
    lines = [
        "## Notifications probe",
        "",
        "| Bundle | Bundle ID | Before | Request | Press | End | Style |",
        "| :--- | :--- | :--- | :--- | :--- | :--- | :--- |",
        *(bundle_row(folders, bundle) for bundle in BUNDLES),
        "",
        f"Route of the app: `{route}`.",
        "",
        "| Post | Slug | Asked | Delivered | Window | Rect | Banner | Control |",
        "| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |",
        *(variant_row(folders, post) for post in posts),
        "",
        f"TCC services that name notifications: {named or 'none'}.",
        f"TCC services in the databases: {len(services)}.",
    ]
    return "\n".join(lines) + "\n"


def measure(build: Path, evidence: Path) -> int:
    """Run every experiment, then write the summary.

    Each experiment runs whatever happened to the ones before it.

    :param build: The build folder.
    :param evidence: The folder of the evidence files.
    :return: Process exit code.
    """
    if os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit(
            "measure posts notifications, writes managed preferences and restarts"
            " usernoted: it runs on a hosted runner only."
        )
    folders = Folders(build, evidence)
    evidence.mkdir(parents=True, exist_ok=True)
    for step in STEPS:
        print(f"## {step.__name__}", flush=True)
        try:
            step(folders)
        # A failed experiment leaves the others to run.
        except Exception:  # noqa: BLE001
            write(folders, "errors.txt", f"{step.__name__}:\n{traceback.format_exc()}")
    text = summary(folders)
    (evidence / "summary.md").write_text(text, encoding="UTF-8")
    print(text, flush=True)
    return 0


def main() -> int:
    arguments = sys.argv[1:]
    if len(arguments) == 2 and arguments[0] == "build":
        return build(Path(arguments[1]))
    if len(arguments) == 3 and arguments[0] == "measure":
        return measure(Path(arguments[1]), Path(arguments[2]))
    sys.exit(__doc__)


if __name__ == "__main__":
    sys.exit(main())
