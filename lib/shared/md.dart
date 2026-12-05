import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// 轻量 Markdown：标题 / 段落（一行一段）/ 表格 / 列表 / 引用 / 分隔线
///
/// 每个块都带 `srcStart/srcEnd`（在原始稿件里的字符区间），ASR 高亮据此定位。
sealed class MdBlock {
  const MdBlock({this.srcStart = 0, this.srcEnd = 0});
  final int srcStart;
  final int srcEnd;
}

class MdHeading extends MdBlock {
  const MdHeading(this.level, this.text, {super.srcStart, super.srcEnd});
  final int level;
  final String text;
}

class MdPara extends MdBlock {
  const MdPara(this.text, {super.srcStart, super.srcEnd});
  final String text;
}

class MdTable extends MdBlock {
  const MdTable(this.head, this.rows, {super.srcStart, super.srcEnd});
  final List<String> head;
  final List<List<String>> rows;
}

class MdList extends MdBlock {
  const MdList(this.items, this.ordered, this.start, {super.srcStart, super.srcEnd});
  final List<String> items;
  final bool ordered;
  final int start;
}

class MdQuote extends MdBlock {
  const MdQuote(this.text, {super.srcStart, super.srcEnd});
  final String text;
}

class MdRule extends MdBlock {
  const MdRule();
}

class MdGap extends MdBlock {
  const MdGap();
}

class MdDoc {
  MdDoc(this.blocks);
  final List<MdBlock> blocks;

  static final RegExp _sep = RegExp(r'^[|:\- ]+$');
  static final RegExp _rule = RegExp(r'^(\*\*\*|---|___)$');

  static List<String> _cells(String s) =>
      s.trim().replaceFirst(RegExp(r'^\|'), '').replaceFirst(RegExp(r'\|$'), '').split('|').map((e) => e.trim()).toList();

  static MdDoc parse(String src) {
    final clean = src.replaceAll('\r', '');
    final lines = clean.split('\n');
    final starts = <int>[];
    var pos = 0;
    for (final l in lines) {
      starts.add(pos);
      pos += l.length + 1;
    }
    int endOf(int lineIdx) =>
        (starts[lineIdx.clamp(0, lines.length - 1)] + lines[lineIdx.clamp(0, lines.length - 1)].length);
    final blocks = <MdBlock>[];
    var i = 0;
    while (i < lines.length) {
      final t = lines[i].trim();
      if (t.isEmpty) {
        blocks.add(const MdGap());
        i++;
        continue;
      }
      final from = starts[i];
      final i0 = i;

      // 表格
      if (t.startsWith('|') && i + 1 < lines.length && _sep.hasMatch(lines[i + 1].trim()) && lines[i + 1].contains('-')) {
        final head = _cells(lines[i]);
        i += 2;
        final rows = <List<String>>[];
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          rows.add(_cells(lines[i]));
          i++;
        }
        blocks.add(MdTable(head, rows, srcStart: from, srcEnd: endOf(i - 1)));
        continue;
      }

      // 标题
      final h = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(t);
      if (h != null) {
        final lv = h.group(1)!.length;
        blocks.add(MdHeading(lv > 3 ? 3 : lv, h.group(2)!.trim(), srcStart: from, srcEnd: endOf(i0)));
        i++;
        continue;
      }

      // 分隔线
      if (_rule.hasMatch(t)) {
        blocks.add(const MdRule());
        i++;
        continue;
      }

      // 引用
      if (t.startsWith('>')) {
        final buf = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          buf.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        blocks.add(MdQuote(buf.join(' '), srcStart: from, srcEnd: endOf(i - 1)));
        continue;
      }

      // 列表
      final ul = RegExp(r'^[-*+]\s+(.*)$').firstMatch(t);
      final ol = RegExp(r'^(\d+)[.)]\s+(.*)$').firstMatch(t);
      if (ul != null || ol != null) {
        final ordered = ol != null;
        final start = ordered ? int.tryParse(ol.group(1)!) ?? 1 : 1;
        final items = <String>[];
        while (i < lines.length) {
          final cur = lines[i].trim();
          final u = RegExp(r'^[-*+]\s+(.*)$').firstMatch(cur);
          final o = RegExp(r'^(\d+)[.)]\s+(.*)$').firstMatch(cur);
          if (u == null && o == null) break;
          items.add(u != null ? u.group(1)! : o!.group(2)!);
          i++;
        }
        blocks.add(MdList(items, ordered, start, srcStart: from, srcEnd: endOf(i - 1)));
        continue;
      }

      blocks.add(MdPara(t, srcStart: from, srcEnd: endOf(i0)));
      i++;
    }
    return MdDoc(blocks);
  }
}

