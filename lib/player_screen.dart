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

class PlayerScreen extends StatefulWidget {
  const PlayerScreen(
      {super.key, required this.video, required this.isOn, required this.toggle, required this.open});
  final V video;
  final bool Function(String) isOn;
  final Future<void> Function(String) toggle;
  final Future<void> Function(V) open;
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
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

  @override
  void initState() {
    super.initState();
    positionSub = player.stream.position.listen(_skip);
    bg?.attach(player, widget.video);
    _load();
    _loadSponsors();
    _loadInfo();
  }

  @override
  void dispose() {
    positionSub?.cancel();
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

  Future<void> _load() async {
    const limit = Duration(seconds: 25);
    final id = widget.video.id;
    Object? last;
    if (mounted) setState(() => status = 'Cargando...');
    if (widget.video.live) {
      try {
        final url = await yt.videos.streams.getHttpLiveStreamUrl(id).timeout(limit);
        if (!mounted) return;
        await player.open(Media(url));
        setState(() => status = '');
        return;
      } catch (e) {
        last = e;
      }
    } else {
      // Si un cliente de YouTube falla o tarda demasiado, se prueba el siguiente.
      final clients = [
        YoutubeApiClient.androidVr,
        YoutubeApiClient.androidSdkless,
        YoutubeApiClient.ios,
        YoutubeApiClient.tv,
      ];
      for (var i = 0; i < clients.length; i++) {
        if (!mounted) return;
        setState(() => status = 'Cargando... (intento ${i + 1} de ${clients.length})');
        try {
          final m = await yt.videos.streams
              .getManifest(id, ytClients: [clients[i]]).timeout(limit);
          if (!mounted) return;
          await _openStreams(m);
          if (!mounted) return;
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
    if (mounted) setState(() => status = 'No se pudo reproducir. Toca para reintentar.\n$last');
  }

  Future<void> _loadSponsors() async {
    try {
      final uri = Uri.https('sponsor.ajay.app', '/api/skipSegments', {
        'videoID': widget.video.id.value,
        'categories': jsonEncode(['sponsor', 'selfpromo', 'interaction']),
      });
      final r = await http.get(uri);
      if (r.statusCode != 200) return; // 404 = sin segmentos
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

  Future<void> _save({required bool audio}) async {
    final m = manifest;
    if (m == null || progress != null) return;
    setState(() => progress = 0);
    IOSink? sink;
    File? file;
    try {
      // En Android 11+ no hace falta permiso para crear archivos en Descargas.
      if (Platform.isAndroid) await Permission.storage.request();
      final StreamInfo info;
      if (audio) {
        final m4a = m.audioOnly.where((s) => s.container.name == 'mp4');
        info = (m4a.isNotEmpty ? m4a : m.audioOnly).withHighestBitrate();
      } else {
        info = m.muxed.where((s) => s.container.name == 'mp4').withHighestBitrate();
      }
      final ext = audio ? (info.container.name == 'mp4' ? 'm4a' : info.container.name) : 'mp4';
      var title = widget.video.title.replaceAll(RegExp(r'[\\/:*?"<>|\n]'), '_').trim();
      if (title.length > 50) title = title.substring(0, 50);
      final dir = await downloadsDir();
      await dir.create(recursive: true);
      file = File('${dir.path}/CT_${title}_${DateTime.now().millisecondsSinceEpoch}.$ext');
      sink = file.openWrite();
      var received = 0;
      var percent = 0;
      await for (final chunk in yt.videos.streams.get(info)) {
        sink.add(chunk);
        received += chunk.length;
        final p = received * 100 ~/ info.size.totalBytes;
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

  Future<void> _fullscreen() async {
    await SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (!mounted) return;
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => Scaffold(
                body: mkv.Video(
                    controller: controller, pauseUponEnteringBackgroundMode: false))));
    await SystemChrome.setPreferredOrientations([]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _loadInfo() async {
    Future<void> attempt(Future<void> Function() task) async {
      try {
        await task();
        if (mounted) setState(() {});
      } catch (e) {
        debugPrint('Info: $e');
      }
    }

    await attempt(() async => channel = await yt.channels.get(ChannelId(widget.video.channel)));
    await attempt(() async => details = await yt.videos.get(widget.video.id));
    final d = details;
    if (d == null || !mounted) return;
    await attempt(() async => related =
        (await yt.videos.getRelatedVideos(d))?.map(V.from).toList() ?? []);
    await attempt(() async => comments =
        (await yt.videos.commentsClient.getComments(d))?.toList() ?? []);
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
    await widget.toggle(key);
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
    final v = widget.video;
    final canSave = manifest != null && progress == null;
    final subbed = widget.isOn('sub');
    final likes = details?.engagement.likeCount;
    final subsCount = channel?.subscribersCount;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          _video(),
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
                  _action(widget.isOn('liked') ? Icons.thumb_up : Icons.thumb_up_outlined,
                      likes == null ? 'Me gusta' : _short(likes), () => _flip('liked')),
                  _action(audioOnly ? Icons.videocam : Icons.headphones,
                      audioOnly ? 'Ver video' : 'Solo audio', _ghost),
                  _action(Icons.share, 'Copiar enlace', () {
                    Clipboard.setData(
                        ClipboardData(text: 'https://youtu.be/${v.id.value}'));
                    _msg('Enlace copiado');
                  }),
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
                  _action(Icons.fullscreen, 'Pantalla completa', _fullscreen),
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
                  onTap: () {
                    player.pause();
                    widget.open(r);
                  },
                  child: Column(children: [
                    AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Image.network(r.thumb, fit: BoxFit.cover)),
                    ListTile(title: Text(r.title, maxLines: 2), subtitle: Text(r.info)),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
