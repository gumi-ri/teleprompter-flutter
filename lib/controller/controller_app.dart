import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../shared/theme.dart';
import '../shared/tp_protocol.dart';
import 'ctl_model.dart';

class ControllerShell extends StatelessWidget {
  const ControllerShell({super.key, required this.model});

  final CtlModel model;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: model,
        builder: (context, _) => MaterialApp(
          title: '提词器控制端',
          debugShowCheckedModeBanner: false,
          theme: tpTheme(light: true),
          darkTheme: tpTheme(),
          themeMode: tpThemeMode(model.st?.themeMode ?? 'system'),
          builder: (context, child) => TpBrightness(child: child),
          home: CtlHome(model: model),
        ),
      );
}

class CtlHome extends StatefulWidget {
  const CtlHome({super.key, required this.model});

  final CtlModel model;

  @override
  State<CtlHome> createState() => _CtlHomeState();
}

class _CtlHomeState extends State<CtlHome> {
  CtlModel get m => widget.model;

  Future<void> _manualAdd() async {
    final host = TextEditingController(text: '192.168.1.');
    final port = TextEditingController(text: '${TpConst.port}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TpColors.surfaceHigh,
        title: Text('手动连接', style: TextStyle(fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: host,
              decoration: InputDecoration(labelText: '电脑 IP'),
              keyboardType: TextInputType.number,
            ),
            SizedBox(height: 8),
            TextField(
              controller: port,
              decoration: InputDecoration(labelText: '端口（默认 8787）'),
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('连接')),
        ],
      ),
    );
    if (ok == true) {
      m.connect(TpTarget(
        host: host.text.trim(),
        port: int.tryParse(port.text.trim()) ?? TpConst.port,
        directorPort: TpConst.directorPort,
        name: '手动',
        manual: true,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    // 依赖 Theme：系统主题一变，整页重建并换成对应调色板
    TpColors.adopt(Theme.of(context).brightness == Brightness.light);
    return AnimatedBuilder(
      animation: m,
      builder: (context, _) {
        final st = m.st;
        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                Icon(Icons.campaign_rounded, size: 24),
                SizedBox(width: 8),
                Text('提词器', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
              ],
            ),
            actions: [
              _statusChip(),
              PopupMenuButton<String>(
                tooltip: '主题',
                icon: Icon(
                  (st?.themeMode ?? 'system') == 'light'
                      ? Icons.light_mode_rounded
                      : ((st?.themeMode ?? 'system') == 'dark'
                          ? Icons.dark_mode_rounded
                          : Icons.brightness_auto_rounded),
                ),
                onSelected: (v) => m.send({'cmd': 'theme', 'value': v}),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'system', child: Text('主题：跟随系统${(st?.themeMode ?? 'system') == 'system' ? ' ✓' : ''}')),
                  PopupMenuItem(value: 'light', child: Text('主题：亮色${st?.themeMode == 'light' ? ' ✓' : ''}')),
                  PopupMenuItem(value: 'dark', child: Text('主题：暗色${st?.themeMode == 'dark' ? ' ✓' : ''}')),
                ],
              ),
              IconButton(onPressed: _manualAdd, icon: Icon(Icons.add_link_rounded), tooltip: '手动连接'),
              SizedBox(width: 6),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                _deviceBar(),
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: SegmentedButton<CtlMode>(
                    segments: [
                      ButtonSegment(value: CtlMode.remote, icon: Icon(Icons.tune_rounded), label: Text('遥控')),
                      ButtonSegment(value: CtlMode.director, icon: Icon(Icons.campaign_outlined), label: Text('导播')),
                    ],
                    selected: {m.mode},
                    onSelectionChanged: (v) => m.setMode(v.first),
                    style: SegmentedButton.styleFrom(
                      minimumSize: Size(0, 52),
                      backgroundColor: TpColors.surface,
                      selectedBackgroundColor: TpColors.primary,
                      selectedForegroundColor: Colors.white,
                    ),
                  ),
                ),
                if (!m.connected && m.error != null)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Icon(Icons.wifi_off_rounded, size: 18, color: TpColors.amber),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            m.error!,
                            style: TextStyle(color: TpColors.textDim, fontSize: 13),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: m.mode == CtlMode.remote
                      ? _RemoteView(model: m, st: st)
                      : _DirectorView(model: m),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _statusChip() {
    final on = m.connected;
    return Container(
      margin: EdgeInsets.only(right: 4),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: (on ? TpColors.ok : TpColors.amber).withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: (on ? TpColors.ok : TpColors.amber).withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          Icon(on ? Icons.check_circle : Icons.search, size: 15, color: on ? TpColors.ok : TpColors.amber),
          SizedBox(width: 5),
          Text(
            on ? '已连接' : '发现中',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: on ? TpColors.ok : TpColors.amber,
            ),
          ),
        ],
      ),
    );
  }

  Widget _deviceBar() {
    final list = m.targets;
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 16),
        children: [
          Center(
            child: Text(
              list.isEmpty ? '局域网内没发现提词器，点右上角手动连' : '发现 ${list.length} 台',
              style: TextStyle(color: TpColors.textDim, fontSize: 13),
            ),
          ),
          SizedBox(width: 8),
          for (final t in list)
            Padding(
              padding: EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(t.name.isEmpty ? t.host : t.name),
                selected: m.target?.key == t.key,
                onSelected: (_) => m.connect(t),
                avatar: Icon(
                  m.target?.key == t.key && m.connected ? Icons.smartphone : Icons.computer_rounded,
                  size: 18,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------- 遥控 ----------------
class _RemoteView extends StatefulWidget {
  const _RemoteView({required this.model, required this.st});

  final CtlModel model;
  final TpState? st;

  @override
  State<_RemoteView> createState() => _RemoteViewState();
}

class _RemoteViewState extends State<_RemoteView> {
  double? _dragValue;
  double? _weightDrag;
  final TextEditingController _text = TextEditingController();
  final TextEditingController _asr = TextEditingController();

  CtlModel get m => widget.model;
  TpState? get st => widget.st;

  @override
  void dispose() {
    _text.dispose();
    _asr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = st;
    final progress = (_dragValue ?? s?.progress ?? 0.0).toDouble();
    final weight = (_weightDrag ?? s?.weight ?? TpFont.wDefault).toDouble().clamp(TpFont.wMin, TpFont.wMax);
    final spaced = s == null ? 0 : s.text.replaceAll(RegExp(r'\s'), '').length;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${(progress * 100).round()}%',
                      style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900),
                    ),
                    SizedBox(width: 8),
                    Text('$spaced 字', style: TextStyle(color: TpColors.textDim, fontSize: 14)),
                    Spacer(),
                    Text(
                      (progress * 100).toStringAsFixed(0),
                      style: TextStyle(color: TpColors.textDim, fontSize: 13),
                    ),
                  ],
                ),
                Slider(
                  value: progress.clamp(0.0, 1.0),
                  onChanged: s == null
                      ? null
                      : (v) {
                          setState(() => _dragValue = v);
                        },
                  onChangeEnd: s == null
                      ? null
                      : (v) {
                          setState(() => _dragValue = null);
                          m.seekRatio(v);
                        },
                ),
                Text(
                  '拖动进度条直接定位；播放时进度实时回传',
                  style: TextStyle(color: TpColors.textDim, fontSize: 12),
                ),
                SizedBox(height: 6),
              ],
            ),
          ),
        ),
        SizedBox(height: 12),
        SizedBox(
          height: 92,
          child: FilledButton(
            onPressed: s == null ? null : () => m.send({'cmd': 'toggle'}),
            style: FilledButton.styleFrom(
              backgroundColor: (s?.playing ?? false) ? TpColors.surfaceHigh : TpColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  (s?.playing ?? false) ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 40,
                  color: (s?.playing ?? false) ? TpColors.amber : Colors.white,
                ),
                SizedBox(width: 10),
                Text(
                  (s?.playing ?? false) ? '暂停' : '播放',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 3,
                    color: (s?.playing ?? false) ? TpColors.amber : Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _HoldButton(model: m, dir: -1, icon: Icons.keyboard_arrow_up_rounded, label: '按住向上')),
            SizedBox(width: 10),
            Expanded(child: _HoldButton(model: m, dir: 1, icon: Icons.keyboard_arrow_down_rounded, label: '按住向下')),
          ],
        ),
        SizedBox(height: 12),
        Card(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(
              children: [
                _stepper(
                  title: '速度',
                  value: '${(s?.speed ?? 56).round()} px/s',
                  onMinus: () => m.send({'cmd': 'speed', 'delta': -6}),
                  onPlus: () => m.send({'cmd': 'speed', 'delta': 6}),
                ),
                Divider(height: 1, color: TpColors.line),
                _stepper(
                  title: '字号',
                  value: '${(s?.font ?? 64).round()} px',
                  onMinus: () => m.send({'cmd': 'font', 'delta': -4}),
                  onPlus: () => m.send({'cmd': 'font', 'delta': 4}),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 12),
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text('字体', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Spacer(),
                    Text(
                      (s?.face ?? 'vf') == 'vf' ? TpFont.vfLabel : TpFont.sysLabel,
                      style: TextStyle(color: TpColors.amber, fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'vf', label: Text('思源黑体 VF')),
                    ButtonSegment(value: 'sys', label: Text('系统默认')),
                  ],
                  selected: {s?.face ?? 'vf'},
                  showSelectedIcon: false,
                  onSelectionChanged: s == null ? null : (v) => m.send({'cmd': 'face', 'value': v.first}),
                  style: SegmentedButton.styleFrom(
                    backgroundColor: TpColors.surfaceHigh,
                    selectedBackgroundColor: TpColors.primary,
                    selectedForegroundColor: Colors.white,
                    minimumSize: Size(0, 46),
                    textStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                ),
                SizedBox(height: 8),
                Row(
                  children: [
                    Text('字重', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    SizedBox(width: 8),
                    Text('无级 100–900', style: TextStyle(color: TpColors.textDim, fontSize: 12)),
                    Spacer(),
                    Text(
                      '${weight.round()}',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: TpColors.amber),
                    ),
                  ],
                ),
                Slider(
                  value: weight,
                  min: TpFont.wMin,
                  max: TpFont.wMax,
                  divisions: 800,
                  label: '${weight.round()}',
                  onChanged: s == null ? null : (v) => setState(() => _weightDrag = v),
                  onChangeEnd: s == null
                      ? null
                      : (v) {
                          setState(() => _weightDrag = null);
                          m.send({'cmd': 'weight', 'value': v.round()});
                        },
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilterChip(
              avatar: Icon(Icons.flip_rounded, size: 18),
              label: Text('水平镜像'),
              selected: s?.mirrorH ?? false,
              onSelected: (_) => m.send({'cmd': 'mirrorH'}),
            ),
            FilterChip(
              avatar: Icon(Icons.flip_camera_android_rounded, size: 18),
              label: Text('垂直翻转'),
              selected: s?.mirrorV ?? false,
              onSelected: (_) => m.send({'cmd': 'mirrorV'}),
            ),
            FilterChip(
              avatar: Icon(Icons.article_outlined, size: 18),
              label: Text('Markdown'),
              selected: s?.md ?? true,
              onSelected: (_) => m.send({'cmd': 'md', 'value': !(s?.md ?? true)}),
            ),
          ],
        ),
        SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => m.send({'cmd': 'top'}),
                icon: Icon(Icons.vertical_align_top_rounded),
                label: Text('回到开头'),
              ),
            ),
            SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => m.send({'cmd': 'bottom'}),
                icon: Icon(Icons.vertical_align_bottom_rounded),
                label: Text('跳到结尾'),
              ),
            ),
          ],
        ),
        SizedBox(height: 12),
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('文稿推送', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Spacer(),
                    Text('${_text.text.length} 字', style: TextStyle(color: TpColors.textDim, fontSize: 12)),
                  ],
                ),
                SizedBox(height: 8),
                TextField(
                  controller: _text,
                  minLines: 4,
                  maxLines: 8,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 15, height: 1.5),
                  decoration: InputDecoration(
                    hintText: '粘贴 Markdown 文稿，推送到提词窗口（同时写入本地）',
                    border: OutlineInputBorder(),
                  ),
                ),
                SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      final t = _text.text.trim();
                      if (t.isEmpty) return;
                      m.send({'cmd': 'text', 'text': t});
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已推送，提词窗口回到开头并暂停')),
                      );
                    },
                    icon: Icon(Icons.send_rounded),
                    label: Text('推送到提词窗口'),
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 12),
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.mic_rounded, size: 22, color: TpColors.amber),
                    SizedBox(width: 8),
                    Text('语音跟随 ASR', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Spacer(),
                    Text(
                      m.asrStatus,
                      style: TextStyle(color: TpColors.textDim, fontSize: 12),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: s?.asrOn ?? false,
                  onChanged: s == null ? null : (v) => m.setAsr(v),
                  title: Text('开启语音跟随（离线识别）', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    m.asrUnavailable ? '离线识别引擎不可用，可用下方手动输入定位' : '手机本地识别，不依赖小米/系统语音服务',
                    style: TextStyle(fontSize: 12, color: TpColors.textDim),
                  ),
                ),
                if (m.asrDiag.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(left: 2, bottom: 6),
                    child: Text(
                      m.asrDiag,
                      style: TextStyle(fontSize: 11, color: TpColors.textDim, height: 1.35),
                    ),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: s?.asrFollow ?? true,
                  onChanged: s == null ? null : (v) => m.setAsrFollow(v),
                  title: Text('自动滚动', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  subtitle: Text('关掉只做高亮，不跟着滚', style: TextStyle(fontSize: 12, color: TpColors.textDim)),
                ),
                if (m.asrText.isNotEmpty)
                  Container(
                    margin: EdgeInsets.only(top: 4, bottom: 8),
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: TpColors.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.graphic_eq_rounded, size: 18, color: TpColors.amber),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            m.asrText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _asr,
                        style: TextStyle(fontSize: 14),
                        decoration: InputDecoration(
                          hintText: '手动贴一句刚说的话，也能定位',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        final t = _asr.text.trim();
                        if (t.isEmpty) return;
                        m.sendAsr(t);
                        _asr.clear();
                        setState(() {});
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('已发送定位')),
                        );
                      },
                      style: FilledButton.styleFrom(minimumSize: Size(0, 46)),
                      child: Text('定位'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 12),
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.folder_open_rounded, size: 22, color: TpColors.amber),
                    SizedBox(width: 8),
                    Text('稿件库', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Spacer(),
                    IconButton(
                      tooltip: '刷新',
                      onPressed: m.refreshScripts,
                      icon: Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                if (m.scripts.isEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: 2, bottom: 6),
                    child: Text(
                      '还没拉到稿件。PC 端「稿件库」里保存过的稿子会出现在这里',
                      style: TextStyle(color: TpColors.textDim, fontSize: 12.5),
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final sc in m.scripts)
                        ActionChip(
                          avatar: Icon(Icons.description_outlined, size: 16),
                          label: Text(
                            sc['title'].toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () {
                            m.openScript(sc['id'].toString());
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('已在提词窗口载入：${sc['title']}')),
                            );
                          },
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _stepper({
    required String title,
    required String value,
    required VoidCallback onMinus,
    required VoidCallback onPlus,
  }) => Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(width: 64, child: Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
            Spacer(),
            IconButton.filledTonal(onPressed: onMinus, icon: Icon(Icons.remove_rounded)),
            SizedBox(
              width: 96,
              child: Text(
                value,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: TpColors.amber),
              ),
            ),
            IconButton.filledTonal(onPressed: onPlus, icon: Icon(Icons.add_rounded)),
          ],
        ),
      );
}

