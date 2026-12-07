# lain-ttml-api 接口文档

基于 [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) 的逐词歌词搜索与下载服务。
歌词数据来自 AMLL TTML DB（CC0-1.0）；索引由本仓库的 `tool/build_index.dart` 从
TTML 头部的 `<amll:meta>` 生成。

- 根路径 `/`：搜索页面，支持结果卡片、逐词时间轴预览、复制与下载。
- `/docs`：文档页面，可在预览视图与 Markdown 原文之间切换；`/docs?raw=1` 返回原始 Markdown。
- `/admin`：需要管理密钥的索引控制台。
- `/api/*`：搜索、解析与歌词获取接口，统一使用 `{ code, msg, body }` 信封。

---

## 目录

1. [通用约定](#1-通用约定)
2. [鉴权与限流](#2-鉴权与限流)
3. [接口清单](#3-接口清单)
4. [GET /api/search — 搜索](#4-get-apisearch--搜索)
5. [GET /api/resolve — 解析最佳匹配](#5-get-apiresolve--解析最佳匹配)
6. [GET /api/lyric/{source}/{id} — 按条目取 TTML](#6-get-apilyricsourceid--按条目取-ttml)
7. [GET /api/ttml/{source}/{id} — TTML 原文](#7-get-apittmlsourceid--ttml-原文)
8. [管理接口（索引 / 定时任务）](#8-管理接口索引--定时任务)
9. [GET /health、GET /api/stats — 状态](#9-get-healthget-apistats--状态)
10. [字段参考](#10-字段参考)
11. [错误与排错](#11-错误与排错)

---

## 1. 通用约定

### 响应信封

所有 `/api/*` 接口（包括错误）都返回同一结构：

```json
{ "code": 200, "msg": "success", "body": { } }
```

- `code`：与 HTTP 状态码一致；
- `msg`：`success` 或错误描述；
- `body`：失败时可能为空，成功时为接口描述的对象/数组。

### 音源名称

| `source` | 含义 | AMLL 目录 |
| --- | --- | --- |
| `ncm` | 网易云音乐 | `ncm-lyrics/` |
| `qq` | QQ 音乐 | `qq-lyrics/` |
| `am` | Apple Music | `am-lyrics/` |
| `spotify` | Spotify | `spotify-lyrics/` |

### 路径参数

`{id}` 是 AMLL TTML 文件名（不含 `.ttml`），只允许字母、数字、`_`、`-`、`.`，
最长 80 字符。

### CORS

所有接口允许跨域（`Access-Control-Allow-Origin: *`），页面与第三方前端可直接调用。

---

## 2. 鉴权与限流

### Token

部署时设置了 `API_USERNAME` 或 `API_PASSWORD` 才会启用。启用后所有接口需要 token：

```text
token = sha256(username + password + 调用时使用的 base url)
```

base url 是客户端实际请求的地址；若服务端配置了 `PUBLIC_BASE_URL`，则用该地址计算
（LAN 和公网地址两种都会接受）。

携带方式任选其一：

```sh
curl 'http://127.0.0.1:8383/api/search?title=晴天&token=<token>'
curl -H 'Authorization: Bearer <token>' 'http://127.0.0.1:8383/api/search?title=晴天'
```

缺少 token 返回 `403 missing token`，错误返回 `403 invalid token`。

### 管理密钥

`/admin` 与 `/api/admin/*` 使用独立的管理密钥，由 `ADMIN_KEY` 环境变量配置，
默认值为 `lain-ttml-admin`（生产部署请修改）。

```sh
# 浏览器登录：POST key 换 12 小时会话 Cookie
curl -c cookie.txt -X POST 'http://127.0.0.1:8383/api/admin/login' \
  -H 'Content-Type: application/json' -d '{"key":"lain-ttml-admin"}'

# 脚本调用管理接口：直接带 X-Admin-Key
curl -H 'X-Admin-Key: lain-ttml-admin' 'http://127.0.0.1:8383/api/admin/index/status'
```

会话 Cookie 名为 `lain_admin_session`，`HttpOnly` + `SameSite=Strict`，有效期
12 小时。未认证的管理接口返回 `401 admin authentication required`。管理密钥与
上面的 API token 相互独立。

### 限流

每个客户端 IP 默认每分钟 `RATE_LIMIT_PER_MINUTE`（120）次 `/api/*` 请求。
超限返回：

```json
{ "code": 429, "msg": "rate limited", "body": null }
```

并带 `Retry-After: <秒>` 响应头。页面 `/` 与 `/docs` 不计入限流。

---

## 3. 接口清单

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/` | 搜索页面（预览 / 复制 / 下载） |
| GET | `/docs` | 文档页面（预览 / Markdown 切换） |
| GET | `/docs?raw=1` | 原始 Markdown |
| GET | `/health` | 健康检查与索引状态（不需要 token） |
| GET | `/api/stats` | 服务、索引与缓存信息 |
| GET | `/api/search` | 搜索，返回候选列表 |
| GET | `/api/resolve` | 返回最佳匹配 + 候选 |
| GET | `/api/lyric/{source}/{id}` | 取 TTML（JSON 信封） |
| GET | `/api/ttml/{source}/{id}` | 取 TTML 原文 |
| GET | `/admin` | 索引管理页面（需管理密钥） |
| POST | `/api/admin/login` | 用管理密钥换会话 Cookie |
| POST | `/api/admin/logout` | 清除管理会话 |
| GET | `/api/admin/session` | 当前管理会话 |
| GET/PUT | `/api/admin/settings` | 自动更新计划（需管理会话或 `X-Admin-Key`） |
| POST | `/api/admin/index/refresh` | 立即刷新索引（需管理会话或 `X-Admin-Key`） |
| GET | `/api/admin/index/status` | 索引 / 服务 / 缓存 / 任务 / 计划状态 |
| GET | `/api/admin/logs` | API 请求日志（过滤 / 分页 / 汇总） |

---

## 4. GET /api/search — 搜索

### 参数

至少提供 `q`、`title`、`artist`、`sourceId` 之一。

| 参数 | 类型 | 说明 |
| --- | --- | --- |
| `q` / `query` | string | 任意关键词，匹配歌名/艺人/专辑 |
| `title` | string | 歌名。给了它就必须命中歌名，艺人只影响排序 |
| `artist` | string | 艺人，用于加权 |
| `album` | string | 专辑，用于加权 |
| `source` | string | 限定音源：`ncm`/`qq`/`am`/`spotify` |
| `sourceId` | string | 音源 ID 精确匹配（也接受 `source_id`） |
| `limit` | int | 每页条数，1–100，默认 20 |
| `offset` | int | 偏移，默认 0 |

### 排序规则（`match` 字段）

| `match` | 含义 | 分数 |
| --- | --- | --- |
| `source-id` | 该音源下的精确 ID | 1000 |
| `source-id-other` | 通过条目内的其他音源 ID 命中 | 900 |
| `title-exact` | 歌名完全相同 | 120 + 艺人/专辑加分 |
| `title-prefix` | 歌名以查询开头 | 100 + … |
| `title-contains` | 歌名包含查询 | 60–90 + … |
| `artist-exact` / `artist-contains` | 未给歌名时按艺人匹配 | 40 / 22 |
| `query` / `query-tokens` | 任意词命中 | 50 / 30 |

### 示例

```sh
curl 'http://127.0.0.1:8383/api/search?title=晴天&artist=周杰伦&limit=10'
```

```json
{
  "code": 200,
  "msg": "success",
  "body": {
    "total": 2,
    "limit": 10,
    "offset": 0,
    "items": [
      {
        "ttmlId": "167669",
        "source": "qq",
        "sourceLabel": "QQ Music",
        "title": "晴天",
        "artists": ["周杰伦"],
        "album": "叶惠美",
        "ttmlPath": "qq-lyrics/0000Dso20pNy35.ttml",
        "ids": { "qq": "0000Dso20pNy35", "ncm": "186016", "am": "..." },
        "score": 160.0,
        "match": "title-exact+artist-exact"
      }
    ]
  }
}
```

---

## 5. GET /api/resolve — 解析最佳匹配

参数与 `/api/search` 相同，`limit` 固定为 5。返回 `best` 与 `candidates`，每个结果都带
`ttmlUrl` / `lyricUrl`，方便客户端直接取词。

```json
{
  "code": 200,
  "msg": "success",
  "body": {
    "total": 1,
    "best": {
      "ttmlId": "1987638572",
      "source": "ncm",
      "title": "かくれんぼ",
      "artists": ["RUQOA"],
      "ttmlPath": "ncm-lyrics/1987638572.ttml",
      "score": 1000.0,
      "match": "source-id",
      "ttmlUrl": "/api/ttml/ncm/1987638572",
      "lyricUrl": "/api/lyric/ncm/1987638572"
    },
    "candidates": [ ]
  }
}
```

无匹配时 `best` 为 `null`，`total` 为 0。

---

## 6. GET /api/lyric/{source}/{id} — 按条目取 TTML

返回信封中的 TTML 文本与条目标识，适合移动端一次拿到全部信息。

| 参数 | 说明 |
| --- | --- |
| `refresh=1` | 跳过缓存重新拉取 |

```json
{
  "code": 200,
  "msg": "success",
  "body": {
    "source": "ncm",
    "ttmlId": "1987638572",
    "path": "ncm-lyrics/1987638572.ttml",
    "cached": false,
    "ttml": "<tt xmlns=...>...</tt>"
  }
}
```

---

## 7. GET /api/ttml/{source}/{id} — TTML 原文

直接返回 `application/ttml+xml; charset=utf-8`，便于播放器/编辑器直接使用。
首次请求会并发尝试 `AMLL_RAW_BASE` 与 `AMLL_FALLBACK_BASES`，取最先成功的响应；
12 秒内全部失败返回 `504`。成功后写入缓存，后续请求命中缓存。

响应头：

| Header | 说明 |
| --- | --- |
| `X-TTML-Cache` | `hit` 来自本地缓存，`miss` 本次从上游获取 |
| `Cache-Control` | `public, max-age=86400` |

```sh
curl 'http://127.0.0.1:8383/api/ttml/ncm/1987638572' -o lyric.ttml
```

---

## 8. 管理接口（索引 / 定时任务）

管理页面 `/admin` 只是这些接口的查看器；也可以直接调用。所有 `/api/admin/*`
接口都需要管理会话 Cookie 或请求头 `X-Admin-Key: <ADMIN_KEY>`。

### POST /api/admin/login

```json
{ "key": "lain-ttml-admin" }
```

成功返回会话信息并写入 `Set-Cookie`：

```json
{
  "code": 200,
  "msg": "success",
  "body": { "authenticated": true, "expiresAt": "2026-12-04T21:44:05.664Z" }
}
```

密钥错误返回 `401 invalid admin key`；1 分钟内超过 10 次尝试返回 `429`。

### POST /api/admin/logout

清除 Cookie：

```json
{ "code": 200, "msg": "success", "body": { "authenticated": false } }
```

### GET /api/admin/session

```json
{ "code": 200, "msg": "success", "body": { "authenticated": true, "expiresAt": "..." } }
```

无效或过期时 `authenticated` 为 `false`，仍返回 200。

### GET /api/admin/index/status

这是控制台的数据源，包含索引、服务、缓存、任务、计划与音源分布：

```json
{
  "code": 200,
  "msg": "success",
  "body": {
    "settings": { "autoRefresh": true, "intervalHours": 6, "source": "release",
                  "lastRunAt": "...", "lastResult": "success", "lastEntries": 12707 },
    "job": { "state": "success", "phase": "完成", "source": "release",
             "startedAt": "...", "finishedAt": "...", "entries": 12707 },
    "index": { "ready": true, "entries": 12707, "sources": { "ncm": 3842 },
               "builtAt": "...", "sourceCommit": "...", "state": "fresh",
               "loadedFrom": "...", "loadedAt": "...", "snapshotBytes": 697404,
               "refreshMinutes": 360 },
    "server": { "version": "1.1.1", "startedAt": "...", "now": "...",
                "uptimeSeconds": 42, "port": 8383, "authEnabled": false,
                "adminKeyIsDefault": true, "rateLimitPerMinute": 120,
                "rawBase": "...", "mirrorPrefix": "", "ttmlCacheTtlHours": 168 },
    "cache": { "ttmlFiles": 7, "ttmlBytes": 412345, "bySource": { "ncm": 7 },
               "memoryEntries": 7, "cacheDir": "cache", "indexBytes": 697404 },
    "schedule": { "enabled": true, "intervalHours": 6, "source": "release",
                  "nextRunAt": "...", "lastRunAt": "...", "lastResult": "success" },
    "sources": [ { "id": "ncm", "label": "NetEase Cloud Music", "entries": 3842 } ]
  }
}
```

`job.state` 为 `idle` / `running` / `success` / `failed`；`running` 时 `phase` 是当前步骤
（下载索引 / 下载 AMLL TTML DB / 解压 / 解析元数据 / 应用索引）。

### GET /api/admin/settings

返回与 `/api/admin/index/status` 相同的完整状态对象（`settings`、`job`、`index`、
`server`、`cache`、`schedule`、`sources`）。

### PUT /api/admin/settings

Body（字段均可选）：

```json
{ "autoRefresh": true, "intervalHours": 6, "source": "release" }
```

- `intervalHours` 范围 1–720；
- `source`：`release`（下载预构建索引，快）或 `amll-db`（下载 AMLL DB 全量重建，约 300MB，需要 `unzip`）；
- 保存后会立即重新安排定时任务。

### POST /api/admin/index/refresh

参数 `source`（可选，默认取设置）。立即开始一次刷新并返回任务：

```json
{ "code": 202, "msg": "refresh started",
  "body": { "job": { "state": "running", "phase": "下载索引", "source": "release" } } }
```

已有刷新在跑时返回 `409`。刷新回归属索引的 `/health` 的 `job` 字段。

---

### GET /api/admin/logs

返回 SQLite 中的 API 请求日志。日志只记录 `/api/*`，不记录 `/api/admin/*` 与页面。
日志数据库默认位于 `CACHE_DIR/requests.sqlite3`，可用 `REQUEST_LOG_PATH` 修改。

| 参数 | 说明 |
| --- | --- |
| `limit` | 每页条数，1–200，默认 50 |
| `offset` | 偏移，默认 0 |
| `q` | 匹配 path / IP / query 子串 |
| `status` | `2xx`–`5xx` 或具体状态码 |
| `method` | `GET` / `POST` / `PUT` / `DELETE` / `OPTIONS` |
| `ok` | `true` / `false` |
| `since` | ISO-8601 时间，只返回此时间之后的记录 |

```json
{
  "code": 200,
  "msg": "success",
  "body": {
    "enabled": true,
    "items": [
      {
        "id": 42,
        "createdAt": "2026-12-07T10:00:00.000Z",
        "method": "GET",
        "path": "/api/search",
        "query": "q=晴天",
        "ip": "192.168.1.20",
        "status": 200,
        "ok": true,
        "durationMs": 18,
        "userAgent": "Mozilla/5.0"
      }
    ],
    "total": 1,
    "limit": 50,
    "offset": 0,
    "summary": {
      "total": 1,
      "success": 1,
      "failed": 0,
      "successRate": 100.0,
      "avgDurationMs": 18.0,
      "maxDurationMs": 18
    }
  }
}
```

## 9. GET /health、GET /api/stats — 状态

`/health`（不需要 token，不计限流）：

```json
{
  "code": 200,
  "msg": "success",
  "body": {
    "status": "ok",
    "uptimeSeconds": 42,
    "index": {
      "ready": true,
      "entries": 12707,
      "sources": { "ncm": 3842, "qq": 3298, "am": 2885, "spotify": 2682 },
      "builtAt": "2026-12-04T07:37:19.000Z",
      "sourceCommit": "…",
      "state": "local:data/amll-index.json.gz"
    }
  }
}
```

索引尚未加载时 `status` 为 `warming`，此时 `/api/*` 返回 `503`。

`/api/stats` 额外返回 `service`、`version` 与 `ttml` 配置（raw base、镜像前缀、缓存 TTL）。

---

## 10. 字段参考

| 字段 | 说明 |
| --- | --- |
| `ttmlId` | AMLL 文件名去掉后缀，即 `{id}` |
| `source` | 文件所在音源目录 |
| `sourceLabel` | 音源的可读名称 |
| `title` | TTML 元数据 `musicName` |
| `artists` | TTML 元数据 `artists`，按 `&` / `/` 拆分 |
| `album` | TTML 元数据 `album` |
| `ttmlPath` | 在 AMLL TTML DB 仓库中的路径 |
| `ids` | 文件声明的各音源 ID（`ncm`/`qq`/`am`/`spotify`） |
| `score` | 匹配分数，仅用于排序与调试 |
| `match` | 命中原因 |
| `cached` | 该次请求是否命中本地缓存 |

---

## 11. 错误与排错

| code | 场景 | 处理 |
| --- | --- | --- |
| 400 | 缺少搜索参数、未知 `source`、非法 `id` | 检查 query |
| 401 | 管理接口未认证 | 登录 `/admin`，或带 `X-Admin-Key` |
| 403 | 缺少/错误 token | 按第 2 节重新计算 |
| 404 | 索引里没有该条目，或上游文件缺失 | 换一个候选；或等 AMLL DB 收录 |
| 429 | 超过每分钟限流 | 按 `Retry-After` 重试 |
| 502 | 上游（GitHub raw）返回异常状态 | 检查网络/代理/镜像前缀 |
| 504 | 上游获取超时 | 检查网络，或配置 `AMLL_FALLBACK_BASES` |
| 409 | 已有刷新任务在运行 | 轮询 `/api/admin/index/status`，完成后重试 |
| 503 | 索引尚未加载完成 | 稍后重试，或检查 `/health` 的 `index.error` |
| 500 | 服务内部错误 | 查看容器日志 |

常见问题：

1. **索引为空**：`/health` 里 `index.ready=false`，说明 `BUNDLED_INDEX` 不存在且
   `INDEX_URL` 拉取失败。确认镜像内含 `data/amll-index.json.gz`，或配置可达的 `INDEX_URL`。
2. **上游 502 / 超时**：GitHub raw 在部分网络不可直连。设置 `HTTPS_PROXY`，或设置
   `AMLL_MIRROR_PREFIX`（例如 `https://ghproxy.net/`）走镜像。
3. **检索不到某首歌**：AMLL TTML DB 里尚未收录。可到 AMLL 歌词站搜索确认，或向
   AMLL TTML DB 投稿。
