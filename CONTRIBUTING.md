# 参与贡献

欢迎通过 [Issues](https://github.com/LTCpond/neuq-one/issues) 反馈问题或建议，通过 Pull Request 提交修改。[开发环境与启动方式](README.md#本地开发)

## 代码约定

遵循 [工程约定](AGENTS.md)。教务登录使用 App 表单和校方统一身份认证入口。遇到校方交互验证时，引导用户在系统浏览器打开官方教务。新增远程数据源时说明来源、授权、缓存有效性及失败策略。[校园接入状态](docs/integration-status.md)

测试和演示使用虚构数据。提交 Issue、截图、日志或测试样本前，请移除学校凭据、Cookie、真实学生数据和签名密钥。[安全问题报告](SECURITY.md)

## 提交前检查

```sh
dart format lib test
flutter analyze
flutter test
```

修改 Drift 或 JSON 模型后，先运行 `dart run build_runner build`，并一并提交生成文件。修改 Android 配置或原生代码后，补跑 `flutter build apk --debug`。

涉及 Android 通知时，检查 APK 内的图标和合并 Manifest，分别记录设备上的通知授权、精确闹钟及降级、重启和覆盖安装验证。[Android 签名与 APK 检查](docs/android-signing.md)

涉及校园网络时，可运行 `flutter test test/campus_access_test.dart test/neuq_webvpn_protocol_test.dart test/neuq_client_test.dart`。提交说明应列出已运行的检查，并分别记录模拟测试和真机验收。[Android 真机验收](docs/campus-access.md#android-真机验收)

文档变更应检查本地路径、锚点和 `git diff --check`。当前功能以源码和工作流为准，发布历史见 [GitHub Releases](https://github.com/LTCpond/neuq-one/releases)。

## 资源与依赖

原始图标位于 [app_icon.png](assets/branding/app_icon.png)。Android 自适应图标使用额外内边距补偿系统裁切，更新时保留原图留白。iOS 图标使用无 alpha 通道的 PNG。

修改依赖时同时提交 [pubspec.yaml](pubspec.yaml) 和 [pubspec.lock](pubspec.lock)。工具链、构建产物、设备数据和私钥留在本地。