class _HoldButton extends StatefulWidget {
  const _HoldButton({required this.model, required this.dir, required this.icon, required this.label});

  final CtlModel model;
  final int dir;
  final IconData icon;
  final String label;

  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton> {
  Timer? _timer;
  bool _down = false;

  void _press(PointerDownEvent e) {
    setState(() => _down = true);
    widget.model.send({'cmd': 'nudge', 'dir': widget.dir});
    _timer?.cancel();
    _timer = Timer.periodic(Duration(milliseconds: 800), (_) {
      widget.model.send({'cmd': 'nudge', 'dir': widget.dir});
    });
  }

  void _release() {
    _timer?.cancel();
    _timer = null;
    if (!_down) return;
    setState(() => _down = false);
    widget.model.send({'cmd': 'nudge', 'dir': 0});
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _press,
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedContainer(
        duration: Duration(milliseconds: 120),
        height: 92,
        decoration: BoxDecoration(
          color: _down ? TpColors.primary : TpColors.surfaceHigh,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _down ? TpColors.primary : TpColors.line),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(widget.icon, size: 30, color: _down ? Colors.white : TpColors.amber),
            Text(
              widget.label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: _down ? Colors.white : TpColors.text,
              ),
            ),
            Text(
              '松开即停',
              style: TextStyle(fontSize: 11, color: _down ? Colors.white70 : TpColors.textDim),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- 导播 ----------------
class _DirectorView extends StatefulWidget {
  const _DirectorView({required this.model});

  final CtlModel model;

  @override
  State<_DirectorView> createState() => _DirectorViewState();
}

class _DirectorViewState extends State<_DirectorView> {
  final TextEditingController _ctrl = TextEditingController();

  /// 0..3 -> 5 秒 / 15 秒 / 1 分 / 常驻
  static const List<int> _durSec = [5, 15, 60, 0];
  static const List<String> _durLabel = ['5 秒', '15 秒', '1 分', '常驻'];
  int _durIdx = 1;

  static const List<String> _presets = [
    '加快一点',
    '放慢一点',
    '看镜头',
    '微笑一点',
    '还有 30 秒',
    '跳过这一条',
    '声音大一点',
    '卡住了，重来',
  ];

  CtlModel get m => widget.model;

  @override
  Widget build(BuildContext context) {
    final cues = m.cues
        .where((c) => c.text.isNotEmpty && (c.duration <= 0 || c.remainingMs > 0))
        .toList();
    final online = m.connected;
    final dur = _durLabel[_durIdx];
    final durSec = _durSec[_durIdx];

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('导播提醒', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                SizedBox(height: 4),
                Text(
                  '先选显示时长，再点发送；红底白字浮在提词窗口顶部，不影响滚动',
                  style: TextStyle(color: TpColors.textDim, fontSize: 13),
                ),
                SizedBox(height: 12),
                TextField(
                  controller: _ctrl,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    hintText: '输入一句提醒…',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _send(),
                ),
                SizedBox(height: 8),
                Row(
                  children: [
                    Text('显示时长', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    Spacer(),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: TpColors.cue.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        dur,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: TpColors.amber),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _durIdx.toDouble(),
                  min: 0,
                  max: 3,
                  divisions: 3,
                  label: dur,
                  onChanged: (v) => setState(() => _durIdx = v.round()),
                ),
                Row(
                  children: [
                    for (var i = 0; i < 4; i++)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: i == 3 ? 0 : 6),
                          child: OutlinedButton(
                            onPressed: () => setState(() => _durIdx = i),
                            style: OutlinedButton.styleFrom(
                              minimumSize: Size(0, 42),
                              padding: EdgeInsets.zero,
                              backgroundColor:
                                  _durIdx == i ? TpColors.amber.withValues(alpha: 0.18) : null,
                              side: BorderSide(
                                color: _durIdx == i ? TpColors.amber : TpColors.line,
                              ),
                            ),
                            child: Text(
                              _durLabel[i],
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: _durIdx == i ? TpColors.amber : TpColors.text,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in _presets)
                      ActionChip(
                        label: Text(p),
                        onPressed: () {
                          _ctrl.text = p;
                          _send();
                        },
                      ),
                  ],
                ),
                SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => _send(),
                  icon: Icon(Icons.send_rounded),
                  label: Text(durSec == 0 ? '发送并常驻' : '发送 · $dur'),
                  style: FilledButton.styleFrom(
                    minimumSize: Size(0, 60),
                    textStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                ),
                SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: m.cueMulti,
                  onChanged: (v) => m.setCueMulti(v),
                  title: Text('多条提醒模式', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    '开启后新提醒叠加悬浮，最多 6 条，各自倒计时、可逐条点掉',
                    style: TextStyle(fontSize: 12.5, color: TpColors.textDim),
                  ),
                  secondary: Icon(
                    m.cueMulti ? Icons.layers_rounded : Icons.layers_outlined,
                    color: m.cueMulti ? TpColors.amber : TpColors.textDim,
                  ),
                ),
                Divider(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: () {
                      _ctrl.clear();
                      m.clearCue();
                    },
                    icon: Icon(Icons.close_rounded),
                    label: Text('清除全部提醒'),
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 12),
        Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('当前悬浮', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    SizedBox(width: 8),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: cues.isEmpty ? TpColors.surfaceHigh : TpColors.cue,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${cues.length}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: cues.isEmpty ? TpColors.textDim : Colors.white,
                        ),
                      ),
                    ),
                    Spacer(),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: (online ? TpColors.ok : TpColors.amber).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        online ? '提词窗口在线' : '离线',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: online ? TpColors.ok : TpColors.amber,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 10),
                if (cues.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 18),
                    decoration: BoxDecoration(
                      color: TpColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '（没有正在显示的提醒）',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: TpColors.textDim),
                    ),
                  )
                else
                  for (final c in cues.reversed)
                    Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Container(
                        decoration: BoxDecoration(
                          color: TpColors.cue.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                          border: Border(left: BorderSide(color: TpColors.cue, width: 4)),
                        ),
                        padding: EdgeInsets.fromLTRB(12, 8, 4, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.text,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  height: 1.3,
                                ),
                              ),
                            ),
                            SizedBox(width: 8),
                            Container(
                              padding: EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: c.duration == 0 ? TpColors.amber : TpColors.cue,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                c.duration == 0 ? '常驻' : '${(c.remainingMs / 1000).ceil()}s',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                  color: c.duration == 0 ? TpColors.bg : Colors.white,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '关掉这条',
                              onPressed: () => m.dropCue(c.id),
                              icon: Icon(Icons.close_rounded, size: 20),
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _send() {
    final t = _ctrl.text.trim();
    if (t.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('先写点内容再发')));
      return;
    }
    final seconds = _durSec[_durIdx];
    m.cueText(t, seconds * 1000);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          seconds == 0
              ? '已常驻显示：$t'
              : '已发出（$seconds 秒）：$t${m.cueMulti ? '（多条模式）' : ''}',
        ),
      ),
    );
  }
}
