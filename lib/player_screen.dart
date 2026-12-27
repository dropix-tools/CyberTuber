import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:permission_handler/permission_handler.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'main.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.video});
  final Video video;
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
  String status = 'CARGANDO...';

  @override
  void initState() {
    super.initState();
    positionSub = player.stream.position.listen(_skip);
    _load();
    _loadSponsors();
  }

  @override
  void dispose() {
    positionSub?.cancel();
    player.dispose();
    // Si hay una descarga activa, _save cierra el cliente al terminar.
    if (progress == null) yt.close();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final id = widget.video.id;
      StreamManifest m;
      try {
        m = await yt.videos.streams.getManifest(id, ytClients: [YoutubeApiClient.androidVr]);
      } catch (_) {
        m = await yt.videos.streams.getManifest(id);
      }
      if (!mounted) return;
      manifest = m;
      // HD: video hasta 1080p + pista de audio externa. Si no hay, stream combinado.
      final videos = m.videoOnly
          .where((s) => s.container.name == 'mp4' && s.videoResolution.height <= 1080)
          .toList()
        ..sort((a, b) => b.videoResolution.height.compareTo(a.videoResolution.height));
      if (videos.isNotEmpty && m.audioOnly.isNotEmpty) {
        await player.open(Media(videos.first.url.toString()), play: false);
        await player.setAudioTrack(AudioTrack.uri(m.audioOnly.withHighestBitrate().url.toString()));
        await player.play();
      } else {
        await player.open(Media(m.muxed.withHighestBitrate().url.toString()));
      }
      if (mounted) setState(() => status = '');
    } catch (e) {
      if (mounted) setState(() => status = 'ERROR_STREAM: $e');
    }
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

  String _fmt(Duration d) => d.toString().split('.').first;

  Widget _button(String label, VoidCallback? onTap) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
            foregroundColor: kGreen,
            side: const BorderSide(color: kGreen),
            shape: const RoundedRectangleBorder()),
        child: Text(label),
      );

  Widget _controls() => Column(children: [
        StreamBuilder<Duration>(
          stream: player.stream.position,
          builder: (_, snap) {
            final pos = snap.data ?? player.state.position;
            final total = player.state.duration;
            final max = total.inMilliseconds.toDouble();
            return Column(children: [
              Slider(
                activeColor: kGreen,
                inactiveColor: kCard,
                max: max > 0 ? max : 1,
                value: pos.inMilliseconds.toDouble().clamp(0, max > 0 ? max : 1),
                onChanged: (v) => player.seek(Duration(milliseconds: v.round())),
              ),
              Text('${_fmt(pos)} / ${_fmt(total)}', style: const TextStyle(color: kCyan)),
            ]);
          },
        ),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              color: kGreen,
              iconSize: 36,
              icon: const Icon(Icons.replay_10),
              onPressed: () => player.seek(player.state.position - const Duration(seconds: 10))),
          StreamBuilder<bool>(
            stream: player.stream.playing,
            builder: (_, snap) => IconButton(
                color: kGreen,
                iconSize: 56,
                icon: Icon(snap.data ?? player.state.playing ? Icons.pause : Icons.play_arrow),
                onPressed: player.playOrPause),
          ),
          IconButton(
              color: kGreen,
              iconSize: 36,
              icon: const Icon(Icons.forward_10),
              onPressed: () => player.seek(player.state.position + const Duration(seconds: 10))),
        ]),
      ]);

  @override
  Widget build(BuildContext context) {
    final ready = manifest != null;
    return Scaffold(
      appBar: AppBar(title: Text(widget.video.title, style: const TextStyle(fontSize: 14))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.55),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: audioOnly
                  ? const Center(
                      child: Text('[MODO_FANTASMA] audio activo', style: TextStyle(color: kGreen)))
                  : mkv.Video(
                      controller: controller,
                      controls: mkv.NoVideoControls,
                      pauseUponEnteringBackgroundMode: false,
                    ),
            ),
          ),
        ),
        if (status.isNotEmpty)
          Padding(padding: const EdgeInsets.all(8), child: Text(status)),
        _controls(),
        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
          _button(audioOnly ? '[VER_VIDEO]' : '[SOLO_AUDIO]', ready ? _ghost : null),
          _button('[BAJAR_MP4]',
              ready && progress == null ? () => _save(audio: false) : null),
          _button('[EXTRAER_MP3]',
              ready && progress == null ? () => _save(audio: true) : null),
        ]),
        if (progress != null) ...[
          const SizedBox(height: 16),
          LinearProgressIndicator(value: progress),
          Text('DESCARGANDO ${(progress! * 100).round()}%', textAlign: TextAlign.center),
        ],
      ]),
    );
  }
}
