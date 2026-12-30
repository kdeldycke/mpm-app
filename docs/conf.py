from __future__ import annotations

import json
import re
import shutil
import tomllib
import xml.etree.ElementTree as ET
from email.utils import parsedate_to_datetime
from pathlib import Path
from urllib.parse import urljoin

from extra_platforms import is_github_ci
from sphinx.util import logging

TYPE_CHECKING = False
if TYPE_CHECKING:
    from sphinx.application import Sphinx

logger = logging.getLogger(__name__)

project_path = Path(__file__).parent.parent.resolve()

# Fetch general information about the project from pyproject.toml.
toml_path = project_path / "pyproject.toml"
toml_config = tomllib.loads(toml_path.read_text(encoding="UTF-8"))

# Redistribute pyproject.toml config to Sphinx.
project_id = toml_config["project"]["name"]
author = ", ".join(a["name"] for a in toml_config["project"]["authors"])

# Root of the published site, read from the one place that declares its address.
# `Documentation` names `https://mpm.run/app/`, the home of the mpm.app pages in
# `docs/app/`. This build also publishes what sits above them: the landing page,
# and the redirects of the mpm CLI documentation, which moved from the root to
# `/cli/`. Sphinx joins page paths onto this verbatim to build each
# `<link rel="canonical">`.
site_url = urljoin(toml_config["project"]["urls"]["Documentation"], "/")

# The name of the app, which a title-cased project ID would spell `Mpm App`.
project = "mpm.app"

# GitHub account owning the project. Factored out so a rename touches one line
# instead of every URL built from it below.
github_user = "kdeldycke"

# Addons.
extensions = [
    "sphinx.ext.autosectionlabel",
    "sphinx.ext.todo",
    # Adds a copy button to code blocks.
    "sphinx_copybutton",
    # Renders the `{octicon}` roles of the page titles.
    "sphinx_design",
    "sphinxext.opengraph",
    "myst_parser",
    "click_extra.sphinx",
]

# Register every heading as a resolvable cross-reference target, so the build
# resolves each authored `[text](#anchor)` and `[text](page.md#anchor)` link.
# The slug function is myst-parser's `docutils` preset, which returns the IDs of
# docutils' `make_id`, so an authored anchor is the same string as the section ID
# the page publishes.
myst_heading_anchors = 6
myst_heading_slug_func = "docutils"

# Fail the build on a fragment link that lands nowhere. myst-parser logs a
# `myst.xref_missing` warning for a link it cannot place, and ships the link as
# written anyway. CI fails on every warning through `[tool.repomatic]
# sphinx.fail-on-warning`, so this list is what still fails a local build run
# without `--fail-on-warning`.
click_extra_fail_on_warnings = ["myst.xref_missing"]

# The mpm.app documentation opens at `/app/`, which leaves the root of the site to
# the landing page.
root_doc = "app/index"

exclude_patterns = ["_build", "_linkcheck", "html", "Thumbs.db", ".DS_Store"]

nitpicky = True

# Prefix document path to section labels, to use:
# `path/to/file:heading` instead of just `heading`.
autosectionlabel_prefix_document = True

# Where these pages are published, which is what makes Sphinx emit a
# `<link rel="canonical">` on each one.
html_baseurl = site_url

# Theme config.
html_theme = "furo"
html_title = project
# The app icon marks the site in the browser tab and above the sidebar. Its
# squircle is dark and its mark light, so one file reads on both themes.
html_favicon = "assets/app-icon.svg"
html_logo = "assets/app-icon.svg"
html_theme_options = {
    # Activates edit links.
    "source_repository": f"https://github.com/{github_user}/{project_id}",
    "source_branch": "main",
    "source_directory": "docs/",
    # The banner of mpm.app, which `assets/app-banner.css` draws. The documentation
    # of the mpm CLI, in kdeldycke/meta-package-manager, has the same one: change
    # its docs/conf.py too.
    "announcement": (
        '<span class="words"><strong>Upgrade packages from the menu bar.</strong> '
        '<span class="details">Checks 40+ package managers, and upgrades what is '
        "outdated in one click.</span> "
        f'<a class="button macos" href="{site_url}app/install/" '
        'aria-label="Install mpm.app on macOS">Install mpm.app</a> '
        f'<a class="button linux" href="{site_url}app/gnome-shell/">'
        "Linux (GNOME)</a></span>"
    ),
}

