# {octicon}`globe` Infrastructure

Everything needed to rebuild the hosting of `mpm.run` from nothing, and the reason for each deviation from a stock setup. This repository publishes the root of the host and the documentation of mpm.app. [meta-package-manager](https://github.com/kdeldycke/meta-package-manager) publishes the documentation of the mpm CLI under `/cli/`, and [its own page](https://mpm.run/cli/infrastructure/) covers that part. No account or zone identifier is recorded here: this repository is public, and every one of them is resolved at runtime from the credential instead. Find them with `wrangler whoami` or in any dashboard URL.

## What the host runs on

| Piece         | Where                                             | Notes                                                          |
| ------------- | ------------------------------------------------- | -------------------------------------------------------------- |
| Host          | `mpm.run`                                         | The custom domain of the `mpm-app` Worker                      |
| Hosting       | Cloudflare Worker `mpm-app`                       | Static assets alone: the Worker runs no code                   |
| Build         | GitHub Actions, `.github/workflows/docs.yaml`     | Sphinx `dirhtml`, then `repomatic cloudflare-workers --deploy` |
| Deploy target | `[tool.repomatic] site.deploy`                    | `cloudflare-workers`, selecting the job that publishes         |
| Landing page  | `docs/_templates/landing.html`, at `/`            | Written by hand; Sphinx fills in the version of each card      |
| `/app/`       | `docs/app/`                                       | The documentation of mpm.app                                   |
| `/cli/`       | Cloudflare Worker `meta-package-manager`          | The documentation of the mpm CLI, on two routes: see below     |
| URL shape     | `/app/install/`, no extension                     | `sphinx.builder` is `dirhtml`                                  |
| DNS           | Cloudflare                                        | Apex and the wildcard are **proxied**; nothing is DNS-only     |
| Redirects     | `docs/_redirects` for paths, zone rules for hosts | The file matches on path only, never on host                   |
| Certificates  | Cloudflare, for everything                        | Issued and renewed internally, no ACME, no token               |

The whole edge configuration is one custom domain, one DNS record, two redirect rules, the two routes of `/cli/`, and two zone settings. There are no KV namespaces and no D1 databases.

## Cloudflare never builds this site

The `deploy-docs-cloudflare` job of repomatic's shared `docs.yaml` renders the site on GitHub Actions and uploads the finished tree. Cloudflare has no access to this repository.

One repository secret feeds that job. `CLOUDFLARE_API_TOKEN` needs exactly one role, **Individual Workers → Editor**, scoped to the `mpm-app` Worker. [The manual of repomatic](https://repomatic.net/cloudflare#the-token) says how to create and rotate it.

## `/cli/` is the site of the mpm CLI

meta-package-manager deploys its documentation to a Worker of its own, with the same `docs.yaml` job. Two routes of the zone point at that Worker:

| Route           | Answer                                                          |
| --------------- | --------------------------------------------------------------- |
| `mpm.run/cli`   | `307` to `/cli/`                                                |
| `mpm.run/cli/*` | The same path, in the tree of the `meta-package-manager` Worker |

A route runs before the Worker that a custom domain points at, so no request under `/cli/` reaches this site: `docs/_redirects` and `docs/404.html` never apply there.

The landing page shows the logo, the favicon, the link preview and the terminal capture of that site, from `/cli/_static/`. meta-package-manager names each file in its `docs/conf.py`, through `html_favicon` or `html_static_path`, which keeps their URLs stable.

The other way, the pages of that site load `/_static/app-banner.css` from this one: it draws the banner of mpm.app at the top of each page of both sites. The markup of the banner is the `announcement` option in the `docs/conf.py` of each repository. Change both together, and deploy this site first.

## What the edge serves, exactly

| Request              | Answer                            | Why                                                                                                                      |
| -------------------- | --------------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| `/`                  | `200`                             | The landing page                                                                                                         |
| `/app/install/`      | `200`                             | The page                                                                                                                 |
| `/app/install`       | `307` to `/app/install/`          | The Worker sends a directory to its trailing slash                                                                       |
| `/app/appcast.xml`   | `200`                             | The update feed that every copy of mpm.app reads                                                                         |
| `/managers/apk/`     | `301` to `/cli/managers/apk/`     | `docs/_redirects`, for the former address of a page of the CLI                                                           |
| `/managers/apk.html` | `301` to `/cli/managers/apk.html` | The same file, for the address before the switch to `dirhtml`. The CLI Worker then sends a `307` to `/cli/managers/apk/` |
| `/usage.html`        | `301` to `/cli/cli-parameters/`   | The same file, for a page renamed twice since 2021                                                                       |
| `/nope`              | `404`                             | `docs/404.html`                                                                                                          |

Three findings sit behind that table:

- **The documentation of the mpm CLI answered at the root of the host first.** `docs/_redirects` sends each of its former addresses to `/cli/` with a permanent `301`. GitHub Pages still sends each `kdeldycke.github.io/meta-package-manager/…` link to the same path of `mpm.run`, so the links to that former host go through the file too.
- **A rule runs before the Worker looks for a file.** A rule that matches the address of a page hides that page, so the build fails on one, as `check_redirects` in `docs/conf.py` says.
- **Without `404.html`, an unmatched path gets an empty `404`.** `docs/404.html` is deliberately self-contained, with no stylesheet and no script, because it is reached from arbitrary depth and a relative asset path would break on half of them.

## Why the apex is proxied

GitHub Pages hosted `mpm.run` until 2026-08-15. It validates its Let's Encrypt renewal over HTTP against the domain, so putting Cloudflare's proxy in front of the apex broke that renewal months later, silently. The apex therefore had to stay DNS-only, and an unproxied apex is one no edge rule can touch: no redirects, no caching, no analytics, on the one hostname that matters.

Cloudflare issues the certificate for the custom domain of a Worker itself, so that constraint is gone. The apex is proxied, and the redirects below exist because of it.

## Hosts are canonicalized at the edge

Every hostname but `mpm.run` answers `301`, never `200`. Two rules in the zone's `http_request_dynamic_redirect` phase do it, and neither could live in `_redirects`: that file matches on path, never on host.

```
description: 301 <manager>.mpm.run to that manager's documentation page
expression:  ends_with(http.host, ".mpm.run") and http.host ne "www.mpm.run"
target:      concat("https://mpm.run/cli/managers/", substring(http.host, 0, -8), "/")
             301, preserve_query_string

description: 301 www.mpm.run to the canonical host
expression:  (http.host eq "www.mpm.run")
target:      concat("https://mpm.run", http.request.uri.path)
             301, preserve_query_string
```

`substring(http.host, 0, -8)` trims the eight characters of `.mpm.run`, leaving the label. It was chosen over `regex_replace()` because it is core to the Rules language and works on the Free plan. The path in the first target is the only thing that rule says about page layout, and it is edited by hand.

Both targets take the path from the expression and leave the query string to `preserve_query_string`. `http.request.uri` already carries the query, so concatenating *it* while the flag is set appends the query twice.

Three consequences worth keeping:

- **A manager added to the pool of the CLI gets its vanity host for free.** Nothing here can drift from `meta_package_manager.pool`, because nothing here knows what a manager is.
- **An unknown label lands on a 404 page of the site**, not on an edge error. `wrong.mpm.run` redirects to `/cli/managers/wrong/` and fails there, which is the friendlier of the two failures.
- **`www` names itself.** It is excluded from the wildcard rule and handled by its own.

## DNS

Cloudflare writes the record of `mpm.run` itself, because the host is a custom domain of the Worker. One record is added by hand:

| Type | Name        | Content | Proxied |
| ---- | ----------- | ------- | ------- |
| AAAA | `*.mpm.run` | `100::` | yes     |

`www.mpm.run` has no record of its own: the wildcard covers it, and the rule above redirects it. `100::` is the IPv6 discard prefix, the documented placeholder for a hostname that exists only to be intercepted at the edge. A proxied hostname needs at least one record for Cloudflare to answer for it at all, and the wildcard's traffic never reaches an origin.

## Email Address Obfuscation is off

Cloudflare turns on Email Address Obfuscation for each new zone. The feature replaces each string shaped like an email address with an `[email protected]` link, and adds its `email-decode.min.js` script to the page, which puts the text back when JavaScript runs. The host publishes no email address, but some commands match the pattern, like `gext install mpm@kdeldycke.github.io` on the landing page, or `git clone git@github.com:kdeldycke/meta-package-manager.git` on `/cli/contributing/`. Without JavaScript, both commands showed `[email protected]`.

The switch is on the zone's Security **Settings** page, under the **Client side abuse** filter. The feature is off when the HTML of `/` holds no `/cdn-cgi/l/email-protection` link.

## Always Use HTTPS is on

The custom domain of a Worker answers plain HTTP with the page itself. The **Always Use HTTPS** switch, on the **Edge Certificates** page of **SSL/TLS**, sends each `http://` request of the zone to HTTPS with a `301` first.

## What crawlers get

`html_baseurl` makes every page emit a `<link rel="canonical">`, and the landing page declares its own. A crawler reads `robots.txt` at the root of a host only, so `docs/robots.txt` names the sitemap of the CLI documentation. The pages of mpm.app are in no sitemap: a crawler reaches them from the landing page.

The site answers on `mpm.run` alone: the deploy turns off the `*.workers.dev` host of the Worker, so no second copy competes with the canonical one.

## Rebuilding from nothing

1. Register the domain and point its nameservers at Cloudflare.
2. Create the Worker from a `wrangler login` session, with `repomatic cloudflare-workers --create`. It is named after the repository, unless `site.cloudflare-worker` says otherwise.
3. Create the API token and set `CLOUDFLARE_API_TOKEN` as a repository secret.
4. Push, or run the Docs workflow by hand, to produce the first deployment.
5. Attach the domain from the same session, with `repomatic cloudflare-workers --attach-domain mpm.run`, then add the proxied `*` `AAAA` at `100::`.
6. Add the two redirect rules.
7. Turn off Email Address Obfuscation, and turn on Always Use HTTPS.
8. Rebuild the site of the mpm CLI and its two routes, as [its own page](https://mpm.run/cli/infrastructure/) says.

A token for the record, the rules and the settings of steps 5 to 7 needs `Zone → Read`, `DNS → Edit`, `Dynamic URL Redirects → Edit` and `Zone Settings → Edit`, scoped to **this zone only**. The account carries other zones whose mail records cannot be reconstructed if damaged, so an all-zones token is the wrong instrument.

## Working with the API

Two things cost an afternoon each and are not written down anywhere obvious:

- **An account-owned token (the `cfat_` prefix) is rejected by `/user/tokens/verify`.** That endpoint is user-scoped, and answers `HTTP 401`, error `1000`, "Invalid API Token", for a token that works on every zone and account call. Never gate a script on a verify step; prove the credential against the resource it is meant to touch.
- **Cloudflare answers `403` to urllib's default user agent.** Anything probing the live site from Python has to set one, or every check fails in a way that looks like the site is down.

Single Redirects live in the `rulesets` API, which accepts account-owned tokens: `GET /zones/{zone}/rulesets` finds the `http_request_dynamic_redirect` phase, and `PATCH …/rules/{rule}` edits one in place. The legacy `pagerules` endpoint is a different thing.

## Known gaps

- **Nothing reconciles the edge configuration.** The rules, the record, the zone settings and the `/cli/` routes above are recorded here by hand; no script diffs them against the live zone, so this file can drift from reality without anything noticing.
- **The wildcard covers hostnames nobody registered.** `*.mpm.run` answers for every label, so a typo becomes a redirect into a 404 page of the site rather than a DNS failure. That is the friendlier failure, and it is deliberate, but it does mean the zone answers for names the project never chose.
- **The Read the Docs era cannot be redirected from here.** The documentation of the mpm CLI was published to `meta-package-manager.readthedocs.io` between 2016-12-25 and 2021-10-08, and that project was deleted: its host answers `404` to every path, including the root. The rules `docs/_redirects` carries for those paths are inert until somebody reclaims the project and points it here, which is also the reason to reclaim it: the subdomain is unclaimed, and a name that once served this documentation is a name worth not leaving to someone else.

## Keeping this current

The Cloudflare dashboard is not the source of truth for *why*: this file is. When the two disagree about *what*, reconcile deliberately rather than editing this file to match whatever is live.

Record what was checked and how, not just the conclusion, so a later reader can tell a verified fact from a plausible assumption.
