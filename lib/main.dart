import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'player_screen.dart';

const kBg = Color(0xFF050505);
const kCard = Color(0xFF111111);
const kGreen = Color(0xFF00FF41);
const kCyan = Color(0xFF00F3FF);
const kFirma = '[ CREATED BY DROPIX TOOLS // CYBERTUBER ]';
const kRepo = String.fromEnvironment('GH_REPO', defaultValue: 'USUARIO/CyberTuber');

Future<Directory> downloadsDir() async {
  if (Platform.isAndroid) return Directory('/storage/emulated/0/Download');
  return await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(MaterialApp(
    title: 'CyberTuber',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: kBg,
      fontFamily: Platform.isWindows ? 'Consolas' : 'monospace',
      colorScheme: const ColorScheme.dark(primary: kGreen, secondary: kCyan, surface: kCard),
      appBarTheme: const AppBarTheme(backgroundColor: kBg, foregroundColor: kGreen),
    ),
    home: const HomeScreen(),
  ));
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final yt = YoutubeExplode();
  final search = TextEditingController();
  int tab = 0;
  bool loading = false;
  String? error;
  List<Video> feed = [], trends = [], subVideos = [];
  Map<String, String> subs = {}; // channelId -> nombre
  List<File> vault = [];

  @override
  void initState() {
    super.initState();
    _run(() async => feed = await _search('tecnologia programacion'));
    _loadSubs();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdate());
  }

  @override
  void dispose() {
    yt.close();
    search.dispose();
    super.dispose();
  }

  Future<List<Video>> _search(String q) async => (await yt.search.search(q)).toList();

  Future<void> _run(Future<void> Function() task) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      await task();
    } catch (e) {
      error = 'ERROR: $e';
    }
    if (mounted) setState(() => loading = false);
  }

  Future<File> _subsFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/subs.json');

  Future<void> _loadSubs() async {
    try {
      final f = await _subsFile();
      if (await f.exists()) {
        subs = Map<String, String>.from(jsonDecode(await f.readAsString()));
      }
    } catch (_) {
      _msg('No se pudieron leer las suscripciones');
    }
  }

  Future<void> _toggleSub(Video v) async {
    final id = v.channelId.value;
    final added = !subs.containsKey(id);
    setState(() => added ? subs[id] = v.author : subs.remove(id));
    await (await _subsFile()).writeAsString(jsonEncode(subs));
    _msg(added ? 'Suscrito a ${v.author}' : 'Suscripción eliminada');
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _select(int i) async {
    setState(() => tab = i);
    if (i == 1 && trends.isEmpty) {
      await _run(() async => trends = await _search('tendencias hoy'));
    } else if (i == 2) {
      await _run(() async {
        final all = <Video>[];
        for (final id in subs.keys) {
          all.addAll(await yt.channels.getUploads(ChannelId(id)).take(8).toList());
        }
        subVideos = all;
      });
    } else if (i == 3) {
      await _run(() async {
        final dir = await downloadsDir();
        vault = dir
            .listSync()
            .whereType<File>()
            .where((f) => f.uri.pathSegments.last.startsWith('CT_'))
            .toList();
      });
    }
  }

  bool _isNewer(String remote, String local) {
    List<int> p(String s) => s
        .replaceFirst('v', '')
        .split(RegExp(r'[+-]'))
        .first
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final a = p(remote), b = p(local);
    for (var i = 0; i < 3; i++) {
      final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  Future<void> _checkUpdate() async {
    try {
      final r = await http.get(Uri.parse('https://api.github.com/repos/$kRepo/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'CyberTuber'});
      if (r.statusCode != 200) return;
      final data = jsonDecode(r.body);
      final tag = data['tag_name'] as String;
      final info = await PackageInfo.fromPlatform();
      if (!_isNewer(tag, info.version)) return;
      final name = Platform.isAndroid ? 'CyberTuber-Android.apk' : 'CyberTuber-Windows.zip';
      final assets = (data['assets'] as List).where((a) => a['name'] == name);
      if (assets.isEmpty || !mounted) return; // el build aún no terminó
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('[NUEVO_PARCHE_DETECTADO]', style: TextStyle(color: kGreen)),
          content: Text('${info.version} -> $tag'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('[LUEGO]')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('[DESCARGAR]')),
          ],
        ),
      );
      if (ok == true) await _download(assets.first['browser_download_url'], name);
    } catch (e) {
      debugPrint('Updater: $e');
    }
  }

  Future<void> _download(String url, String name) async {
    _msg('Descargando parche...');
    final client = http.Client();
    try {
      final dir = Platform.isAndroid ? await getTemporaryDirectory() : await downloadsDir();
      final res = await client.send(http.Request('GET', Uri.parse(url)));
      if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
      final file = File('${dir.path}/$name');
      await res.stream.pipe(file.openWrite());
      if (Platform.isAndroid) {
        await Permission.requestInstallPackages.request();
        final r = await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
        if (r.type != ResultType.done) _msg(r.message);
      } else {
        _msg('Parche listo en: ${file.path}');
      }
    } catch (e) {
      _msg('Falló la actualización: $e');
    } finally {
      client.close();
    }
  }

  Widget _box({required Widget child, VoidCallback? onTap}) => Material(
        color: kCard,
        shape: const RoundedRectangleBorder(side: BorderSide(color: kGreen)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: child),
      );

  Widget _card(Video v) => _box(
        onTap: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => PlayerScreen(video: v))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Image.network(v.thumbnails.mediumResUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(Icons.broken_image)),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
          Row(children: [
            const SizedBox(width: 8),
            Expanded(
              child: Text(v.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kCyan, fontSize: 12)),
            ),
            IconButton(
              tooltip: 'Suscribirse',
              onPressed: () => _toggleSub(v),
              icon: Icon(subs.containsKey(v.channelId.value) ? Icons.star : Icons.star_border,
                  color: kCyan),
            ),
          ]),
        ]),
      );

  Widget _grid(List<Video> list) => list.isEmpty
      ? Center(child: Text(tab == 2 ? '> marca ★ en un canal para seguirlo' : '> sin_resultados'))
      : GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 400, mainAxisExtent: 290, crossAxisSpacing: 12, mainAxisSpacing: 12),
          itemCount: list.length,
          itemBuilder: (_, i) => _card(list[i]),
        );

  Widget _vault() => ListView(padding: const EdgeInsets.all(12), children: [
        const Text(kFirma, textAlign: TextAlign.center, style: TextStyle(color: kCyan)),
        const SizedBox(height: 12),
        if (vault.isEmpty) const Text('> bóveda_vacía: descarga algo desde el reproductor'),
        for (final f in vault)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _box(
              onTap: () async {
                if (Platform.isAndroid) {
                  await [Permission.videos, Permission.audio].request();
                }
                final r = await OpenFilex.open(f.path);
                if (r.type != ResultType.done) _msg(r.message);
              },
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(f.uri.pathSegments.last),
              ),
            ),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final body = [() => _grid(feed), () => _grid(trends), () => _grid(subVideos), _vault][tab];
    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(child: Text(kFirma, style: TextStyle(fontSize: 16))),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: search,
            textInputAction: TextInputAction.search,
            style: const TextStyle(color: kGreen),
            decoration: const InputDecoration(
              hintText: '> buscar_video...',
              filled: true,
              fillColor: kCard,
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: kGreen)),
              focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: kCyan, width: 2)),
            ),
            onSubmitted: (q) {
              if (q.trim().isEmpty) return;
              setState(() => tab = 0);
              _run(() async => feed = await _search(q.trim()));
            },
          ),
        ),
        if (loading) const LinearProgressIndicator(),
        if (error != null) Padding(padding: const EdgeInsets.all(8), child: Text(error!)),
        Expanded(child: body()),
      ]),
      bottomNavigationBar: NavigationBar(
        backgroundColor: kCard,
        indicatorColor: kGreen.withAlpha(50),
        selectedIndex: tab,
        onDestinationSelected: _select,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.terminal), label: 'Feed'),
          NavigationDestination(icon: Icon(Icons.whatshot), label: 'Tendencias'),
          NavigationDestination(icon: Icon(Icons.subscriptions), label: 'Subs'),
          NavigationDestination(icon: Icon(Icons.lock), label: 'Bóveda'),
        ],
      ),
    );
  }
}
