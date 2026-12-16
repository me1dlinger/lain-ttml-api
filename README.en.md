# lain-ttml-api

[![Docker Hub](https://img.shields.io/docker/v/meidlinger1024/lain-ttml-api?logo=docker&label=docker%20hub&color=2496ED)](https://hub.docker.com/repository/docker/meidlinger1024/lain-ttml-api/general)
[![License](https://img.shields.io/badge/license-GPL--3.0-green)](LICENSE)
[![Data](https://img.shields.io/badge/data-AMLL%20TTML%20DB%20(CC0)-brightgreen)](https://github.com/amll-dev/amll-ttml-db)

[简体中文](README.md)

Word-level lyric search and TTML delivery for [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db), with a search page, TTML preview, download API and an index console.

## Features

- Search the AMLL index by title, artist, album or source ID.
- Preview word-level timing in the browser: playback, raw view, copy and download.
- One API key protects search, TTML and admin endpoints; a page login keeps it in a cookie.
- `/admin` console for index state, cache, update jobs, schedules and request logs.
- Index available at startup, with manual refresh, scheduled updates and full rebuild.

## Screenshots

| Search | Lyric preview |
|:---:|:---:|
| ![Search page](docs/screenshots/home.png) | ![Lyric preview](docs/screenshots/preview.png) |

| Admin console | API docs |
|:---:|:---:|
| ![Admin console](docs/screenshots/admin.png) | ![API docs](docs/screenshots/docs.png) |

## Quick start

### Docker

```sh
docker run -d --name lain-ttml-api \
  -p 8383:8383 \
  -e API_KEY=change-me \
  -v "$PWD/lain-ttml-data:/app/data" \
  --restart unless-stopped \
  meidlinger1024/lain-ttml-api:latest
```

### Docker Compose

```yaml
services:
  lain-ttml-api:
    image: meidlinger1024/lain-ttml-api:latest
    container_name: lain-ttml-api
    ports:
      - "8383:8383"
    environment:
      PORT: 8383
      API_KEY: change-me
      DATA_DIR: /app/data
      RATE_LIMIT_PER_MINUTE: 120
    volumes:
      - ./lain-ttml-data:/app/data
    restart: unless-stopped
```

### From source

```sh
dart pub get
dart run bin/lain_ttml_api.dart
```

Open <http://localhost:8383> and log in with `API_KEY`.

## Pages

| Path | Contents |
| --- | --- |
| `/` | Search, preview, copy and download |
| `/admin` | Index console |
| `/docs` | API reference |
| `/docs?raw=1` | Raw Markdown |
| `/health` | Service and index state |

Every page except `/health` and static assets checks the login cookie first. Without one, the server returns the login page; a successful login sets an HttpOnly cookie, so refreshes enter directly without asking for the key again.

Static site: <https://me1dlinger.github.io/lain-ttml-api/>. It uses the bundled index by default; entering an API base and key in the header switches search and lyrics to the service API. See [site/README.md](site/README.md).

## API

| Method | Path | Contents |
| --- | --- | --- |
| GET | `/api/search` | Search: `q`, `title`, `artist`, `album`, `source`, `sourceId`, `limit`, `offset` |
| GET | `/api/resolve` | Best match and candidates |
| GET | `/api/lyric/{source}/{id}` | TTML with entry metadata |
| GET | `/api/ttml/{source}/{id}` | Raw TTML |
| GET | `/api/stats` | Service and cache configuration |
| GET | `/health` | Status and index |

`/api/*` requires the key via `X-API-Key`, `Authorization: Bearer` or `?api_key=`; the login cookie works too. A missing or wrong key returns `403 {"code":403,"msg":"invalid api key","body":null}`. Responses use `{ code, msg, body }`; see [docs/API.md](docs/API.md).

```sh
curl -H 'X-API-Key: admin@ttml' 'http://127.0.0.1:8383/api/search?title=晴天&artist=周杰伦'
curl -H 'X-API-Key: admin@ttml' 'http://127.0.0.1:8383/api/ttml/ncm/186016' -o lyric.ttml
```

## Authentication

The key is read from the `API_KEY` environment variable, then `[api] api_key` in `config.conf`, then the default `admin@ttml`.

- API clients: any credential header or query parameter.
- Browser pages: `POST /api/auth/login` checks the key and sets `lain_ttml_session` for 12 hours. With remember enabled it also sets `lain_ttml_remember` for 30 days and renews the session automatically.
- Logout: `POST /api/auth/logout` clears both cookies.

## Configuration

Environment variables override the config file, which overrides defaults. The config file is `./config.conf` unless `CONFIG_FILE` points elsewhere.

| Variable | Default | Description |
| --- | --- | --- |
| `PORT` | `8383` | Listen port |
| `API_KEY` | `admin@ttml` | Key shared by the API and the pages |
| `CONFIG_FILE` | `config.conf` | INI config path |
| `DATA_DIR` | `./data` (`/app/data` in the image) | Root of the index, TTML cache, logs and settings |
| `INDEX_URL` | Release asset of this repository | Index refresh source |
| `INDEX_REFRESH_HOURS` | `6` | Background index refresh interval |
| `TTML_CACHE_TTL_HOURS` | `168` | TTML cache lifetime |
| `AMLL_RAW_BASE` | AMLL TTML DB raw URL | TTML upstream |
| `AMLL_MIRROR_PREFIX` | empty | Upstream mirror prefix |
| `AMLL_FALLBACK_BASES` | jsDelivr | Fallback upstreams, `none` disables |
| `REQUEST_LOG_PATH` | `DATA_DIR/requests.sqlite3` | Request log database |
| `REQUEST_LOG_ENABLED` | `true` | Record API requests |
| `REQUEST_LOG_RETENTION_DAYS` | `30` | Log retention, `0` keeps everything |
| `AMLL_DB_ZIP_URL` | codeload `main` | Full rebuild download URL; point it at a reachable mirror |
| `ADMIN_SETTINGS` | `DATA_DIR/admin-settings.json` | Persisted console settings |
| `RATE_LIMIT_PER_MINUTE` | `120` | Requests per IP per minute |
| `GITHUB_TOKEN` | empty | Token for upstream and index requests |
| `HTTPS_PROXY` / `HTTP_PROXY` | empty | Upstream proxy |

## Index and cache

The image bundles `amll-index.json.gz` (`/app/bundle`) with TTML metadata only, so search works at startup.

- The service refreshes from `INDEX_URL` every `INDEX_REFRESH_HOURS`.
- The fast path is the **prebuilt index (Release asset)**: a snapshot download, no full archive.
- `amll-db` is a **full rebuild**: it downloads the ~300 MB AMLL DB archive and parses ~30k TTML files locally, so it is much slower than the prebuilt path.
- A download fails after 30 seconds without new bytes; it retries at most three times and resumes the partial file with `Range`. `AMLL_DB_ZIP_URL` can point at a reachable mirror.
- Stop a rebuild from `/admin`, or call `POST /api/admin/index/cancel`. The download stops immediately; extraction finishes the current step, and parsing checks for cancellation every 500 files.
- The `sync-index` workflow only updates the bundled snapshot and the rolling release; the service runs without it.

TTML bodies are fetched from the primary upstream and the fallback mirrors in parallel, first success wins, and are then cached in `DATA_DIR/ttml`. A single fetch waits at most 12 seconds.

## Build and release

Pushing a `v*` tag builds `linux/amd64` and `linux/arm64` images and pushes them to `meidlinger1024/lain-ttml-api`; the repository needs the `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN` secrets. Images are tagged with the full version and `latest`.

```sh
git tag v1.2.6
git push origin v1.2.6
```

## Development

```sh
dart pub get
dart analyze --fatal-infos
dart test
```

## Data and license

Lyrics come from AMLL TTML DB under CC0-1.0. This project is GPL-3.0; see [LICENSE](LICENSE).
