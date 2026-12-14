import 'dart:convert';

/// One button on the deck. kind: "app" | "url" | "folder".
class DeckButton {
  final String id;
  String label;
  String kind;
  String target;
  String? icon; // base64 PNG from the computer (apps only)

  DeckButton({
    required this.id,
    required this.label,
    required this.kind,
    required this.target,
    this.icon,
  });

  Map<String, dynamic> toJson() =>
      {'id': id, 'label': label, 'kind': kind, 'target': target, 'icon': icon};

  factory DeckButton.fromJson(Map<String, dynamic> j) => DeckButton(
        id: j['id'] as String,
        label: j['label'] as String,
        kind: j['kind'] as String,
        target: j['target'] as String,
        icon: j['icon'] as String?,
      );
}

/// A paired computer. token == null means it was "Allow once".
class Computer {
  final String id;
  String name;
  String os; // darwin | win32
  List<String> hosts;
  int port;
  String? token;

  Computer({
    required this.id,
    required this.name,
    required this.os,
    required this.hosts,
    required this.port,
    this.token,
  });

  bool get isMac => os == 'darwin';

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'os': os, 'hosts': hosts, 'port': port, 'token': token};

  factory Computer.fromJson(Map<String, dynamic> j) => Computer(
        id: j['id'] as String,
        name: j['name'] as String,
        os: j['os'] as String,
        hosts: (j['hosts'] as List).cast<String>(),
        port: j['port'] as int,
        token: j['token'] as String?,
      );
}

/// What the QR code (or manual entry) gives us.
class PairInfo {
  final List<String> hosts;
  final int port;
  final String code;

  PairInfo({required this.hosts, required this.port, required this.code});

  static PairInfo? fromQr(String raw) {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j['app'] != 'ashdeck') return null;
      return PairInfo(
        hosts: (j['hosts'] as List).cast<String>(),
        port: j['port'] as int,
        code: j['code'] as String,
      );
    } catch (_) {
      return null;
    }
  }
}

class RemoteApp {
  final String name;
  final String path;
  RemoteApp(this.name, this.path);
}
