# 更新记录

## 仓库整理（2026-12）

- 删除单测、IDE 配置、旧系统 ASR 诊断分支与未使用依赖
- 清理未使用代码：`TpClient.progress`、`TpClient.cueState`、`Cue.visible`
- `build.ps1` 版本号改读 `pubspec.yaml`，APK 固定 arm64 + arm，去掉演示稿拷贝
- 新增 `docs/ARCHITECTURE.md`，README 补文档与下载说明
- 采用 MIT（第三方组件单独声明），仓库公开并发布 `v2.5.2`

## 2.5.2

- ASR 匹配改为两级：精确匹配 + LCS 模糊匹配（抗错字、漏字、多字，优先就近），未命中保留上次高亮
- 解码器从 `greedy_search` 换成 `modified_beam_search`（beam=4）
- `/api/asr` 返回 `hit.score` / `hit.text`，便于排查定位质量
- 删除单测与旧的系统 ASR 诊断分支

## 2.5.1

- 修复局域网发现：PC 回包固定发到控制端的 `41234`（之前回查询源端口，控制端收不到）
- 修复 release 包启动引擎失败：R8 混淆了 sherpa-onnx 的类，JNI 按字段名找不到；加 `-keep class com.k2fsa.sherpa.onnx.**`
- 修复重装后 `asrOn` 显示开启但引擎未启动；连上后自动补启动

## 2.5.0

- ASR 全面切到离线 sherpa-onnx（MIUI 不允许第三方调用系统 `SpeechRecognizer`，会报 `ERROR_CLIENT`）
- 模型：`streaming-zipformer-zh-int8-2025-06-30`，16 kHz 单声道，partial 实时上屏、断句出 final
- 引擎通过 MethodChannel 桥接，无需 Flutter 插件；`TpAsr` 日志可查加载/采集/断句

## 2.4

- 亮色 / 暗色 / 跟随系统三档主题，两端同步
- 诊断与稳定性：连接重试、SSE 断线重连

## 2.3

- 稿件库：`%APPDATA%\Teleprompter\scripts\*.md`，PC 与控制端都能存取、换稿
- 相机屏蔽区：可拖动的深色矩形，贴边时正文自动内缩
- ASR 自动跟随与高亮（初版走系统识别，2.5 已替换）

## 2.2

- 导播提醒：显示时长（5 秒 / 15 秒 / 1 分 / 常驻）+ 多条提醒模式，独立计时
- 控制端双模式：遥控 / 导播

## 2.0

- Flutter 重写，替代 Electron + Node 版：一套工程两个入口（PC 提词端 / Android 控制端）
- 无插件实现：user32 FFI 置顶、`state.json` 持久化、`RawDatagramSocket` 局域网发现
- Material Design 3 暖色高对比主题、内置思源黑体 VF 无级字重、Markdown 排版
