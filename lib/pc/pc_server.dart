import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../shared/asr.dart';
import '../shared/script_lib.dart';
import '../shared/store.dart';
import '../shared/tp_discovery.dart';
import '../shared/tp_protocol.dart';

/// PC 端：状态权威 + 内嵌 HTTP/SSE 服务 + 局域网广播
class PcServer extends ChangeNotifier {
  PcServer();

  TpState st = TpState();
  int port = TpConst.port;
  int directorPort = TpConst.directorPort;
  String hostName = '提词器';
  List<String> lan = const [];

  HttpServer? _main;
  HttpServer? _director;
  TpAdvertiser? _adv;
  Timer? _beat;

  final Set<HttpResponse> _sse = {};
  int _cueId = 0;

  /// 每次「外部定位」加一，界面据此跳转
  int seekStamp = 0;

  int get peers => _sse.length;

  bool _fontSaved = false;
  bool get fontIsFirstRun => !_fontSaved;

  /// 「载入示例」用的内置示例稿
  String get sample => _sample;

  Future<void> boot() async {
    hostName = _safeHostName();
    lan = await lanIPv4();
    _loadPrefs();
    await _startMain();
    await _startDirector();
    _adv = TpAdvertiser(name: hostName, port: port, directorPort: directorPort);
    await _adv!.start();
    _beat = Timer.periodic(const Duration(seconds: 20), (_) {
      for (final r in _sse.toList()) {
        try {
          r.write(': ping\n\n');
        } catch (_) {
          _sse.remove(r);
        }
      }
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (pruneCues()) _cueChanged();
    });
  }

  Timer? _tick;

  String _safeHostName() {
    try {
      return Platform.localHostname;
    } catch (_) {
      return '提词器';
    }
  }

  // ---------- 持久化 ----------
  void _loadPrefs() {
    final j = TpStore.load();
    final savedText = j['text'];
    st.text = savedText is String && savedText.isNotEmpty ? savedText : _sample;
    st.textRev = (j['textRev'] as num?)?.toInt() ?? 1;
    st.speed = (j['speed'] as num?)?.toDouble() ?? 56;
    _fontSaved = j['font'] != null;
    st.font = (j['font'] as num?)?.toDouble() ?? 64;
    st.line = (j['line'] as num?)?.toDouble() ?? 1.55;
    st.face = (j['face'] as String?) == 'sys' ? 'sys' : 'vf';
    st.weight = ((j['weight'] as num?)?.toDouble() ?? 600).clamp(100.0, 900.0);
    st.md = j['md'] as bool? ?? true;
    st.cueMulti = j['cueMulti'] as bool? ?? false;
    st.mirrorH = j['mirrorH'] as bool? ?? false;
    st.mirrorV = j['mirrorV'] as bool? ?? false;
    st.asrFollow = j['asrFollow'] as bool? ?? true;
    st.maskOn = j['maskOn'] as bool? ?? false;
    st.maskX = (j['maskX'] as num?)?.toDouble() ?? 0.34;
    st.maskY = (j['maskY'] as num?)?.toDouble() ?? 0.58;
    st.maskW = (j['maskW'] as num?)?.toDouble() ?? 0.32;
    st.maskH = (j['maskH'] as num?)?.toDouble() ?? 0.38;
    final tm = (j['themeMode'] ?? 'system').toString();
    st.themeMode = tm == 'light' || tm == 'dark' ? tm : 'system';
  }

  void _save() {
    _saveT?.cancel();
    _saveT = null;
    TpStore.save({
      'text': st.text,
      'textRev': st.textRev,
      'speed': st.speed,
      'font': st.font,
      'line': st.line,
      'face': st.face,
      'weight': st.weight,
      'md': st.md,
      'cueMulti': st.cueMulti,
      'mirrorH': st.mirrorH,
      'mirrorV': st.mirrorV,
      'asrFollow': st.asrFollow,
      'maskOn': st.maskOn,
      'maskX': st.maskX,
      'maskY': st.maskY,
      'maskW': st.maskW,
      'maskH': st.maskH,
      'themeMode': st.themeMode,
    });
  }

  Timer? _saveT;

  /// 拖字重滑杆会连发很多次，攒一下再落盘
  void _saveSoon() {
    _saveT?.cancel();
    _saveT = Timer(const Duration(milliseconds: 700), _save);
  }

