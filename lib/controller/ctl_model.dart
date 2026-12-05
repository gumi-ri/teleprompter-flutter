import 'dart:async';

import 'package:flutter/foundation.dart';

import '../shared/tp_client.dart';
import '../shared/tp_discovery.dart';
import '../shared/tp_protocol.dart';
import 'asr_native.dart';

enum CtlMode { remote, director }

/// 控制端模型：自动发现 -> 连接 -> SSE 状态同步 -> 指令下发
class CtlModel extends ChangeNotifier {
  final TpDiscovery discovery = TpDiscovery();

  List<TpTarget> targets = [];
  TpTarget? target;
  TpClient? client;
  TpState? st;
  Cue? cue;
  List<Cue> cues = [];
  bool cueMulti = false;

  bool connected = false;
  String? error;
  CtlMode mode = CtlMode.remote;

  /// 稿件库
  List<Map<String, dynamic>> scripts = [];

  /// 语音跟随
  String asrText = '';
  String asrStatus = '';
  String asrDiag = '';
  bool asrUnavailable = false;
  DateTime _lastAsrSent = DateTime.fromMillisecondsSinceEpoch(0);
  String _lastAsrText = '';
  StreamSubscription<AsrEvent>? _asrSub;

  StreamSubscription<TpEvent>? _sub;
  Timer? _pulse;
  Timer? _retry;
  bool _closed = false;
  bool _connecting = false;
  bool _autoAsrTried = false;

  Future<void> init() async {
    _asrSub ??= NativeAsr.events.listen(_onAsrEvent);
    discovery.stream.listen((list) {
      targets = list;
      if (target == null && list.isNotEmpty) {
        connect(list.first);
      }
      notifyListeners();
    });
    await discovery.start();
  }

  void setMode(CtlMode m) {
    mode = m;
    notifyListeners();
  }

  Future<void> connect(TpTarget t) async {
    if (_connecting) return;
    _connecting = true;
    _retry?.cancel();
    await _teardown();
    target = t;
    client = TpClient(t);
    connected = false;
    error = null;
    _autoAsrTried = false;
    notifyListeners();

    try {
      final info = await client!.info();
      t.version = (info['version'] ?? '').toString();
      st = await client!.state();
      _applyStateCues(st!);
      connected = true;
      error = null;
      _startStream();
      unawaited(refreshScripts());
      _pulse = Timer.periodic(const Duration(milliseconds: 1000), (_) {
        if (!_closed) notifyListeners();
      });
    } catch (e) {
      connected = false;
      error = '连不上 ${t.label}：$e';
      _scheduleRetry();
    } finally {
      _connecting = false;
      if (!_closed) notifyListeners();
    }
  }

