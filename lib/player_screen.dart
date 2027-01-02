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

import 'main.dart';
import 'official.dart';
import 'pip.dart';
import 'share.dart';
import 'rewards.dart';

final List<V> cola = [];

class PlayerScreen extends StatefulWidget {
  const PlayerScreen(
      {super.key,
      required this.request,
      required this.mini,
      required this.onMini,
      required this.onExpand,
      required this.onClose, required this.isOn, required this.toggle, required this.seen});
  final ValueNotifier<V> request;
  final bool mini;
  final VoidCallback onMini, onExpand, onClose;
  final bool Function(String, V) isOn;
  final Future<void> Function(String, V) toggle;
  final Future<void> Function(V) seen;
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> with WidgetsBindingObserver {
  int life = 0;
  int? bgGen; // video que quedo en solo audio al salir de la app
  Map<String, String>? bgUrls;
  String? officialShown;

  void _pipChanged() {
    if (mounted) setState(() {});
  }

  // Al salir de la app se cambia a la pista de audio para no gastar datos.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid) return;
    if (state == AppLifecycleState.paused) {
      _onlyAudio(++life);
    } else if (state == AppLifecycleState.resumed) {
      _restoreVideo(++life);
    }
  }

  Future<void> _onlyAudio(int l) async {
    if (audioOnly || video.live || Pip.active.value || status.isNotEmpty || bgGen == gen) return;
    final g = gen;
    try {
      final r = await const MethodChannel('cybertuber/motor')
          .invokeMapMethod<String, String>('streams', {'id': video.id.value})
          .timeout(const Duration(seconds: 20));
      if (!mounted || g != gen || l != life || r?['audio'] == null) return;
      bgUrls = r;
      bgGen = g;
      await player.open(Media(r!['audio']!, start: player.state.position),
          play: player.state.playing);
    } catch (e) {
      debugPrint('Solo audio: $e');
      if (mounted && l == life) await player.setVideoTrack(VideoTrack.no());
    }
  }

  Future<void> _restoreVideo(int l) async {
    if (bgGen != gen) {
      bgGen = null;
      if (!audioOnly) await player.setVideoTrack(VideoTrack.auto());
      return;
    }
    bgGen = null;
    final r = bgUrls!;
    final position = player.state.position;
    final playing = player.state.playing;
    final muxed = r['muxed'];
    await player.open(Media(muxed ?? r['video']!, start: position), play: false);
    if (muxed == null) await player.setAudioTrack(AudioTrack.uri(r['audio']!));
    if (playing && l == life) await player.play();
  }

  void _official() {
    if (!mounted) return;
    player.pause();
    Navigator.push(
        context, MaterialPageRoute(builder: (_) => OfficialPage(id: video.id.value)));
  }

  final yt = YoutubeExplode();
  final player = Player();
  late final controller = mkv.VideoController(player);
  StreamSubscription<Duration>? positionSub;
  StreamManifest? manifest;
  List<(double, double)> segments = [];
  bool audioOnly = false;
  double? progress;
  String status = 'Cargando...';
  Video? details;
  Channel? channel;
  List<Comment> comments = [];
  List<V> related = [];
  bool showControls = false;
  late V video = widget.request.value;
  int gen = 0;
  bool autoplay = true, repeat = false, stopAtEnd = false;
  double speed = 1;
  Timer? sleep;
  StreamSubscription<bool>? endSub;
  final played = <String>{};

  @override
  void initState() {
    super.initState();
    Rewards.mark('video');
    WidgetsBinding.instance.addObserver(this);
    Pip.init();
    Pip.active.addListener(_pipChanged);
    positionSub = player.stream.position.listen(_skip);
    endSub = player.stream.completed.listen((end) {
      if (end) _ended();
    });
    widget.request.addListener(_requested);
    played.add(video.id.value);
    bg?.attach(player, video);
    _load();
    _loadSponsors();
    _loadInfo();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Pip.active.removeListener(_pipChanged);
    Pip.auto(false);
    widget.request.removeListener(_requested);
    positionSub?.cancel();
    endSub?.cancel();
    sleep?.cancel();
    gen++;
    if (bg?.player == player) bg?.detach();
    player.dispose();
    // Si hay una descarga activa, _save cierra el cliente al terminar.
    if (progress == null) yt.close();
    super.dispose();
  }