  static const String _sample = '''# 提词器 · 示例稿

## 开场 · 00:00

先把这段念一遍，确认字号、速度、镜像都对。手机打开控制端，同一个局域网会自动发现这台电脑。

### 互动

| 动作 | 放在哪儿 | 内容 |
| --- | --- | --- |
| 点赞 | 开场 | 点亮红心，评论区报个到 |
| 转发 | 中段 | 转给需要的同事 |

- 手机遥控：播放、速度、字号、进度
- 导播提醒：另一台设备推到窗口顶部
''';

  // ---------- 端口 ----------
  Future<void> _startMain() async {
    for (var p = TpConst.port; p < TpConst.port + 12; p++) {
      try {
        _main = await HttpServer.bind(InternetAddress.anyIPv4, p, shared: true);
        port = p;
        _main!.listen(_handle, onError: (_) {});
        return;
      } catch (_) {}
    }
    throw StateError('端口 ${TpConst.port} 起被占用，无法启动');
  }

  Future<void> _startDirector() async {
    for (var p = TpConst.directorPort; p < TpConst.port + 20; p++) {
      if (p == port) continue;
      try {
        _director = await HttpServer.bind(InternetAddress.anyIPv4, p, shared: true);
        directorPort = p;
        _director!.listen(_handle, onError: (_) {});
        return;
      } catch (_) {}
    }
  }

