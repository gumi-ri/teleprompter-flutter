# 架构说明

一套 Flutter 工程、两个入口、三个层次：PC 提词端是状态权威，Android 控制端是纯客户端，`lib/shared` 放两端共用的协议与算法。

```
┌─────────────────────────────┐        HTTP / SSE         ┌────────────────────────────┐
│  PC 端 (Windows)            │  ←──────────────────────  │  Android 控制端             │
│  main_pc.dart               │     8787 主端口            │  main_controller.dart      │
│   ├─ PcServer  状态 + 服务   │     8790 导播端口          │   ├─ CtlModel 连接/状态     │
│   ├─ PcHome    提词窗口      │  ──────────────────────→  │   ├─ ControllerShell 遥控    │
│   └─ Win       user32 FFI   │       UDP 41234 发现       │   └─ NativeAsr MethodChannel│
└─────────────────────────────┘                            └────────────────────────────┘
```

## 两个入口

| 入口 | 文件 | 用途 |
| --- | --- | --- |
| `lib/main.dart` | 转调 `pc.main()` | `flutter run` / `flutter build windows` 的默认入口 |
| `lib/pc/main_pc.dart` | PC 提词端 | 启动 `PcServer`、置顶右半屏窗口、挂 `PcHome` |
| `lib/controller/main_controller.dart` | 手机控制端 | 初始化 `CtlModel`，自动发现并连接 PC |

Android 构建必须显式指定 `--target lib/controller/main_controller.dart`，否则默认打进 PC 入口。

## 状态权威在 PC

`PcServer` 持有唯一的 `TpState`。控制端不发“我要滚到 20%”这种本地状态，而是发指令或比例，由服务端计算后通过 SSE 回推：

```
手机操作 → POST /api/cmd → applyCmd 修改 TpState
                              ├─ broadcast('state', …)
                              └─ _seek() → broadcast('seek', …)
                                            ↓
                              PC 窗口滚动 + 手机进度条同步
```

这样做的原因：

- 两端字号、字重、镜像、主题必须一致，不能各算各的
- PC 窗口自己滚动（自动播放）时也要让手机进度跟上，统一由 `setLocalProgress` 广播 `progress`
- 断线重连后手机拉一次 `/api/state` 就能完全恢复，不需要补事件

`TpState` 的关键字段：`text/textRev`、`playing`、`speed`、`font/line/face/weight`、`mirrorH/mirrorV`、`progress`、`md`、`maskOn/maskX/maskY/maskW/maskH`、`cues/cueMulti`、`asrOn/asrFollow/asrText`、`themeMode`。

## 端口与发现

- 主端口从 `8787` 起，被占用则 +12 顺延；导播端口从 `8790` 起顺延，且跳过主端口
- 实际端口写进 `/api/info` 和 UDP 广播载荷，控制端不假设默认端口
- UDP `41234` 是固定发现端口：
  - 控制端每 2 s 单播 `TP-DISCOVER-V1` 到广播地址
  - PC 收到后**单播回 41234**，不能回查询源端口（源端口是随机的，控制端收不到）
  - PC 每 3 s 向 `255.255.255.255:41234` 广播自身，作为补充
- 控制端 9 s 没有新广播就移除设备

## HTTP 接口

完整表见 [API.md](API.md)，实现都在 `lib/pc/pc_server.dart` 的 `_handle`：

- `/api/info`、`/api/state`、`/api/cmd`、`/api/progress`
- `/api/cue`、`/api/cue/remove`（导播端口也能调）
- `/api/scripts`、`/api/scripts/open`、`/api/scripts/delete`
- `/api/asr`
- `/events` SSE：`state` / `seek` / `cue` / `progress` / `asr`

服务端给所有响应加 CORS 头，浏览器脚本可以直接调。

## 离线语音跟随链路

```
AudioRecord 16k / mono / PCM16
   ↓
sherpa-onnx OnlineRecognizer（流式 zipformer zh int8，modified_beam_search，beam=4）
   ↓ partial / final
MethodChannel 'tp/asr' → NativeAsr.events
   ↓ 限流（partial 最快 450 ms 一次）
CtlModel.sendAsr → POST /api/asr
   ↓
matchScript（精确匹配 → LCS 模糊匹配）
   ↓ 命中
_seek(ratio) + 高亮区间 + SSE 回推
```

