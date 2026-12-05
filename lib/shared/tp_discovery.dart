import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'tp_protocol.dart';

/// PC 端：监听发现查询、周期性广播自己
///
/// 注意：发送与接收用两个独立 socket。
/// Windows 上广播到 255.255.255.255 会招来同网段主机的 ICMP 端口不可达，
/// 该错误会挂在“发送过广播”的那个 socket 上；如果同一个 socket 还负责接收，
/// Dart VM 的 recvfrom 会踩到未处理的错误码直接崩掉（socket_base.cc unreachable）。
/// 拆开后，接收 socket 从不发包，也就不会收到 ICMP。
class TpAdvertiser {
  TpAdvertiser({required this.name, this.port = TpConst.port, this.directorPort = TpConst.directorPort});

  final String name;
  final int port;
  final int directorPort;
  RawDatagramSocket? _recv;
  RawDatagramSocket? _send;
  Timer? _timer;

  Future<void> start() async {
    try {
      _recv = await RawDatagramSocket.bind(InternetAddress.anyIPv4, TpConst.discoveryPort,
          reuseAddress: true, reusePort: false);
      _recv!.listen(_onEvent, onError: (_) {}, cancelOnError: false);
    } catch (_) {
      _recv = null;
    }
    try {
      _send = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _send!.broadcastEnabled = true;
    } catch (_) {
      _send = null;
    }
    if (_send == null) {
      _recv?.close();
      _recv = null;
      return; // 无法发送时静默降级：仍可用手动 IP 连接
    }
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _announce());
    _announce();
  }

  void _onEvent(RawSocketEvent e) {
    if (e != RawSocketEvent.read) return;
    Datagram? dg;
    try {
      dg = _recv?.receive();
    } catch (_) {
      return;
    }
    if (dg == null) return;
    String text;
    try {
      text = utf8.decode(dg.data, allowMalformed: true).trim();
    } catch (_) {
      return;
    }
    final isQuery = text == TpConst.discoveryQuery || (text.startsWith('{') && text.contains('"discover"'));
    if (!isQuery) return;
    // 关键：查询包是从控制端的“发送 socket”（随机端口）发出的，
    // 而控制端只在 discoveryPort(41234) 上收包。回包必须回到 41234，
    // 回到 dg.port 会落到对方的发送 socket 上，永远收不到。
    _sendTo(dg.address, TpConst.discoveryPort);
  }

  Map<String, dynamic> _payload() => {
        'tp': TpConst.discoveryMagic,
        'name': name,
        'port': port,
        'directorPort': directorPort,
        'ver': TpConst.version,
      };

  void _sendTo(InternetAddress addr, int port) {
    try {
      _send?.send(utf8.encode(jsonEncode(_payload())), addr, port);
    } catch (_) {}
  }

  void _announce() {
    try {
      _send?.send(utf8.encode(jsonEncode(_payload())), InternetAddress('255.255.255.255'), TpConst.discoveryPort);
    } catch (_) {}
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _recv?.close();
    _recv = null;
    _send?.close();
    _send = null;
  }
}

/// 控制端（Android）：局域网自动发现
class TpDiscovery {
  final Map<String, TpTarget> _found = {};
  final StreamController<List<TpTarget>> _out = StreamController<List<TpTarget>>.broadcast();
  RawDatagramSocket? _recv;
  RawDatagramSocket? _send;
  Timer? _queryTimer;
  Timer? _pruneTimer;

  Stream<List<TpTarget>> get stream => _out.stream;
  List<TpTarget> get current => _list();

  Future<void> start() async {
    try {
      _recv = await RawDatagramSocket.bind(InternetAddress.anyIPv4, TpConst.discoveryPort,
          reuseAddress: true, reusePort: false);
      _recv!.listen(_onEvent, onError: (_) {}, cancelOnError: false);
    } catch (_) {
      _recv = null; // 端口被占用时仍然可以手动填 IP
    }
    try {
      _send = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _send!.broadcastEnabled = true;
    } catch (_) {
      _send = null;
    }
    if (_recv == null || _send == null) return;
    _queryTimer = Timer.periodic(const Duration(seconds: 2), (_) => _query());
    _pruneTimer = Timer.periodic(const Duration(seconds: 2), (_) => _prune());
    _query();
  }

  void _query() {
    try {
      _send?.send(utf8.encode(TpConst.discoveryQuery), InternetAddress('255.255.255.255'), TpConst.discoveryPort);
    } catch (_) {}
  }

  void _onEvent(RawSocketEvent e) {
    if (e != RawSocketEvent.read) return;
    Datagram? dg;
    try {
      dg = _recv?.receive();
    } catch (_) {
      return;
    }
    if (dg == null) return;
    String text;
    try {
      text = utf8.decode(dg.data, allowMalformed: true).trim();
    } catch (_) {
      return;
    }
    if (!text.startsWith('{') || !text.contains(TpConst.discoveryMagic)) return;
    try {
      final j = jsonDecode(text) as Map<String, dynamic>;
      if (j['tp'] != TpConst.discoveryMagic) return;
      final t = TpTarget.fromJson(j, dg.address.address);
      _found[t.key] = t;
      _emit();
    } catch (_) {}
  }

  void _prune() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _found.removeWhere((k, v) => now - v.lastSeen > 9000);
    _emit();
  }

  List<TpTarget> _list() {
    final l = _found.values.toList()..sort((a, b) => a.name.compareTo(b.name));
    return l;
  }

  void _emit() {
    if (!_out.isClosed) _out.add(_list());
  }

  void stop() {
    _queryTimer?.cancel();
    _pruneTimer?.cancel();
    _recv?.close();
    _recv = null;
    _send?.close();
    _send = null;
    if (!_out.isClosed) _out.close();
  }
}
