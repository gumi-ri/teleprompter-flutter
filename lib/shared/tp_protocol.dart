import 'dart:io';

/// 协议常量：与旧版 Node 实现保持一致，便于浏览器/脚本继续调用
class TpConst {
  static const int port = 8787;
  static const int directorPort = 8790;
  static const int discoveryPort = 41234;
  static const String discoveryQuery = 'TP-DISCOVER-V1';
  static const String discoveryMagic = 'teleprompter';
  static const String version = '2.5.2';
}

class Cue {
  Cue({this.text = '', this.duration = 0, this.ts = 0, this.id = 0});
  final String text;
  final int duration; // 毫秒，0 = 常驻
  final int ts;
  final int id;

  bool get visible {
    if (text.isEmpty) return false;
    if (duration <= 0) return true;
    return DateTime.now().millisecondsSinceEpoch - ts < duration;
  }

  int get remainingMs {
    if (duration <= 0) return 0;
    final left = duration - (DateTime.now().millisecondsSinceEpoch - ts);
    return left < 0 ? 0 : left;
  }

  factory Cue.fromJson(dynamic j) {
    if (j is! Map) return Cue();
    return Cue(
      text: (j['text'] ?? '').toString(),
      duration: int.tryParse('${j['duration'] ?? 0}') ?? 0,
      ts: int.tryParse('${j['ts'] ?? 0}') ?? 0,
      id: int.tryParse('${j['id'] ?? 0}') ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {'text': text, 'duration': duration, 'ts': ts, 'id': id};
}

/// 提词窗口状态（PC 端权威，控制端只读）
class TpState {
  TpState({
    this.text = '',
    this.textRev = 1,
    this.playing = false,
    this.speed = 56,
    this.font = 64,
    this.line = 1.55,
    this.face = 'vf',
    this.weight = 600,
    this.mirrorH = false,
    this.mirrorV = false,
    this.nudge = 0,
    this.progress = 0,
    this.md = true,
    this.cueMulti = false,
    List<Cue>? cues,
    Cue? cue,
    this.asrOn = false,
    this.asrFollow = true,
    this.asrText = '',
    this.asrStart = -1,
    this.asrEnd = -1,
    this.maskOn = false,
    this.maskX = 0.34,
    this.maskY = 0.58,
    this.maskW = 0.32,
    this.maskH = 0.38,
    this.themeMode = 'system',
  })  : cue = cue ?? Cue(),
        cues = cues ?? <Cue>[];

  String text;
  int textRev;
  bool playing;
  double speed;
  double font;
  double line;
  String face; // 'vf' 内置思源黑体可变字体 / 'sys' 系统字体
  double weight; // 可变字重 100–900，无级
  bool mirrorH;
  bool mirrorV;
  int nudge;
  double progress;
  bool md;
  Cue cue;

  /// 判重提醒模式：true = 可同时悬浮多条
  bool cueMulti;

  /// 当前仍在悬浮的提醒（单条模式下最多 1 条）
  List<Cue> cues;

  /// 语音跟随（ASR）：总开关 / 自动滚动 / 最近识别原文 / 命中的稿件字符区间
  bool asrOn;
  bool asrFollow;
  String asrText;
  int asrStart;
  int asrEnd;

  /// 相机屏蔽区（归一化 0–1，相对提词窗口）
  bool maskOn;
  double maskX;
  double maskY;
  double maskW;
  double maskH;

  /// 主题：system / light / dark（两端共用，PC 端持久化）
  String themeMode;

  factory TpState.fromJson(Map<String, dynamic> j) {
    double d(dynamic v, double fallback) => v == null ? fallback : (double.tryParse('$v') ?? fallback);
    final rawCues = j['cues'];
    var cues = <Cue>[];
    if (rawCues is List) {
      cues = rawCues.map((e) => Cue.fromJson(e)).toList();
    }
    final latest = Cue.fromJson(j['cue']);
    if (cues.isEmpty && latest.text.isNotEmpty) cues = [latest];
    return TpState(
      text: (j['text'] ?? '').toString(),
      textRev: int.tryParse('${j['textRev'] ?? 1}') ?? 1,
      playing: j['playing'] == true,
      speed: d(j['speed'], 56),
      font: d(j['font'], 64),
      line: d(j['line'], 1.55),
      face: (j['face'] ?? 'vf').toString() == 'sys' ? 'sys' : 'vf',
      weight: d(j['weight'], 600),
      mirrorH: j['mirrorH'] == true,
      mirrorV: j['mirrorV'] == true,
      nudge: int.tryParse('${j['nudge'] ?? 0}') ?? 0,
      progress: d(j['progress'], 0),
      md: j['md'] != false,
      cue: latest,
      cueMulti: j['cueMulti'] == true,
      cues: cues,
      asrOn: j['asrOn'] == true,
      asrFollow: j['asrFollow'] != false,
      asrText: (j['asrText'] ?? '').toString(),
      asrStart: int.tryParse('${j['asrStart'] ?? -1}') ?? -1,
      asrEnd: int.tryParse('${j['asrEnd'] ?? -1}') ?? -1,
      maskOn: j['maskOn'] == true,
      maskX: d(j['maskX'], 0.34),
      maskY: d(j['maskY'], 0.58),
      maskW: d(j['maskW'], 0.32),
      maskH: d(j['maskH'], 0.38),
      themeMode: switch ((j['themeMode'] ?? 'system').toString()) {
        'light' => 'light',
        'dark' => 'dark',
        _ => 'system',
      },
    );
  }

  Map<String, dynamic> toJson() => {
        'text': text,
        'textRev': textRev,
        'playing': playing,
        'speed': speed,
        'font': font,
        'line': line,
        'face': face,
        'weight': weight,
        'mirrorH': mirrorH,
        'mirrorV': mirrorV,
        'nudge': nudge,
        'progress': progress,
        'md': md,
        'cueMulti': cueMulti,
        'cues': [for (final c in cues) c.toJson()],
        'cue': (cues.isEmpty ? cue : cues.last).toJson(),
        'asrOn': asrOn,
        'asrFollow': asrFollow,
        'asrText': asrText,
        'asrStart': asrStart,
        'asrEnd': asrEnd,
        'maskOn': maskOn,
        'maskX': maskX,
        'maskY': maskY,
        'maskW': maskW,
        'maskH': maskH,
        'themeMode': themeMode,
      };
}

/// 发现到的 PC 端
class TpTarget {
  TpTarget({
    required this.host,
    this.name = '',
    this.port = TpConst.port,
    this.directorPort = TpConst.directorPort,
    this.version = '',
    this.lastSeen = 0,
    this.manual = false,
  });

  final String host;
  String name;
  int port;
  int directorPort;
  String version;
  int lastSeen;
  bool manual;

  String get key => '$host:$port';
  String get label => name.isEmpty ? host : '$name · $host';

  factory TpTarget.fromJson(Map<String, dynamic> j, String host) => TpTarget(
        host: host,
        name: (j['name'] ?? '').toString(),
        port: int.tryParse('${j['port'] ?? TpConst.port}') ?? TpConst.port,
        directorPort: int.tryParse('${j['directorPort'] ?? TpConst.directorPort}') ?? TpConst.directorPort,
        version: (j['ver'] ?? '').toString(),
        lastSeen: DateTime.now().millisecondsSinceEpoch,
      );

  Map<String, dynamic> toJson() => {
        'tp': TpConst.discoveryMagic,
        'name': name,
        'port': port,
        'directorPort': directorPort,
        'ver': version,
      };
}

/// 本机局域网 IPv4（过滤 VPN/TUN 之类）
Future<List<String>> lanIPv4() async {
  final out = <String>[];
  try {
    final ifs = await NetworkInterface.list(includeLinkLocal: false, type: InternetAddressType.IPv4);
    for (final i in ifs) {
      for (final a in i.addresses) {
        if (a.isLoopback) continue;
        final s = a.address;
        if (s.startsWith('11.') || s.startsWith('10.18.')) continue; // FlClash TUN 常见段
        if (s.startsWith('169.254.')) continue;
        out.add(s);
      }
    }
  } catch (_) {}
  out.sort((a, b) {
    int rank(String s) {
      if (s.startsWith('192.168.')) return 0;
      if (s.startsWith('172.')) return 1;
      if (s.startsWith('10.')) return 2;
      return 3;
    }

    final r = rank(a) - rank(b);
    return r != 0 ? r : a.compareTo(b);
  });
  return out;
}