/// 行内样式：**粗体**、*斜体*、`代码`、[文字](链接) 取文字
List<InlineSpan> mdInline(String s, TextStyle base, {double boldW = 800}) {
  TextStyle bold(TextStyle b) => b.copyWith(
        fontWeight: tpFontWeight(boldW),
        fontVariations: [FontVariation('wght', boldW)],
      );
  final out = <InlineSpan>[];
  final buf = StringBuffer();
  void flush() {
    if (buf.isNotEmpty) {
      out.add(TextSpan(text: buf.toString()));
      buf.clear();
    }
  }

  var i = 0;
  while (i < s.length) {
    if (s.startsWith('**', i) || s.startsWith('__', i)) {
      final tag = s.substring(i, i + 2);
      final e = s.indexOf(tag, i + 2);
      if (e > i + 2) {
        flush();
        out.add(TextSpan(text: s.substring(i + 2, e), style: bold(base)));
        i = e + 2;
        continue;
      }
    }
    if (s[i] == '`') {
      final e = s.indexOf('`', i + 1);
      if (e > i + 1) {
        flush();
        out.add(TextSpan(
          text: s.substring(i + 1, e),
          style: base.copyWith(fontFamily: 'Consolas', fontWeight: FontWeight.w600),
        ));
        i = e + 1;
        continue;
      }
    }
    if (s[i] == '*') {
      final e = s.indexOf('*', i + 1);
      if (e > i + 1) {
        flush();
        out.add(TextSpan(text: s.substring(i + 1, e), style: base.copyWith(fontStyle: FontStyle.italic)));
        i = e + 1;
        continue;
      }
    }
    if (s[i] == '[') {
      final close = s.indexOf('](', i);
      final rp = close > 0 ? s.indexOf(')', close) : -1;
      if (close > 0 && rp > 0) {
        flush();
        out.add(TextSpan(text: s.substring(i + 1, close)));
        i = rp + 1;
        continue;
      }
    }
    buf.write(s[i]);
    i++;
  }
  flush();
  return out;
}

/// 把 MdDoc 渲染成一组 widget（PC 提词页用，字号/字重跟着设置走）
class MdView extends StatelessWidget {
  const MdView({
    super.key,
    required this.doc,
    required this.fontSize,
    this.color,
    this.family,
    this.weight = 600,
    this.asrStart = -1,
    this.asrEnd = -1,
  });

  final MdDoc doc;
  final double fontSize;

  /// 正文颜色；null 表示用当前调色板的正文色（随亮/暗主题变）
  final Color? color;

  /// 内置思源黑体 VF 的 family；null 表示系统字体
  final String? family;

  /// 正文可变字重 100–900
  final double weight;

  /// ASR 命中的字符区间；-1 表示没开/没命中
  final int asrStart;
  final int asrEnd;

