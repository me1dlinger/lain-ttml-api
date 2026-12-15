# GitHub Pages static site

This directory is a standalone static version of the search page. By default it
has no backend: it downloads the index from the repository and fetches TTML
files from AMLL's public mirrors in the browser. It can also talk to a deployed
Lain TTML API when an API base and key are configured in the header.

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

## API mode

Click **密钥** in the header to configure an API base (`https://your-host`) and
an API key. With both set, search goes through `GET /api/search` and lyrics
through `GET /api/ttml/{source}/{id}`, always sending `X-API-Key`. The key is
validated against `GET /api/stats` before it is saved; a wrong key or a `403`
shows an inline error in the panel or the result area. Clear the fields to
return to the local index.

The key is encrypted with AES-GCM and a non-extractable `CryptoKey` kept in
IndexedDB; only the ciphertext and IV are stored in `localStorage`. Browsers
without WebCrypto (or IndexedDB) fall back to `localStorage` plaintext. The API
base is not secret and is stored as plain text. Nothing is sent anywhere except
the configured API.

The API must allow the Pages origin via CORS. The service already answers
`OPTIONS` with `Access-Control-Allow-Origin: *`.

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
`assets/page.js` if you fork the repository or want a different mirror. The
API base and key are runtime settings and do not need a rebuild.
