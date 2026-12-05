# 构建与打包

安装项目所需的 Flutter 和平台工具后，在仓库根目录执行：

```bash
flutter pub get
flutter build macos --release  # 需要 macOS 和 Xcode
flutter build apk --release    # 需要 Android SDK 和 JDK
```

macOS 应用输出到 `build/macos/Build/Products/Release/mdAll.app`；Android APK 输出到 `build/app/outputs/flutter-apk/`。

同时构建两端并生成交付目录，可在 macOS 上运行 `./scripts/release_build.sh`。如已构建，可用 `./scripts/refresh_deliverables.sh <新目录>` 汇总产物。脚本不会覆盖已有交付目录。

版本号与构建编号以 `pubspec.yaml` 为准。用于对外分发的应用需另行设置签名；不要提交签名文件、密钥或本机配置。Android 升级安装需要与已安装版本使用相同签名。
