import 'dart:io';

import 'store.dart';

/// 稿件库里的一条记录
class TpScript {
  const TpScript({
    required this.id,
    required this.title,
    required this.preview,
    required this.size,
    required this.mtime,
  });

  final String id;
  final String title;
  final String preview;
  final int size;
  final int mtime;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'preview': preview,
        'size': size,
        'mtime': mtime,
      };
}

/// 稿件库：%APPDATA%\Teleprompter\scripts\*.md
///
/// 文件名就是 id，标题取稿件第一行（去掉 # 和首尾空白）。
class TpScriptLib {
  static Directory get dir {
    final sep = Platform.pathSeparator;
    return Directory('${TpStore.dirPath}${sep}scripts');
  }

  static final RegExp _idOk = RegExp(r'^[A-Za-z0-9_\-]{1,64}$');

  static File? _fileOf(String id) {
    if (!_idOk.hasMatch(id)) return null;
    return File('${dir.path}${Platform.pathSeparator}$id.md');
  }

  static String titleOf(String text) {
    for (final raw in text.split('\n')) {
      final t = raw.trim().replaceFirst(RegExp(r'^#{1,6}\s*'), '').trim();
      if (t.isEmpty) continue;
      final cut = t.length > 40 ? '${t.substring(0, 40)}…' : t;
      return cut;
    }
    return '未命名稿件';
  }

  static String previewOf(String text) {
    final flat = text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !e.startsWith('|') && !RegExp(r'^[-*+]').hasMatch(e))
        .map((e) => e.replaceFirst(RegExp(r'^#{1,6}\s*'), ''))
        .join(' ');
    return flat.length > 70 ? '${flat.substring(0, 70)}…' : flat;
  }

  static List<TpScript> list() {
    final out = <TpScript>[];
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
      for (final f in dir.listSync().whereType<File>()) {
        final name = f.path.split(Platform.pathSeparator).last;
        if (!name.endsWith('.md')) continue;
        final id = name.substring(0, name.length - 3);
        if (!_idOk.hasMatch(id)) continue;
        try {
          final text = f.readAsStringSync();
          final stat = f.statSync();
          out.add(TpScript(
            id: id,
            title: titleOf(text),
            preview: previewOf(text),
            size: stat.size,
            mtime: stat.modified.millisecondsSinceEpoch,
          ));
        } catch (_) {}
      }
    } catch (_) {}
    out.sort((a, b) => b.mtime.compareTo(a.mtime));
    return out;
  }

  static String? read(String id) {
    final f = _fileOf(id);
    if (f == null) return null;
    try {
      return f.existsSync() ? f.readAsStringSync() : null;
    } catch (_) {
      return null;
    }
  }

  /// 保存（id 为空则新建），返回新记录
  static TpScript? save(String title, String text, {String? id}) {
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final useId = (id != null && _idOk.hasMatch(id))
          ? id
          : 's${DateTime.now().millisecondsSinceEpoch}';
      final f = File('${dir.path}${Platform.pathSeparator}$useId.md');
      // 首行不是标题就把用户填的标题补成 Markdown 一级标题
      var body = text;
      final first = text.trimLeft();
      if (!first.startsWith('#')) {
        body = '# ${title.trim().isEmpty ? '未命名稿件' : title.trim()}\n\n$body';
      }
      f.writeAsStringSync(body);
      final stat = f.statSync();
      return TpScript(
        id: useId,
        title: titleOf(body),
        preview: previewOf(body),
        size: stat.size,
        mtime: stat.modified.millisecondsSinceEpoch,
      );
    } catch (_) {
      return null;
    }
  }

  static bool remove(String id) {
    final f = _fileOf(id);
    if (f == null) return false;
    try {
      if (!f.existsSync()) return false;
      f.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }
}
