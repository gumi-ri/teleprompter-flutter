# 第三方组件与许可

本项目源码采用 MIT（见 `LICENSE`）。以下第三方组件不适用 MIT，按其各自许可证分发：

| 组件 | 版本 / 说明 | 许可证 | 用途 |
| --- | --- | --- | --- |
| sherpa-onnx | 2.0.3 AAR（`tool/fetch_assets.ps1` 下载，不入库） | Apache-2.0 | Android 离线语音识别引擎 |
| sherpa-onnx 中文流式模型 | `streaming-zipformer-zh-int8-2025-06-30`（脚本下载，不入库） | Apache-2.0（以上游发布页为准） | 离线识别模型 |
| Flutter / Dart SDK | 3.50 / 3.14 | BSD-3-Clause | 跨端框架 |
| material_ui | ^1.12.0 | BSD-3-Clause | Material 组件库 |
| http | ^1.2.2 | BSD-3-Clause | HTTP 客户端 |
| ffi | ^2.1.3 | BSD-3-Clause | Windows user32 调用 |
| 思源黑体（Source Han Sans CN VF） | `assets/fonts/SourceHanSansCN-VF.ttf` | SIL Open Font License 1.1 | 内置可变字体 |

说明：

- 模型与 AAR 体积超过仓库限制，不随仓库分发，由 `tool/fetch_assets.ps1` 从上游项目下载，使用时请遵守上游许可证。
- Flutter 构建产物中包含 Flutter 引擎（BSD-3-Clause）与各依赖的编译结果，分发 binary 时请保留对应许可证声明。
