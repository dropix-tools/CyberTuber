import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'main.dart';
import 'rewards.dart';

/// Buscador con sugerencias e historial, como en YouTube.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.initial = ''});
  final String initial;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final yt = YoutubeExplode();
  late final text = TextEditingController(text: widget.initial);
  List<String> history = [], suggestions = [];
  Timer? wait;

  Future<File> get _file async =>
      File('${(await getApplicationSupportDirectory()).path}/searches.json');

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    wait?.cancel();
    text.dispose();
    yt.close();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    try {
      final f = await _file;
      if (!await f.exists()) return;
      final list = List<String>.from(jsonDecode(await f.readAsString()));
      if (mounted) setState(() => history = list);
    } catch (e) {
      debugPrint('Historial: $e');
    }
  }

  Future<void> _save() async => (await _file).writeAsString(jsonEncode(history));

  void _changed(String q) {
    wait?.cancel();
    setState(() {
      if (q.trim().isEmpty) suggestions = [];
    });
    if (q.trim().isEmpty) return;
    wait = Timer(const Duration(milliseconds: 250), () async {
      try {
        final s = await yt.search.getQuerySuggestions(q);
        if (mounted && text.text == q) setState(() => suggestions = s.toList());
      } catch (e) {
        debugPrint('Sugerencias: $e');
      }
    });
  }

  Future<void> _submit(String q) async {
    q = q.trim();
    if (q.isEmpty) return;
    history
      ..remove(q)
      ..insert(0, q);
    if (history.length > 20) history.removeLast();
    await _save();
    await Rewards.mark('search');
    if (mounted) Navigator.pop(context, q);
  }

  @override
  Widget build(BuildContext context) {
    final typing = text.text.trim().isNotEmpty;
    final items = typing ? suggestions : history;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: text,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: 'Buscar', border: InputBorder.none),
          onChanged: _changed,
          onSubmitted: _submit,
        ),
        actions: [
          IconButton(
              icon: const Icon(Icons.close),
              onPressed: () {
                text.clear();
                _changed('');
              }),
        ],
      ),
      body: ListView(children: [
        for (final q in items)
          ListTile(
            leading: Icon(typing ? Icons.search : Icons.history, color: kCyan),
            title: Text(q),
            trailing: IconButton(
                icon: const Icon(Icons.north_west),
                onPressed: () {
                  text.text = q;
                  _changed(q);
                }),
            onTap: () => _submit(q),
            onLongPress: typing
                ? null
                : () {
                    setState(() => history.remove(q));
                    _save();
                  },
          ),
      ]),
    );
  }
}
