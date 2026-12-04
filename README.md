# lain-ttml-api

[![Container](https://img.shields.io/badge/ghcr.io-meidlinger%2Flain--ttml--api-blue)](https://github.com/me1dlinger/lain-ttml-api/pkgs/container/lain-ttml-api)
[![License](https://img.shields.io/badge/license-GPL--3.0-green)](LICENSE)
[![Data](https://img.shields.io/badge/data-AMLL%20TTML%20DB%20(CC0)-brightgreen)](https://github.com/amll-dev/amll-ttml-db)

基于 [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) 的**逐词歌词搜索与下载服务**，
为 [Lain（临音）](https://github.com/me1dlinger/lain) 以及任何音乐客户端提供：

- 按歌名 / 艺人 / 音源 ID 搜索 AMLL 歌词库；
- 用已有刮削结果里的网易云 / QQ / Apple Music / Spotify ID 精确命中；
- 按需拉取原始 TTML 并缓存，客户端只认一个地址。

AMLL TTML DB 是按音源 ID 组织的大仓库（约 12.7k 个 TTML，512MB），直接让客户端访问
GitHub 既慢又容易被限流。本服务把它拆成两步：**一个很小的元数据索引**（约 0.7MB gzip）
负责搜索，**TTML 正文按需拉取**并落盘缓存。部署轻，几乎不占空间。

## 特性

- **轻索引**：索引只含每首 TTML 的元数据（歌名、艺人、专辑、各音源 ID、路径），
  随仓库提交/Release 分发，启动即可搜索，不依赖 GitHub API。
- **按需拉取**：TTML 正文第一次被请求时从 AMLL TTML DB 取回，之后走本地缓存；
  并发请求合并为一次上游请求，避免把上游打成筛子。
- **精确 + 模糊**：`sourceId` 精确命中优先，其次歌名精确/前缀/包含、艺人匹配；
  一个音源的 ID 可以命中另一个音源下收录的同一首歌。
- **统一响应**：沿用 `ncm-comment-api` 的 `{ code, msg, body }` 信封。
- **可选鉴权与限流**：与评论服务同一套 token 方案，另有按 IP 的固定窗口限流。
- **自带页面**：`/` 提供搜索、TTML 可视化预览（逐词时间轴 / 原文切换）、
  一键复制与下载；`/docs` 可在渲染视图与 Markdown 原文之间切换；`/admin` 是带
  管理密钥的索引控制台。页面使用系统字体与 Apple 风格设计语言，无外部前端依赖。
- **索引自动刷新**：`sync-index` workflow 每周从 AMLL TTML DB 重建索引并发布。

## 架构

```
客户端 ──GET──> lain-ttml-api
                  ├── 检索: 内置/Release 索引 (data/amll-index.json.gz)
                  └── 取词: cache/ttml/<source>/<id>.ttml
                              └── 未命中时 ──GET──> AMLL TTML DB (raw / mirror)
```

完整的接口说明见 **[docs/API.md](docs/API.md)**。

## 快速开始

### Docker（GHCR）

```sh
docker run -d --name lain-ttml-api \
  -p 8383:8383 \
  -e ADMIN_KEY=lain-ttml-admin \
  -v "$PWD/lain-ttml-cache:/app/cache" \
  --restart unless-stopped \
  ghcr.io/meidlinger/lain-ttml-api:latest
```

镜像内置索引快照；`/app/cache` 存放按需下载的 TTML，建议挂出来。

### Docker Compose

```yaml
services:
  lain-ttml-api:
    image: ghcr.io/meidlinger/lain-ttml-api:latest
    container_name: lain-ttml-api
    ports:
      - "8383:8383"
    environment:
      PORT: 8383
      ADMIN_KEY: lain-ttml-admin
      RATE_LIMIT_PER_MINUTE: 120
      API_USERNAME: ""
      API_PASSWORD: ""
      # 需要走代理访问 GitHub 时：
      # HTTPS_PROXY: http://192.168.1.2:7890
    volumes:
      - ./lain-ttml-cache:/app/cache
    restart: unless-stopped
```

### 从源码运行

```sh
dart pub get
dart run bin/lain_ttml_api.dart
```

打开 <http://127.0.0.1:8383/> 即可搜索。

### 搜索与预览

打开 <http://127.0.0.1:8383/>：

- 按歌名 / 艺人 / 专辑 / 任意关键词搜索，也可以粘贴音源 ID 精确命中；
- 结果卡片显示音源、匹配原因、所有可用音源 ID，支持分页加载；
- 「预览歌词」会拉取 TTML 并渲染真实的逐词时间轴：可播放、拖动进度、点击任意
  行跳转，支持原文 / 可视化切换、复制全文、下载 `.ttml`；
- Token 输入（启用鉴权时）保存在浏览器 localStorage。

### 索引管理页面

打开 <http://127.0.0.1:8383/admin>。页面默认需要一个**管理密钥**：

- `ADMIN_KEY` 环境变量配置，未配置时使用默认值 **`lain-ttml-admin`**；
- 验证成功后写入 12 小时有效的 HttpOnly + SameSite=Strict 会话 Cookie；
- 脚本可以改用请求头 `X-Admin-Key: <ADMIN_KEY>` 调用 `/api/admin/*`。

控制台提供：

- **概览**：索引条目、音源覆盖、运行时长、TTML 缓存文件与占用；
- **索引快照**：构建时间、AMLL DB commit、快照大小、载入位置与时间、刷新周期；
- **服务与时间**：启动时间、服务时间、版本、端口、鉴权、限流、上游与镜像、TTML TTL；
- **音源分布**与缓存明细；
- **立即更新**：下载本仓库 `index-latest` Release 资产（几秒）；
- **全量重建（AMLL DB）**：下载 AMLL TTML DB（约 300MB）在本机解析元数据重建
  （需要 `unzip`，Docker 镜像已自带）；
- **定时更新**：勾选后按「间隔 N 小时」在后台自动执行，选择数据源（快 / 慢），
  显示下次运行时间，设置持久化在 `CACHE_DIR/admin-settings.json`。

任务状态也可以从 `/api/admin/index/status` 或 `/health` 的 `job` 字段读取。

### 自建索引（可选）

仓库已内置一份索引快照；需要更新或离线重建时：

```sh
# 先取得 AMLL TTML DB 的一份副本（任意方式）
git clone --depth 1 https://github.com/amll-dev/amll-ttml-db.git

dart run tool/build_index.dart \
  --repo ./amll-ttml-db \
  --commit "$(git -C amll-ttml-db rev-parse HEAD)" \
  --out data/amll-index.json.gz
```

工具只读每个 TTML 头部的 `<amll:meta>`，不解析正文；12.7k 个文件约 5 秒。

## 接口一览

| 接口 | 说明 |
| --- | --- |
| `GET /` | 搜索页面（浏览器用），支持预览 / 复制 / 下载 |
| `GET /docs` | 接口文档页面（渲染 / Markdown 切换） |
| `GET /docs?raw=1` | 接口文档原始 Markdown |
| `GET /health` | 健康检查 + 索引状态 |
| `GET /api/stats` | 服务信息、索引与缓存配置 |
| `GET /api/search` | 搜索：`q` / `title` / `artist` / `album` / `source` / `sourceId` / `limit` / `offset` |
| `GET /api/resolve` | 解析：同样参数，返回最佳匹配 + 候选，附 TTML 地址 |
| `GET /api/lyric/{source}/{id}` | 取 TTML（JSON 信封，带条目标识与缓存标记） |
| `GET /api/ttml/{source}/{id}` | 取 TTML 原文（`application/ttml+xml`） |
| `GET /admin` | 索引管理页面（需管理密钥）：立即更新 / 全量重建 / 定时任务 |
| `POST /api/admin/login` | 用管理密钥换取会话 Cookie |
| `POST /api/admin/logout` | 清除管理会话 |
| `GET /api/admin/session` | 当前管理会话状态 |
| `GET/PUT /api/admin/settings` | 读取 / 修改自动更新计划（需管理会话或 `X-Admin-Key`） |
| `POST /api/admin/index/refresh` | 立即刷新索引（`source=release` 或 `amll-db`） |
| `GET /api/admin/index/status` | 索引、服务、缓存、任务与计划的完整状态 |

`source` 取 `ncm`（网易云）、`qq`、`am`（Apple Music）、`spotify`。

响应示例：

```json
{
  "code": 200,
  "msg": "success",
  "body": {
    "total": 1,
    "limit": 20,
    "offset": 0,
    "items": [
      {
        "ttmlId": "1987638572",
        "source": "ncm",
        "sourceLabel": "NetEase Cloud Music",
        "title": "かくれんぼ",
        "artists": ["RUQOA"],
        "album": "かくれんぼ",
        "ttmlPath": "ncm-lyrics/1987638572.ttml",
        "ids": { "ncm": "1987638572" },
        "score": 120.0,
        "match": "title-exact"
      }
    ]
  }
}
```

## 使用示例

```sh
# 按歌名 + 艺人搜索
curl 'http://127.0.0.1:8383/api/search?title=晴天&artist=周杰伦'

# 用刮削得到的网易云 ID 精确命中
curl 'http://127.0.0.1:8383/api/resolve?source=ncm&sourceId=1987638572'

# 一个音源的 ID 命中另一个音源下收录的同一首
curl 'http://127.0.0.1:8383/api/search?source=qq&sourceId=1987638572'

# 取 TTML 原文
curl 'http://127.0.0.1:8383/api/ttml/ncm/1987638572' -o lyric.ttml
```

## 配置

| 环境变量 | 说明 | 默认值 |
| --- | --- | --- |
| `PORT` | 监听端口 | `8383` |
| `BUNDLED_INDEX` | 内置索引路径 | `data/amll-index.json.gz` |
| `INDEX_URL` | 索引刷新地址（gzip JSON，或普通 JSON） | 本仓库 `index-latest` Release 资产 |
| `INDEX_REFRESH_HOURS` | 索引后台刷新间隔（小时） | `6` |
| `CACHE_DIR` | TTML 缓存目录 | `cache` |
| `TTML_CACHE_TTL_HOURS` | TTML 缓存有效期（小时） | `168` |
| `AMLL_RAW_BASE` | AMLL TTML DB raw 地址 | `https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main` |
| `AMLL_MIRROR_PREFIX` | 镜像前缀，拼在完整上游 URL 前（如 `https://ghproxy.net/`） | 空 |
| `AMLL_DB_ZIP_URL` | 全量重建时下载 AMLL TTML DB 的 zip 地址 | codeload `main` |
| `ADMIN_KEY` | `/admin` 与 `/api/admin/*` 的管理密钥 | `lain-ttml-admin` |
| `ADMIN_SETTINGS` | 管理页面设置的持久化路径 | `CACHE_DIR/admin-settings.json` |
| `GITHUB_TOKEN` | 访问 raw / 索引时可选携带 | 空 |
| `HTTPS_PROXY` / `HTTP_PROXY` | 访问上游时使用的代理 | 空 |
| `RATE_LIMIT_PER_MINUTE` | 每 IP 每分钟 API 请求上限 | `120` |
| `API_USERNAME` / `API_PASSWORD` | 非空则启用 token 校验 | 空 |
| `PUBLIC_BASE_URL` | 服务对外地址；设置后 token 以它为准 | 空 |

### Token 校验

当 `username` 或 `password` 非空时，所有 `/api/*` 与 `/api/ttml/*` 请求都需要 `token`：

```text
token = sha256(username + password + 调用时使用的 base url)
```

`token` 可作为查询参数（`?token=`），也可作为 `Authorization: Bearer <token>`。
若配置了 `PUBLIC_BASE_URL`，客户端应用它计算；否则用实际请求的 origin
（LAN 与公网地址会自动各算一份）。

管理接口使用独立的 `ADMIN_KEY`，不与上面的 API token 共用；浏览器验证后会
使用 12 小时会话，命令行可直接发送 `X-Admin-Key`。

## 索引更新

`.github/workflows/sync-index.yml` 每周三 04:00 UTC（也可手动触发）：

1. 记录 AMLL TTML DB 当前 commit；
2. 下载整个数据库（约 300MB zip）；
3. 生成 `data/amll-index.json.gz` 并提交回仓库（镜像内置的快照）；
4. 同时发布到滚动 Release `index-latest`，服务默认从这里刷新索引。

## 构建与自动发布

### 本地构建镜像

镜像只包含编译好的二进制，构建分两步：

```sh
dart pub get
dart compile exe bin/lain_ttml_api.dart -o build/lain_ttml_api-amd64
docker build --platform linux/amd64 -t lain-ttml-api .
```

### 自动构建

推送 `v*` 标签即构建并推送多架构镜像：

```sh
git tag v1.0.0
git push origin v1.0.0
```

- 默认推送到 **GHCR**：`ghcr.io/me1dlinger/lain-ttml-api`（用仓库自带 `GITHUB_TOKEN`，无需配置）；
- 若仓库配置了 `DOCKERHUB_USERNAME` / `DOCKERHUB_TOKEN` 两个 secret，会额外推送到
  Docker Hub 的 `meidlinger1024/lain-ttml-api`；
- 流程：`test`（analyze + test）→ 两个架构各自原生 `dart compile exe` → 一次多平台
  `buildx` 推送；标签为 `1.0.0` / `1.0` / `latest`。

## 开发

```sh
dart pub get
dart analyze --fatal-infos
dart test
```

## 数据来源与致谢

- 歌词数据：[AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db)（CC0-1.0），
  逐词 TTML 歌词的社区仓库；本仓库只做元数据索引与按需分发，不修改歌词内容。
- 编辑器与生态：[AMLL TTML Tool](https://github.com/amll-dev/amll-ttml-tool)、
  [AMLL](https://github.com/amll-dev/applemusic-like-lyrics)。
- 搜索实现参考：[SearchInAMLLDB](https://github.com/SteamFinder/search-in-amlldb)
  （前端检索 AMLL DB 的先例）。
- 服务模板：[ncm-comment-api](https://github.com/me1dlinger/ncm-comment-api)
  （响应信封、token 方案、Docker/CI 结构均与之保持一致）。

## License

[GPL-3.0](LICENSE)
