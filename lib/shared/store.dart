import 'dart:convert';
import 'dart:io';

/// 零插件持久化：%APPDATA%\Teleprompter\state.json
class TpStore {
  static String get dirPath {
    final appdata = Platform.environment['APPDATA'];
    if (Platform.isWindows && appdata != null && appdata.isNotEmpty) {
      return '$appdata\\Teleprompter';
    }
    return '${Directory.current.path}${Platform.pathSeparator}TeleprompterData';
  }

  static File get file => File('$dirPath${Platform.pathSeparator}state.json');

  static Map<String, dynamic> load() {
    try {
      final f = file;
      if (!f.existsSync()) return {};
      final raw = f.readAsStringSync();
      if (raw.isEmpty) return {};
      final j = jsonDecode(raw);
      return j is Map<String, dynamic> ? j : {};
    } catch (_) {
      return {};
    }
  }

  static void save(Map<String, dynamic> data) {
    try {
      Directory(dirPath).createSync(recursive: true);
      file.writeAsStringSync(jsonEncode(data));
    } catch (_) {}
  }
}
