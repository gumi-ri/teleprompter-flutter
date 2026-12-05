import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../shared/md.dart';
import '../shared/script_lib.dart';
import '../shared/theme.dart';
import '../shared/tp_protocol.dart';
import 'pc_server.dart';
import 'win32.dart';

class PcHome extends StatefulWidget {
  const PcHome({super.key, required this.server});

  final PcServer server;

  @override
  State<PcHome> createState() => _PcHomeState();
}

class _PcHomeState extends State<PcHome> with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  late Ticker _ticker;

  MdDoc _doc = MdDoc.parse('');
  double _offset = 0;
  double _max = 0;
  Duration? _lastTick;
  int _lastRev = -1;
  int _lastSeek = -1;
  int _lastReport = 0;

  /// 当前悬浮的导播提醒（多条模式可叠）
  final List<Cue> _cues = [];
  final Map<int, Timer> _cueTimers = {};
  int _nudgeDir = 0;
  int _nudgeDeadline = 0;

  bool _onTop = true;

  PcServer get s => widget.server;

  @override
  void initState() {
    super.initState();
    s.addListener(_sync);
    _sync();
    _ticker = createTicker(_tick);
    _ticker.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (s.fontIsFirstRun) {
        final w = MediaQuery.sizeOf(context).width;
        s.applyCmd({'cmd': 'font', 'delta': (w / 17 - s.st.font).round()});
      }
      _jump(s.st.progress);
    });
  }

  @override
  void dispose() {
    for (final t in _cueTimers.values) {
      t.cancel();
    }
    _cueTimers.clear();
    _cueSecond?.cancel();
    s.removeListener(_sync);
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ---------- 与后端同步 ----------
  void _sync() {
    final st = s.st;
    if (st.textRev != _lastRev) {
      _lastRev = st.textRev;
      _doc = MdDoc.parse(st.text);
      _offset = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) => _jump(0));
      if (mounted) setState(() {});
    }
    if (s.seekStamp != _lastSeek) {
      _lastSeek = s.seekStamp;
      WidgetsBinding.instance.addPostFrameCallback((_) => _jump(st.progress));
    }
    _syncCues(st);
    if (st.nudge != 0) {
      _nudgeDir = st.nudge;
      _nudgeDeadline = DateTime.now().millisecondsSinceEpoch + 2600;
    } else {
      _nudgeDir = 0;
    }
    if (mounted) setState(() {});
  }

  /// 和服务器上的提醒列表对齐：新增的挂上本地定时器（到点精确消失），被撤掉的同步移除
  void _syncCues(TpState st) {
    final ids = <int>{for (final c in st.cues) c.id};
    final gone = _cues.where((c) => !ids.contains(c.id)).toList();
    for (final c in gone) {
      _cueTimers.remove(c.id)?.cancel();
      _cues.remove(c);
    }
    for (final c in st.cues) {
      if (_cues.any((e) => e.id == c.id)) continue;
      _cues.add(c);
      if (c.duration > 0) {
        _cueTimers[c.id] = Timer(Duration(milliseconds: c.remainingMs), () {
          _cueTimers.remove(c.id);
          if (mounted) setState(() => _cues.removeWhere((e) => e.id == c.id));
        });
      }
    }
    // 保持与服务器同序（旧→新）
    _cues.sort((a, b) => a.id.compareTo(b.id));
    _syncCueSecond();
  }

  /// 有倒计时提醒时每秒刷一次，让横幅上的秒数走起来
  Timer? _cueSecond;

  void _syncCueSecond() {
    final need = _cues.any((c) => c.duration > 0);
    if (need && _cueSecond == null) {
      _cueSecond = Timer.periodic(Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!need && _cueSecond != null) {
      _cueSecond!.cancel();
      _cueSecond = null;
    }
  }

  void _jump(double ratio) {
    if (!_scroll.hasClients) return;
    _max = _scroll.position.maxScrollExtent;
    final target = (_max * (ratio.isNaN ? 0 : ratio)).clamp(0.0, _max);
    _offset = target;
    _scroll.jumpTo(target);
  }

  // ---------- 帧驱动 ----------
  void _tick(Duration elapsed) {
    final last = _lastTick;
    _lastTick = elapsed;
    if (last == null) return;
    final dt = (elapsed - last).inMicroseconds / 1e6;
    if (!_scroll.hasClients || dt <= 0) return;
    _max = _scroll.position.maxScrollExtent;

    var delta = 0.0;
    if (s.st.playing) delta += s.st.speed * dt;
    if (_nudgeDir != 0 && DateTime.now().millisecondsSinceEpoch < _nudgeDeadline) {
      delta += _nudgeDir * 220 * dt;
    }
    if (delta == 0) return;

    final next = (_offset + delta).clamp(0.0, _max);
    if (next != _offset) {
      _offset = next;
      _scroll.jumpTo(next);
    }
    if (s.st.playing && _max > 0 && _offset >= _max - 0.5) {
      s.applyCmd({'cmd': 'pause'});
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastReport > 140 && _max > 0) {
      _lastReport = now;
      s.setLocalProgress(_offset / _max);
    }
  }

  Future<void> _setOnTop(bool v) async {
    setState(() => _onTop = v);
    Win.setTopmost(v);
  }

  void _editScript() {
    final ctrl = TextEditingController(text: s.st.text);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TpColors.surfaceHigh,
        title: Text('编辑文稿', style: TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 620,
          height: 460,
          child: TextField(
            controller: ctrl,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            style: TextStyle(fontSize: 16, height: 1.6),
            decoration: InputDecoration(
              hintText: '支持 Markdown：# 标题、| 表格 |、- 列表、> 引用',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              ctrl.text = s.sample;
            },
            child: Text('载入示例'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('取消')),
          FilledButton(
            onPressed: () {
              s.applyCmd({'cmd': 'text', 'text': ctrl.text});
              Navigator.pop(ctx);
            },
            child: Text('保存并回到开头'),
          ),
        ],
      ),
    );
  }

  void _copyAddress() {
    final ip = s.lan.isEmpty ? '127.0.0.1' : s.lan.first;
    Clipboard.setData(ClipboardData(text: 'http://$ip:${s.port}')).then((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已复制 http://$ip:${s.port}')),
      );
    });
  }

  /// 拖动屏蔽区时的临时几何（归一化），松手才写回服务端
  Rect? _maskLive;

  @override
  Widget build(BuildContext context) {
    // 依赖 Theme：系统主题一变，整页重建并换成对应调色板
    TpColors.adopt(Theme.of(context).brightness == Brightness.light);
    final size = MediaQuery.sizeOf(context);
    final st = s.st;
    final mask = _maskRect(st, size);
    final insets = _bodyInsets(st, size, mask);
    return Scaffold(
      backgroundColor: TpColors.bg,
      body: Focus(
        autofocus: true,
        onKeyEvent: (node, e) {
          if (e is! KeyDownEvent) return KeyEventResult.ignored;
          final k = e.logicalKey;
          if (k == LogicalKeyboardKey.space) {
            s.applyCmd({'cmd': 'toggle'});
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.arrowUp) {
            s.applyCmd({'cmd': 'speed', 'delta': 4});
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.arrowDown) {
            s.applyCmd({'cmd': 'speed', 'delta': -4});
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.arrowLeft) {
            s.applyCmd({'cmd': 'seek', 'ratio': (_offset - _max * 0.04).clamp(0.0, _max).toDouble() / (_max == 0 ? 1 : _max)});
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.arrowRight) {
            s.applyCmd({'cmd': 'seek', 'ratio': ((_offset + _max * 0.04) / (_max == 0 ? 1 : _max)).clamp(0.0, 1.0)});
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.home) {
            s.applyCmd({'cmd': 'top'});
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.end) {
            s.applyCmd({'cmd': 'bottom'});
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Stack(
          children: [
            // 正文
            Positioned.fill(
              child: SingleChildScrollView(
                controller: _scroll,
                physics: ClampingScrollPhysics(),
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.diagonal3Values(
                    st.mirrorH ? -1 : 1,
                    st.mirrorV ? -1 : 1,
                    1,
                  ),
                  child: Padding(
                    padding: insets,
                    child: _body(st),
                  ),
                ),
              ),
            ),

            // 导播提醒横幅（红底白字，可多条叠在顶部）
            if (_cues.isNotEmpty)
              Positioned(
                left: 12,
                right: 12,
                top: 8,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final c in _cues.reversed.take(4))
                      Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: _cueBanner(c, size),
                      ),
                  ],
                ),
              ),

            // 相机屏蔽区（放在正文之上，模拟电视前相机占位）
            if (st.maskOn)
              Positioned(
                left: mask.left,
                top: mask.top,
                width: mask.width,
                height: mask.height,
                child: _maskBox(st, size),
              ),

            // 顶部工具条
            Positioned(
              left: 10,
              right: 10,
              top: 10,
              child: _cues.isEmpty ? _toolbar(st) : SizedBox.shrink(),
            ),

            // 底部状态条
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _bottomBar(st, size),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(TpState st) {
    final family = TpFont.familyOf(st.face);
    if (!st.md) {
      final style = tpStyle(
        size: st.font,
        weight: st.weight,
        family: family,
        color: TpColors.text,
        height: st.line,
        letterSpacing: 0.2,
      );
      if (st.asrStart < 0 || st.asrEnd <= st.asrStart || st.asrEnd > st.text.length) {
        return Text(st.text, style: style);
      }
      // 纯文本模式：已念过的变淡，当前识别段琥珀底
      final a = st.asrStart.clamp(0, st.text.length);
      final b = st.asrEnd.clamp(a, st.text.length);
      return Text.rich(
        TextSpan(
          style: style,
          children: [
            if (a > 0) TextSpan(text: st.text.substring(0, a), style: style.copyWith(color: TpColors.textDim)),
            TextSpan(
              text: st.text.substring(a, b),
              style: style.copyWith(
                backgroundColor: TpColors.amber.withValues(alpha: 0.28),
                color: TpColors.amber,
              ),
            ),
            TextSpan(text: st.text.substring(b)),
          ],
        ),
      );
    }
    return MdView(
      doc: _doc,
      fontSize: st.font,
      family: family,
      weight: st.weight,
      asrStart: st.asrOn ? st.asrStart : -1,
      asrEnd: st.asrEnd,
    );
  }

  /// 归一化几何 → 像素矩形
  Rect _maskRect(TpState st, Size size) {
    final live = _maskLive;
    final x = live?.left ?? st.maskX;
    final y = live?.top ?? st.maskY;
    final w = live?.width ?? st.maskW;
    final h = live?.height ?? st.maskH;
    return Rect.fromLTWH(x * size.width, y * size.height, w * size.width, h * size.height);
  }

  /// 正文内缩：屏蔽区贴边时把文字让开，中间位置只做遮挡（相机本身就挡那儿）
  EdgeInsets _bodyInsets(TpState st, Size size, Rect mask) {
    final w = size.width;
    final h = size.height;
    var l = 28.0;
    var r = 28.0;
    var t = (h * 0.13).clamp(72.0, 260.0);
    var b = (h * 0.26).clamp(120.0, 420.0);
    if (st.maskOn) {
      t = 64;
      b = 64;
      final mx = mask.left / w;
      final my = mask.top / h;
      final mr = 1 - (mask.left + mask.width) / w;
      final mb = 1 - (mask.top + mask.height) / h;
      const dock = 0.12;
      if (mx <= dock) {
        l += mask.right + 12;
      } else if (mr <= dock) {
        r += w - mask.left + 12;
      }
      if (my <= dock) {
        t += mask.bottom + 12;
      } else if (mb <= dock) {
        b += h - mask.top + 12;
      }
    }
    return EdgeInsets.fromLTRB(l, t, r, b);
  }

  Widget _maskBox(TpState st, Size size) {
    Rect current() =>
        _maskLive ?? Rect.fromLTWH(st.maskX, st.maskY, st.maskW, st.maskH);
    void commit(Rect g) {
      s.applyCmd({
        'cmd': 'mask',
        'value': {
          'x': g.left.clamp(0.0, 0.95),
          'y': g.top.clamp(0.0, 0.95),
          'w': g.width.clamp(0.05, 1.0),
          'h': g.height.clamp(0.05, 1.0),
          'on': true,
        },
      });
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: (d) {
        setState(() {
          final g = current();
          _maskLive = Rect.fromLTWH(
            (g.left + d.delta.dx / size.width).clamp(0.0, 1.0 - g.width),
            (g.top + d.delta.dy / size.height).clamp(0.0, 1.0 - g.height),
            g.width,
            g.height,
          );
        });
      },
      onPanEnd: (_) {
        final g = _maskLive;
        setState(() => _maskLive = null);
        if (g != null) commit(g);
      },
      child: Container(
        decoration: BoxDecoration(
          color: TpColors.bg.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: TpColors.amber.withValues(alpha: 0.7), width: 2),
        ),
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.videocam_rounded, size: 30, color: TpColors.amber.withValues(alpha: 0.9)),
                  SizedBox(height: 6),
                  Text(
                    '相机位 · 屏蔽区',
                    style: TextStyle(
                      color: TpColors.amber.withValues(alpha: 0.9),
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    '拖动移动 · 右下角拉伸',
                    style: TextStyle(color: TpColors.textDim, fontSize: 11),
                  ),
                ],
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (d) {
                  setState(() {
                    final g = current();
                    _maskLive = Rect.fromLTWH(
                      g.left,
                      g.top,
                      (g.width + d.delta.dx / size.width).clamp(0.05, 1.0 - g.left),
                      (g.height + d.delta.dy / size.height).clamp(0.05, 1.0 - g.top),
                    );
                  });
                },
                onPanEnd: (_) {
                  final g = _maskLive;
                  setState(() => _maskLive = null);
                  if (g != null) commit(g);
                },
                child: Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  child: Icon(Icons.open_in_full_rounded, size: 18, color: TpColors.amber.withValues(alpha: 0.9)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cueBanner(Cue c, Size size) {
    final fs = (size.width / 34).clamp(22.0, 52.0);
    return TweenAnimationBuilder<double>(
      key: ValueKey(c.id),
      tween: Tween(begin: -1.15, end: 0.0),
      duration: Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (_, v, child) => FractionalTranslation(translation: Offset(0, v), child: child),
      child: GestureDetector(
        onTap: () => s.removeCue(c.id),
        child: Container(
          constraints: BoxConstraints(minHeight: 76),
          decoration: BoxDecoration(
            color: TpColors.cue,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [BoxShadow(color: Color(0x99000000), blurRadius: 26, offset: Offset(0, 10))],
          ),
          padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  c.text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: fs,
                    fontWeight: FontWeight.w900,
                    height: 1.2,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              if (c.duration > 0) ...[
                SizedBox(width: 10),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.30),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${(c.remainingMs / 1000).ceil()}s',
                    style: TextStyle(color: Colors.white, fontSize: fs * 0.40, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolbar(TpState st) {
    Widget iconBtn(IconData i, String tip, VoidCallback onTap, {bool on = false}) => Tooltip(
          message: tip,
          child: IconButton(
            onPressed: onTap,
            icon: Icon(i, size: 22, color: on ? TpColors.amber : TpColors.text),
            style: IconButton.styleFrom(
              backgroundColor: on ? TpColors.primary.withValues(alpha: 0.22) : Colors.transparent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        );

    return Container(
      height: 50,
      padding: EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: TpColors.surface.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: TpColors.lineSoft),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => s.applyCmd({'cmd': 'toggle'}),
                    icon: Icon(st.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        size: 28, color: TpColors.primary),
                    tooltip: '空格：播放/暂停',
                  ),
                  const _Dot(),
                  IconButton(
                    onPressed: () => s.applyCmd({'cmd': 'speed', 'delta': -6}),
                    icon: Icon(Icons.remove_circle_outline, size: 20),
                    tooltip: '降速',
                  ),
                  Text('${st.speed.round()}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                  IconButton(
                    onPressed: () => s.applyCmd({'cmd': 'speed', 'delta': 6}),
                    icon: Icon(Icons.add_circle_outline, size: 20),
                    tooltip: '提速',
                  ),
                  const _Dot(),
                  IconButton(
                    onPressed: () => s.applyCmd({'cmd': 'font', 'delta': -4}),
                    icon: Icon(Icons.text_decrease, size: 20),
                    tooltip: '字号 -',
                  ),
                  Text('${st.font.round()}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                  IconButton(
                    onPressed: () => s.applyCmd({'cmd': 'font', 'delta': 4}),
                    icon: Icon(Icons.text_increase, size: 20),
                    tooltip: '字号 +',
                  ),
                  const _Dot(),
                  iconBtn(Icons.text_fields_rounded, '字体与字重', _fontSettings, on: st.face == 'vf'),
                  const _Dot(),
                  iconBtn(Icons.flip_rounded, '水平镜像（演讲玻璃）', () => s.applyCmd({'cmd': 'mirrorH'}), on: st.mirrorH),
                  iconBtn(Icons.flip_camera_android_rounded, '垂直翻转', () => s.applyCmd({'cmd': 'mirrorV'}), on: st.mirrorV),
                  iconBtn(Icons.article_outlined, '编辑文稿', _editScript, on: st.md),
                  iconBtn(Icons.folder_open_rounded, '稿件库', _scriptLibrary),
                  iconBtn(Icons.videocam_rounded, '相机屏蔽区（拖到相机位置）', () => s.applyCmd({'cmd': 'mask'}), on: st.maskOn),
                  iconBtn(Icons.mic_rounded, 'ASR 自动跟随', () => s.applyCmd({'cmd': 'asr'}), on: st.asrOn),
                  iconBtn(
                    st.themeMode == 'light'
                        ? Icons.light_mode_rounded
                        : (st.themeMode == 'dark' ? Icons.dark_mode_rounded : Icons.brightness_auto_rounded),
                    '主题：${tpThemeModeLabel(st.themeMode)}',
                    () => s.applyCmd({'cmd': 'theme'}),
                    on: st.themeMode != 'system',
                  ),
                  SizedBox(width: 4),
                  TextButton.icon(
                    onPressed: _copyAddress,
                    icon: Icon(Icons.smartphone, size: 18),
                    label: Text(
                      s.lan.isEmpty ? '控制端 …' : '${s.lan.first}:${s.port}',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            icon: Icon(Icons.more_horiz),
            onSelected: (v) {
              switch (v) {
                case 'md':
                  s.applyCmd({'cmd': 'md', 'value': !st.md});
                  break;
                case 'multi':
                  s.applyCmd({'cmd': 'cueMulti', 'value': !st.cueMulti});
                  break;
                case 'top':
                  _setOnTop(!_onTop);
                  break;
                case 'dir':
                  _showDirectorInfo();
                  break;
                case 'scripts':
                  _scriptLibrary();
                  break;
                case 'mask':
                  s.applyCmd({'cmd': 'mask'});
                  break;
                case 'asr':
                  s.applyCmd({'cmd': 'asr'});
                  break;
                case 'asrFollow':
                  s.applyCmd({'cmd': 'asrFollow'});
                  break;
                case 'themeSystem':
                  s.applyCmd({'cmd': 'theme', 'value': 'system'});
                  break;
                case 'themeLight':
                  s.applyCmd({'cmd': 'theme', 'value': 'light'});
                  break;
                case 'themeDark':
                  s.applyCmd({'cmd': 'theme', 'value': 'dark'});
                  break;
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'md', child: Text(st.md ? 'Markdown 排版：开' : 'Markdown 排版：关')),
              PopupMenuItem(value: 'multi', child: Text(st.cueMulti ? '多条提醒：开' : '多条提醒：关')),
              PopupMenuItem(value: 'mask', child: Text(st.maskOn ? '相机屏蔽区：开' : '相机屏蔽区：关')),
              PopupMenuItem(value: 'asr', child: Text(st.asrOn ? 'ASR 跟随：开' : 'ASR 跟随：关')),
              PopupMenuItem(value: 'asrFollow', child: Text(st.asrFollow ? 'ASR 自动滚动：开' : 'ASR 自动滚动：关')),
              PopupMenuItem(value: 'themeSystem', child: Text('主题：跟随系统${st.themeMode == 'system' ? ' ✓' : ''}')),
              PopupMenuItem(value: 'themeLight', child: Text('主题：亮色${st.themeMode == 'light' ? ' ✓' : ''}')),
              PopupMenuItem(value: 'themeDark', child: Text('主题：暗色${st.themeMode == 'dark' ? ' ✓' : ''}')),
              PopupMenuItem(value: 'scripts', child: Text('稿件库（${TpScriptLib.list().length} 篇）')),
              PopupMenuItem(value: 'top', child: Text(_onTop ? '窗口置顶：开' : '窗口置顶：关')),
              PopupMenuItem(value: 'dir', child: Text('导播端口地址')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(TpState st, Size size) {
    return Container(
      padding: EdgeInsets.fromLTRB(22, 8, 22, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [TpColors.bg.withValues(alpha: 0), TpColors.bg.withValues(alpha: 0.92)],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: st.progress.clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: TpColors.lineSoft,
              color: TpColors.primary,
            ),
          ),
          SizedBox(height: 10),
          Row(
            children: [
              _pill(st.playing ? '播放中' : '暂停', st.playing ? TpColors.ok : TpColors.amber),
              SizedBox(width: 8),
              Text(
                '${st.speed.round()} px/s · ${st.font.round()} px · ${st.face == 'vf' ? '思源' : '系统'} ${st.weight.round()} · ${(st.progress * 100).round()}%',
                style: TextStyle(color: TpColors.textDim, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              Spacer(),
              if (st.asrOn) ...[
                _pill(st.asrStart >= 0 ? 'ASR 跟随中' : 'ASR 待识别', st.asrStart >= 0 ? TpColors.primary : TpColors.amber),
                SizedBox(width: 10),
              ],
              Text(
                '控制端在线 ${s.peers}',
                style: TextStyle(
                  color: s.peers > 0 ? TpColors.ok : TpColors.textDim,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color color) => Container(
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.55)),
        ),
        child: Text(text, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800)),
      );

  void _fontSettings() {
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final st = s.st;
          final family = TpFont.familyOf(st.face);
          final previewSize = 30.0;
          return AlertDialog(
            backgroundColor: TpColors.surfaceHigh,
            title: Row(
              children: [
                Icon(Icons.text_fields_rounded, color: TpColors.amber),
                SizedBox(width: 10),
                Text('字体与字重', style: TextStyle(fontWeight: FontWeight.w800)),
              ],
            ),
            content: SizedBox(
              width: 660,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                        value: 'vf',
                        label: Text(TpFont.vfLabel),
                        icon: Icon(Icons.font_download_rounded, size: 18),
                      ),
                      ButtonSegment(
                        value: 'sys',
                        label: Text(TpFont.sysLabel),
                        icon: Icon(Icons.desktop_windows_rounded, size: 18),
                      ),
                    ],
                    selected: {st.face},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) {
                      s.applyCmd({'cmd': 'face', 'value': v.first});
                      setD(() {});
                    },
                    style: SegmentedButton.styleFrom(
                      backgroundColor: TpColors.surface,
                      selectedBackgroundColor: TpColors.primary,
                      selectedForegroundColor: Colors.white,
                      foregroundColor: TpColors.text,
                      minimumSize: Size(0, 54),
                    ),
                  ),
                  SizedBox(height: 16),
                  Row(
                    children: [
                      Text('字重', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      SizedBox(width: 8),
                      Text(
                        st.face == 'vf' ? '无级可变 · wght 轴' : '系统字体按档位近似',
                        style: TextStyle(color: TpColors.textDim, fontSize: 13),
                      ),
                      Spacer(),
                      Text(
                        '${st.weight.round()}',
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: TpColors.amber),
                      ),
                    ],
                  ),
                  Slider(
                    value: st.weight.clamp(TpFont.wMin, TpFont.wMax),
                    min: TpFont.wMin,
                    max: TpFont.wMax,
                    divisions: 800,
                    label: '${st.weight.round()}',
                    onChanged: (v) {
                      s.applyCmd({'cmd': 'weight', 'value': v.round()});
                      setD(() {});
                    },
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('细 100', style: TextStyle(color: TpColors.textDim, fontSize: 12)),
                      Text('常规 400', style: TextStyle(color: TpColors.textDim, fontSize: 12)),
                      Text('粗 900', style: TextStyle(color: TpColors.textDim, fontSize: 12)),
                    ],
                  ),
                  SizedBox(height: 14),
                  Container(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 16),
                    decoration: BoxDecoration(
                      color: TpColors.bg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: TpColors.lineSoft),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '预览',
                          style: TextStyle(color: TpColors.textDim, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        SizedBox(height: 8),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: '青山桥皮鞋专场 · '),
                              TextSpan(
                                text: '主播 丁书记',
                                style: tpStyle(
                                  size: previewSize,
                                  weight: tpWeightShift(st.weight, 250),
                                  family: family,
                                  color: TpColors.text,
                                ),
                              ),
                              TextSpan(text: '：先把福利款打出来'),
                            ],
                            style: tpStyle(
                              size: previewSize,
                              weight: st.weight,
                              family: family,
                              color: TpColors.text,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  s.applyCmd({'cmd': 'face', 'value': 'vf'});
                  s.applyCmd({'cmd': 'weight', 'value': TpFont.wDefault});
                  setD(() {});
                },
                child: Text('恢复默认'),
              ),
              FilledButton(onPressed: () => Navigator.pop(ctx), child: Text('关闭')),
            ],
          );
        },
      ),
    );
  }

  void _scriptLibrary() {
    final name = TextEditingController(text: TpScriptLib.titleOf(s.st.text));
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final list = TpScriptLib.list();
          final chars = s.st.text.replaceAll(RegExp(r'\s'), '').length;
          return AlertDialog(
            backgroundColor: TpColors.surfaceHigh,
            title: Row(
              children: [
                Icon(Icons.folder_open_rounded, color: TpColors.amber),
                SizedBox(width: 10),
                Text('稿件库', style: TextStyle(fontWeight: FontWeight.w800)),
                Spacer(),
                Text('${list.length} 篇', style: TextStyle(color: TpColors.textDim, fontSize: 13)),
              ],
            ),
            content: SizedBox(
              width: 860,
              height: 580,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: TpColors.bg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: TpColors.lineSoft),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: name,
                            style: TextStyle(fontSize: 15),
                            decoration: InputDecoration(
                              labelText: '保存当前稿为…',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        SizedBox(width: 10),
                        FilledButton.icon(
                          onPressed: () {
                            final r = TpScriptLib.save(name.text, s.st.text);
                            if (r == null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('保存失败：写不了文件')),
                              );
                              return;
                            }
                            setD(() {});
                          },
                          icon: Icon(Icons.save_rounded, size: 18),
                          label: Text('存这 $chars 字'),
                          style: FilledButton.styleFrom(minimumSize: Size(0, 46)),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 12),
                  Expanded(
                    child: list.isEmpty
                        ? Center(
                            child: Text(
                              '稿件库还是空的，先把当前稿存一篇试试',
                              style: TextStyle(color: TpColors.textDim, fontSize: 15),
                            ),
                          )
                        : ListView.separated(
                            itemCount: list.length,
                            separatorBuilder: (_, _) => SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final sc = list[i];
                              final dt = DateTime.fromMillisecondsSinceEpoch(sc.mtime);
                              final when =
                                  '${dt.month}/${dt.day} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                              return Container(
                                padding: EdgeInsets.fromLTRB(14, 10, 8, 10),
                                decoration: BoxDecoration(
                                  color: TpColors.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: TpColors.lineSoft),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            sc.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                                          ),
                                          SizedBox(height: 3),
                                          Text(
                                            sc.preview,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: TpColors.textDim, fontSize: 12.5),
                                          ),
                                          SizedBox(height: 3),
                                          Text(
                                            '$when · ${(sc.size / 1024).toStringAsFixed(1)} KB',
                                            style: TextStyle(color: TpColors.textDim.withValues(alpha: 0.75), fontSize: 11.5),
                                          ),
                                        ],
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    FilledButton(
                                      onPressed: () {
                                        final t = TpScriptLib.read(sc.id);
                                        if (t == null) return;
                                        s.applyCmd({'cmd': 'text', 'text': t});
                                        Navigator.pop(ctx);
                                      },
                                      style: FilledButton.styleFrom(minimumSize: Size(0, 40)),
                                      child: Text('载入'),
                                    ),
                                    IconButton(
                                      tooltip: '删除',
                                      onPressed: () async {
                                        final ok = await showDialog<bool>(
                                          context: context,
                                          builder: (c2) => AlertDialog(
                                            backgroundColor: TpColors.surfaceHigh,
                                            title: Text('删掉这篇？', style: TextStyle(fontWeight: FontWeight.w800)),
                                            content: Text(sc.title, style: TextStyle(fontSize: 15)),
                                            actions: [
                                              TextButton(onPressed: () => Navigator.pop(c2, false), child: Text('取消')),
                                              FilledButton(
                                                onPressed: () => Navigator.pop(c2, true),
                                                style: FilledButton.styleFrom(backgroundColor: TpColors.cue),
                                                child: Text('删除'),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (ok == true) {
                                          TpScriptLib.remove(sc.id);
                                          setD(() {});
                                        }
                                      },
                                      icon: Icon(Icons.delete_outline_rounded, size: 20),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text('关闭')),
            ],
          );
        },
      ),
    ).whenComplete(name.dispose);
  }

  void _showDirectorInfo() {
    final ip = s.lan.isEmpty ? '127.0.0.1' : s.lan.first;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TpColors.surfaceHigh,
        title: Text('导播端口', style: TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
          '导播页 / 导播模式请连：\nhttp://$ip:${s.directorPort}\n\n手机 App 里切到「导播」模式即可，端口会自动匹配。',
          style: TextStyle(fontSize: 16, height: 1.6),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text('知道了'))],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 6),
        child: Container(width: 1, height: 18, color: TpColors.line),
      );
}
