<img src="assets/branding/app_icon.png" alt="NEUQ One 图标" width="128" />

# NEUQ One

NEUQ One 是面向东北大学秦皇岛分校学生的非官方校园工具。使用学校统一身份认证账号登录后，可以查看课表、成绩和培养方案，管理考试安排，并访问常用校园服务。未登录时可先使用游客模式浏览空教室、校园地图、学校政策与就业活动等公共服务。

## 下载

当前提供 **Android 公测版**，设备需运行 Android 7.0 或更新版本。请优先前往 [NEUQ One 官网](https://neuq.one) 下载，也可从 [GitHub Releases](https://github.com/LTCpond/neuq-one/releases) 获取安装包和历次更新记录。大多数 Android 手机选择 `arm64-v8a`，32 位 ARM 设备和 x86-64 设备可选择对应安装包。

## 核心功能

- 在 **课表**中左右滑动时以动画切换教学周。课表沿用学校固定节次，支持切换当前或历史学期、编辑本地课程和导出 ICS 日历。每天首次打开课表时，应用会在后台检查本学期的考试安排。周课表可显示考试，发现考试与课程或其他考试时间重叠时可查看冲突。课表菜单和「我的」共用「课表设置」，可管理考试显示、课前提醒和考试冲突提醒。
- 在 **学业**中可查看单学期和全部学期成绩、累计 GPA 与学期 GPA 趋势，按培养方案查看课程完成状态和学分进度。「考试安排」默认同步本学期所有批次的考试，支持切换学期，也可手动添加、编辑和删除本地考试，座位号选填。
- 通过 **Android 桌面小组件**查看今日课表、周课表和考试安排。「我的 → 桌面小组件」提供预览。[尺寸与使用说明](docs/android-widgets.md)
- 在 **服务**中可查空教室和校园卡余额，使用校方充值流程和学生邮箱，查看校园地图、学校政策与就业活动。教务、一网通办、校园网和 WebVPN 等官方入口可用系统浏览器打开。当前公测版的 WebVPN 认证在官方浏览器流程中完成。[校园接入状态](docs/integration-status.md)
- **离线查看**支持已同步的学期、课表、成绩、培养方案、教务考试和本地考试。空教室、地图和政策可使用已下载的缓存。可在「我的」管理缓存、查看诊断并检查更新。
- **登录与游客模式**：登录页跟随系统或应用主题显示浅色或深色外观，保留密码显示切换、记住密码的安全存储说明、加载状态和官方认证入口。选择「暂不登录，直接使用」后可进入「服务」「我的」及公共服务；课表、学业与需要独立认证的功能保留登录提示。游客状态会保存在本机，登录后自动切换为账号模式。登录页和「我的」均可查看完整隐私政策与关于信息。

## 技术架构

客户端使用 Flutter 和 Dart，按功能拆分模块。页面通过 Riverpod 访问数据层，GoRouter 管理登录、游客模式与导航，Drift 保存按账号隔离的学业数据。游客状态独立于学校会话，不读取账号数据库。Android 原生小组件通过 Flutter 数据桥接读取本地快照。空教室、静态资源与更新清单由独立的 Data 仓库发布。[架构与数据流](docs/architecture.md)

## 本地开发

CI 使用 **Flutter 3.50.1**、**Dart 3.14.0** 和 **JDK 17**。Android 构建使用 SDK 35、36 和 37.0，Build Tools 36.0.0、NDK 28.2.13676358 和 CMake 3.22.1。具体版本见[共享 CI 检查](.github/actions/verify-android/action.yml)。

```sh
git clone https://github.com/LTCpond/neuq-one.git
cd neuq-one
flutter pub get --enforce-lockfile
flutter run
```

`flutter build apk --debug` 生成 `build/app/outputs/flutter-apk/app-debug.apk`。调试版的应用名称为 NEUQ One Dev，可与公测版并存。[提交前检查](CONTRIBUTING.md#提交前检查)

## 项目文档

- [架构](docs/architecture.md) · [公共数据与更新清单](docs/public-data.md) · [部署与发布](docs/deployment.md)
- [校园接入状态](docs/integration-status.md) · [校园网络与 WebVPN](docs/campus-access.md) · [Android 桌面小组件](docs/android-widgets.md)
- [路线图](docs/roadmap.md) · [Android 签名与 APK 检查](docs/android-signing.md)

## 参与贡献

欢迎通过 [Issues](https://github.com/LTCpond/neuq-one/issues) 反馈问题或提出建议，也欢迎通过 Pull Request 参与贡献。[贡献指南](CONTRIBUTING.md) · [安全问题报告](SECURITY.md)

## 隐私与免责声明

学校账号凭据仅提交给校方统一身份认证入口。Android 用户可选择加密保存用于教务续登的凭据，并在「我的」删除。已同步的个人学业数据按账号保存在本机。ICS 导出包含明文课表，分享前请检查其中的信息。

NEUQ One 与学校无隶属关系。课程、考试、成绩等校务信息以校方系统为准。提交日志或截图前请移除个人信息。

## 开源许可证

原创源码采用 [MIT 许可证](LICENSE)。依赖项目遵循各自的许可证。
