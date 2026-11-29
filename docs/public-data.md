# 公共数据与应用更新清单

## 生产地址

App 通过 `PublicDataClient` 访问公开 HTTPS 资源，无需学校账号或会话。两个资源组各自切换主备。

| 资源组 | Azure Static Web Apps 主源 | Cloudflare Pages 备用源 |
| --- | --- | --- |
| 空教室 | `https://blue-flower-0e0c87f00.4.azurestaticapps.net` | `https://neuq-one-data.pages.dev` |
| 地图、政策、应用更新清单 | `https://agreeable-wave-005580b00.4.azurestaticapps.net` | `https://neuq-one-assets.pages.dev` |

| 资源 | Azure GET 路径 | Cloudflare Pages GET 路径 |
| --- | --- | --- |
| 七日空教室快照 | `/data/v1/classrooms/week.json` | `/api/v1/classrooms/week.json` |
| 当天空教室、采集状态 | `/data/v1/classrooms/today.json`、`/data/v1/status.json` | `/api/v1/classrooms/today.json`、`/api/v1/status.json` |
| 校园地图 | `/assets/maps/campus-map.png` | 同左 |
| 学校政策 | `/assets/policies/index.json`、`/assets/policies/<id>.pdf` | 同左 |
| 应用更新清单 | `/assets/app/latest.json` | 同左 |

App 的空教室页面读取七日快照。业务层使用 `/api/v1/` 逻辑路径，客户端为 `*.azurestaticapps.net` 的空教室站点转换成 `/data/v1/`。自定义空教室域名使用 `/api/v1/`。空教室 Pages 站仍提供旧客户端使用的地图和政策路径。[服务端响应契约](https://github.com/LTCpond/neuq-one-data/blob/main/docs/api.md)

官网浏览器读取支持跨域的 Pages 更新清单。清单提供下载索引，APK 文件由 [Cloudflare R2 分发流程](deployment.md#android-标签发布)发布到 `download.neuq.one`，GitHub Releases 保留备用附件。

## 主备切换与缓存

- 连接、DNS、超时、HTTP 429 或 5xx、资源缺失、响应超限或内容无效时，App 可切换到备用源。客户端拒绝重定向。连接、等待响应头和读空闲的上限分别为 3 秒、4 秒和 4 秒。JSON 共享 12 秒总时限，地图和 PDF 共享 30 秒。
- 网络错误、超时、限流和服务端错误可触发 45 秒冷却。空教室和静态资源独立维护健康状态，冷却结束后允许探测主源。单个文件无效引发的切换允许同站其他文件继续请求。
- `ETag` 和 `Last-Modified` 与实际资源 URL 绑定。仅对来源匹配且可用的缓存发送条件请求。两源均失败时，空教室、地图和政策目录继续显示已有缓存；空教室使用采集时间和各时段有效期，地图和政策目录使用保存时间。
- 空教室快照上限 8 MiB，校验北京时间日期、采集时间与时段有效期。过期时段按历史数据展示，HTTP 304 不会延长有效期。地图上限 25 MiB，校验 PNG 结构、尺寸及解码结果。政策目录上限 128 KiB，PDF 上限 25 MiB，按目录中的 SHA-256 校验并以文件标识和摘要缓存。

## 应用更新清单

`latest.json` 上限为 16 KiB，`schemaVersion` 固定为 `1`。顶层 `release` 和 `prerelease` 分别保存对应渠道版本，未发布的渠道值为 `null`。版本对象包含以下字段。

| 字段 | 含义 |
| --- | --- |
| `version` | 三段数字版本号，无 `v` 前缀和 Android 构建号。 |
| `url` | 对应标签的 GitHub Release 页面，格式为 `https://github.com/LTCpond/neuq-one/releases/tag/v<version>`。 |
| `prerelease` | 布尔值。正式版为 `false`，公测版为 `true`。 |
| `changelog` | 可选纯文本数组，从 Release Notes 的「本次更新」提取，最多五条，每条至多 160 个 Unicode 码点。 |
| `downloads` | 可选的 APK 下载元数据数组，新发布包含三种 ABI 各一项。旧发布没有 `apk-downloads.json` 时省略。 |

| `downloads` 条目字段 | 含义 |
| --- | --- |
| `abi` | `arm64-v8a`、`armeabi-v7a` 或 `x86_64`。 |
| `filename` | `neuq-one-v<version>-<abi>.apk`。 |
| `url` | R2 下载地址，格式为 `https://download.neuq.one/releases/v<version>/<filename>`。 |
| `fallbackUrl` | 同一文件的 GitHub 附件地址，格式为 `https://github.com/LTCpond/neuq-one/releases/download/v<version>/<filename>`。 |
| `size` | APK 字节数，范围为 1 至 2 GiB 减 1。 |
| `sha256` | APK 内容的 SHA-256，使用 64 位小写十六进制字符串。 |

正式版只读取 `release`。公测版按数字比较两个渠道的版本，选较高的一项，同版本时选正式版。App 仍接受只有 `release` 的旧清单，顶层字段、版本链接及清单版本保持兼容。旧客户端可以继续从其支持的渠道打开 Release 页面。

Android 按系统返回的 ABI 优先顺序选择首个匹配项。下载字段缺失、元数据无效、无法读取 ABI 或没有匹配架构时，App 提供 Release 页面链接。匹配成功时，「立即更新」和「GitHub 备用下载」均打开系统浏览器。发布工作流校验实际文件，官网可展示与复制校验值，App 校验的是元数据格式和地址。官网和设备下载行为见[部署与发布](deployment.md)。

## 构建参数

构建时用 `--dart-define=名称=HTTPS 根地址` 覆盖对应来源。Android 正式签名流水线也读取同名 GitHub Actions Variables。

| 参数 | 覆盖范围 |
| --- | --- |
| `NEUQ_ONE_DATA_ORIGIN` | 空教室主源 |
| `NEUQ_ONE_DATA_BACKUP_ORIGIN` | 空教室备用源 |
| `NEUQ_ONE_ASSETS_ORIGIN` | 地图、政策和应用更新清单主源 |
| `NEUQ_ONE_ASSETS_BACKUP_ORIGIN` | 地图、政策和应用更新清单备用源 |