  TextStyle _w(TextStyle base, double w, {Color? color, double? size, double? height, FontStyle? fontStyle}) => base.copyWith(
        fontSize: size,
        color: color,
        height: height,
        fontStyle: fontStyle,
        fontWeight: tpFontWeight(w),
        fontVariations: [FontVariation('wght', w.clamp(TpFont.wMin, TpFont.wMax))],
      );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [for (final b in doc.blocks) _decorate(_block(b, context), b)],
    );
  }

  /// ASR 高亮：已念过的块变淡，当前命中的块加琥珀底色 + 左侧竖条（不改变排版宽度，避免跳字）
  Widget _decorate(Widget child, MdBlock b) {
    if (asrStart < 0 || b is MdGap || b is MdRule) return child;
    final current = b.srcStart < asrEnd && b.srcEnd > asrStart;
    final spoken = !current && b.srcEnd > 0 && b.srcEnd <= asrStart;
    Widget out = child;
    if (current) {
      out = Stack(
        fit: StackFit.passthrough,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: TpColors.amber.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(8),
            ),
            child: out,
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 6,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: TpColors.amber,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ],
      );
    } else if (spoken) {
      out = Opacity(opacity: 0.42, child: out);
    }
    return out;
  }

  Widget _block(MdBlock b, BuildContext ctx) {
    final base = tpStyle(
      size: fontSize,
      weight: weight,
      family: family,
      color: color ?? TpColors.text,
      height: 1.55,
      letterSpacing: 0.2,
    );
    final boldW = tpWeightShift(weight, 250);
    switch (b) {
      case MdGap():
        return SizedBox(height: fontSize * 0.45);
      case MdHeading(level: final lv, text: final text):
        final size = lv == 1 ? fontSize * 1.32 : (lv == 2 ? fontSize * 1.14 : fontSize * 0.9);
        final col = lv == 3
            ? (TpColors.isLight ? const Color(0xFFB23A00) : const Color(0xFFFF8A63))
            : TpColors.amber;
        final style = _w(base, tpWeightShift(weight, 200), size: size, color: col).copyWith(letterSpacing: 0.3);
        if (lv == 1) {
          return Padding(
            padding: EdgeInsets.only(top: fontSize * 0.12, bottom: fontSize * 0.34),
            child: Text.rich(TextSpan(children: mdInline(text, style, boldW: boldW), style: style)),
          );
        }
        if (lv == 2) {
          return Padding(
            padding: EdgeInsets.only(top: fontSize * 0.26, bottom: fontSize * 0.3),
            child: Text.rich(TextSpan(children: mdInline(text, style, boldW: boldW), style: style)),
          );
        }
        return Padding(
          padding: EdgeInsets.only(top: fontSize * 0.18, bottom: fontSize * 0.26),
          child: Container(
            decoration: const BoxDecoration(
              border: Border(left: BorderSide(color: TpColors.primary, width: 5)),
            ),
            padding: const EdgeInsets.only(left: 10),
            child: Text.rich(TextSpan(children: mdInline(text, style, boldW: boldW), style: style)),
          ),
        );
      case MdPara(text: final text):
        return Text.rich(TextSpan(children: mdInline(text, base, boldW: boldW), style: base));
      case MdQuote(text: final text):
        final qs = _w(base, weight, color: TpColors.textDim);
        return Padding(
          padding: EdgeInsets.symmetric(vertical: fontSize * 0.1),
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: TpColors.primary.withValues(alpha: 0.9), width: 4)),
            ),
            padding: const EdgeInsets.only(left: 12),
            child: Text.rich(
              TextSpan(children: mdInline(text, qs, boldW: boldW), style: qs),
              style: qs,
            ),
          ),
        );
      case MdRule():
        return Padding(
          padding: EdgeInsets.symmetric(vertical: fontSize * 0.3),
          child: Container(height: 2, color: TpColors.primary.withValues(alpha: 0.55)),
        );
      case MdList(items: final items, ordered: final ordered, start: final start):
        final style = _w(base, weight, size: fontSize * 0.94);
        final bullet = _w(base, tpWeightShift(weight, 200), size: fontSize * 0.94, color: TpColors.primary);
        return Padding(
          padding: EdgeInsets.only(top: fontSize * 0.06, bottom: fontSize * 0.2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var k = 0; k < items.length; k++)
                Padding(
                  padding: EdgeInsets.only(bottom: fontSize * 0.1),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: fontSize * 0.95,
                        child: Text(ordered ? '${start + k}.' : '›', style: bullet),
                      ),
                      Expanded(
                        child: Text.rich(TextSpan(children: mdInline(items[k], style, boldW: boldW), style: style)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      case MdTable(head: final head, rows: final rows):
        final tSize = (fontSize * 0.44).clamp(13.0, 30.0);
        final flex = head.length == 4
            ? const [16, 20, 44, 20]
            : List<int>.filled(head.length, 100 ~/ (head.isEmpty ? 1 : head.length));
        final tStyle = _w(base, tpWeightShift(weight, -120), size: tSize, height: 1.4);
        final hWeight = tpWeightShift(weight, 180);
        final hStyle = _w(base, hWeight, size: tSize * 0.96, height: 1.4);
        Widget cell(String text, {bool header = false}) => Container(
              padding: EdgeInsets.symmetric(horizontal: tSize * 0.5, vertical: tSize * 0.42),
              color: header ? TpColors.primary.withValues(alpha: 0.24) : null,
              child: Text.rich(
                TextSpan(
                  children: mdInline(text, header ? hStyle : tStyle, boldW: boldW),
                  style: header ? hStyle : tStyle,
                ),
              ),
            );
        return Padding(
          padding: EdgeInsets.symmetric(vertical: fontSize * 0.22),
          child: Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.top,
            columnWidths: {
              for (var c = 0; c < flex.length; c++) c: FlexColumnWidth(flex[c].toDouble()),
            },
            border: TableBorder.all(color: TpColors.line, width: 1),
            children: [
              TableRow(children: [for (var c = 0; c < head.length; c++) cell(head[c], header: true)]),
              for (var r = 0; r < rows.length; r++)
                TableRow(
                  decoration: BoxDecoration(
                    color: r.isOdd ? (TpColors.isLight ? Color(0x0F2A1608) : Colors.white.withValues(alpha: 0.045)) : Colors.transparent,
                  ),
                  children: [
                    for (var c = 0; c < head.length; c++) cell(c < rows[r].length ? rows[r][c] : ''),
                  ],
                ),
            ],
          ),
        );
    }
  }
}
