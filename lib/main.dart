import 'package:audio_service/audio_service.dart';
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
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;

const kBg = Color(0xFF000000);
const kCard = Color(0xFF1C1C1E);
const kGreen = Color(0xFF00D95A);
const kCyan = Color(0xFF00F3FF);
const kFirma = '[ CREATED BY DROPIX TOOLS // CYBERTUBER ]';
const kRepo = String.fromEnvironment('GH_REPO', defaultValue: 'USUARIO/CyberTuber');

Future<Directory> downloadsDir() async {
  if (Platform.isAndroid) return Directory('/storage/emulated/0/Download');
  return await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
}

Background? bg;

class Background extends BaseAudioHandler with SeekHandler {
  Player? player;
  final subs = <StreamSubscription>[];

  void attach(Player p, V v) {
    detach();
    player = p;
    mediaItem.add(MediaItem(
        id: v.id.value,
        title: v.title,
        artist: v.author,
        artUri: Uri.parse(v.thumb),
        duration: v.live ? null : Duration(seconds: v.secs)));
    subs.add(p.stream.playing.listen((_) => _publish()));
    subs.add(p.stream.buffering.listen((_) => _publish()));
    subs.add(p.stream.position
        .map((d) => d.inSeconds ~/ 5)
        .distinct()
        .listen((_) => _publish()));
  }

  void _publish() {
    final p = player;
    if (p == null) return;
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.rewind,
        p.state.playing ? MediaControl.pause : MediaControl.play,
        MediaControl.fastForward,
      ],
      androidCompactActionIndices: const [0, 1, 2],
      systemActions: const {MediaAction.seek},
      processingState: AudioProcessingState.ready,
      playing: p.state.playing,
      updatePosition: p.state.position,
    ));
  }

  void detach() {
    for (final s in subs) {
      s.cancel();
    }
    subs.clear();
    player = null;
    playbackState.add(PlaybackState());
  }

  @override
  Future<void> play() async => player?.play();
  @override
  Future<void> pause() async => player?.pause();
  @override
  Future<void> seek(Duration position) async {
    await player?.seek(position);
    _publish();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (Platform.isAndroid) {
    try {
      bg = await AudioService.init(
        builder: Background.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.cybertuber.audio',
          androidNotificationChannelName: 'Reproducción',
          androidNotificationOngoing: true,
        ),
      );
    } catch (e) {
      debugPrint('Segundo plano: $e');
    }
  }
  runApp(MaterialApp(
    title: 'CyberTuber',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: kBg,
      colorScheme: const ColorScheme.dark(primary: kGreen, secondary: kCyan, surface: kCard),
      appBarTheme: const AppBarTheme(backgroundColor: kBg, foregroundColor: kGreen),
    ),
    home: const HomeScreen(),
  ));
}

class V {
  V(this.id, this.title, this.author, this.channel, this.secs, this.views, this.live);
  V.from(Video v)
      : this(v.id, v.title, v.author, v.channelId.value, v.duration?.inSeconds ?? 0,
            v.engagement.viewCount, v.isLive);
  V.json(Map j) : this(VideoId(j['id']), j['t'], j['a'], j['c'], j['d'], j['v'], j['l']);
  final VideoId id;
  final String title, author, channel;
  final int secs, views;
  final bool live;
  Map<String, dynamic> toJson() => {
        'id': id.value, 't': title, 'a': author, 'c': channel, 'd': secs, 'v': views, 'l': live
      };
  String get thumb => 'https://i.ytimg.com/vi/${id.value}/hqdefault.jpg';
  String get time => live
      ? 'EN VIVO'
      : Duration(seconds: secs).toString().split('.').first.replaceFirst(RegExp(r'^0:'), '');
  String get info => views >= 1000000
      ? '$author · ${(views / 1000000).toStringAsFixed(1)} M vistas'
      : views >= 1000
          ? '$author · ${views ~/ 1000} mil vistas'
          : author;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final yt = YoutubeExplode();
  final search = TextEditingController();
  int tab = 0, chip = 0;
  bool loading = false;
  String? error;
  List<V> feed = [], shorts = [];
  Map<String, List<V>> lists = {'history': [], 'later': [], 'liked': []};
  Map<String, String> subs = {}; // channelId -> nombre
  List<File> vault = [];

