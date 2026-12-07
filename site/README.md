# GitHub Pages static site

This directory is a standalone static version of the search page. It has no
backend: it downloads the index from the repository and fetches TTML files from
AMLL's public mirrors in the browser.

## Deploy

1. In the repository settings, open **Pages** and set **Source** to
   **GitHub Actions**.
2. Push changes under `site/` or run the **Deploy static site** workflow.
3. The page is published at `https://me1dlinger.github.io/lain-ttml-api/`.

Relative asset paths are used, so the project-site subpath works without extra
configuration.

## Data updates

The page fetches the current `data/amll-index.json.gz` from GitHub raw, with a
jsDelivr fallback. The existing `sync-index` workflow can keep that file and the
rolling release up to date; no Pages redeploy is needed when only the index
changes.

## Local preview

```sh
cd site
python3 -m http.server 8080
```

Open <http://127.0.0.1:8080/>. The index and TTML data are loaded remotely, so
network access is required.

## Using the static site from another app

There is no `/api/search` or `/api/ttml` on GitHub Pages. Pages only serves
static HTML, CSS and JavaScript. An app can consume the same public files
directly:

- Index: `https://raw.githubusercontent.com/me1dlinger/lain-ttml-api/main/data/amll-index.json.gz`
  (gzip; CORS `*`). Unzip it and run the search locally. For a cache-stable
  version, resolve the current commit via
  `https://api.github.com/repos/me1dlinger/lain-ttml-api/commits/main` and use
  `https://cdn.jsdelivr.net/gh/me1dlinger/lain-ttml-api@<commit>/data/amll-index.json.gz`.
  The plain `@main` jsDelivr URL is a fallback and may be stale.
- TTML: `https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main/<ttmlPath>`
  (CORS `*`), where `ttmlPath` is the field in the index entry.

If the app needs a real search HTTP API, use the Docker service on a server
instead. The static page cannot provide a query-dependent JSON API.

## Configuration

Edit the `INDEX_URLS` and `TTML_BASES` constants at the top of
`assets/page.js` if you fork the repository or want a different mirror.
