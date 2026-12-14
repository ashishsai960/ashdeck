import 'package:flutter/material.dart';

import '../deck.dart';
import '../models.dart';

class EditButtonScreen extends StatefulWidget {
  final Deck deck;
  final DeckButton? existing;
  const EditButtonScreen({super.key, required this.deck, this.existing});

  @override
  State<EditButtonScreen> createState() => _EditButtonScreenState();
}

class _EditButtonScreenState extends State<EditButtonScreen> {
  late String _kind = widget.existing?.kind ?? 'app';
  late final _label = TextEditingController(text: widget.existing?.label ?? '');
  late final _target = TextEditingController(text: widget.existing?.target ?? '');
  late String? _icon = widget.existing?.icon;
  String? _appName;
  String? _error;

  bool get _isMac => widget.deck.current?.isMac ?? true;

  Future<void> _pickApp() async {
    if (!widget.deck.connected) {
      setState(() => _error = 'Connect to the computer first to see its apps.');
      return;
    }
    final app = await Navigator.push<RemoteApp>(
      context,
      MaterialPageRoute(builder: (_) => AppPickerScreen(deck: widget.deck)),
    );
    if (app == null) return;
    final icon = await widget.deck.getIcon(app.path);
    setState(() {
      _target.text = app.path;
      _appName = app.name;
      _icon = icon;
      if (_label.text.trim().isEmpty) _label.text = app.name;
      _error = null;
    });
  }

  void _save() {
    var target = _target.text.trim();
    final label = _label.text.trim();
    if (target.isEmpty) {
      setState(() => _error = _kind == 'app' ? 'Choose an app.' : 'Enter a ${_kind == 'url' ? 'link' : 'folder path'}.');
      return;
    }
    if (_kind == 'url' && !target.startsWith(RegExp(r'https?://'))) target = 'https://$target';
    widget.deck.upsertButton(DeckButton(
      id: widget.existing?.id ?? widget.deck.newId(),
      label: label.isEmpty ? (_appName ?? target) : label,
      kind: _kind,
      target: target,
      icon: _kind == 'app' ? _icon : null,
    ));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'New button' : 'Edit button'),
        actions: [TextButton(onPressed: _save, child: const Text('Save'))],
      ),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'app', icon: Icon(Icons.apps), label: Text('App')),
            ButtonSegment(value: 'url', icon: Icon(Icons.public), label: Text('Link')),
            ButtonSegment(value: 'folder', icon: Icon(Icons.folder), label: Text('Folder')),
          ],
          selected: {_kind},
          onSelectionChanged: (s) => setState(() {
            _kind = s.first;
            _target.clear();
            _icon = null;
            _appName = null;
            _error = null;
          }),
        ),
        const SizedBox(height: 24),
        if (_kind == 'app')
          Card(
            child: ListTile(
              leading: const Icon(Icons.search),
              title: Text(_appName ?? (_target.text.isEmpty ? 'Choose an app on the computer' : _target.text.split(RegExp(r'[\\/]')).last)),
              subtitle: _target.text.isEmpty ? null : Text(_target.text, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.chevron_right),
              onTap: _pickApp,
            ),
          ),
        if (_kind == 'url')
          TextField(
            controller: _target,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Link', hintText: 'https://github.com'),
          ),
        if (_kind == 'folder')
          TextField(
            controller: _target,
            decoration: InputDecoration(
              labelText: 'Folder path on the computer',
              hintText: _isMac ? '/Users/ashish/Projects' : r'C:\Users\Ashish\Projects',
            ),
          ),
        const SizedBox(height: 16),
        TextField(controller: _label, decoration: const InputDecoration(labelText: 'Button label')),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ]),
    );
  }
}

class AppPickerScreen extends StatefulWidget {
  final Deck deck;
  const AppPickerScreen({super.key, required this.deck});

  @override
  State<AppPickerScreen> createState() => _AppPickerScreenState();
}

class _AppPickerScreenState extends State<AppPickerScreen> {
  late final Future<List<RemoteApp>> _apps = widget.deck.listApps();
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Search apps', border: InputBorder.none),
          onChanged: (v) => setState(() => _q = v.toLowerCase()),
        ),
      ),
      body: FutureBuilder<List<RemoteApp>>(
        future: _apps,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Could not load apps: ${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = snap.data!.where((a) => a.name.toLowerCase().contains(_q)).toList();
          if (list.isEmpty) return const Center(child: Text('No apps found'));
          return ListView.builder(
            itemCount: list.length,
            itemBuilder: (_, i) => ListTile(
              leading: const Icon(Icons.apps),
              title: Text(list[i].name),
              onTap: () => Navigator.pop(context, list[i]),
            ),
          );
        },
      ),
    );
  }
}
