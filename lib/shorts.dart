import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'main.dart';

/// Shorts a pantalla completa: se desliza hacia arriba para pasar al siguiente.
class ShortsScreen extends StatefulWidget {
  const ShortsScreen(
      {super.key,
      required this.list,
      required this.start,
      required this.isOn,
      required this.toggle});
  final List<V> list;
  final bool Function(String, V) isOn;
  final Future<void> Function(String, V) toggle;
  final int start;
  @override
  State<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends State<ShortsScreen> {
  late final pages = PageController(initialPage: widget.start);
  late int index = widget.start;

  @override
  void initState() {
    super.initState();
    bg?.player?.pause();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          PageView.builder(
            controller: pages,
            scrollDirection: Axis.vertical,
            onPageChanged: (i) => setState(() => index = i),
            itemCount: widget.list.length,
            itemBuilder: (_, i) => _Short(
                key: ValueKey(widget.list[i].id.value),
                video: widget.list[i],
                active: i == index,
                isOn: widget.isOn,
                toggle: widget.toggle),
          ),
          const SafeArea(child: BackButton(color: Colors.white)),
        ]),
      );
}

class _Short extends StatefulWidget {
  const _Short(
      {super.key,
      required this.video,
      required this.active,
      required this.isOn,
      required this.toggle});
  final V video;
  final bool Function(String, V) isOn;
  final Future<void> Function(String, V) toggle;
  final bool active;
  @override
  State<_Short> createState() => _ShortState();
}

class _ShortState extends State<_Short> {
  final yt = YoutubeExplode();
  final player = Player();
  late final controller = mkv.VideoController(player);
  bool ready = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_Short old) {
    super.didUpdateWidget(old);
    if (ready) widget.active ? player.play() : player.pause();
  }

  @override
  void dispose() {
    player.dispose();
    yt.close();
    super.dispose();
  }

  Future<void> _open(String video, String? audio) async {
    await player.open(Media(video), play: false);
    if (audio != null) await player.setAudioTrack(AudioTrack.uri(audio));
    await player.setPlaylistMode(PlaylistMode.single);
  }

  Future<void> _load() async {
    final id = widget.video.id.value;
    try {
      var done = false;
      if (Platform.isAndroid) {
        try {
          final r = await const MethodChannel('cybertuber/motor')
              .invokeMapMethod<String, String>('streams', {'id': id}).timeout(
                  const Duration(seconds: 20));
          if (!mounted) return;
          final muxed = r?['muxed'];
          await _open(muxed ?? r!['video']!, muxed == null ? r!['audio'] : null);
          done = true;
        } catch (e) {
          debugPrint('Motor: $e');
        }
      }
      if (!done) {
        final m = await yt.videos.streams.getManifest(widget.video.id,
            ytClients: [YoutubeApiClient.androidVr]).timeout(const Duration(seconds: 20));
        if (!mounted) return;
        await _open(m.muxed.withHighestBitrate().url.toString(), null);
      }
      if (!mounted) return;
      setState(() => ready = true);
      if (widget.active) await player.play();
    } catch (e) {
      if (mounted) setState(() => error = 'No disponible. Desliza para ver otro.');
    }
  }

  Future<List<String>> _getComments() async {
    final video = await yt.videos.get(widget.video.id);
    final list = await yt.videos.commentsClient.getComments(video);
    return [for (final c in list ?? []) '${c.author}\n${c.text}'];
  }

  void _comments() {
    final future = _getComments();
    showModalBottomSheet(
      context: context,
      backgroundColor: kCard,
      builder: (_) => FutureBuilder<List<String>>(
        future: future,
        builder: (_, s) {
          if (s.hasError) return const Center(child: Text('No se pudieron cargar'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          if (s.data!.isEmpty) return const Center(child: Text('Sin comentarios'));
          return ListView(children: [for (final t in s.data!) ListTile(title: Text(t))]);
        },
      ),
    );
  }

  Widget _button(IconData icon, String label, VoidCallback onTap) => Column(children: [
        IconButton(iconSize: 32, color: Colors.white, icon: Icon(icon), onPressed: onTap),
        Text(label,
            style: const TextStyle(
                color: Colors.white, fontSize: 12, shadows: [Shadow(blurRadius: 6)])),
        const SizedBox(height: 8),
      ]);

  Future<void> _toggle(String key) async {
    await widget.toggle(key, widget.video);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: player.playOrPause,
        child: Stack(fit: StackFit.expand, children: [
          if (ready)
            mkv.Video(controller: controller, controls: mkv.NoVideoControls, fit: BoxFit.cover)
          else
            Center(child: error == null ? const CircularProgressIndicator() : Text(error!)),
          Positioned(
            right: 8,
            bottom: 100,
            child: Column(children: [
              _button(
                  widget.isOn('liked', widget.video) ? Icons.favorite : Icons.favorite_border,
                  'Me gusta',
                  () => _toggle('liked')),
              _button(Icons.comment_outlined, 'Comentarios', _comments),
              _button(
                  widget.isOn('later', widget.video) ? Icons.bookmark : Icons.bookmark_border,
                  'Guardar',
                  () => _toggle('later')),
              _button(Icons.share, 'Compartir', () {
                Clipboard.setData(
                    ClipboardData(text: 'https://youtu.be/${widget.video.id.value}'));
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Enlace copiado')));
              }),
            ]),
          ),
          Positioned(
            left: 16,
            right: 96,
            bottom: 24,
            child: Text('${widget.video.author}\n${widget.video.title}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, shadows: [Shadow(blurRadius: 6)])),
          ),
        ]),
      );
}
