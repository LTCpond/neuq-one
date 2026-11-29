# 部署与发布

## 服务分工

| 仓库或服务 | 生产职责 |
| --- | --- |
| [NEUQ One](https://github.com/LTCpond/neuq-one) | 构建和验签 Android APK，发布 GitHub Release、下载元数据和更新记录。GitHub Releases 同时提供备用下载。 |
| [NEUQ One Web](https://github.com/LTCpond/neuq-one-web) | 官网部署到独立的 Azure Static Web Apps，通过 [neuq.one](https://neuq.one) 提供项目介绍和下载入口。 |
| Cloudflare R2 | 通过 `download.neuq.one` 分发经验证的 APK，路径为 `/releases/<tag>/<filename>`。 |
| [NEUQ One Data](https://github.com/LTCpond/neuq-one-data) | 分别发布空教室快照和静态资源。两组资源各有 Azure Static Web Apps 和 Cloudflare Pages 站点。应用更新清单随静态资源部署。[生产地址](public-data.md#生产地址) |

## Android 标签发布

[Android Release 工作流](../.github/workflows/release.yml)仅在上游仓库收到 `v*` 标签推送时发布。标签采用 `vMAJOR.MINOR.PATCH`，须匹配目标提交 [pubspec.yaml](../pubspec.yaml) 的版本号部分。准备新版时使用未发布过的版本号和递增的 Android 构建号。

| 标签提交的 [release-channel](../.github/release-channel) | GitHub Release | APK 更新渠道 |
| --- | --- | --- |
| `beta` | 预发行版，标题带「公测版」 | 写入 `NEUQ_ONE_UPDATE_CHANNEL=beta` |
| `stable` | 正式版，标记为 Latest | 写入 `NEUQ_ONE_UPDATE_CHANNEL=stable` |

1. 工作流先复用 Flutter 与 Android CI 检查，再用 `--split-per-abi` 构建 `armeabi-v7a`、`arm64-v8a`、`x86_64` 三个 APK，检查发布证书指纹、通知资源和合并 Manifest。已验证的构建产物保留七天。[Android 签名](android-signing.md)
2. 发布任务先检查该标签已有的 Release 状态及附件，再计算每个 APK 的字节数和 SHA-256。R2 仅对缺失对象执行条件写入。发布脚本分别回读 R2 源站对象和公开 HTTPS 下载内容，核对大小、摘要及下载响应头。S3 凭据由 `R2_ACCESS_KEY_ID`、`R2_SECRET_ACCESS_KEY`、`R2_ENDPOINT` 三个 Actions Secrets 提供，`R2_BUCKET` 和 `R2_PUBLIC_URL` 使用仓库 Variables。公开地址为 `https://download.neuq.one`。
3. R2 校验通过后，任务向对应 GitHub Release 草稿上传三种 APK 和 `apk-downloads.json`，再按 GitHub 返回的附件状态、大小及摘要校验，全部就绪后公开发布。[发布脚本](../.github/scripts/release-apks.py)

维护者可在目标提交提供 `.github/release-notes/<tag>.md`，内容放在 GitHub 自动生成的 Release Notes 前。用 `## 本次更新` 和短列表记录面向用户的变化，Data 从中提取纯文本摘要。完整的历史更新记录见 [GitHub Releases](https://github.com/LTCpond/neuq-one/releases)。

## 清单刷新与官网联动

1. 发布成功后，Android 工作流显式调用 [Update app version manifest](../.github/workflows/app-version.yml)。它使用 `NEUQ_ASSETS_DISPATCH_TOKEN` 触发 Data 仓库 `main` 的 `assets.yml`。令牌限定到 Data 仓库，需有 Actions 读写权限。显式调用覆盖 GitHub 内置令牌发布 Release 的场景。工作流也监听公开 Release 的发布、编辑、撤回和删除，并支持手动触发。
2. Data 的 **Deploy static assets** 从 GitHub Releases 选出两个渠道各自版本最高、已发布且带 APK 的记录。若有 `apk-downloads.json`，构建会校验元数据附件和三种 APK 的 GitHub 附件信息后再写入清单。两项独立的部署任务将同一构建产物发布到 Azure 和 Cloudflare Pages。[Data 工作流](https://github.com/LTCpond/neuq-one-data/blob/main/.github/workflows/assets.yml) · [清单契约](public-data.md#应用更新清单)
3. App 使用 Azure 静态资源主源和 Pages 备用源。官网浏览器直接读取支持跨域的 Pages 清单，显示正式版和公测版、各 ABI 的 R2 下载、GitHub 备用链接及校验值。Release 更新由新清单生效，官网无需重新构建。浏览器缓存 5 分钟内直接使用，刷新失败时可保留 7 天内的有效清单。[官网版本读取实现](https://github.com/LTCpond/neuq-one-web/blob/main/src/releases/version-service.ts)

## 官网部署

官网仓库的 **Deploy website to Azure** 在推送 `main` 或从 `main` 手动触发时运行。工作流用 Node.js 22 执行 `npm ci`、`npm test` 和 `npm run build`，校验站点地图、社交封面和 Azure 配置，再核对当前产物对应最新的 `main` 后上传 `dist/`。官网用仓库变量 `SITE_URL` 配置站点根地址，生产站点的 canonical 指向 `https://neuq.one`，部署使用官网 Azure 资源对应的 `AZURE_STATIC_WEB_APPS_API_TOKEN`。[官网工作流](https://github.com/LTCpond/neuq-one-web/blob/main/.github/workflows/deploy.yml)

空教室由 Data 仓库的 **Collect classrooms** 校验并发布，独立于官网部署和 APK 发布。其 Cloudflare Pages 站还保留旧客户端使用的地图和政策路径。[Data 部署说明](https://github.com/LTCpond/neuq-one-data/blob/main/docs/architecture.md)

## 失败恢复与发布验证

| 失败阶段 | 恢复方式 |
| --- | --- |
| 构建或验签失败 | 查看原运行的构建日志，排除工具链或签名问题。若修复涉及已打标签的工作流或 APK 内容，先检查该标签是否已有产物，再用新版本发布更改后的 APK。 |
| R2 或 GitHub 发布失败 | 在原 **Android Release** 运行选择 **Re-run failed jobs**，复用保留期内的已验签 APK。原产物已过期时，重新构建的文件必须与同标签已有对象及附件完全匹配。R2 已存在的对象须与原 APK 一致。GitHub 已验证的附件会复用，草稿可补齐缺失附件或重传失败的空占位附件。已公开 Release 的附件不完整或内容冲突会中止，内容变化时使用新版本。 |
| Release 已发布，清单触发失败 | 重跑失败工作或手动运行 **Update app version manifest**。也可从 Data 仓库的 `main` 手动运行 **Deploy static assets**，无需再次发布 APK。 |
| 清单构建或平台部署失败 | 在 Data 仓库分别检查构建、Azure 和 Pages 的任务结果。修复原因后从 `main` 重新运行静态资源部署，核对两个平台已提供相同清单。 |
| 官网部署失败 | 查看 Web 仓库的构建、产物校验和 Azure 部署结果，修复后从 `main` 重跑。下载信息滞后时，先检查 Pages 清单和浏览器缓存。 |

发布后检查两个清单的渠道、版本、三种 ABI 和下载元数据，核对 R2 和 GitHub 附件。再从官网验证下载入口，并分别用旧版客户端和支持 R2 的 Android 客户端验证检查更新、按 ABI 下载和覆盖安装。[GitHub Releases](https://github.com/LTCpond/neuq-one/releases) · [Pages 线上清单](https://neuq-one-assets.pages.dev/assets/app/latest.json)