  void _scheduleRetry() {
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 2), () {
      final t = target;
      if (t != null && !_closed) connect(t);
    });
  }

  void _startStream() {
    _sub?.cancel();
    final c = client;
    if (c == null) return;
    _sub = c.events().listen(
      (ev) {
        connected = true;
        switch (ev.type) {
          case 'state':
            st = TpState.fromJson(ev.data);
            _applyStateCues(st!);
            // PC 端持久化着 asrOn=true 时，本地引擎不会自动启动（重装/重启后
            // 开关显示“开”但实际没在识别）。连上后补齐一次启动。
            if (st!.asrOn && !_autoAsrTried) {
              _autoAsrTried = true;
              unawaited(setAsr(true));
            }
            break;
          case 'cue':
            _applyCueEvent(ev.data);
            break;
          case 'seek':
            final r = (ev.data['ratio'] as num?)?.toDouble();
            if (r != null && st != null) {
              st!.progress = r;
            }
            break;
          case 'progress':
            final r = (ev.data['ratio'] as num?)?.toDouble();
            if (r != null && st != null) st!.progress = r;
            break;
          case 'asr':
            asrText = (ev.data['text'] ?? '').toString();
            final s2 = st;
            if (s2 != null) {
              s2.asrText = asrText;
              s2.asrStart = int.tryParse('${ev.data['start'] ?? -1}') ?? -1;
              s2.asrEnd = int.tryParse('${ev.data['end'] ?? -1}') ?? -1;
            }
            break;
        }
        notifyListeners();
      },
      onError: (_) {
        connected = false;
        error = '连接中断，正在重连…';
        notifyListeners();
        _scheduleRetry();
      },
      onDone: () {
        connected = false;
        notifyListeners();
        _scheduleRetry();
      },
    );
  }

  Future<void> send(Map<String, dynamic> cmd) async {
    try {
      await client?.cmd(cmd);
    } catch (e) {
      connected = false;
      error = '指令发送失败：$e';
      notifyListeners();
    }
  }

  Future<void> seekRatio(double r) async {
    final s = st;
    if (s != null) {
      s.progress = r.clamp(0.0, 1.0);
      notifyListeners();
    }
    try {
      await client?.cmd({'cmd': 'seek', 'ratio': r});
    } catch (_) {}
  }

  Future<void> cueText(String text, int ms) async {
    try {
      final pack = await client!.cue(text, ms);
      _applyPack(pack);
      notifyListeners();
    } catch (e) {
      error = '导播端口发送失败：$e';
      notifyListeners();
    }
  }

  Future<void> dropCue(int id) async {
    try {
      final pack = await client!.removeCue(id);
      _applyPack(pack);
      notifyListeners();
    } catch (e) {
      error = '关闭提醒失败：$e';
      notifyListeners();
    }
  }

  Future<void> setCueMulti(bool v) async {
    cueMulti = v;
    notifyListeners();
    try {
      await client?.cmd({'cmd': 'cueMulti', 'value': v});
    } catch (_) {}
  }

  void _applyPack(CuePack pack) {
    cues = pack.cues;
    cueMulti = pack.multi;
    cue = pack.last;
    final s = st;
    if (s != null) {
      s.cues
        ..clear()
        ..addAll(cues);
      s.cueMulti = cueMulti;
    }
  }

  void _applyStateCues(TpState s) {
    cues = [...s.cues];
    cueMulti = s.cueMulti;
    cue = cues.isEmpty ? Cue() : cues.last;
  }

  void _applyCueEvent(Map<String, dynamic> data) {
    final s = st;
    if (data['cues'] is List) {
      cues = [for (final e in (data['cues'] as List)) Cue.fromJson(e)];
    } else if (data['text'] != null) {
      cues = [Cue.fromJson(data)];
    }
    cueMulti = data['cueMulti'] == true;
    cue = cues.isEmpty ? Cue() : cues.last;
    if (s != null) {
      s.cues
        ..clear()
        ..addAll(cues);
      s.cueMulti = cueMulti;
    }
  }

  Future<void> clearCue() async {
    try {
      final pack = await client!.cue('', 0);
      _applyPack(pack);
      notifyListeners();
    } catch (_) {}
  }

  // ---------- ASR ----------
  void _onAsrEvent(AsrEvent e) {
    switch (e.kind) {
      case 'partial':
        asrStatus = '识别中…';
        final now = DateTime.now();
        if (e.text != _lastAsrText && now.difference(_lastAsrSent).inMilliseconds > 450) {
          _lastAsrText = e.text;
          _lastAsrSent = now;
          sendAsr(e.text);
        }
        break;
      case 'final':
        asrStatus = '已识别';
        _lastAsrText = '';
        _lastAsrSent = DateTime.now();
        sendAsr(e.text);
        break;
      case 'error':
        asrStatus = e.text;
        if (e.text.contains('不可用') || e.text.contains('没有可用的') || e.text.contains('初始化失败')) {
          asrUnavailable = true;
        }
        notifyListeners();
        break;
      case 'state':
        asrStatus = switch (e.text) {
          'stopped' => '已停止',
          'loading' => '加载离线模型…',
          'ready' => '模型就绪',
          'listening' => '识别中…',
          _ => '处理中…',
        };
        if (e.text == 'ready' || e.text == 'listening') {
          // 引擎已加载完成，刷新诊断行（避免一直显示“模型未加载”）
          NativeAsr.diag().then((d) {
            asrDiag = d;
            notifyListeners();
          });
        }
        notifyListeners();
        break;
    }
  }

  /// 发一句识别文本给 PC 端定位（手动校准也走这里）
  Future<void> sendAsr(String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    asrText = t;
    notifyListeners();
    try {
      await client?.asr(t);
    } catch (_) {}
  }

  Future<void> setAsr(bool on) async {
    await send({'cmd': 'asr', 'value': on});
    if (on) {
      final ok = await NativeAsr.available();
      asrDiag = await NativeAsr.diag();
      if (!ok) {
        asrUnavailable = true;
        asrStatus = '本机没有可用的系统语音识别，可手动输入句子定位';
      } else {
        final started = await NativeAsr.start();
        asrStatus = started ? '启动中…' : '启动失败，可手动输入句子定位';
      }
    } else {
      await NativeAsr.stop();
      asrStatus = '';
      asrText = '';
      _lastAsrText = '';
      final s = st;
      if (s != null) {
        s.asrStart = -1;
        s.asrEnd = -1;
      }
    }
    notifyListeners();
  }

  Future<void> setAsrFollow(bool on) => send({'cmd': 'asrFollow', 'value': on});

  // ---------- 稿件库 ----------
  Future<void> refreshScripts() async {
    try {
      scripts = await client?.scripts() ?? [];
      error = null;
    } catch (e) {
      scripts = [];
      error = '拉取稿件库失败：$e';
    }
    notifyListeners();
  }

  Future<void> openScript(String id) async {
    try {
      await client?.openScript(id);
    } catch (e) {
      error = '载入稿件失败：$e';
      notifyListeners();
    }
  }

  Future<void> _teardown() async {
    _pulse?.cancel();
    await _sub?.cancel();
    _sub = null;
    client?.close();
  }

  @override
  void dispose() {
    _closed = true;
    _retry?.cancel();
    _asrSub?.cancel();
    NativeAsr.stop();
    _teardown();
    discovery.stop();
    super.dispose();
  }
}
