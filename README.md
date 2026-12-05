# mdAll

把网页、文字和附件剪藏成 Markdown，写进你自己选择的文件夹。mdAll 是面向 **macOS 和 Android** 的 Flutter 工具，适合把零散素材整理进 Obsidian 或其他支持 Markdown 的编辑器。

## 可以做什么

- **剪藏与导入**：粘贴网址或文字，导入图片、录音和文件；Android 提供系统分享及选中文字入口。
- **本地 Markdown**：在剪藏收件箱中编辑正文、标题、标签与附件，再存到本地 Markdown 文件夹。你可以用别的编辑器继续处理这些文件。
- **按需配置服务**：可自行配置链接解析、OCR、转写、AI 整理及 S3 兼容存储。第三方服务的可用性、数据处理方式与费用以各自服务为准。仓库不提供服务凭据，也不承诺任何平台永久可解析。

## 从源码运行

需要支持 Dart 3.12.2 的 Flutter SDK。macOS 需要 Xcode；Android 需要 Android SDK 和 JDK 17。

```bash
git clone https://github.com/edmondsket/mdall.git
cd mdall
flutter pub get
flutter devices
flutter run -d macos
# 或选择 flutter devices 列出的 Android 设备
flutter run -d <Android设备ID>
```

首次运行先选一个自己的 Markdown 目录。只想手动存笔记，可以先不填 API；需要从特定平台抓正文或转写时，再到设置里配置对应服务。相机、麦克风和文件访问按所用功能授权。

## 数据和隐私

笔记写入你选择的本地目录。启用解析、OCR、转写、AI 或 S3 时，相应链接、正文或附件可能发到你配置的第三方服务。不想外发，就不要启用对应服务。密钥通过系统安全存储等本地机制保存；不要把调试日志、`.mdall_local_ai.json`、`android/key.properties` 或账号信息提交到 GitHub。

## 开发

- `lib/main.dart`：Flutter 主应用。
- `android/`、`macos/`：平台入口与配置。
- `test/`：测试。
- `docs/`：[构建与打包说明](docs/RELEASE_PROCESS.md)。
- `third_party/appflowy_editor/`：AppFlowy Editor 6.2.0，带 Flutter 输入兼容补丁；保留上游 [许可证](third_party/appflowy_editor/LICENSE)。平台图标来源见 [图标说明](assets/brand_icons/README.md)。

本仓库公开供查看，mdAll 自有代码尚未声明开源许可证；第三方代码和素材各自适用其原授权。
