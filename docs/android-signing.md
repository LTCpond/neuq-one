# Android 签名与 APK 检查

## 本地签名构建

使用现有发布 Keystore。在本地创建 UTF-8 编码的 `android/key.properties`，填写自己的配置。

```properties
storeFile=/private/path/to/release.jks
storePassword=<Keystore 密码>
keyAlias=<发布密钥别名>
keyPassword=<发布密钥密码>
```

`storeFile` 支持绝对路径和相对于 `android/` 的路径。Windows 可写为 `D:/private/release.jks`。Java Properties 的反斜杠写成 `\\`，前导空格写成 `\ `。Keystore 与配置保存在本机，备份也按私钥处理。

```sh
flutter pub get --enforce-lockfile
flutter build apk --release --split-per-abi --no-pub --dart-define=NEUQ_ONE_UPDATE_CHANNEL=beta
```

命令示例构建公测渠道。构建正式渠道时使用 `NEUQ_ONE_UPDATE_CHANNEL=stable`。两种渠道使用相同的发布包名 `org.neuqone.neuq_one` 和发布证书。Debug 构建使用调试签名和 `org.neuqone.neuq_one.debug`，可与发布包同时安装。发布签名缺失或配置不完整时，Gradle 会终止 release 构建。

APK 输出到 `build/app/outputs/flutter-apk/`。覆盖安装须匹配包名、签名和设备 ABI，并遵守 Android 的版本码规则。Flutter 分 ABI 包包含与 ABI 对应的版本码偏移，通用 APK 使用 `pubspec.yaml` 中的构建号。

## 验签与通知资源

对每个 ABI 的 APK 执行 `apksigner verify --print-certs <APK路径>`，核对 APK 签名证书的 SHA-256 指纹与 Keystore 指定别名的证书一致。[Android apksigner 文档](https://developer.android.com/tools/apksigner)

运行 `python3 .github/actions/verify-android/verify_notifications.py <aapt2路径> <APK路径>`，检查打包后的通知图标、合并 Manifest 中的通知和精确闹钟权限及相关接收器。Debug CI 和签名发布复用这一检查。通知投递、授权变更及重启恢复需在设备上验证。[检查脚本](../.github/actions/verify-android/verify_notifications.py)

## GitHub Actions Secrets

| Secret | 用途 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | 发布 Keystore 的 Base64 |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore 密码 |
| `ANDROID_KEY_ALIAS` | Keystore 中的发布密钥别名 |
| `ANDROID_KEY_PASSWORD` | 发布密钥密码 |

发布工作流只在签名构建步骤读取这些 Secrets，在 runner 上创建临时 Keystore 和 `android/key.properties`，步骤退出时清理。它验证发布证书指纹后再归档安装包。[发布工作流](../.github/workflows/release.yml) · [分发与文件 SHA-256 校验](deployment.md#android-标签发布)