# Linkcheck configuration.
# GitHub renders issue comments, README tab anchors and blob line anchors with
# JavaScript, so the linkcheck builder cannot find them in the static HTML:
# skip anchor checks for the whole host instead of stacking per-anchor patterns.
linkcheck_anchors_ignore_for_url = [
    r"https://github\.com/",
]

# Some links time out the linkcheck bot intermittently: retry before reporting
# them as broken.
linkcheck_retries = 3

# Render each `{todo}` admonition, and collect them all on the todo-list page.
todo_include_todos = True

# OpenGraph / social previews.
# Absolute base URL for OpenGraph, so the `og:url` a crawler gets names the same
# host as the canonical link beside it.
ogp_site_url = site_url
# The preview image of a link to the docs, as a PNG: social networks take no SVG.
# The path is relative to the site root, where its `html_static_path` entry
# copies the file.
ogp_image = "_static/app-icon-1024.png"

# Footer content.
html_last_updated_fmt = "%Y-%m-%d"
copyright = f"{author} and contributors"
html_show_sphinx = False

# Do not publish a copy of every source document under `_sources/`. Nothing links
# to it, and the sources are the repository. Both settings are named because
# they gate different halves of the feature, `html_copy_source` the files and
# `html_show_sourcelink` the link.
html_copy_source = False
html_show_sourcelink = False

# Copied verbatim to the root of the site, the only place where each of these
# works. Cloudflare reads `_headers` and `_redirects` there, a crawler reads
# `robots.txt` there, and the Worker answers an unmatched path with `404.html`.
html_extra_path = ["404.html", "_headers", "_redirects", "robots.txt"]

# The pages have no index entry. Without this setting, Sphinx still writes a
# `/genindex/` page, the former address of the index of the mpm CLI, which
# `_redirects` sends to `/cli/`.
html_use_index = False

# Copied to `_static/` under their own names, so each keeps a stable URL. The
# landing page shows them: dropping or renaming an entry breaks a picture there,
# or the preview image that `ogp_image` names. The documentation of the mpm CLI
# loads `app-banner.css`, which shows the two pictures of the panel. `custom.css`
# is for the pages of this site alone.
html_static_path = [
    "assets/app-banner.css",
    "assets/app-icon-1024.png",
    "assets/custom.css",
    "assets/desktop-dark.png",
    "assets/desktop-light.png",
    "assets/gnome-shell-grouped-standard-rendering-dark.png",
    "assets/gnome-shell-grouped-standard-rendering-light.png",
    "assets/panel-dark.png",
    "assets/panel-light.png",
    "assets/swiftbar-grouped-standard-rendering-dark.png",
    "assets/swiftbar-grouped-standard-rendering-light.png",
]
html_css_files = ["app-banner.css", "custom.css"]


def newest_app_release() -> dict[str, str]:
    """Read the newest release of mpm.app from its update feed.

    Sparkle offers the item with the highest build number, whatever the order of
    the feed.
    """
    sparkle = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
    items = ET.parse(project_path / "docs" / "appcast.xml").iter("item")
    newest = max(items, key=lambda item: int(item.findtext(f"{sparkle}version", "")))
    enclosure = newest.find("enclosure")
    assert enclosure is not None
    return {
        "version": newest.findtext(f"{sparkle}shortVersionString", ""),
        "month": f"{parsedate_to_datetime(newest.findtext('pubDate', '')):%B %Y}",
        "url": enclosure.attrib["url"],
    }


def file_version(path: str, key: str) -> str:
    """Return the string that `key` holds in a JSON file of the repository."""
    return json.loads((project_path / path).read_text(encoding="UTF-8"))[key]


# The landing page of the host, `docs/_templates/landing.html`. Each card shows the
# version that this repository ships or bundles, so a release or a bump updates the
# page with no edit. `[tool.repomatic] workflow.extend-paths` makes the docs
# workflow run on a change of the two JSON files.
templates_path = ["_templates"]
html_additional_pages = {"index": "landing.html"}
html_context = {
    "landing": {
        "app": newest_app_release(),
        "bar_plugin": re.findall(
            r"<xbar\.version>(.+)</xbar\.version>",
            (project_path / "bar-plugin" / "bar_plugin.py").read_text(encoding="UTF-8"),
        )[0],
        "cli": file_version("vendor/mpm.json", "version"),
        "gnome_shell": file_version(
            "gnome-shell/mpm@kdeldycke.github.io/metadata.json", "version-name"
        ),
    }
}

