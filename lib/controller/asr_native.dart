import 'dart:async';

import 'package:flutter/services.dart';

/// 离线语音识别桥（Android 原生 sherpa-onnx，不用插件）
class AsrEvent {
  const AsrEvent(this.kind, this.text);

  /// partial / final / error / state
  final String kind;
  final String text;
}

class NativeAsr {
  static const MethodChannel _ch = MethodChannel('tp/asr');
  static final StreamController<AsrEvent> _ctl = StreamController<AsrEvent>.broadcast();
  static bool _inited = false;

  static Stream<AsrEvent> get events => _ctl.stream;

  static void init() {
    if (_inited) return;
    _inited = true;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'event') {
        final m = call.arguments;
        if (m is Map) {
          _ctl.add(AsrEvent(
            (m['kind'] ?? '').toString(),
            (m['text'] ?? '').toString(),
          ));
        }
      }
      return null;
    });
  }

  static Future<bool> available() async {
    init();
    try {
      return await _ch.invokeMethod<bool>('available') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> start() async {
    init();
    try {
      return await _ch.invokeMethod<bool>('start') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stop() async {
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
  }

  /// 返回一句可展示的诊断信息：引擎、模型、加载状态
  static Future<String> diag() async {
    init();
    try {
      final m = await _ch.invokeMethod<Map<dynamic, dynamic>>('diag');
      if (m == null) return '';
      final model = (m['model'] ?? '').toString();
      final ready = m['ready'] == true;
      return '引擎：离线 sherpa-onnx · $model · ${ready ? '模型就绪' : '模型未加载'}';
    } catch (_) {
      return '';
    }
  }
}
