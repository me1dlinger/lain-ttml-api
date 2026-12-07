# lain-ttml-api

[![Docker Hub](https://img.shields.io/docker/v/meidlinger1024/lain-ttml-api?logo=docker&label=docker%20hub&color=2496ED)](https://hub.docker.com/repository/docker/meidlinger1024/lain-ttml-api/general)
[![License](https://img.shields.io/badge/license-GPL--3.0-green)](LICENSE)
[![Data](https://img.shields.io/badge/data-AMLL%20TTML%20DB%20(CC0)-brightgreen)](https://github.com/amll-dev/amll-ttml-db)

[English](README.en.md)

基于 [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) 的逐词歌词搜索与下载服务。
提供搜索页、TTML 可视化预览、下载接口和索引控制台，无外部前端依赖。

## 截图

| 搜索 | 歌词预览 |
|:---:|:---:|
| ![搜索页面](docs/screenshots/home.png) | ![歌词预览](docs/screenshots/preview.png) |

| 管理控制台 | 接口文档 |
|:---:|:---:|
| ![管理控制台](docs/screenshots/admin.png) | ![接口文档](docs/screenshots/docs.png) |


## 功能

- 按歌名、艺人、专辑或音源 ID 搜索 AMLL 索引。
- 浏览器内预览逐词时间轴，支持播放、原文切换、复制和下载。
- 管理密钥保护的 `/admin`：索引、缓存、更新任务、计划与请求日志。
- 索引随服务启动，支持手动刷新、定时更新和全量重建。

## 快速开始

### Docker

```sh
docker run -d --name lain-ttml-api \
  -p 8383:8383 \
  -e ADMIN_KEY=change-me \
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
      ADMIN_KEY: change-me
      RATE_LIMIT_PER_MINUTE: 120
    volumes:
      - ./lain-ttml-cache:/app/cache
    restart: unless-stopped
```

### 源码

```sh
dart pub get
dart run bin/lain_ttml_api.dart
```

打开 <http://localhost:8383>。

## 页面

| 路径 | 说明 |
| --- | --- |
| `/` | 搜索、预览、复制与下载 |
| `/admin` | 索引控制台，需要 `ADMIN_KEY`；默认 `lain-ttml-admin` |
| `/docs` | 接口文档，预览 / Markdown 切换 |
| `/docs?raw=1` | 原始 Markdown |
| `/health` | 服务与索引状态 |

静态版：<https://me1dlinger.github.io/lain-ttml-api/>。只有搜索、预览、复制与下载，
没有 `/api/*` 和 `/admin`；部署与外部应用接入见 [site/README.md](site/README.md)。

## API

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/api/search` | 搜索：`q`、`title`、`artist`、`album`、`source`、`sourceId`、`limit`、`offset` |
| GET | `/api/resolve` | 最佳匹配与候选 |
| GET | `/api/lyric/{source}/{id}` | TTML 与条目标识 |
| GET | `/api/ttml/{source}/{id}` | TTML 原文 |
| GET | `/health` | 状态与索引 |
| GET | `/api/stats` | 服务与缓存配置 |

所有接口返回 `{ code, msg, body }`。完整说明见 [docs/API.md](docs/API.md)。

```sh
curl 'http://127.0.0.1:8383/api/search?title=晴天&artist=周杰伦'
curl 'http://127.0.0.1:8383/api/ttml/ncm/186016' -o lyric.ttml
```

## 配置

| 环境变量 | 默认值 | 说明 |
| --- | --- | --- |
| `PORT` | `8383` | 监听端口 |
| `ADMIN_KEY` | `lain-ttml-admin` | 管理密钥 |
| `CACHE_DIR` | `cache` | TTML 与设置缓存目录 |
| `INDEX_URL` | 本仓库 Release 资产 | 索引刷新地址 |
| `INDEX_REFRESH_HOURS` | `6` | 索引后台刷新间隔 |
| `TTML_CACHE_TTL_HOURS` | `168` | TTML 缓存有效期 |
| `AMLL_RAW_BASE` | AMLL TTML DB raw 地址 | TTML 上游 |
| `AMLL_MIRROR_PREFIX` | 空 | 上游镜像前缀 |
| `AMLL_FALLBACK_BASES` | jsDelivr（默认 AMLL 源） | 备用上游 base，`none` 关闭 |
| `REQUEST_LOG_PATH` | `CACHE_DIR/requests.sqlite3` | 请求日志数据库 |
| `REQUEST_LOG_ENABLED` | `true` | 是否记录 API 请求 |
| `REQUEST_LOG_RETENTION_DAYS` | `30` | 日志保留天数，`0` 不清理 |
| `AMLL_DB_ZIP_URL` | codeload `main` | 全量重建下载地址 |
| `ADMIN_SETTINGS` | `CACHE_DIR/admin-settings.json` | 管理设置持久化 |
| `RATE_LIMIT_PER_MINUTE` | `120` | 每 IP 每分钟请求上限 |
| `API_USERNAME` / `API_PASSWORD` | 空 | 非空则启用 token 校验 |
| `PUBLIC_BASE_URL` | 空 | 对外地址，用于计算 token |
| `GITHUB_TOKEN` | 空 | 上游与索引请求令牌 |
| `HTTPS_PROXY` / `HTTP_PROXY` | 空 | 上游代理 |

## 索引与缓存

镜像内置 `data/amll-index.json.gz`，只含 TTML 元数据，启动即可搜索。运行中的服务不依赖
`sync-index` workflow：

- 服务按 `INDEX_REFRESH_HOURS`（默认 6 小时）自动从 `INDEX_URL` 刷新，不需要手动拉取。
- `/admin` 的定时任务可选择 `amll-db`：由服务进程自行下载 AMLL DB 并重建索引，不经过 GitHub Actions。
- `sync-index` workflow 只负责更新仓库内置快照和滚动 Release，让新镜像与默认 `INDEX_URL` 保持最新；不运行它服务也能正常工作。

TTML 正文首次请求时并发尝试主上游与备用镜像，取最先成功的响应；成功后写入 `CACHE_DIR/ttml`，后续请求命中缓存。单次获取最多等待 12 秒。

## 构建与发布

推送 `v*` 标签会构建 `linux/amd64` 与 `linux/arm64` 镜像：

```sh
git tag v1.1.0
git push origin v1.1.0
```

推送到 Docker Hub（`meidlinger1024/lain-ttml-api`），需要配置
`DOCKERHUB_USERNAME` 和 `DOCKERHUB_TOKEN`。镜像标签为完整版本号与 `latest`。

## 开发

```sh
dart pub get
dart analyze --fatal-infos
dart test
```

## 数据与许可

歌词数据来自 AMLL TTML DB（CC0-1.0）。本项目使用 GPL-3.0，见 [LICENSE](LICENSE)。
