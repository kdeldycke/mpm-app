from __future__ import annotations

import re
import tomllib
from pathlib import Path

from extra_platforms import is_github_ci
from sphinx.util import logging

TYPE_CHECKING = False
if TYPE_CHECKING:
    from sphinx.application import Sphinx

ROOT_RELATIVE_URL = re.compile(r'(?:href|src)="(/(?!/)[^"]*)"')
"""A link or an image of a page body that starts at the root of the host."""

logger = logging.getLogger(__name__)

project_path = Path(__file__).parent.parent.resolve()

# Fetch general information about the project from pyproject.toml.
toml_path = project_path / "pyproject.toml"
toml_config = tomllib.loads(toml_path.read_text(encoding="UTF-8"))

# Redistribute pyproject.toml config to Sphinx.
project_id = toml_config["project"]["name"]
author = ", ".join(a["name"] for a in toml_config["project"]["authors"])

# Canonical origin of the published site, read from the one place that declares
# it. mpm.run serves this tree under `/app/`, beside the documentation of the
# mpm CLI at its root. The trailing slash is mandatory: Sphinx joins page paths
# onto this verbatim to build each `<link rel="canonical">`.
docs_site_url = toml_config["project"]["urls"]["Documentation"].rstrip("/") + "/"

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

exclude_patterns = ["_build", "_linkcheck", "html", "Thumbs.db", ".DS_Store"]

nitpicky = True

# Prefix document path to section labels, to use:
# `path/to/file:heading` instead of just `heading`.
autosectionlabel_prefix_document = True

# Where these pages are published, which is what makes Sphinx emit a
# `<link rel="canonical">` on each one. The Cloudflare Pages project serves the
# same pages from its own `pages.dev` host, and the canonical tag tells a
# crawler that mpm.run is the real one.
html_baseurl = docs_site_url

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
ogp_site_url = docs_site_url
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

# Copied verbatim to the root of the build, which is the directory
# `wrangler pages deploy` uploads: Cloudflare Pages answers an unmatched route
# with `/404.html`, and falls back to the home page with a `200` without one.
# `appcast.xml` is the Sparkle update feed that mpm.app reads from
# https://mpm.run/app/appcast.xml. Do not move or rename it: every shipped copy
# of the app keeps that URL. It sits under `docs/` so that a push that changes it
# matches the `paths:` filter of the docs workflow, which then deploys it.
html_extra_path = ["404.html", "appcast.xml"]

# Copied to `_static/` under their own names, so each keeps a stable URL. The
# landing page of https://mpm.run/, built by meta-package-manager, shows them from
# `/app/_static/`: dropping or renaming an entry breaks a picture there, or the
# preview image that `ogp_image` names.
html_static_path = [
    "assets/app-icon-1024.png",
    "assets/desktop-dark.png",
    "assets/desktop-light.png",
    "assets/gnome-shell-grouped-standard-rendering-dark.png",
    "assets/gnome-shell-grouped-standard-rendering-light.png",
    "assets/swiftbar-grouped-standard-rendering-dark.png",
    "assets/swiftbar-grouped-standard-rendering-light.png",
]

# Copy only the commands of a session block, without their prompt: `$ ` for a
# shell, `>>> ` and `... ` for Python. A block holding no prompt is copied whole.
copybutton_prompt_text = r"\$ |>>> |\.\.\. "
copybutton_prompt_is_regexp = True
# Also copy the line after a trailing backslash, which continues the command.
copybutton_line_continuation_character = "\\"


def reject_root_relative_urls(
    app: Sphinx,
    pagename: str,
    templatename: str,
    context: dict[str, object],
    doctree: object,
) -> None:
    """Warn on each URL of a page body that starts at the root of the host.

    mpm.run serves this site under `/app/`, so `/_images/…` lands on the site of
    the mpm CLI instead of on an image of this one. Write such a link relative to
    the page, like `../_images/…`. The build runs with warnings as errors, so the
    warning fails it.
    """
    body = context.get("body")
    if not isinstance(body, str):
        return
    for url in sorted(set(ROOT_RELATIVE_URL.findall(body))):
        logger.warning(
            "%s starts at the root of mpm.run, which serves this site under /app/.",
            url,
            location=pagename,
        )


def prune_build_artifacts(app: Sphinx, exception: Exception | None) -> None:
    """Delete what Sphinx leaves in the output tree that is not content.

    `.buildinfo` records the configuration hash an incremental build compares
    against, and `.buildinfo.bak` is the copy Sphinx keeps when that comparison
    fails. The HTML builder writes `.buildinfo` from a finish task
    unconditionally, and `wrangler pages deploy` uploads dot files, so the only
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


def setup(app: Sphinx) -> None:
    """Sphinx extension entry point.

    Warns on each URL that starts at the root of the host, with
    :func:`reject_root_relative_urls`, and removes what the build leaves in the
    output tree that is not content, with :func:`prune_build_artifacts`.
    """
    app.connect("html-page-context", reject_root_relative_urls)
    app.connect("build-finished", prune_build_artifacts)
