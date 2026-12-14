import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'models.dart';

enum LinkState { idle, connecting, waitingApproval, connected, failed }

class DeckException implements Exception {
  final String message;
  DeckException(this.message);
  @override
  String toString() => message;
}

/// App state: saved computers, buttons, and the WebSocket link to the desktop agent.
class Deck extends ChangeNotifier {
  late SharedPreferences _prefs;

  String deviceId = '';
  String deviceName = 'Android phone';
  List<Computer> computers = [];
  String? currentId;
  List<DeckButton> buttons = [];

  LinkState state = LinkState.idle;
  String? status;

  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  int _seq = 0;
  final Map<int, Completer<Map<String, dynamic>>> _waiting = {};
  Timer? _retry;
  bool _busy = false;

  Computer? get current => computers.where((c) => c.id == currentId).firstOrNull;
  bool get connected => state == LinkState.connected;

  // ---------------- startup / storage ----------------

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    deviceId = _prefs.getString('deviceId') ?? _randomId();
    await _prefs.setString('deviceId', deviceId);
    deviceName = _prefs.getString('deviceName') ?? 'Android phone';
    final raw = jsonDecode(_prefs.getString('computers') ?? '[]') as List;
    computers = raw.map((e) => Computer.fromJson(e as Map<String, dynamic>)).toList();
    currentId = _prefs.getString('currentId');
    if (current == null && computers.isNotEmpty) currentId = computers.first.id;
    _loadButtons();
    notifyListeners();
    reconnect();
  }

  String _randomId() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> setDeviceName(String name) async {
    deviceName = name.trim().isEmpty ? 'Android phone' : name.trim();
    await _prefs.setString('deviceName', deviceName);
    notifyListeners();
  }

  Future<void> _saveComputers() async {
    await _prefs.setString('computers', jsonEncode(computers.map((c) => c.toJson()).toList()));
    if (currentId != null) await _prefs.setString('currentId', currentId!);
  }

  void _loadButtons() {
    final c = current;
    if (c == null) {
      buttons = [];
      return;
    }
    final raw = jsonDecode(_prefs.getString('buttons_${c.id}') ?? '[]') as List;
    buttons = raw.map((e) => DeckButton.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> _saveButtons() async {
    final c = current;
    if (c == null) return;
    await _prefs.setString('buttons_${c.id}', jsonEncode(buttons.map((b) => b.toJson()).toList()));
    notifyListeners();
  }

  // ---------------- buttons ----------------

  String newId() => _randomId();

  Future<void> upsertButton(DeckButton b) async {
    final i = buttons.indexWhere((x) => x.id == b.id);
    if (i >= 0) {
      buttons[i] = b;
    } else {
      buttons.add(b);
    }
    await _saveButtons();
  }

  Future<void> deleteButton(String id) async {
    buttons.removeWhere((b) => b.id == id);
    await _saveButtons();
  }

  Future<void> moveButton(String id, int delta) async {
    final i = buttons.indexWhere((b) => b.id == id);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= buttons.length) return;
    final b = buttons.removeAt(i);
    buttons.insert(j, b);
    await _saveButtons();
  }

  // ---------------- computers ----------------

  Future<void> switchComputer(String id) async {
    if (id == currentId) return;
    await _close();
    currentId = id;
    await _saveComputers();
    _loadButtons();
    state = LinkState.idle;
    status = null;
    notifyListeners();
    reconnect();
  }

  Future<void> forgetComputer(String id) async {
    if (id == currentId) await _close();
    computers.removeWhere((c) => c.id == id);
    await _prefs.remove('buttons_$id');
    if (currentId == id) currentId = computers.isEmpty ? null : computers.first.id;
    await _saveComputers();
    if (currentId == null) await _prefs.remove('currentId');
    _loadButtons();
    state = LinkState.idle;
    status = null;
    notifyListeners();
    reconnect();
  }

  // ---------------- connection ----------------

  Future<WebSocketChannel> _open(List<String> hosts, int port) async {
    for (final h in hosts) {
      final ch = WebSocketChannel.connect(Uri.parse('ws://$h:$port'));
      try {
        await ch.ready.timeout(const Duration(seconds: 3));
        return ch;
      } catch (_) {
        try {
          await ch.sink.close();
        } catch (_) {}
      }
    }
    throw DeckException('Could not reach the computer. Check both are on the same Wi-Fi and AshDeck is running.');
  }

  void _attach(WebSocketChannel ch) {
    _ch = ch;
    _sub = ch.stream.listen(
      (data) {
        try {
          final m = jsonDecode(data as String) as Map<String, dynamic>;
          final id = m['id'];
          if (id is int) {
            final c = _waiting.remove(id);
            if (c != null && !c.isCompleted) c.complete(m);
          }
        } catch (_) {}
      },
      onDone: _onDropped,
      onError: (_) => _onDropped(),
      cancelOnError: true,
    );
  }

  void _failWaiting() {
    for (final c in _waiting.values) {
      if (!c.isCompleted) c.completeError(DeckException('Disconnected'));
    }
    _waiting.clear();
  }

  void _onDropped() {
    _failWaiting();
    _ch = null;
    _sub = null;
    if (state == LinkState.connected) {
      state = LinkState.idle;
      status = 'Disconnected';
      notifyListeners();
      _scheduleRetry();
    }
  }

  Future<void> _close() async {
    _retry?.cancel();
    final ch = _ch;
    _ch = null;
    await _sub?.cancel();
    _sub = null;
    _failWaiting();
    if (ch != null) {
      try {
        await ch.sink.close();
      } catch (_) {}
    }
  }

  void _scheduleRetry() {
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 5), reconnect);
  }

  Future<Map<String, dynamic>> _send(Map<String, dynamic> msg,
      {Duration timeout = const Duration(seconds: 10)}) async {
    final ch = _ch;
    if (ch == null) throw DeckException('Not connected');
    final id = ++_seq;
    final c = Completer<Map<String, dynamic>>();
    _waiting[id] = c;
    ch.sink.add(jsonEncode({...msg, 'id': id}));
    try {
      return await c.future.timeout(timeout);
    } on TimeoutException {
      throw DeckException('The computer did not answer in time');
    } finally {
      _waiting.remove(id);
    }
  }

  Future<Map<String, dynamic>> _request(Map<String, dynamic> msg) async {
    final r = await _send(msg);
    if (r['type'] == 'error') throw DeckException(r['error'].toString());
    return r;
  }

  String _reason(dynamic r) {
    switch (r) {
      case 'bad_code':
        return 'Wrong or expired pairing code. Scan the QR code again.';
      case 'user_denied':
        return 'The computer denied the connection.';
      case 'token_invalid':
        return 'This phone was removed on the computer. Pair again.';
      default:
        return 'Connection refused ($r)';
    }
  }

  /// New pairing from a QR code or manual entry. The computer shows Allow / Allow once / Deny.
  Future<void> pair(PairInfo p) async {
    while (_busy) {
      await Future.delayed(const Duration(milliseconds: 100)); // let a running reconnect finish
    }
    _busy = true;
    await _close();
    state = LinkState.connecting;
    status = 'Connecting…';
    notifyListeners();
    try {
      _attach(await _open(p.hosts, p.port));
      state = LinkState.waitingApproval;
      status = 'Click "Allow" on your computer';
      notifyListeners();
      final r = await _send(
        {'type': 'hello', 'deviceId': deviceId, 'deviceName': deviceName, 'code': p.code},
        timeout: const Duration(minutes: 2),
      );
      if (r['type'] != 'welcome') throw DeckException(_reason(r['reason']));
      final m = r['machine'] as Map<String, dynamic>;
      final comp = Computer(
        id: m['id'] as String,
        name: m['name'] as String,
        os: m['os'] as String,
        hosts: p.hosts,
        port: p.port,
        token: r['token'] as String?,
      );
      computers.removeWhere((c) => c.id == comp.id);
      computers.add(comp);
      currentId = comp.id;
      await _saveComputers();
      _loadButtons();
      state = LinkState.connected;
      status = null;
      notifyListeners();
    } catch (e) {
      await _close();
      state = LinkState.failed;
      status = e.toString();
      notifyListeners();
      rethrow;
    } finally {
      _busy = false;
    }
  }

  /// Reconnect to the current computer with its saved token ("Allow").
  Future<void> reconnect() async {
    _retry?.cancel();
    final c = current;
    if (c == null || _busy || (connected && _ch != null)) return;
    if (c.token == null) {
      state = LinkState.idle;
      status = 'This computer was "Allow once". Scan its QR code to connect again.';
      notifyListeners();
      return;
    }
    _busy = true;
    await _close();
    state = LinkState.connecting;
    status = 'Connecting to ${c.name}…';
    notifyListeners();
    try {
      _attach(await _open(c.hosts, c.port));
      final r = await _send({'type': 'hello', 'deviceId': deviceId, 'deviceName': deviceName, 'token': c.token});
      if (r['type'] != 'welcome') {
        if (r['reason'] == 'token_invalid') {
          c.token = null;
          await _saveComputers();
        }
        throw DeckException(_reason(r['reason']));
      }
      state = LinkState.connected;
      status = null;
      notifyListeners();
    } catch (e) {
      await _close();
      state = LinkState.failed;
      status = e.toString();
      notifyListeners();
      if (c.token != null) _scheduleRetry();
    } finally {
      _busy = false;
    }
  }

  // ---------------- actions ----------------

  Future<void> press(DeckButton b) =>
      _request({'type': 'run', 'action': {'kind': b.kind, 'target': b.target}});

  Future<List<RemoteApp>> listApps() async {
    final r = await _request({'type': 'list_apps'});
    return (r['apps'] as List)
        .map((e) => RemoteApp((e as Map)['name'] as String, e['path'] as String))
        .toList();
  }

  Future<String?> getIcon(String path) async {
    try {
      final r = await _request({'type': 'get_icon', 'path': path});
      return r['icon'] as String?;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }
}
