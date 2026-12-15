// Serves https://mpm.run/app/ from the mpm-app Cloudflare Pages project, which
// publishes the documentation site of this repository at its root.
//
// mpm.run is the Pages project of meta-package-manager. This Worker takes the
// requests under /app/ on that host, through the routes `mpm.run/app/*` and
// `mpm.run/app`, and fetches the same path without the prefix from the
// `mpm-app.pages.dev` host. Deployed by hand, with a token that can edit
// Workers scripts and routes:
//
//   wrangler deploy cloudflare/app-router.js --name mpm-app-router
//     --compatibility-date 2026-11-20 --route 'mpm.run/app/*' --route mpm.run/app
//
// XXX Delete this Worker at the repomatic 9.0.0 upgrade, when this repository
// serves the root of mpm.run: see that todo in docs/contributing.md.

const PREFIX = "/app";
const ORIGIN = "https://mpm-app.pages.dev";

export default {
  async fetch(request) {
    const url = new URL(request.url);
    // The site lives at /app/: a bare /app gets the trailing slash.
    if (url.pathname === PREFIX) {
      return Response.redirect(`${url.origin}${PREFIX}/${url.search}`, 301);
    }
    const upstream = new URL(url.pathname.slice(PREFIX.length) + url.search, ORIGIN);
    const response = await fetch(new Request(upstream, request), { redirect: "manual" });
    const location = response.headers.get("Location");
    if (!location) {
      return response;
    }
    // Pages redirects some paths to its own root, like /install to
    // /install/: put the prefix back.
    const target = new URL(location, upstream);
    if (target.origin !== ORIGIN) {
      return response;
    }
    const rewritten = new Response(response.body, response);
    rewritten.headers.set("Location", `${PREFIX}${target.pathname}${target.search}${target.hash}`);
    return rewritten;
  },
};