  @override
  void initState() {
    super.initState();
    _home(0);
    _loadData();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdate());
  }

  @override
  void dispose() {
    yt.close();
    search.dispose();
    super.dispose();
  }

  Future<List<V>> _search(String q) async => (await yt.search.search(q)).map(V.from).toList();

  static const chips = {'Todo': 'música y entretenimiento', 'En directo': 'en vivo ahora', 'Juegos': 'gameplay'};

  Future<void> _home(int i) {
    chip = i;
    return _run(() async => feed = await _search(chips.values.elementAt(i)));
  }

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

  Future<File> _file(String n) async =>
      File('${(await getApplicationSupportDirectory()).path}/$n.json');

  Future<void> _loadData() async {
    try {
      final f = await _file('subs');
      if (await f.exists()) subs = Map<String, String>.from(jsonDecode(await f.readAsString()));
      final l = await _file('lists');
      if (await l.exists()) {
        (jsonDecode(await l.readAsString()) as Map).forEach(
            (k, v) => lists[k] = [for (final j in v as List) V.json(j)]);
      }
      if (mounted) setState(() {});
    } catch (_) {
      _msg('No se pudieron leer tus datos');
    }
  }

  Future<void> _toggle(String key, V v) async {
    final l = lists[key]!;
    final had = l.any((e) => e.id == v.id);
    setState(() => had ? l.removeWhere((e) => e.id == v.id) : l.insert(0, v));
    await (await _file('lists')).writeAsString(jsonEncode(lists));
    _msg(had ? 'Quitado' : 'Guardado');
  }

  Future<void> _toggleSub(V v) async {
    final added = !subs.containsKey(v.channel);
    setState(() => added ? subs[v.channel] = v.author : subs.remove(v.channel));
    await (await _file('subs')).writeAsString(jsonEncode(subs));
    _msg(added ? 'Suscrito a ${v.author}' : 'Suscripción eliminada');
  }

  Future<void> _addToList(V v) async {
    var typed = '';
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Añadir a una lista'),
        content: SingleChildScrollView(
          child: Column(children: [
            for (final k in lists.keys.where((k) => k.startsWith('pl:')))
              TextButton(
                  onPressed: () => Navigator.pop(c, k.substring(3)),
                  child: Text(k.substring(3))),
            TextField(
                decoration: const InputDecoration(hintText: 'Nueva lista'),
                onChanged: (t) => typed = t),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, typed.trim()), child: const Text('Crear')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    lists.putIfAbsent('pl:$name', () => []);
    await _toggle('pl:$name', v);
  }

  Future<void> _play(V v) async {
    final h = lists['history']!
      ..removeWhere((e) => e.id == v.id)
      ..insert(0, v);
    if (h.length > 50) h.removeLast();
    await (await _file('lists')).writeAsString(jsonEncode(lists));
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => PlayerScreen(
          video: v,
          isOn: (k) => k == 'sub'
              ? subs.containsKey(v.channel)
              : lists[k]!.any((e) => e.id == v.id),
          toggle: (k) => k == 'sub'
              ? _toggleSub(v)
              : k == 'pl'
                  ? _addToList(v)
                  : _toggle(k, v),
          open: _play,
        )));
    if (mounted) setState(() {});
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _select(int i) async {
    setState(() => tab = i);
    if (i == 1 && shorts.isEmpty) {
      await _run(() async =>
          shorts = (await _search('#shorts')).where((v) => v.secs > 0 && v.secs <= 180).toList());
    } else if (i == 3) {
      await _run(() async {
        vault = (await downloadsDir())
            .listSync()
            .whereType<File>()
            .where((f) => f.uri.pathSegments.last.startsWith('CT_'))
            .toList();
      });
    }
  }

  void _open(String title, Future<List<V>> items) => Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => Scaffold(
                appBar: AppBar(title: Text(title)),
                body: FutureBuilder<List<V>>(
                  future: items,
                  builder: (_, s) => s.hasError
                      ? Center(child: Text('Error: ${s.error}'))
                      : s.hasData
                          ? _list(s.data!)
                          : const Center(child: CircularProgressIndicator()),
                ),
              )));

  Future<List<V>> _subVideos() async => [
        for (final id in subs.keys)
          ...await yt.channels.getUploads(ChannelId(id)).take(8).map(V.from).toList()
      ];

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
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: child),
      );

  Widget _thumb(V v) => AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(fit: StackFit.expand, children: [
          Image.network(v.thumb,
              fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image)),
          Positioned(
            right: 6,
            bottom: 6,
            child: Container(
              color: v.live ? Colors.red : Colors.black87,
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              child: Text(v.time, style: const TextStyle(fontSize: 12)),
            ),
          ),
        ]),
      );

  Widget _card(V v) => InkWell(
        onTap: () => _play(v),
        child: Column(children: [
          _thumb(v),
          ListTile(
            title: Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(v.info, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: PopupMenuButton<String>(
              onSelected: (k) => k == 'sub'
                  ? _toggleSub(v)
                  : k == 'pl'
                      ? _addToList(v)
                      : _toggle(k, v),
              itemBuilder: (_) => [
                PopupMenuItem(
                    value: 'sub',
                    child: Text(subs.containsKey(v.channel) ? 'Anular suscripción' : 'Suscribirse')),
                const PopupMenuItem(value: 'later', child: Text('Ver más tarde (poner/quitar)')),
                const PopupMenuItem(value: 'pl', child: Text('Añadir a lista')),
                const PopupMenuItem(value: 'liked', child: Text('Me gusta (poner/quitar)')),
              ],
            ),
          ),
        ]),
      );

  Widget _list(List<V> l) => l.isEmpty
      ? const Center(child: Text('No hay videos todavía'))
      : ListView.builder(itemCount: l.length, itemBuilder: (_, i) => _card(l[i]));

  Widget _homeTab() => Column(children: [
        Row(children: [
          for (var i = 0; i < chips.length; i++)
            TextButton(
              onPressed: () => _home(i),
              child: Text(chips.keys.elementAt(i),
                  style: TextStyle(
                      color: chip == i ? Colors.white : Colors.grey,
                      fontWeight: FontWeight.bold)),
            ),
        ]),
        Expanded(child: _list(feed)),
      ]);

  Widget _mine() {
    Widget tile(IconData icon, String t, Future<List<V>> Function() items) => _box(
          onTap: () => _open(t, items()),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: kGreen),
            const SizedBox(height: 8),
            Text(t, textAlign: TextAlign.center),
          ]),
        );
    return ListView(padding: const EdgeInsets.all(12), children: [
      const Text('Vistos recientemente', style: TextStyle(fontWeight: FontWeight.bold)),
      SizedBox(
        height: 160,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final v in lists['history']!.take(10))
            Container(
              width: 180,
              padding: const EdgeInsets.only(top: 8, right: 8),
              child: InkWell(
                onTap: () => _play(v),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _thumb(v),
                  Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ),
        ]),
      ),
      GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        childAspectRatio: 1.8,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        children: [
          tile(Icons.subscriptions_outlined, 'Suscripciones', _subVideos),
          tile(Icons.history, 'Historial', () async => lists['history']!),
          tile(Icons.watch_later_outlined, 'Ver más tarde', () async => lists['later']!),
          tile(Icons.thumb_up_outlined, 'Me gusta', () async => lists['liked']!),
          for (final k in lists.keys.where((k) => k.startsWith('pl:')))
            tile(Icons.playlist_play, k.substring(3), () async => lists[k]!),
        ],
      ),
    ]);
  }

  Widget _vault() => ListView(padding: const EdgeInsets.all(12), children: [
        if (vault.isEmpty) const Text('Sin descargas todavía'),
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
    final body = [_homeTab, () => _list(shorts), _mine, _vault][tab];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: SizedBox(
          height: 42,
          child: TextField(
            controller: search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Buscar',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: kCard,
              contentPadding: EdgeInsets.zero,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
            ),
            onSubmitted: (q) {
              if (q.trim().isEmpty) return;
              _open(q.trim(), _search(q.trim()));
            },
          ),
        ),
      ),
      body: Column(children: [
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
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Inicio'),
          NavigationDestination(icon: Icon(Icons.bolt), label: 'Shorts'),
          NavigationDestination(icon: Icon(Icons.video_library_outlined), label: 'Mis videos'),
          NavigationDestination(icon: Icon(Icons.folder_outlined), label: 'Local'),
        ],
      ),
    );
  }
}

class PlayerScreen extends StatefulWidget {
  const PlayerScreen(
      {super.key, required this.video, required this.isOn, required this.toggle,
