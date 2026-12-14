import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../deck.dart';
import '../models.dart';

class ConnectScreen extends StatefulWidget {
  final Deck deck;
  const ConnectScreen({super.key, required this.deck});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _ip = TextEditingController();
  final _port = TextEditingController(text: '8765');
  final _code = TextEditingController();
  late final TextEditingController _name = TextEditingController(text: widget.deck.deviceName);
  bool _working = false;
  String? _error;

  Future<void> _pair(PairInfo p) async {
    await widget.deck.setDeviceName(_name.text);
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await widget.deck.pair(p);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _scan() async {
    final raw = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScanScreen()));
    if (raw == null) return;
    final p = PairInfo.fromQr(raw);
    if (p == null) {
      setState(() => _error = 'That is not an AshDeck QR code.');
      return;
    }
    _pair(p);
  }

  void _manual() {
    final ip = _ip.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 8765;
    final code = _code.text.trim();
    if (ip.isEmpty || code.length != 6) {
      setState(() => _error = 'Enter the IP address and the 6-digit code shown on the computer.');
      return;
    }
    _pair(PairInfo(hosts: [ip], port: port, code: code));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pair a computer')),
      body: ListenableBuilder(
        listenable: widget.deck,
        builder: (context, _) {
          if (_working) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 24),
                  Text(widget.deck.status ?? 'Connecting…', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18)),
                  if (widget.deck.state == LinkState.waitingApproval) ...[
                    const SizedBox(height: 8),
                    const Text('Choose "Allow" to remember this phone, or "Allow once" for this session only.', textAlign: TextAlign.center),
                  ],
                ]),
              ),
            );
          }
          return ListView(padding: const EdgeInsets.all(20), children: [
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Phone name (shown on the computer)')),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Padding(padding: EdgeInsets.all(12), child: Text('Scan QR code')),
            ),
            const SizedBox(height: 8),
            const Text('Open AshDeck on the computer → tray/menu bar icon → "Pair a phone…"', textAlign: TextAlign.center),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 32),
            const Text('Or enter manually', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(controller: _ip, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Computer IP (e.g. 192.168.1.20)')),
            TextField(controller: _port, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Port')),
            TextField(controller: _code, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: '6-digit pairing code')),
            OutlinedButton(onPressed: _manual, child: const Text('Connect')),
          ]);
        },
      ),
    );
  }
}

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan the code on your computer')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_done) return;
          final v = capture.barcodes.isNotEmpty ? capture.barcodes.first.rawValue : null;
          if (v == null) return;
          _done = true;
          Navigator.pop(context, v);
        },
      ),
    );
  }
}
