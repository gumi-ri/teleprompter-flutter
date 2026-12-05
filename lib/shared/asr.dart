/// ASR 文本 ↔ 稿件定位
///
/// 两级匹配：
/// 1. 精确：把稿件与识别结果都归一化（去空白/标点/Markdown 符号，英文小写），
///    拿识别结果尾部片段在稿件里原样查找（最快、最准）；
/// 2. 模糊：发音不标准/识别出错时，用「字符二元组重合度 + LCS 相似度」在
///    上次位置附近的稿件窗口里滑窗比对，容忍错字、漏字、多字，找到最像的一段。
///
/// 只依赖纯 Dart，方便单测。
library;

class AsrMatch {
  const AsrMatch({
    required this.start,
    required this.end,
    required this.ratio,
    required this.hit,
    this.score = 1.0,
  });

  /// 稿件里的原始字符区间 [start, end)
  final int start;
  final int end;

  /// 按字符位置估算的滚动比例 0–1
  final double ratio;

  /// 实际命中的归一化片段
  final String hit;

  /// 相似度 0–1（精确命中为 1.0）
  final double score;

  @override
  String toString() => 'AsrMatch($start..$end ${(ratio * 100).round()}% '
      '${(score * 100).round()}% "$hit")';
}

class _Normalized {
  _Normalized(this.text, this.map, this.srcLen);
  final String text;

  /// 归一化后的第 i 个字符 → 原文下标
  final List<int> map;
  final int srcLen;
}

const String _punct =
    '，。、；：！？,.!?;:""\'\'“”‘’（）()《》〈〉<>【】[]{}「」『』…—–-~·`@#\$%^&*_+=|\\\\/ \t\r\n\u3000';

_Normalized _normalize(String src) {
  final sb = StringBuffer();
  final map = <int>[];
  for (var i = 0; i < src.length; i++) {
    final ch = src[i];
    if (_punct.contains(ch)) continue;
    // ASCII 字母统一小写；中文与数字保留
    final low = ch.toLowerCase();
    if (low.codeUnitAt(0) < 128 && !RegExp(r'[a-z0-9]').hasMatch(low)) continue;
    sb.write(low);
    map.add(i);
  }
  return _Normalized(sb.toString(), map, src.length);
}

/// 在 [script] 里定位 [asr] 说的是哪一段。
///
/// [around] 是上一次命中的原文起点（-1 表示没有），用来在重复句里挑最近的一处，
/// 避免「谢谢大家」重复出现时直接跳到全稿结尾。
AsrMatch? matchScript(
  String script,
  String asr, {
  int around = -1,
  int maxWindow = 16,
  int minWindow = 4,
}) {
  if (script.isEmpty) return null;
  final sn = _normalize(script);
  final an = _normalize(asr);
  if (an.text.isEmpty || sn.text.isEmpty) return null;

  final exact = _matchExact(sn, an, around, maxWindow, minWindow);
  if (exact != null) return exact;
  final fuzzy = _matchFuzzy(sn, an, around);
  if (fuzzy != null) return fuzzy;
  // 上次位置附近没找到，再全稿找一遍（用户可能直接跳读了别的段落）
  if (around >= 0) {
    final global = _matchFuzzy(sn, an, -1);
    if (global != null) return global;
  }
  return null;
}

AsrMatch? _matchExact(
  _Normalized sn,
  _Normalized an,
  int around,
  int maxWindow,
  int minWindow,
) {
  final w0 = an.text.length < maxWindow ? an.text.length : maxWindow;
  for (var w = w0; w >= minWindow; w--) {
    final probe = an.text.substring(an.text.length - w);
    final hits = _occurrences(sn.text, probe);
    if (hits.isEmpty) continue;
    var idx = hits.last;
    if (around >= 0) {
      var best = -1;
      var bestDist = 1 << 30;
      for (final h in hits) {
        final src = sn.map[h];
        final dist = (src - around).abs();
        if (dist < bestDist) {
          bestDist = dist;
          best = h;
        }
      }
      // 只有离上次位置不远才认（约 600 字内），否则按最后一次出现
      if (best >= 0 && bestDist < 600) idx = best;
    }
    final s = sn.map[idx];
    final e = sn.map[idx + w - 1] + 1;
    return AsrMatch(
      start: s,
      end: e,
      ratio: sn.srcLen == 0 ? 0 : (s / sn.srcLen).clamp(0.0, 1.0),
      hit: probe,
    );
  }
  return null;
}