# Copy only the commands of a session block, without their prompt: `$ ` for a
# shell, `>>> ` and `... ` for Python. A block holding no prompt is copied whole.
copybutton_prompt_text = r"\$ |>>> |\.\.\. "
copybutton_prompt_is_regexp = True
# Also copy the line after a trailing backslash, which continues the command.
copybutton_line_continuation_character = "\\"


def check_redirects(app: Sphinx, exception: Exception | None) -> None:
    """Warn on each rule of `_redirects` that hides a page, or that leads to none.

    The Worker reads the rules before it looks for a file, so a rule that matches
    a page of this site hides it. A target under `/cli/` is a page of the mpm CLI
    documentation, which another repository publishes: this build cannot check it.
    The build runs with warnings as errors, so a warning fails it.
    """
    if exception or app.builder.format != "html":
        return
    outdir = Path(app.outdir)
    pages = {
        f"/{page.parent.relative_to(outdir).as_posix()}/".replace("/./", "/")
        for page in outdir.rglob("index.html")
    }
    for line in (outdir / "_redirects").read_text(encoding="UTF-8").splitlines():
        if not line or line.startswith("#"):
            continue
        source, target, _ = line.split()
        pattern = re.sub(r":[a-z]+", "[^/]+", re.escape(source).replace(r"\*", ".*"))
        for page in sorted(pages):
            if re.fullmatch(pattern, page):
                logger.warning("The redirect of %s hides the page %s.", source, page)
        if target not in pages and not target.startswith(("/cli/", "/_")):
            logger.warning("The redirect of %s leads to no page: %s.", source, target)


def prune_build_artifacts(app: Sphinx, exception: Exception | None) -> None:
    """Delete what Sphinx leaves in the output tree that is not content.

    `.buildinfo` records the configuration hash an incremental build compares
    against, and `.buildinfo.bak` is the copy Sphinx keeps when that comparison
    fails. The HTML builder writes `.buildinfo` from a finish task
    unconditionally, and `wrangler deploy` uploads dot files, so the only
    way to keep them out of the published tree is to remove them once written.

    `_sources/` is created unconditionally too, before `html_copy_source` is
    consulted, so switching that off empties the directory without removing it.
    It is deleted here only while empty.

    The markers go in a GitHub Actions build alone. That build starts from an
    empty output directory, and its tree is the one that gets published. A
    local incremental build needs `.buildinfo`: without it, Sphinx compares file
    times only, so a changed html-only setting like `html_title` leaves every
    page as it was.
    """
    if exception:
        return
    outdir = Path(app.outdir)
    if is_github_ci():
        for marker in (".buildinfo", ".buildinfo.bak"):
            (outdir / marker).unlink(missing_ok=True)
    sources = outdir / "_sources"
    if sources.is_dir() and not any(sources.iterdir()):
        sources.rmdir()


def publish_update_feed(app: Sphinx, exception: Exception | None) -> None:
    """Copy the Sparkle update feed to `/app/appcast.xml`.

    Every shipped copy of mpm.app reads the feed at that address, so it never
    moves. `html_extra_path` copies a file to the root of the site only. The feed
    sits under `docs/` so that a push that changes it matches the `paths:` filter
    of the docs workflow, which then deploys it.
    """
    if exception or app.builder.format != "html":
        return
    shutil.copyfile(
        project_path / "docs" / "appcast.xml",
        Path(app.outdir) / "app" / "appcast.xml",
    )


def setup(app: Sphinx) -> None:
    """Sphinx extension entry point.

    Checks the redirects with :func:`check_redirects`, adds the update feed of
    mpm.app with :func:`publish_update_feed`, and removes what the build leaves in
    the output tree that is not content, with :func:`prune_build_artifacts`.
    """
    app.connect("build-finished", check_redirects)
    app.connect("build-finished", publish_update_feed)
    app.connect("build-finished", prune_build_artifacts)