  Future<void> _openStreams(StreamManifest m, {Duration? start}) async {
    if (m.muxed.isNotEmpty) {
      await player.open(Media(m.muxed.withHighestBitrate().url.toString(), start: start));
      return;
    }
    final videos = m.videoOnly
        .where((s) => s.container.name == 'mp4' && s.videoResolution.height <= 720)
        .toList()
      ..sort((a, b) => b.videoResolution.height.compareTo(a.videoResolution.height));
    if (videos.isEmpty || m.audioOnly.isEmpty) throw 'sin formatos compatibles';
    await player.open(Media(videos.first.url.toString(), start: start), play: false);
    await player.setAudioTrack(AudioTrack.uri(m.audioOnly.withHighestBitrate().url.toString()));
    await player.play();
  }

  void _requested() => _change(widget.request.value);

  Widget _miniBar() => Material(
        color: kCard,
        elevation: 8,
        child: InkWell(
          onTap: widget.onExpand,
          child: SizedBox(
            height: 72,
            child: Row(children: [
              SizedBox(
                width: 128,
                height: 72,
                child: audioOnly
                    ? const Icon(Icons.headphones, color: kGreen)
                    : mkv.Video(
                        controller: controller,
                        controls: mkv.NoVideoControls,
                        pauseUponEnteringBackgroundMode: false),
              ),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(status.isEmpty ? video.title : status,
                      maxLines: 2, overflow: TextOverflow.ellipsis)),
              StreamBuilder<bool>(
                stream: player.stream.playing,
                builder: (_, s) => IconButton(
                    icon: Icon(s.data ?? player.state.playing ? Icons.pause : Icons.play_arrow),
                    onPressed: player.playOrPause),
              ),
              IconButton(icon: const Icon(Icons.close), onPressed: widget.onClose),
            ]),
          ),
        ),
      );

  Future<void> _change(V v) async {
    final g = ++gen;
    setState(() {
      video = v;
      status = 'Cargando...';
      manifest = null;
      details = null;
      channel = null;
      comments = [];
      related = [];
      segments = [];
    });
    played.add(v.id.value);
    bg?.attach(player, v);
    await player.stop();
    await widget.seen(v);
    if (!mounted || g != gen) return;
    _load();
    _loadSponsors();
    _loadInfo();
  }

  void _ended() {
    if (!mounted || status.isNotEmpty || video.live || repeat) return;
    if (stopAtEnd) {
      stopAtEnd = false;
      return;
    }
    if (cola.isNotEmpty) {
      _change(cola.removeAt(0));
    } else if (autoplay) {
      final next = related.where((r) => !played.contains(r.id.value));
      if (next.isNotEmpty) _change(next.first);
    }
  }

  void _enqueue(V v) {
    setState(() => cola.add(v));
    _msg('En cola: ${cola.length}');
  }

  void _showQueue() => showModalBottomSheet(
        context: context,
        backgroundColor: kCard,
        builder: (_) => StatefulBuilder(
          builder: (c, refresh) => ListView(children: [
            if (cola.isEmpty) const ListTile(title: Text('La cola está vacía')),
            for (var i = 0; i < cola.length; i++)
              ListTile(
                title: Text(cola[i].title, maxLines: 2),
                onTap: () {
                  Navigator.pop(c);
                  _change(cola.removeAt(i));
                },
                trailing: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      refresh(() => cola.removeAt(i));
                      setState(() {});
                    }),
              ),
          ]),
        ),
      );

  void _setSleep(int minutes) {
    sleep?.cancel();
    stopAtEnd = minutes < 0;
    if (minutes > 0) {
      sleep = Timer(Duration(minutes: minutes), () {
        player.pause();
        _msg('Temporizador: reproducción pausada');
      });
    }
    _msg(minutes == 0
        ? 'Temporizador apagado'
        : minutes < 0
            ? 'Se detendrá al terminar este video'
            : 'Se pausará en $minutes min');
  }

  Widget _menu<T>(IconData icon, String label, Map<T, String> items, void Function(T) pick) =>
      PopupMenuButton<T>(
        onSelected: pick,
        itemBuilder: (_) => [
          for (final e in items.entries) PopupMenuItem<T>(value: e.key, child: Text(e.value)),
        ],
        child: IgnorePointer(child: _action(icon, label, () {})),
      );

  Future<void> _load() async {
    const limit = Duration(seconds: 25);
    final id = video.id;
    final g = gen;
    Object? last;
    Object? motor;
    if (mounted) setState(() => status = 'Cargando...');
    if (video.live) {
      try {
        final url = await yt.videos.streams.getHttpLiveStreamUrl(id).timeout(limit);
        if (!mounted || g != gen) return;
        await player.open(Media(url));
        setState(() => status = '');
        return;
      } catch (e) {
        last = e;
      }
    } else {
      // Se piden los 4 clientes a la vez y se usa el primero que responda bien.
      if (Platform.isAndroid) {
        try {
          final r = await const MethodChannel('cybertuber/motor')
              .invokeMapMethod<String, String>('streams', {'id': id.value})
              .timeout(limit);
          if (!mounted || g != gen) return;
          final muxed = r?['muxed'];
          if (muxed != null) {
            await player.open(Media(muxed));
          } else {
            await player.open(Media(r!['video']!), play: false);
            await player.setAudioTrack(AudioTrack.uri(r['audio']!));
            await player.play();
          }
          await player.setRate(speed);
          if (!mounted || g != gen) return;
          setState(() => status = '');
          // Para los botones de calidad y descarga, si el motor anterior responde.
          yt.videos.streams.getManifest(id).then((m) {
            if (mounted && g == gen) setState(() => manifest = m);
          }).catchError((Object e) {
            debugPrint('Descargas: $e');
          });
          return;
        } catch (e) {
          motor = e;
        }
      }
      // De uno en uno cada 3 s: si el primero responde, no se piden los demas.
      final tries = [
        (YoutubeApiClient.androidVr, false),
        (YoutubeApiClient.androidSdkless, true),
        (YoutubeApiClient.ios, false),
        (YoutubeApiClient.tv, true),
        (YoutubeApiClient.android, true),
      ];
      final requests = [
        for (var i = 0; i < tries.length; i++)
          Future<StreamManifest>.delayed(Duration(seconds: i * 3), () {
            if (!mounted || g != gen || status.isEmpty) throw 'cancelado';
            return yt.videos.streams
                .getManifest(id, ytClients: [tries[i].$1], requireWatchPage: tries[i].$2)
                .timeout(const Duration(seconds: 20));
          })
      ];
      final answers =
          Stream<StreamManifest>.fromFutures(requests).handleError((Object e) => last = e);
      await for (final m in answers) {
        if (!mounted || g != gen) return;
        try {
          await _openStreams(m).timeout(const Duration(seconds: 12));
          if (!mounted || g != gen) return;
          await player.setRate(speed);
          setState(() {
            manifest = m;
            status = '';
          });
          return;
        } catch (e) {
          last = e;
        }
      }
    }
    if (mounted && g == gen) setState(() => status = 'No se pudo reproducir. Toca para reintentar.\n$last\n${motor ?? ''}');
    // Plan B automatico, una sola vez por video.
    if (mounted && g == gen && Platform.isAndroid && !widget.mini && officialShown != video.id.value) {
      officialShown = video.id.value;
      _official();
    }
  }

  Future<void> _loadSponsors() async {
    final g = gen;
    try {
      final uri = Uri.https('sponsor.ajay.app', '/api/skipSegments', {
        'videoID': video.id.value,
        'categories': jsonEncode(['sponsor', 'selfpromo', 'interaction']),
      });
      final r = await http.get(uri);
      if (r.statusCode != 200 || g != gen) return; // 404 = sin segmentos
      segments = [
        for (final s in jsonDecode(r.body) as List)
          ((s['segment'][0] as num).toDouble(), (s['segment'][1] as num).toDouble())
      ];
    } catch (e) {
      debugPrint('SponsorBlock: $e');
    }
  }

  void _skip(Duration pos) {
    final t = pos.inMilliseconds / 1000;
    for (final (start, end) in segments) {
      if (t >= start && t < end - 0.5) {
        player.seek(Duration(milliseconds: (end * 1000).round()));
        _msg('[SPONSOR_SALTADO]');
        break;
      }
    }
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _ghost() async {
    final value = !audioOnly;
    await player.setVideoTrack(value ? VideoTrack.no() : VideoTrack.auto());
    if (mounted) setState(() => audioOnly = value);
  }

  // Direccion directa que entrega el motor de Android (null si no puede).
  Future<String?> _motorUrl(bool audio) async {
    if (!Platform.isAndroid) return null;
    try {
      final r = await const MethodChannel('cybertuber/motor')
          .invokeMapMethod<String, String>('streams', {'id': video.id.value})
          .timeout(const Duration(seconds: 25));
      return r?[audio ? 'audio' : 'muxed'];
    } catch (e) {
      debugPrint('Motor descarga: $e');
      return null;
    }
  }

  // Se baja por trozos: YouTube frena o corta las descargas pedidas de una sola vez.
  Stream<(List<int>, int)> _chunks(String url) async* {
    const size = 1024 * 1024;
    final client = http.Client();
    try {
      var start = 0;
      var total = 1;
      while (start < total) {
        final req = http.Request('GET', Uri.parse(url))
          ..headers['Range'] = 'bytes=$start-${start + size - 1}';
        final res = await client.send(req).timeout(const Duration(seconds: 30));
        if (res.statusCode != 206 && res.statusCode != 200) throw 'HTTP ${res.statusCode}';
        final range = res.headers['content-range'];
        total = range != null ? int.parse(range.split('/').last) : res.contentLength!;
        await for (final part in res.stream.timeout(const Duration(seconds: 30))) {
          start += part.length;
          yield (part, total);
        }
      }
    } finally {
      client.close();
    }
  }

  Future<void> _save({required bool audio}) async {
    if (progress != null) return;
    final m = manifest;
    setState(() => progress = 0);
    final name = video.title;
    IOSink? sink;
    File? file;
    try {
      // En Android 11+ no hace falta permiso para crear archivos en Descargas.
      if (Platform.isAndroid) await Permission.storage.request();
      final url = await _motorUrl(audio);
      final Stream<(List<int>, int)> data;
      final String ext;
      if (url != null) {
        data = _chunks(url);
        final mime = Uri.parse(url).queryParameters['mime'] ?? '';
        ext = !audio ? 'mp4' : (mime.contains('webm') ? 'webm' : 'm4a');
      } else {
        if (m == null) throw 'este video no permite la descarga';
        final m4a = m.audioOnly.where((s) => s.container.name == 'mp4');
        final StreamInfo info = audio
            ? (m4a.isNotEmpty ? m4a : m.audioOnly).withHighestBitrate()
            : m.muxed.where((s) => s.container.name == 'mp4').withHighestBitrate();
        ext = audio ? (info.container.name == 'mp4' ? 'm4a' : info.container.name) : 'mp4';
        data = yt.videos.streams.get(info).map((c) => (c, info.size.totalBytes));
      }
      var title = name.replaceAll(RegExp(r'[\\/:*?"<>|\n]'), '_').trim();
      if (title.length > 50) title = title.substring(0, 50);
      final dir = await downloadsDir();
      await dir.create(recursive: true);
      file = File('${dir.path}/CT_${title}_${DateTime.now().millisecondsSinceEpoch}.$ext');
      sink = file.openWrite();
      var received = 0;
      var percent = 0;
      await for (final (chunk, total) in data) {
        sink.add(chunk);
        received += chunk.length;
        final p = received * 100 ~/ total;
        if (p != percent && mounted) setState(() => progress = (percent = p) / 100);
      }
      await sink.close();
      sink = null;
      _msg('Guardado: ${file.path}');
    } catch (e) {
      try {
        await sink?.close();
        if (file != null && await file.exists()) await file.delete();
      } catch (_) {}
      _msg('ERROR_DESCARGA: $e');
    } finally {
      progress = null;
      if (mounted) {
        setState(() {});
      } else {
        yt.close();
      }
    }
  }

  Future<void> _quality(int height) async {
    final m = manifest;
    if (m == null) return;
    final pos = player.state.position;
    try {
      if (height == 0) {
        await _openStreams(m, start: pos);
      } else {
        final s = m.videoOnly.firstWhere(
            (s) => s.container.name == 'mp4' && s.videoResolution.height == height);
        await player.open(Media(s.url.toString(), start: pos), play: false);
        await player.setAudioTrack(AudioTrack.uri(m.audioOnly.withHighestBitrate().url.toString()));
        await player.play();
      }
    } catch (e) {
      _msg('Esa calidad no cargó');
    }
  }

  List<int> get _heights => (manifest?.videoOnly
          .where((s) => s.container.name == 'mp4' && s.videoResolution.height <= 1080)
          .map((s) => s.videoResolution.height)
          .toSet()
          .toList() ??
      [])
    ..sort((a, b) => b.compareTo(a));

  bool wasLandscape = false;
  double tapX = 0;

  Future<void> _fullscreen({bool auto = false}) async {
    wasLandscape = true;
    final tall = (player.state.height ?? 0) > (player.state.width ?? 0);
    var fill = false;
    if (!auto) await SystemChrome.setPreferredOrientations(tall
        ? [DeviceOrientation.portraitUp]
        : [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (!mounted) return;
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => StatefulBuilder(
                builder: (c, redraw) {
                  // Si entro al girar, sale al volver a vertical.
                  if (auto && MediaQuery.orientationOf(c) == Orientation.portrait) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (c.mounted && (ModalRoute.of(c)?.isCurrent ?? false)) Navigator.pop(c);
                    });
                  }
                  return Scaffold(
                        body: Stack(children: [
                      mkv.Video(
                          key: ValueKey(fill),
                          controller: controller,
                          fit: fill ? BoxFit.cover : BoxFit.contain,
                          pauseUponEnteringBackgroundMode: false),
                      Positioned(
                          top: 12,
                          right: 12,
                          child: IconButton(
                              icon: Icon(fill ? Icons.zoom_in_map : Icons.zoom_out_map,
                                  color: Colors.white),
                              onPressed: () => redraw(() => fill = !fill))),
                    ]));
                })));
    await SystemChrome.setPreferredOrientations([]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _loadInfo() async {
    final g = gen;
    final v = video;
    Future<void> attempt<T>(Future<T> Function() task, void Function(T) use) async {
      try {
        final r = await task();
        if (mounted && g == gen) setState(() => use(r));
      } catch (e) {
        debugPrint('Info: $e');
      }
    }

    await attempt(() => yt.channels.get(ChannelId(v.channel)), (r) => channel = r);
    await attempt(() => yt.videos.get(v.id), (r) => details = r);
    final d = details;
    if (d == null || !mounted || g != gen) return;
    await attempt(() => yt.videos.getRelatedVideos(d),
        (r) => related = r?.map(V.from).toList() ?? []);
    await attempt(() => yt.videos.commentsClient.getComments(d),
        (r) => comments = r?.toList() ?? []);
  }

  String _short(int n) => n >= 1000000
      ? '${(n / 1000000).toStringAsFixed(1)} M'
      : n >= 1000
          ? '${(n / 1000).toStringAsFixed(1)} K'
          : '$n';

  Widget _action(IconData icon, String label, VoidCallback? onTap) => InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 84,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              Icon(icon),
              const SizedBox(height: 6),
              Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
            ]),
          ),
        ),
      );

  Future<void> _flip(String key) async {
    await widget.toggle(key, video);
    if (mounted) setState(() {});
  }

  void _showComments() => showModalBottomSheet(
        context: context,
        backgroundColor: kCard,
        builder: (_) => ListView(children: [
          for (final c in comments) ListTile(title: Text(c.author), subtitle: Text(c.text)),
        ]),
      );

  Widget _video() => AspectRatio(
        aspectRatio: 16 / 9,
        child: GestureDetector(
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) > 200) widget.onMini();
          },
          onDoubleTapDown: (d) => tapX = d.localPosition.dx,
          onDoubleTap: () {
            final back = tapX < MediaQuery.sizeOf(context).width / 2;
            player.seek(player.state.position + Duration(seconds: back ? -10 : 10));
          },
          onTap: () {
            if (status.startsWith('No se pudo')) {
              _load();
            } else {
              setState(() => showControls = !showControls);
            }
          },
          child: Stack(fit: StackFit.expand, children: [
            audioOnly
                ? const Center(child: Icon(Icons.headphones, size: 64, color: kGreen))
                : mkv.Video(
                    controller: controller,
                    controls: mkv.NoVideoControls,
                    pauseUponEnteringBackgroundMode: false,
                  ),
            if (status.isNotEmpty) Center(child: Text(status, textAlign: TextAlign.center)),
            if (showControls)
              Container(
                color: Colors.black45,
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  IconButton(
                      iconSize: 36,
                      icon: const Icon(Icons.replay_10),
                      onPressed: () =>
                          player.seek(player.state.position - const Duration(seconds: 10))),
                  StreamBuilder<bool>(
                    stream: player.stream.playing,
                    builder: (_, s) => IconButton(
                        iconSize: 56,
                        icon: Icon(s.data ?? player.state.playing ? Icons.pause : Icons.play_arrow),
                        onPressed: player.playOrPause),
                  ),
                  IconButton(
                      iconSize: 36,
                      icon: const Icon(Icons.forward_10),
                      onPressed: () =>
                          player.seek(player.state.position + const Duration(seconds: 10))),
                ]),
              ),
          ]),
        ),
      );

  Widget _bar() => StreamBuilder<Duration>(
        stream: player.stream.position,
        builder: (_, snap) {
          final max = player.state.duration.inMilliseconds.toDouble();
          final top = max > 0 ? max : 1.0;
          return SizedBox(
            height: 24,
            child: SliderTheme(
              data: const SliderThemeData(
                  trackHeight: 2,
                  thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5)),
              child: Slider(
                activeColor: kGreen,
                max: top,
                value: (snap.data ?? player.state.position).inMilliseconds.toDouble().clamp(0, top),
                onChanged: (v) => player.seek(Duration(milliseconds: v.round())),
              ),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    if (Platform.isAndroid) {
      Pip.auto(!widget.mini && !audioOnly && status.isEmpty);
    }
    if (Pip.active.value) {
      return Material(
          color: Colors.black,
          child: mkv.Video(
              controller: controller,
              controls: mkv.NoVideoControls,
              pauseUponEnteringBackgroundMode: false));
    }
    if (widget.mini) return _miniBar();
    if (MediaQuery.orientationOf(context) == Orientation.portrait) {
      wasLandscape = false;
    } else if (Platform.isAndroid &&
        !wasLandscape &&
        status.isEmpty &&
        !audioOnly &&
        MediaQuery.sizeOf(context).width > 500 &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      wasLandscape = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fullscreen(auto: true);
      });
    }
    final v = video;
    final canSave = (Platform.isAndroid || manifest != null) && progress == null;
    final subbed = widget.isOn('sub', v);
    final likes = details?.engagement.likeCount;
    final subsCount = channel?.subscribersCount;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Stack(children: [
            _video(),
            Positioned(
                left: 0,
                top: 0,
                child: IconButton(
                    icon: const Icon(Icons.keyboard_arrow_down), onPressed: widget.onMini)),
          ]),
          _bar(),
          if (progress != null) LinearProgressIndicator(value: progress),
          Expanded(
            child: ListView(children: [
              ExpansionTile(
                title: Text(v.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(v.info),
                shape: const Border(),
                children: [
                  Padding(
                      padding: const EdgeInsets.all(16), child: Text(details?.description ?? ''))
                ],
              ),
              ListTile(
                leading: CircleAvatar(
                    backgroundImage: channel == null ? null : NetworkImage(channel!.logoUrl)),
                title: Text(v.author),
                subtitle:
                    subsCount == null ? null : Text('${_short(subsCount)} suscriptores'),
                trailing: TextButton(
                    onPressed: () => _flip('sub'),
                    child: Text(subbed ? 'SUSCRITO' : 'SUSCRIBIRSE',
                        style: TextStyle(color: subbed ? Colors.grey : kGreen))),
              ),
              const Divider(),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _action(widget.isOn('liked', v) ? Icons.thumb_up : Icons.thumb_up_outlined,
                      likes == null ? 'Me gusta' : _short(likes), () => _flip('liked')),
                  _action(audioOnly ? Icons.videocam : Icons.headphones,
                      audioOnly ? 'Ver video' : 'Solo audio', _ghost),
                  _action(Icons.share, 'Compartir', () => shareVideo(context, v.id.value)),
                  _action(Icons.watch_later_outlined, 'Ver más tarde', () => _flip('later')),
                  _action(Icons.playlist_add, 'Añadir a lista', () => _flip('pl')),
                  PopupMenuButton<int>(
                    onSelected: _quality,
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 0, child: Text('Normal (estable)')),
                      for (final h in _heights) PopupMenuItem(value: h, child: Text('${h}p')),
                    ],
                    child: IgnorePointer(child: _action(Icons.hd, 'Calidad', () {})),
                  ),
                  _action(Icons.queue_music, 'Cola (${cola.length})', _showQueue),
                  _action(autoplay ? Icons.play_circle : Icons.play_circle_outline,
                      autoplay ? 'Autoplay: sí' : 'Autoplay: no',
                      () => setState(() => autoplay = !autoplay)),
                  _action(repeat ? Icons.repeat_one_on : Icons.repeat_one,
                      repeat ? 'Repetir: sí' : 'Repetir: no', () {
                    setState(() => repeat = !repeat);
                    player.setPlaylistMode(repeat ? PlaylistMode.single : PlaylistMode.none);
                  }),
                  _menu<double>(Icons.speed, 'Velocidad ${speed}x', {
                    for (final s in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]) s: '${s}x'
                  }, (s) {
                    setState(() => speed = s);
                    player.setRate(s);
                  }),
                  _menu<int>(Icons.bedtime_outlined, 'Temporizador', const {
                    0: 'Apagado', 15: '15 min', 30: '30 min', 60: '60 min', -1: 'Al terminar el video'
                  }, _setSleep),
                  _action(Icons.fullscreen, 'Pantalla completa', _fullscreen),
                  if (Platform.isAndroid)
                    _action(Icons.picture_in_picture_alt, 'Flotante', Pip.enter),
                  if (Platform.isAndroid) _action(Icons.public, 'Plan B', _official),
                  _action(Icons.download, 'Video',
                      canSave ? () => _save(audio: false) : null),
                  _action(Icons.music_note, 'Audio',
                      canSave ? () => _save(audio: true) : null),
                ]),
              ),
              const Divider(),
              ListTile(
                title: const Text('Comentarios'),
                subtitle: comments.isEmpty
                    ? null
                    : Text(comments.first.text, maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: const Icon(Icons.unfold_more),
                onTap: comments.isEmpty ? null : _showComments,
              ),
              const Divider(),
              for (final r in related)
                InkWell(
                  onTap: () => _change(r),
                  child: Column(children: [
                    AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Image.network(r.thumb, fit: BoxFit.cover)),
                    ListTile(
                        title: Text(r.title, maxLines: 2),
                        subtitle: Text(r.info),
                        trailing: IconButton(
                            icon: const Icon(Icons.playlist_add),
                            tooltip: 'Añadir a la cola',
                            onPressed: () => _enqueue(r))),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