/// 模糊匹配：用识别结果的尾部（最多 24 字）在稿件窗口里滑动。
///
/// 先用二元组（相邻两个字）重合数做粗筛，再对少量候选算 LCS 相似度，
/// 这样既有抗错字能力，又不会在几万字的稿件上卡住。
AsrMatch? _matchFuzzy(_Normalized sn, _Normalized an, int around) {
  const maxProbe = 24;
  final p = an.text.length <= maxProbe
      ? an.text
      : an.text.substring(an.text.length - maxProbe);
  if (p.length < 4) return null;
  final hay = sn.text;
  if (hay.length < 4) return null;

  var lo = 0;
  var hi = hay.length - 4;
  final anchor = around >= 0 ? _normIndexFor(sn, around) : -1;
  if (anchor >= 0) {
    lo = _max(0, anchor - 80);
    hi = _min(hay.length - 4, anchor + 560);
  }

  final grams = <String>{};
  for (var i = 0; i + 1 < p.length; i++) {
    grams.add(p.substring(i, i + 2));
  }

  final cand = <_Cand>[];
  for (var i = lo; i <= hi; i++) {
    final len = _min(p.length, hay.length - i);
    if (len < 4) continue;
    var hit = 0;
    for (var k = 0; k + 1 < len; k++) {
      if (grams.contains(hay.substring(i + k, i + k + 2))) hit++;
    }
    if (hit < 3) continue;
    cand.add(_Cand(i, len, hit));
  }
  if (cand.isEmpty) return null;
  cand.sort((a, b) => b.grams.compareTo(a.grams));
  final top = cand.length > 12 ? cand.sublist(0, 12) : cand;

  _Cand? best;
  var bestScore = 0.0;
  for (final c in top) {
    final sub = hay.substring(c.start, c.start + c.len);
    final lcs = _lcs(p, sub);
    final dice = 2.0 * lcs / (p.length + sub.length);
    if (lcs < 4 || dice < 0.50) continue;
    // 稍微偏向离上次位置近的候选，避免重复句乱跳
    var bonus = 0.0;
    if (anchor >= 0) {
      final dist = (c.start - anchor).abs();
      bonus = dist < 60 ? 0.06 : (dist < 220 ? 0.03 : 0.0);
    }
    // 首尾字对得上，说明窗口没偏（同样相似度时优先这种）
    if (hay.codeUnitAt(c.start) == p.codeUnitAt(0)) bonus += 0.06;
    if (hay.codeUnitAt(c.start + c.len - 1) == p.codeUnitAt(p.length - 1)) {
      bonus += 0.06;
    }
    final score = dice + bonus;
    if (score > bestScore) {
      bestScore = score;
      best = c;
      best.score = score;
    }
  }
  if (best == null) return null;

  final s = sn.map[best.start];
  final e = sn.map[best.start + best.len - 1] + 1;
  return AsrMatch(
    start: s,
    end: e,
    ratio: sn.srcLen == 0 ? 0 : (s / sn.srcLen).clamp(0.0, 1.0),
    hit: hay.substring(best.start, best.start + best.len),
    score: best.score.clamp(0.0, 1.0),
  );
}

class _Cand {
  _Cand(this.start, this.len, this.grams);
  final int start;
  final int len;
  final int grams;
  double score = 0;
}

int _normIndexFor(_Normalized sn, int srcIndex) {
  var lo = 0;
  var hi = sn.map.length - 1;
  if (hi < 0) return -1;
  if (srcIndex <= sn.map[0]) return 0;
  if (srcIndex >= sn.map[hi]) return hi;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (sn.map[mid] < srcIndex) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

int _lcs(String a, String b) {
  final n = b.length;
  var prev = List<int>.filled(n + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(n + 1, 0);
    final ca = a.codeUnitAt(i - 1);
    for (var j = 1; j <= n; j++) {
      cur[j] = ca == b.codeUnitAt(j - 1)
          ? prev[j - 1] + 1
          : (prev[j] > cur[j - 1] ? prev[j] : cur[j - 1]);
    }
    prev = cur;
  }
  return prev[n];
}

List<int> _occurrences(String haystack, String needle) {
  final out = <int>[];
  var from = 0;
  while (true) {
    final i = haystack.indexOf(needle, from);
    if (i < 0) break;
    out.add(i);
    from = i + 1;
  }
  return out;
}

int _min(int a, int b) => a < b ? a : b;
int _max(int a, int b) => a > b ? a : b;
