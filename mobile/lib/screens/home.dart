import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../deck.dart';
import '../models.dart';
import 'connect.dart';
import 'edit_button.dart';

class HomeScreen extends StatefulWidget {
  final Deck deck;
  const HomeScreen({super.key, required this.deck});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Deck get deck => widget.deck;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) deck.reconnect();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  Future<void> _openConnect() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ConnectScreen(deck: deck)));
  }

  Future<void> _edit([DeckButton? b]) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => EditButtonScreen(deck: deck, existing: b)));
  }

  Future<void> _press(DeckButton b) async {
    HapticFeedback.mediumImpact();
    try {
      await deck.press(b);
    } catch (e) {
      _toast('${b.label}: $e');
    }
  }

  void _buttonMenu(DeckButton b) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(b.label, style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text(b.target, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ListTile(leading: const Icon(Icons.edit), title: const Text('Edit'), onTap: () { Navigator.pop(ctx); _edit(b); }),
          ListTile(leading: const Icon(Icons.arrow_back), title: const Text('Move earlier'), onTap: () { Navigator.pop(ctx); deck.moveButton(b.id, -1); }),
          ListTile(leading: const Icon(Icons.arrow_forward), title: const Text('Move later'), onTap: () { Navigator.pop(ctx); deck.moveButton(b.id, 1); }),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Delete'), onTap: () { Navigator.pop(ctx); deck.deleteButton(b.id); }),
        ]),
      ),
    );
  }

  Future<void> _renamePhone() async {
    final ctrl = TextEditingController(text: deck.deviceName);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Phone name'),
        content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(helperText: 'Shown on the computer when you connect')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    if (name != null) deck.setDeviceName(name);
  }

  Future<void> _forget(Computer c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Forget ${c.name}?'),
        content: const Text('Its buttons on this phone will be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Forget')),
        ],
      ),
    );
    if (ok == true) deck.forgetComputer(c.id);
  }

  Color _dot() {
    switch (deck.state) {
      case LinkState.connected:
        return Colors.greenAccent;
      case LinkState.connecting:
      case LinkState.waitingApproval:
        return Colors.amber;
      default:
        return Colors.redAccent;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: deck,
      builder: (context, _) {
        final c = deck.current;
        return Scaffold(
          appBar: AppBar(
            title: Row(children: [
              if (c != null) ...[
                Container(width: 10, height: 10, decoration: BoxDecoration(color: _dot(), shape: BoxShape.circle)),
                const SizedBox(width: 10),
              ],
              Flexible(child: Text(c?.name ?? 'AshDeck', overflow: TextOverflow.ellipsis)),
            ]),
            actions: [
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert),
                onSelected: (v) {
                  if (v == 'pair') {
                    _openConnect();
                  } else if (v == 'name') {
                    _renamePhone();
                  } else if (v == 'forget' && c != null) {
                    _forget(c);
                  } else if (v.startsWith('pc:')) {
                    deck.switchComputer(v.substring(3));
                  }
                },
                itemBuilder: (_) => [
                  for (final pc in deck.computers)
                    CheckedPopupMenuItem(value: 'pc:${pc.id}', checked: pc.id == deck.currentId, child: Text(pc.name)),
                  if (deck.computers.isNotEmpty) const PopupMenuDivider(),
                  const PopupMenuItem(value: 'pair', child: Text('Pair a computer')),
                  const PopupMenuItem(value: 'name', child: Text('Phone name')),
                  if (c != null) const PopupMenuItem(value: 'forget', child: Text('Forget this computer')),
                ],
              ),
            ],
          ),
          floatingActionButton: c == null
              ? null
              : FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Button')),
          body: c == null ? _empty() : _deck(),
        );
      },
    );
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.grid_view_rounded, size: 72),
            const SizedBox(height: 16),
            const Text('Connect your Mac or Windows PC', style: TextStyle(fontSize: 18)),
            const SizedBox(height: 8),
            const Text('Run AshDeck on the computer, then scan its QR code.', textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton.icon(onPressed: _openConnect, icon: const Icon(Icons.qr_code_scanner), label: const Text('Pair a computer')),
          ]),
        ),
      );

  Widget _deck() {
    return Column(children: [
      if (!deck.connected)
        Container(
          width: double.infinity,
          color: Theme.of(context).colorScheme.errorContainer,
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(children: [
            Expanded(child: Text(deck.status ?? 'Not connected')),
            if (deck.state != LinkState.connecting && deck.state != LinkState.waitingApproval)
              TextButton(
                onPressed: deck.current?.token != null ? deck.reconnect : _openConnect,
                child: Text(deck.current?.token != null ? 'Retry' : 'Scan'),
              ),
          ]),
        ),
      Expanded(
        child: deck.buttons.isEmpty
            ? const Center(child: Text('No buttons yet. Tap "+ Button" to add one.'))
            : GridView.builder(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3, mainAxisSpacing: 12, crossAxisSpacing: 12,
                ),
                itemCount: deck.buttons.length,
                itemBuilder: (_, i) => _tile(deck.buttons[i]),
              ),
      ),
    ]);
  }

  Widget _tile(DeckButton b) {
    final scheme = Theme.of(context).colorScheme;
    Widget icon;
    if (b.icon != null) {
      icon = Image.memory(base64Decode(b.icon!), width: 48, height: 48, gaplessPlayback: true);
    } else {
      icon = Icon(
        b.kind == 'url' ? Icons.public : b.kind == 'folder' ? Icons.folder : Icons.apps,
        size: 44,
        color: scheme.primary,
      );
    }
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: deck.connected ? () => _press(b) : null,
        onLongPress: () => _buttonMenu(b),
        child: Opacity(
          opacity: deck.connected ? 1 : 0.45,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              icon,
              const SizedBox(height: 8),
              Text(b.label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
            ]),
          ),
        ),
      ),
    );
  }
}
