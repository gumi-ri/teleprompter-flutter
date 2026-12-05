import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'tp_protocol.dart';

class TpEvent {
  TpEvent(this.type, this.data);
  final String type;
  final Map<String, dynamic> data;
}

/// 控制端 -> PC 端的 HTTP/SSE 客户端
class TpClient {
  TpClient(this.target);

  final TpTarget target;
  final http.Client _http = http.Client();

  static const Duration _timeout = Duration(seconds: 5);

  Uri _u(String path, {bool director = false}) =>
      Uri.parse('http://${target.host}:${director ? target.directorPort : target.port}$path');

  Future<Map<String, dynamic>> info() async {
    final r = await _http.get(_u('/api/info')).timeout(_timeout);
    if (r.statusCode != 200) throw TpException('HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  Future<TpState> state() async {
    final r = await _http.get(_u('/api/state')).timeout(_timeout);
    if (r.statusCode != 200) throw TpException('HTTP ${r.statusCode}');
    return TpState.fromJson(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>);
  }

  Future<void> cmd(Map<String, dynamic> body) async {
    final r = await _http
        .post(_u('/api/cmd'), headers: {'Content-Type': 'application/json; charset=utf-8'}, body: jsonEncode(body))
        .timeout(_timeout);
    if (r.statusCode != 200) throw TpException('HTTP ${r.statusCode}');
  }

  Future<void> progress(double ratio) async {
    await _http
        .post(_u('/api/progress'),
            headers: {'Content-Type': 'application/json; charset=utf-8'}, body: jsonEncode({'ratio': ratio}))
        .timeout(_timeout)
        .catchError((_) => http.Response('', 200));
  }

  /// 导播端口发提醒（独立端口 8790），返回当前全部悬浮提醒
  Future<CuePack> cue(String text, int durationMs) async {
    final r = await _http
        .post(_u('/api/cue', director: true),
            headers: {'Content-Type': 'application/json; charset=utf-8'},
            body: jsonEncode({'text': text, 'duration': durationMs}))
        .timeout(_timeout);
    if (r.statusCode != 200) throw TpException('HTTP ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    return CuePack.fromJson(j);
  }

  /// 关掉指定的一条提醒
  Future<CuePack> removeCue(int id) async {
    final r = await _http
        .post(_u('/api/cue/remove', director: true),
            headers: {'Content-Type': 'application/json; charset=utf-8'}, body: jsonEncode({'id': id}))
        .timeout(_timeout);
    if (r.statusCode != 200) throw TpException('HTTP ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    return CuePack.fromJson(j);
  }

  Future<CuePack> cueState() async {
    final r = await _http.get(_u('/api/cue', director: true)).timeout(_timeout);
    if (r.statusCode != 200) throw TpException('HTTP ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    return CuePack.fromJson(j);
  }

  /// 语音识别结果 → 主端口，服务端负责定位与跟随
  Future<Map<String, dynamic>> asr(String text) async {
    final r = await _http
        .post(_u('/api/asr'),
            headers: {'Content-Type': 'application/json; charset=utf-8'}, body: jsonEncode({'text': text}))
        .timeout(_timeout);
    if (r.statusCode != 200) throw TpException('HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  /// 稿件库列表
  Future<List<Map<String, dynamic>>> scripts() async {
    final r = await _http.get(_u('/api/scripts')).timeout(_timeout);
    if (r.statusCode != 200) throw TpException('HTTP ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final raw = j['scripts'];
    return raw is List ? raw.map((e) => Map<String, dynamic>.from(e as Map)).toList() : [];
  }

  /// 让 PC 端载入某篇稿件
  Future<void> openScript(String id) async {
    final r = await _http
        .post(_u('/api/scripts/open'),
            headers: {'Content-Type': 'application/json; charset=utf-8'}, body: jsonEncode({'id': id}))
        .timeout(_timeout);
    if (r.statusCode != 200) throw TpException('HTTP ${r.statusCode}');
  }

  /// SSE：state / seek / cue
  Stream<TpEvent> events() async* {
    final req = http.Request('GET', _u('/events'));
    req.headers['Accept'] = 'text/event-stream';
    req.headers['Cache-Control'] = 'no-cache';
    final resp = await _http.send(req);
    if (resp.statusCode != 200) throw TpException('SSE HTTP ${resp.statusCode}');

    String type = 'message';
    final buf = StringBuffer();
    await for (final line in resp.stream.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.isEmpty) {
        if (buf.isNotEmpty) {
          try {
            final raw = buf.toString();
            final decoded = jsonDecode(raw);
            if (decoded is Map<String, dynamic>) yield TpEvent(type, decoded);
          } catch (_) {}
          buf.clear();
        }
        type = 'message';
        continue;
      }
      if (line.startsWith('event:')) {
        type = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        buf.write(line.substring(5).trim());
      }
    }
  }

  void close() => _http.close();
}

class CuePack {
  CuePack(this.cues, this.multi);
  final List<Cue> cues;
  final bool multi;

  Cue get last => cues.isEmpty ? Cue() : cues.last;

  factory CuePack.fromJson(Map<String, dynamic> j) {
    final raw = j['cues'];
    final list = <Cue>[];
    if (raw is List) {
      for (final e in raw) {
        list.add(Cue.fromJson(e));
      }
    } else if (j['cue'] is Map) {
      list.add(Cue.fromJson(j['cue']));
    } else {
      list.add(Cue.fromJson(j));
    }
    return CuePack(list, j['cueMulti'] == true);
  }
}

class TpException implements Exception {
  TpException(this.message);
  final String message;
  @override
  String toString() => message;
}
