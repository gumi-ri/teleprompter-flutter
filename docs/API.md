# 协议与 API

PC 提词端内嵌 HTTP + SSE 服务，手机控制端和外部脚本都走这套接口。

## 端口

- 主端口从 **8787** 起，被占用则 +12 顺延（8799、8811…）
- 导播端口从 **8790** 起，同样顺延
- 局域网发现固定 **UDP 41234**
- 广播载荷里的 `port` / `directorPort` 是实际端口，不是默认值

## 接口

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/api/info` | `{port, directorPort, lan[], peers, version, name}` |
| GET | `/api/state` | 完整状态 |
| POST | `/api/cmd` | 指令，见下表 |
| POST | `/api/progress` | `{ratio}`，控制端拖进度条用 |
| GET | `/events` | SSE：`state` / `seek` / `cue` / `progress` / `asr` |
| GET/POST | `/api/cue` | 导播提醒 `{text, duration}`，duration 毫秒，0 = 常驻；两个端口都能调 |
| POST | `/api/cue/remove` | `{id}` 关掉某一条 |
| GET/POST | `/api/scripts` | 稿件库列表 / 保存 `{title, text, id?}` |
| POST | `/api/scripts/open` | `{id}` 载入稿件（回开头并暂停） |
| POST | `/api/scripts/delete` | `{id}` 删除 |
| POST | `/api/asr` | `{text}` 识别文本，自动定位 + 跟随；返回 `hit{start,end,ratio,score,text}`，未命中时 `hit=null` |

## `/api/cmd` 指令

| cmd | 参数 | 作用 |
| --- | --- | --- |
| `toggle` / `play` / `pause` | — | 播放暂停 |
| `speed` | `{delta}` | 速度 ±，范围 5–600 px/s |
| `font` | `{delta}` | 字号 ±，范围 18–260 px |
| `line` | `{delta}` | 行高 ±，范围 0.9–3 |
| `mirrorH` / `mirrorV` | — | 水平镜像 / 垂直翻转 |
| `seek` | `{ratio}` 0–1 | 定位 |
| `top` / `bottom` | — | 回开头（并暂停）/ 跳结尾 |
| `text` | `{text}` | 换稿，回到开头并暂停 |
| `nudge` | `{dir}` -1/0/1 | 按住上下滚动，220 px/s；2.6 s 无心跳自动停 |
| `md` | `{value}` | Markdown 排版开关 |
| `face` | `{value}` `vf`/`sys` | 字体族：内置思源黑体 VF / 系统字体 |
| `weight` | `{value}` 100–900 | 无级可变字重（浮点可用，内部夹紧） |
| `cueMulti` | `{value}`，可省略 | 多条提醒模式；省略即取反 |
| `mask` | `{value:{x,y,w,h,on}}` 或 `{on}` | 相机屏蔽区，几何 0–1 归一化 |
| `asr` | `{value}`，可省略 | 语音跟随总开关（关掉清高亮） |
| `asrFollow` | `{value}`，可省略 | 是否自动滚到识别位置 |
| `theme` | `{value}` system/light/dark，可省略 | 主题；省略即循环 |

## 示例

```bash
curl "http://192.168.1.10:8787/api/info"
curl -X POST "http://192.168.1.10:8787/api/cmd" -H "Content-Type: application/json" -d "{\"cmd\":\"toggle\"}"
curl -X POST "http://192.168.1.10:8790/api/cue" -H "Content-Type: application/json" -d "{\"text\":\"看镜头\",\"duration\":15000}"
curl -X POST "http://192.168.1.10:8787/api/asr" -H "Content-Type: application/json" -d "{\"text\":\"同一个局域网会自动发现这台电脑\"}"
```

## 局域网自动发现

- UDP **41234**：手机每 2 s 发 `TP-DISCOVER-V1`，PC 收到后**单播回 41234**（不是回查询源端口，否则控制端收不到）
- PC 每 3 s 向 `255.255.255.255:41234` 广播自身，作为补充路径
- 载荷：`{"tp":"teleprompter","name":"<计算机名>","port":8787,"directorPort":8790,"ver":"2.5.2"}`
- 手机端 9 s 没新广播就移除设备；自动发现失败时右上角可手动填 IP + 端口
- Windows 防火墙需放行 `teleprompter.exe` 与 UDP 41234

## 使用流程

1. 双击 `dist\pc\teleprompter.exe`，窗口落在右半屏并置顶，正文按 Markdown 排版
2. 手机装 Release 里的 `Teleprompter-2.5.2-android.apk`（本地构建产物在 `dist\apk\提词器控制端-2.5.2.apk`），同一 Wi‑Fi 打开，顶部自动出现这台电脑
3. 遥控页：播放 / 速度 / 字号 / 进度 / 按住上下 / 镜像 / 推稿 / Markdown 开关 / 稿件库 / 语音跟随
4. 导播页：先选显示时长（5 秒 / 15 秒 / 1 分 / 常驻）→ 输入或点常用短语 → 发送；提词窗口顶部浮出红底白字横幅，带剩余秒数，点一下关闭
5. 电视直播：PC 端把「相机屏蔽区」拖到镜头遮挡位置；控制端打开「语音跟随」，手机放主播附近，说到哪滚到哪并高亮当前段
6. 主题：工具条月亮/太阳按钮或「更多 → 主题」切换「跟随系统 / 亮色 / 暗色」，两端同步

PC 快捷键：`空格` 播放暂停 · `↑/↓` 速度 ±4 · `←/→` 前后 4% · `Home/End` 开头结尾。
