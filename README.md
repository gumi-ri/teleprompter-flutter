# 提词器（Flutter 双端）

一套 Flutter 工程、两个入口：Windows 提词窗口 + Android 遥控/导播 App。用来替代早期的 Electron + Node 版本。

- PC 端：自由窗口（默认右半屏 + 置顶）、内嵌 HTTP/SSE 服务、Markdown 排版、思源黑体可变字重、导播提醒横幅、相机屏蔽区
- 手机端：一个 App 两个模式（遥控 / 导播），局域网自动发现电脑，离线语音跟随
- 全部 Material Design 3，暖色高对比（橙 `#FF6A2B` / 琥珀 `#FFC24A` / 深底 `#0F0B08`）

## 目录

```
lib/
  pc/           PC 提词端：main_pc（入口）、pc_app（界面）、pc_server（HTTP+SSE）、win32（置顶 FFI）
  controller/   Android 控制端：main_controller（入口）、controller_app（界面）、ctl_model（连接/指令）、asr_native（MethodChannel 桥）
  shared/       两端共用：协议、HTTP 客户端、UDP 发现、Markdown 渲染、主题、存储、稿件库、ASR 模糊匹配
android/        Android 工程；离线 ASR 的 Kotlin 在 app/src/main/kotlin/.../MainActivity.kt
windows/        Windows runner
assets/fonts/   思源黑体 VF（16.9MB，入库）
tool/           fetch_assets.ps1：拉取不进库的大二进制
docs/API.md     接口、指令、发现协议
docs/ARCHITECTURE.md  分层、状态流、ASR 链路
CHANGELOG.md    版本记录
build.ps1       一键构建两端
```

## 环境

- Flutter 3.50+（Dart 3.14），Windows 桌面构建需 VS 2022 C++ 生成工具
- JDK 17、Android SDK 36（platform-tools 里有 adb）

## 首次构建

模型与 sherpa-onnx AAR 加起来约 210MB，超过 GitHub 单文件限制，**不入库**，先拉一次：

```powershell
pwsh -File tool\fetch_assets.ps1
```

脚本会下载 `sherpa-onnx-2.0.3.aar` 和中文流式模型，解包成：

```
android/app/libs/sherpa-onnx.aar
android/app/src/main/assets/sherpa-zh/{encoder.int8.onnx, decoder.onnx, joiner.int8.onnx, tokens.txt}
```

然后构建：

```powershell
.\build.ps1
```

或分开执行：

```powershell
flutter build windows --release
flutter build apk --release --target lib/controller/main_controller.dart --target-platform android-arm64,android-arm
```

产物：`dist\pc\teleprompter.exe`、`dist\apk\提词器控制端-2.5.2.apk`、`dist\提词器-PC端-2.5.2.zip`。Release 上资产用 ASCII 名（`Teleprompter-2.5.2-android.apk` / `Teleprompter-2.5.2-windows-x64.zip`），避免 GitHub 截断中文。

> Flutter 3.50 把 Material 拆成了独立包，源码统一 `import 'package:material_ui/material_ui.dart';`。

## 离线语音跟随

MIUI/HyperOS 不允许第三方 App 调用系统 `SpeechRecognizer`（一开就 `ERROR_CLIENT`），所以 ASR 完全走 App 自带引擎：

- sherpa-onnx 流式 zipformer 中文 int8（Apache-2.0，纯离线，无需联网与密钥）
- `AudioRecord(16kHz/单声道/PCM16)` → `OnlineStream` → `modified_beam_search` 解码 → partial 实时上屏，断句出 final
- release 包必须保留 `com.k2fsa.sherpa.onnx.**`（`android/app/proguard-rules.pro`），否则 R8 混淆后 JNI 找不到字段，启动引擎会失败
- 识别文本发到 `POST /api/asr`，服务端做两级匹配：先精确找，再用 LCS 模糊匹配抗口音错字；命中后滚动 + 高亮，未命中保留上次位置
- 日志标签 `TpAsr`：`adb logcat -s TpAsr` 可见 `loading → recognizer ready → capture started`

## 为什么没有插件

本机没开 Windows 开发者模式，Flutter 插件建符号链接会失败。因此：

- 窗口置顶 / 半屏 → `lib/pc/win32.dart` 调 `user32.dll`
- 设置持久化 → `%APPDATA%\Teleprompter\state.json`
- 局域网发现 → `dart:io` 的 `RawDatagramSocket`

依赖只有 `material_ui`、`http`、`ffi`。

## 文档

- 架构与状态流：[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- 接口与指令：[docs/API.md](docs/API.md)
- 版本记录：[CHANGELOG.md](CHANGELOG.md)

## 下载

Release 页提供两个资产（ASCII 文件名，避免 GitHub 截断中文）：

| 文件 | 平台 |
| --- | --- |
| `Teleprompter-2.5.2-android.apk` | Android，arm64-v8a + armeabi-v7a |
| `Teleprompter-2.5.2-windows-x64.zip` | Windows x64，解压即用 |

## 已知边界

- 明文 HTTP、无鉴权，仅限可信局域网
- Android 端不保存上次连接的 IP，每次靠自动发现；手动连接需重填
- 半屏几何取主屏宽度一半，多屏/竖屏以手动拖窗口为准
- 流式模型对重口音的识别仍有上限，模糊匹配只能保证“定位不丢”，不能纠正错字

## 许可

本项目源码采用 [MIT](LICENSE)。第三方组件（sherpa-onnx、Flutter、思源黑体等）仍按各自原协议分发，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