匹配实现在 `lib/shared/asr.dart`：

- 先做标点/空白归一化，精确子串匹配
- 未命中时用 LCS 模糊匹配，二元组粗筛候选，限制探测数量，首尾字命中加分
- 返回 `{start, end, ratio, score}`；`score` 低于阈值视作未命中，保留上次高亮，避免乱跳

## Markdown 与排版

`lib/shared/md.dart` 是自写的轻量解析器，支持标题、段落、表格、列表、引用、分隔线。每个块都记录 `srcStart/srcEnd`（在原始稿件中的字符区间），ASR 命中后按字符区间折算成滚动比例，并给对应块加高亮。

排版用 `MdView` 渲染；字号、行高、字重由 `TpState` 驱动，字重走 `FontVariation('wght', …)`，不是只取整百的 `FontWeight`。

## 字体与主题

- `assets/fonts/SourceHanSansCN-VF.ttf`：思源黑体可变字体，`fontFamily: 'SourceHanSansVF'`
- `TpStyle` 同时给 `fontWeight`（兜底）和 `fontVariations`（真实可变轴）
- `TpColors` 用 getter + `TpColors.adopt(light)` 切换；`TpBrightness` 包在 `MaterialApp.builder` 里，按当前 Theme 亮度决定调色板
- 主题模式 `system/light/dark` 存在 `TpState`，两端通过 SSE 同步

## 持久化

| 内容 | 位置 | 实现 |
| --- | --- | --- |
| 提词状态 | `%APPDATA%\Teleprompter\state.json` | `TpStore` |
| 稿件库 | `%APPDATA%\Teleprompter\scripts\*.md` | `TpScriptLib`，文件名即 id，标题取首行 |
| 手机连接 | 不持久化 | 每次靠 UDP 自动发现，手动 IP 需重填 |

## Windows 置顶

`lib/pc/win32.dart` 直接调 `user32.dll`：

- `FindWindowW` 找到当前进程窗口
- `SetWindowPos` 置顶 / 右半屏定位
- `GetSystemMetrics` 取主屏尺寸
- `SetWindowTextW` 改标题显示端口

不引入窗口管理插件，原因是本机没开 Windows 开发者模式，Flutter 插件建符号链接会失败。

## 模块职责

| 文件 | 职责 |
| --- | --- |
| `lib/pc/pc_server.dart` | 状态权威、HTTP/SSE、UDP 广播、稿件库接口、ASR 定位 |
| `lib/pc/pc_app.dart` | 提词窗口、滚动/高亮、工具条、屏蔽区、导播横幅、Markdown 渲染 |
| `lib/pc/win32.dart` | user32 FFI：置顶、半屏、标题 |
| `lib/pc/main_pc.dart` | PC 启动与窗口绑定 |
| `lib/controller/ctl_model.dart` | 发现、连接、SSE 订阅、指令、ASR 上送 |
| `lib/controller/controller_app.dart` | 遥控页 / 导播页 UI、手势、提醒编辑 |
| `lib/controller/asr_native.dart` | `tp/asr` MethodChannel 封装 |
| `lib/shared/tp_protocol.dart` | 常量、`TpState`、`Cue`、`TpTarget`、局域网地址 |
| `lib/shared/tp_client.dart` | 控制端 HTTP/SSE 客户端、`CuePack` |
| `lib/shared/tp_discovery.dart` | UDP 广播与发现 |
| `lib/shared/asr.dart` | 识别文本与稿件的两级匹配 |
| `lib/shared/md.dart` | Markdown 解析 + 渲染 |
| `lib/shared/theme.dart` | 调色板、可变字重、亮暗切换 |
| `lib/shared/script_lib.dart` | 稿件库文件读写 |
| `lib/shared/store.dart` | `state.json` 读写 |

## 不变量

- 比例参数一律 0–1，服务端负责 `clamp`
- 端口以运行结果为准，任何地方不得硬编码 8787/8790 当实际端口
- 版本号三处一致：`pubspec.yaml`、`TpConst.version`、`/api/info` 与发现载荷
- 控制端只读状态，所有修改必须经过 `/api/cmd`、`/api/progress`、`/api/asr` 或 `/api/cue`
