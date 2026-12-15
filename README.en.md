# lain-ttml-api

[![Docker Hub](https://img.shields.io/docker/v/meidlinger1024/lain-ttml-api?logo=docker&label=docker%20hub&color=2496ED)](https://hub.docker.com/repository/docker/meidlinger1024/lain-ttml-api/general)
[![License](https://img.shields.io/badge/license-GPL--3.0-green)](LICENSE)
[![Data](https://img.shields.io/badge/data-AMLL%20TTML%20DB%20(CC0)-brightgreen)](https://github.com/amll-dev/amll-ttml-db)

[简体中文](README.md)

> **Breaking change in v1.2.0**: the API, admin API and `/admin` share one API
> key, read from `API_KEY` or `[api] api_key`, default `admin@ttml`. The old
> `API_USERNAME` / `API_PASSWORD` token scheme and `ADMIN_KEY` were removed;
> browser login now uses `POST /api/auth/login` with the `lain_ttml_session`
> cookie.

Word-level lyric search and TTML delivery for
[AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db). Ships a search page,
TTML preview, download API and an index console. No frontend build step.

## Screenshots

| Search | Lyric preview |
|:---:|:---:|
| ![Search page](docs/screenshots/home.png) | ![Lyric preview](docs/screenshots/preview.png) |

| Admin console | API docs |
|:---:|:---:|
| ![Admin console](docs/screenshots/admin.png) | ![API docs](docs/screenshots/docs.png) |


## Features

- Search by title, artist, album or source ID.
- Word-level TTML preview in the browser: playback, raw view, copy and download.
- One API key protects the API, the admin API and `/admin`.
- `/admin` console for index, cache, jobs, schedules and request logs.
- Index available at startup, with manual refresh, scheduling and full rebuild.

## Quick start

### Docker

```sh
docker run -d --name lain-ttml-api \
  -p 8383:8383 \
  -e API_KEY=change-me \
  -v "$PWD/lain-ttml-cache:/app/cache" \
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
      RATE_LIMIT_PER_MINUTE: 120
    volumes:
      - ./lain-ttml-cache:/app/cache
    restart: unless-stopped
```

### From source

```sh
dart pub get
dart run bin/lain_ttml_api.dart
```

Open <http://localhost:8383>.

## Pages

| Path | Description |
| --- | --- |
| `/` | Search, preview, copy and download |
| `/admin` | Index console; sign in with the API key; anonymous visitors get the login page |
| `/docs` | API docs, preview / Markdown toggle |
| `/docs?raw=1` | Raw Markdown |
| `/health` | Service and index status, no key required |

Static version: <https://me1dlinger.github.io/lain-ttml-api/>. It uses the local
index by default; fill in an API base and key under **密钥** in the header to
send search and lyric requests through a deployed service instead. Deployment
and app access notes: [site/README.md](site/README.md).

## API

| Method | Path | Description |
| --- | --- | --- |
| GET | `/api/search` | Search: `q`, `title`, `artist`, `album`, `source`, `sourceId`, `limit`, `offset` |
| GET | `/api/resolve` | Best match and candidates |
| GET | `/api/lyric/{source}/{id}` | TTML with entry metadata |
| GET | `/api/ttml/{source}/{id}` | Raw TTML |
| GET | `/health` | Status and index |
| GET | `/api/stats` | Service and cache configuration |

Every `/api/*` endpoint requires the API key, sent as `X-API-Key`,
`Authorization: Bearer` or `?api_key=`. Missing or wrong keys return
`403 {"code":403,"msg":"invalid api key","body":null}`. `/health`, `/`, `/docs`
and assets stay public. Responses use the `{ code, msg, body }` envelope; full
reference: [docs/API.md](docs/API.md).

```sh
curl -H 'X-API-Key: admin@ttml' 'http://127.0.0.1:8383/api/search?title=晴天&artist=周杰伦'
curl -H 'X-API-Key: admin@ttml' 'http://127.0.0.1:8383/api/ttml/ncm/186016' -o lyric.ttml
```

## Configuration

Key precedence: `API_KEY` env > `[api] api_key` in `config.conf` > built-in
`admin@ttml`. Other settings follow env > config file > default. The config file
path comes from `CONFIG_FILE`, default `./config.conf`.

| Variable | Default | Description |
| --- | --- | --- |
| `PORT` | `8383` | Listen port |
| `API_KEY` | `admin@ttml` | Shared key for the API and `/admin` |
| `CONFIG_FILE` | `config.conf` | INI config file path |
| `CACHE_DIR` | `cache` | TTML and settings cache |
| `INDEX_URL` | Release asset | Index refresh URL |
| `INDEX_REFRESH_HOURS` | `6` | Background index refresh interval |
| `TTML_CACHE_TTL_HOURS` | `168` | TTML cache TTL |
| `AMLL_RAW_BASE` | AMLL TTML DB raw URL | TTML upstream |
| `AMLL_MIRROR_PREFIX` | empty | Upstream mirror prefix |
| `AMLL_FALLBACK_BASES` | jsDelivr (default AMLL source) | Fallback upstream bases; `none` disables |
| `REQUEST_LOG_PATH` | `CACHE_DIR/requests.sqlite3` | Request log database |
| `REQUEST_LOG_ENABLED` | `true` | Record API requests |
| `REQUEST_LOG_RETENTION_DAYS` | `30` | Log retention days; `0` keeps all |
| `AMLL_DB_ZIP_URL` | codeload `main` | Full rebuild download |
| `ADMIN_SETTINGS` | `CACHE_DIR/admin-settings.json` | Admin settings file |
| `RATE_LIMIT_PER_MINUTE` | `120` | Requests per IP per minute |
| `GITHUB_TOKEN` | empty | Token for upstream and index requests |
| `HTTPS_PROXY` / `HTTP_PROXY` | empty | Upstream proxy |

## Index and cache

The image contains `data/amll-index.json.gz` (metadata only), so search works at
startup. The running service does not depend on the `sync-index` workflow:

- It refreshes from `INDEX_URL` every `INDEX_REFRESH_HOURS` (default 6 hours); no manual pull is needed.
- The `/admin` schedule can use `amll-db`, which downloads AMLL DB and rebuilds the index inside the service, without GitHub Actions.
- The `sync-index` workflow only keeps the bundled snapshot and rolling release current; the service runs fine without it.

On first request, TTML files are fetched from the primary upstream and fallback
mirrors in parallel, using the first successful response. The result is cached
under `CACHE_DIR/ttml`; concurrent requests are coalesced. Each fetch has a hard
12-second limit.

## Build and publish

Pushing a `v*` tag builds `linux/amd64` and `linux/arm64` images:

```sh
git tag v1.2.0
git push origin v1.2.0
```

Images are pushed to Docker Hub (`meidlinger1024/lain-ttml-api`). Set
`DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN`. Tags include the full version and
`latest`.

## Development

```sh
dart pub get
dart analyze --fatal-infos
dart test
```

## Data and license

Lyrics come from AMLL TTML DB (CC0-1.0). This project is GPL-3.0; see
[LICENSE](LICENSE).
