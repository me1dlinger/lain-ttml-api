# lain-ttml-api

[![Docker Hub](https://img.shields.io/docker/v/meidlinger1024/lain-ttml-api?logo=docker&label=docker%20hub&color=2496ED)](https://hub.docker.com/repository/docker/meidlinger1024/lain-ttml-api/general)
[![License](https://img.shields.io/badge/license-GPL--3.0-green)](LICENSE)
[![Data](https://img.shields.io/badge/data-AMLL%20TTML%20DB%20(CC0)-brightgreen)](https://github.com/amll-dev/amll-ttml-db)

[English](README.en.md)

基于 [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) 的逐词歌词搜索与下载服务，提供搜索页、TTML 预览、下载接口和索引控制台。

## 功能

- 按歌名、艺人、专辑或音源 ID 搜索 AMLL 索引。
- 浏览器内预览逐词时间轴，支持播放、查看原文、复制和下载。
- 搜索、TTML 与管理接口共用一个 API 密钥，页面登录后由 Cookie 保持。
- `/admin` 控制台：索引状态、缓存、更新任务、计划任务和请求日志。
- 索引随服务启动，支持手动刷新、定时更新和全量重建。

## 截图

| 搜索 | 歌词预览 |
|:---:|:---:|
| ![搜索页面](docs/screenshots/home.png) | ![歌词预览](docs/screenshots/preview.png) |

| 管理控制台 | 接口文档 |
|:---:|:---:|
| ![管理控制台](docs/screenshots/admin.png) | ![接口文档](docs/screenshots/docs.png) |

## 快速开始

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

### 源码

```sh
dart pub get
dart run bin/lain_ttml_api.dart
```

打开 <http://localhost:8383>，用 `API_KEY` 登录。

## 页面

| 路径 | 说明 |
| --- | --- |
| `/` | 搜索、预览、复制与下载 |
| `/admin` | 索引控制台 |
| `/docs` | 接口文档 |
| `/docs?raw=1` | 原始 Markdown |
| `/health` | 服务与索引状态 |

除 `/health` 与静态资源外，所有页面都先校验登录 Cookie。未登录时服务端直接返回登录页，登录成功后写入 HttpOnly Cookie，刷新页面自动进入，不再重复输入密钥。

静态站点：<https://me1dlinger.github.io/lain-ttml-api/>。默认使用本地索引；在页头填写 API 地址与密钥后，搜索与歌词改由服务接口提供。部署方式见 [site/README.md](site/README.md)。

## API

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/api/search` | 搜索：`q`、`title`、`artist`、`album`、`source`、`sourceId`、`limit`、`offset` |
| GET | `/api/resolve` | 最佳匹配与候选 |
| GET | `/api/lyric/{source}/{id}` | TTML 与条目标识 |
| GET | `/api/ttml/{source}/{id}` | TTML 原文 |
| GET | `/api/stats` | 服务与缓存配置 |
| GET | `/health` | 状态与索引 |

`/api/*` 需要密钥，可通过 `X-API-Key`、`Authorization: Bearer` 或 `?api_key=` 携带；登录 Cookie 同样有效。缺少或错误时返回 `403 {"code":403,"msg":"invalid api key","body":null}`。接口统一返回 `{ code, msg, body }`，完整说明见 [docs/API.md](docs/API.md)。

```sh
curl -H 'X-API-Key: admin@ttml' 'http://127.0.0.1:8383/api/search?title=晴天&artist=周杰伦'
curl -H 'X-API-Key: admin@ttml' 'http://127.0.0.1:8383/api/ttml/ncm/186016' -o lyric.ttml
```

## 鉴权

密钥读取顺序：环境变量 `API_KEY` > `config.conf` 的 `[api] api_key` > 默认值 `admin@ttml`。

- API 调用：任意一种凭证头或查询参数。
- 浏览器页面：`POST /api/auth/login` 校验密钥，签发 `lain_ttml_session`，有效期 12 小时；勾选保持登录时另发 `lain_ttml_remember`，有效期 30 天，并自动续期会话。
- 退出登录：`POST /api/auth/logout`，清除两个 Cookie。

## 配置

其余配置同样遵循环境变量 > 配置文件 > 默认值，配置文件由 `CONFIG_FILE` 指定，默认 `./config.conf`。

| 环境变量 | 默认值 | 说明 |
| --- | --- | --- |
| `PORT` | `8383` | 监听端口 |
| `API_KEY` | `admin@ttml` | 接口与页面共用的密钥 |
| `CONFIG_FILE` | `config.conf` | INI 配置文件路径 |
| `DATA_DIR` | `./data`（镜像内 `/app/data`） | 索引、TTML 缓存、日志与设置的根目录 |
| `INDEX_URL` | 本仓库 Release 资产 | 索引刷新地址 |
| `INDEX_REFRESH_HOURS` | `6` | 索引后台刷新间隔 |
| `TTML_CACHE_TTL_HOURS` | `168` | TTML 缓存有效期 |
| `AMLL_RAW_BASE` | AMLL TTML DB raw 地址 | TTML 上游 |
| `AMLL_MIRROR_PREFIX` | 空 | 上游镜像前缀 |
| `AMLL_FALLBACK_BASES` | jsDelivr | 备用上游地址，`none` 关闭 |
| `REQUEST_LOG_PATH` | `DATA_DIR/requests.sqlite3` | 请求日志数据库 |
| `REQUEST_LOG_ENABLED` | `true` | 是否记录接口请求 |
| `REQUEST_LOG_RETENTION_DAYS` | `30` | 日志保留天数，`0` 不清理 |
| `AMLL_DB_ZIP_URL` | codeload `main` | 全量重建下载地址；可指向可达镜像 |
| `ADMIN_SETTINGS` | `DATA_DIR/admin-settings.json` | 管理设置持久化 |
| `RATE_LIMIT_PER_MINUTE` | `120` | 每 IP 每分钟请求上限 |
| `GITHUB_TOKEN` | 空 | 上游与索引请求令牌 |
| `HTTPS_PROXY` / `HTTP_PROXY` | 空 | 上游代理 |

## 索引与缓存

镜像内置 `amll-index.json.gz`（`/app/bundle`），只含 TTML 元数据，启动即可搜索。

- 服务按 `INDEX_REFRESH_HOURS` 从 `INDEX_URL` 自动刷新。
- 快路径是**预构建索引（Release 资产）**：只下载索引快照，不用下载全量压缩包。
- `amll-db` 是**全量重建**：下载约 300MB 的 AMLL DB 压缩包，再在本机解析约 3 万个 TTML 文件，耗时取决于机器与网络。
- 下载连续 30 秒没有新数据即失败；最多尝试 3 次，已下载的部分文件会自动用 `Range` 续传。`AMLL_DB_ZIP_URL` 可指向可达镜像。
- 重建任务可在 `/admin` 点“停止”，或调用 `POST /api/admin/index/cancel`；下载阶段会立即停止；解压需等当前步骤结束，解析每 500 个文件检查一次取消。
- `sync-index` workflow 只更新仓库内置快照与滚动 Release，不运行它服务也能正常工作。

TTML 正文首次请求时并发尝试主上游与备用镜像，取最先成功的响应；成功后写入 `DATA_DIR/ttml`。单次获取最多等待 12 秒。

## 构建与发布

推送 `v*` 标签构建 `linux/amd64` 与 `linux/arm64` 镜像并推送到 `meidlinger1024/lain-ttml-api`，需要仓库 Secrets 中的 `DOCKERHUB_USERNAME` 与 `DOCKERHUB_TOKEN`。镜像标签为完整版本号与 `latest`。

```sh
git tag v1.2.5
git push origin v1.2.5
```

## 开发

```sh
dart pub get
dart analyze --fatal-infos
dart test
```

## 数据与许可

歌词数据来自 AMLL TTML DB，遵循 CC0-1.0。本项目使用 GPL-3.0，见 [LICENSE](LICENSE)。