  // ---------- 路由 ----------
  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Headers', 'Content-Type');
    res.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    if (req.method == 'OPTIONS') {
      res.statusCode = 204;
      await res.close();
      return;
    }
    final path = req.uri.path;
    try {
      if (path == '/api/info') {
        return _json(res, {
          'port': port,
          'directorPort': directorPort,
          'lan': lan,
          'peers': peers,
          'version': TpConst.version,
          'name': hostName,
        });
      }
      if (path == '/api/state') return _json(res, st.toJson());
      if (path == '/api/cue') {
        if (req.method == 'POST') {
          final b = await _readBody(req);
          final text = (b['text'] ?? '').toString();
          final ms = int.tryParse('${b['duration'] ?? 0}') ?? 0;
          final cue = setCue(text, ms);
          return _json(res, {
            'ok': true,
            'cue': cue.toJson(),
            'cues': [for (final c in st.cues) c.toJson()],
            'cueMulti': st.cueMulti,
            'peers': peers,
          });
        }
        return _json(res, {
          ...st.cue.toJson(),
          'cueMulti': st.cueMulti,
          'cues': [for (final c in st.cues) c.toJson()],
        });
      }
      if (path == '/api/cue/remove' && req.method == 'POST') {
        final b = await _readBody(req);
        final id = int.tryParse('${b['id'] ?? ''}') ?? -1;
        final ok = removeCue(id);
        return _json(res, {'ok': ok, 'cues': [for (final c in st.cues) c.toJson()]}, code: ok ? 200 : 404);
      }
      if (path == '/api/scripts') {
        if (req.method == 'POST') {
          final b = await _readBody(req);
          final title = (b['title'] ?? '').toString();
          final text = (b['text'] ?? '').toString();
          final id = (b['id'] ?? '').toString();
          if (text.trim().isEmpty) return _json(res, {'ok': false, 'error': '空稿件'}, code: 400);
          final saved = TpScriptLib.save(title, text, id: id.isEmpty ? null : id);
          if (saved == null) return _json(res, {'ok': false, 'error': '写文件失败'}, code: 500);
          return _json(res, {'ok': true, 'script': saved.toJson()});
        }
        return _json(res, {'ok': true, 'scripts': [for (final s in TpScriptLib.list()) s.toJson()]});
      }
      if (path == '/api/scripts/open' && req.method == 'POST') {
        final b = await _readBody(req);
        final id = (b['id'] ?? '').toString();
        final text = TpScriptLib.read(id);
        if (text == null) return _json(res, {'ok': false, 'error': '稿件不存在'}, code: 404);
        loadText(text);
        return _json(res, {'ok': true, 'state': st.toJson()});
      }
      if (path == '/api/scripts/delete' && req.method == 'POST') {
        final b = await _readBody(req);
        final id = (b['id'] ?? '').toString();
        final ok = TpScriptLib.remove(id);
        return _json(res, {'ok': ok}, code: ok ? 200 : 404);
      }
      if (path == '/api/asr' && req.method == 'POST') {
        final b = await _readBody(req);
        final hit = applyAsr((b['text'] ?? '').toString());
        return _json(res, {
          'ok': true,
          'hit': hit == null
              ? null
              : {
                  'start': hit.start,
                  'end': hit.end,
                  'ratio': hit.ratio,
                  'score': hit.score,
                  'text': st.text.substring(hit.start, hit.end),
                },
          'state': st.toJson(),
        });
      }
      if (path == '/api/cmd' && req.method == 'POST') {
        final b = await _readBody(req);
        final ok = applyCmd(b);
        return _json(res, {'ok': ok, 'state': st.toJson()}, code: ok ? 200 : 400);
      }
      if (path == '/api/progress' && req.method == 'POST') {
        final b = await _readBody(req);
        setProgress((b['ratio'] as num?)?.toDouble() ?? 0);
        return _json(res, {'ok': true});
      }
      if (path == '/events') return _sseStream(req);
      if (path == '/' || path == '/index.html') {
        res.headers.contentType = ContentType.html;
        res.write('''<!doctype html><meta charset="utf-8"><title>提词器 API</title>
<body style="background:#0F0B08;color:#FFF7F0;font:16px/1.7 system-ui;padding:28px">
<h2 style="color:#FFC24A">提词器 API 已运行</h2>
<p>主端口 <b>$port</b> · 导播端口 <b>$directorPort</b> · 在线控制端 <b>$peers</b></p>
<ul>
<li><code>GET /api/info</code> 端口与局域网地址</li>
<li><code>GET /api/state</code> 完整状态</li>
<li><code>POST /api/cmd</code> 指令：toggle/play/pause/speed/font/line/face/weight/mirrorH/mirrorV/seek/top/bottom/text/nudge/md/cueMulti/mask/asr/asrFollow/theme</li>
<li><code>POST /api/progress</code> {ratio}</li>
<li><code>GET /events</code> SSE：state / seek / cue / progress</li>
<li><code>POST /api/cue</code> {text,duration} 发提醒；多条模式下追加，duration 毫秒 0=常驻</li>
<li><code>POST /api/cue/remove</code> {id} 关掉某一条</li>
<li><code>GET/POST /api/scripts</code> 稿件库：列表 / 保存 {title,text,id?}</li>
<li><code>POST /api/scripts/open</code> {id} 载入稿件 · <code>POST /api/scripts/delete</code> {id} 删除</li>
<li><code>POST /api/asr</code> {text} 语音识别结果，自动定位并跟随</li>
</ul></body>''');
        await res.close();
        return;
      }
      res.statusCode = 404;
      _json(res, {'ok': false, 'error': 'not found: $path'}, code: 404);
    } catch (e) {
      try {
        _json(res, {'ok': false, 'error': '$e'}, code: 500);
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>> _readBody(HttpRequest req) async {
    final raw = await utf8.decoder.bind(req).join();
    if (raw.isEmpty) return {};
    final j = jsonDecode(raw);
    return j is Map<String, dynamic> ? j : <String, dynamic>{};
  }

  void _json(HttpResponse res, Object data, {int code = 200}) {
    res.statusCode = code;
    res.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
    res.headers.set('Cache-Control', 'no-store');
    res.write(jsonEncode(data));
    res.close();
  }

  void _sseStream(HttpRequest req) {
    final res = req.response;
    res.statusCode = 200;
    res.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
    res.headers.set('Cache-Control', 'no-cache');
    res.headers.set('Connection', 'keep-alive');
    res.bufferOutput = false;
    _sse.add(res);
    _send(res, 'state', st.toJson());
    notifyListeners();
    res.done.whenComplete(() => _sse.remove(res)).catchError((_) {});
  }

  void _send(HttpResponse res, String type, Object data) {
    try {
      res.write('event: $type\ndata: ${jsonEncode(data)}\n\n');
    } catch (_) {
      _sse.remove(res);
    }
  }

  void broadcast(String type, Object data) {
    for (final r in _sse.toList()) {
      _send(r, type, data);
    }
  }

  // ---------- 指令 ----------
  bool applyCmd(Map<String, dynamic> b) {
    final c = (b['cmd'] ?? '').toString();
    final d = (b['delta'] as num?)?.toDouble();
    switch (c) {
      case 'toggle':
        st.playing = !st.playing;
        break;
      case 'play':
        st.playing = true;
        break;
      case 'pause':
        st.playing = false;
        break;
      case 'speed':
        st.speed = _clamp(st.speed + (d ?? 0), 5, 600);
        break;
      case 'font':
        st.font = _clamp(st.font + (d ?? 0), 18, 260);
        break;
      case 'line':
        st.line = _clamp(st.line + (d ?? 0), 0.9, 3);
        break;
      case 'mirrorH':
        st.mirrorH = !st.mirrorH;
        break;
      case 'mirrorV':
        st.mirrorV = !st.mirrorV;
        break;
      case 'top':
        st.playing = false;
        _seek(0);
        break;
      case 'bottom':
        _seek(1);
        break;
      case 'seek':
        _seek((b['ratio'] as num?)?.toDouble() ?? 0);
        break;
      case 'text':
        loadText((b['text'] ?? '').toString());
        break;
      case 'nudge':
        st.nudge = ((b['dir'] as num?)?.toInt() ?? 0).clamp(-1, 1);
        break;
      case 'md':
        final v = b['value'];
        st.md = v == null ? !st.md : v == true;
        _save();
        break;
      case 'face':
        st.face = (b['value'] ?? '').toString() == 'sys' ? 'sys' : 'vf';
        _save();
        break;
      case 'weight':
        st.weight = _clamp((b['value'] as num?)?.toDouble() ?? st.weight, 100, 900);
        _saveSoon();
        break;
      case 'cueMulti':
        final v = b['value'];
        st.cueMulti = v == null ? !st.cueMulti : v == true;
        if (!st.cueMulti && st.cues.length > 1) {
          final last = st.cues.last;
          st.cues
            ..clear()
            ..add(last);
          st.cue = last;
        }
        _save();
        broadcast('cue', {'cues': [for (final c in st.cues) c.toJson()], 'cueMulti': st.cueMulti});
        break;
      case 'mask':
        final v = b['value'];
        if (v is Map) {
          double g(String k, double fallback) => (v[k] as num?)?.toDouble() ?? fallback;
          st.maskX = _clamp(g('x', st.maskX), 0, 0.95);
          st.maskY = _clamp(g('y', st.maskY), 0, 0.95);
          st.maskW = _clamp(g('w', st.maskW), 0.05, 1);
          st.maskH = _clamp(g('h', st.maskH), 0.05, 1);
          if (st.maskX + st.maskW > 1) st.maskW = 1 - st.maskX;
          if (st.maskY + st.maskH > 1) st.maskH = 1 - st.maskY;
          final on = v['on'];
          if (on != null) st.maskOn = on == true;
        } else if (b['on'] != null) {
          st.maskOn = b['on'] == true;
        } else {
          st.maskOn = !st.maskOn;
        }
        _save();
        break;
      case 'asr':
        final v = b['value'];
        st.asrOn = v == null ? !st.asrOn : v == true;
        if (!st.asrOn) {
          st.asrText = '';
          st.asrStart = -1;
          st.asrEnd = -1;
        }
        break;
      case 'asrFollow':
        final v = b['value'];
        st.asrFollow = v == null ? !st.asrFollow : v == true;
        _save();
        break;
      case 'theme':
        final v = (b['value'] ?? '').toString();
        if (v == 'system' || v == 'light' || v == 'dark') {
          st.themeMode = v;
        } else {
          // 没给值就按 系统 → 亮 → 暗 循环
          st.themeMode = switch (st.themeMode) {
            'system' => 'light',
            'light' => 'dark',
            _ => 'system',
          };
        }
        _save();
        break;
      default:
        return false;
    }
    notifyListeners();
    broadcast('state', st.toJson());
    return true;
  }

  double _clamp(double v, double a, double b) => v < a ? a : (v > b ? b : v);

  void _seek(double ratio) {
    st.progress = ratio.isNaN ? 0 : ratio.clamp(0.0, 1.0);
    seekStamp += 1;
    broadcast('seek', {'ratio': st.progress});
    notifyListeners();
  }

  /// 提词窗口自己滚动时上报，不触发整窗重建
  void setLocalProgress(double ratio) {
    st.progress = ratio.isNaN ? 0 : ratio.clamp(0.0, 1.0);
    broadcast('progress', {'ratio': st.progress});
  }

  void setProgress(double ratio) {
    st.progress = ratio.isNaN ? 0 : ratio.clamp(0.0, 1.0);
    broadcast('progress', {'ratio': st.progress});
    notifyListeners();
  }

  Cue setCue(String text, int durationMs) {
    final safe = text.trim();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (safe.isEmpty) {
      st.cues.clear();
      st.cue = Cue();
      _cueChanged();
      return Cue();
    }
    final made = Cue(
      text: safe,
      duration: durationMs <= 0 ? 0 : durationMs,
      ts: now,
      id: ++_cueId,
    );
    if (st.cueMulti) {
      st.cues.add(made);
      while (st.cues.length > 6) {
        st.cues.removeAt(0); // 最多同时叠 6 条
      }
    } else {
      st.cues
        ..clear()
        ..add(made);
    }
    st.cue = made;
    _cueChanged();
    return made;
  }

  /// 点掉某一条（多条模式下逐条关闭）
  bool removeCue(int id) {
    final before = st.cues.length;
    st.cues.removeWhere((c) => c.id == id);
    if (st.cues.length == before) return false;
    st.cue = st.cues.isEmpty ? Cue() : st.cues.last;
    _cueChanged();
    return true;
  }

  /// 按各自 duration 清掉到点的提醒
  bool pruneCues() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final keep = <Cue>[];
    for (final c in st.cues) {
      if (c.duration > 0 && now - c.ts >= c.duration) continue;
      keep.add(c);
    }
    if (keep.length == st.cues.length) return false;
    st.cues
      ..clear()
      ..addAll(keep);
    st.cue = st.cues.isEmpty ? Cue() : st.cues.last;
    return true;
  }

  void _cueChanged() {
    broadcast('cue', {'cues': [for (final c in st.cues) c.toJson()], 'cueMulti': st.cueMulti});
    broadcast('state', st.toJson());
    notifyListeners();
  }

  // ---------- 稿件 / ASR ----------
  /// 载入稿（稿件库、编辑弹窗、控制端推送都走这里）
  void loadText(String text) {
    st.text = text;
    st.textRev += 1;
    st.playing = false;
    st.asrText = '';
    st.asrStart = -1;
    st.asrEnd = -1;
    _seek(0);
    _save();
    notifyListeners();
    broadcast('state', st.toJson());
  }

  int _lastAsrSeek = 0;

  /// 语音识别结果：定位到稿件里的位置，按需自动滚过去
  AsrMatch? applyAsr(String text) {
    final t = text.trim();
    st.asrText = t;
    if (t.isEmpty) {
      st.asrStart = -1;
      st.asrEnd = -1;
      _asrChanged();
      return null;
    }
    final m = matchScript(st.text, t, around: st.asrStart);
    if (m == null) {
      // 这一句没找到（口音重/噪声）时保留上一次高亮，避免高亮忽闪或跳回开头
      _asrChanged();
      return null;
    }
    st.asrStart = m.start;
    st.asrEnd = m.end;
    if (st.asrFollow) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final target = (m.ratio - 0.14).clamp(0.0, 1.0);
      if (now - _lastAsrSeek > 1200 && (target - st.progress).abs() > 0.01) {
        _lastAsrSeek = now;
        _seek(target);
      }
    }
    _asrChanged();
    return m;
  }

  void _asrChanged() {
    broadcast('asr', {'text': st.asrText, 'start': st.asrStart, 'end': st.asrEnd});
    broadcast('state', st.toJson());
    notifyListeners();
  }

  void disposeServer() {
    _beat?.cancel();
    _tick?.cancel();
    _saveT?.cancel();
    _adv?.stop();
    for (final r in _sse.toList()) {
      try {
        r.close();
      } catch (_) {}
    }
    _sse.clear();
    _main?.close(force: true);
    _director?.close(force: true);
  }

  @override
  void dispose() {
    disposeServer();
    super.dispose();
  }
}
