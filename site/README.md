# GitHub Pages static site

This directory is a standalone static version of the search page. It has no
backend: search runs in the browser against an index downloaded from the
repository, and TTML files are fetched from AMLL's public mirrors.

## Deploy

The site is deployed by `.github/workflows/pages.yml`, which runs on pushes to
`main` that touch `site/**` or the workflow file itself, and can also be started
manually.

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

## Search and preview

The search field matches song title, artist, album and source IDs, and the
source filter limits results to one service. Results are grouped by title and
artist. Opening a result previews the TTML either as a visual timeline or as
raw text, and the same file can be copied or downloaded.

TTML files are read from the jsDelivr mirror of `amll-dev/amll-ttml-db`, with a
GitHub raw fallback.

## Local preview

```sh
cd site
python3 -m http.server 8080
```

Open <http://127.0.0.1:8080/>. The index and TTML data are loaded remotely, so
network access is required.

## Using the static files from another app

Pages only serves static HTML, CSS and JavaScript. An app can consume the same
public files directly:

- Index: `https://raw.githubusercontent.com/me1dlinger/lain-ttml-api/main/data/amll-index.json.gz`
  (gzip; CORS `*`). Unzip it and run the search locally. For a cache-stable
  version, resolve the current commit via
  `https://api.github.com/repos/me1dlinger/lain-ttml-api/commits/main` and use
  `https://cdn.jsdelivr.net/gh/me1dlinger/lain-ttml-api@<commit>/data/amll-index.json.gz`.
  The plain `@main` jsDelivr URL is a fallback and may be stale.
- TTML: `https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main/<ttmlPath>`
  (CORS `*`), where `ttmlPath` is the field in the index entry.

## Configuration

Edit the `INDEX_URLS` and `TTML_BASES` constants at the top of `assets/page.js`
if you fork the repository or want a different mirror.
