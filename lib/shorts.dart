import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'main.dart';
import 'rewards.dart';

/// Shorts a pantalla completa: se desliza hacia arriba para pasar al siguiente.
class ShortsScreen extends StatefulWidget {
  const ShortsScreen(
      {super.key,
      required this.list,
      required this.start,
      required this.isOn,
      required this.toggle,
      required this.isSub,
      required this.toggleSub,
      this.visible = true});
  final bool visible;
  final bool Function(V) isSub;
  final Future<void> Function(V) toggleSub;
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
  late final list = [...widget.list];
  final yt = YoutubeExplode();
  VideoSearchList? page;
  bool loading = false;

  // Carga mas shorts antes de llegar al final, para que no se acaben.
  Future<void> _more() async {
    if (loading || index < list.length - 4) return;
    loading = true;
    try {
      page = page == null ? await yt.search.search('#shorts') : await page!.nextPage();
      final seen = list.map((v) => v.id.value).toSet();
      final fresh = (page ?? <Video>[])
          .map(V.from)
          .where((v) => v.secs > 0 && v.secs <= 180 && seen.add(v.id.value))
          .toList();
      if (mounted) setState(() => list.addAll(fresh));
    } catch (e) {
      debugPrint('Mas shorts: $e');
    }
    loading = false;
  }

  @override
  void initState() {
    super.initState();
    _more();
    Rewards.mark('shorts');
    bg?.player?.pause();
  }

  @override
  void dispose() {
    pages.dispose();
    yt.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          PageView.builder(
            controller: pages,
            allowImplicitScrolling: true, // deja listo el siguiente
            scrollDirection: Axis.vertical,
            onPageChanged: (i) {
              setState(() => index = i);
              _more();
            },
            itemCount: list.length,
            itemBuilder: (_, i) => _Short(
                key: ValueKey(list[i].id.value),
                video: list[i],
                isSub: widget.isSub,
                toggleSub: widget.toggleSub,
                active: i == index && widget.visible && (ModalRoute.of(context)?.isCurrent ?? true),
                isOn: widget.isOn,
                toggle: widget.toggle),
          ),
          const SafeArea(
              child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Shorts',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          shadows: [Shadow(blurRadius: 6)])))),
        ]),
      );
}

class _Short extends StatefulWidget {
  const _Short(
      {super.key,
      required this.video,
      required this.active,
      required this.isOn,
      required this.toggle,
      required this.isSub,
      required this.toggleSub});
  final bool Function(V) isSub;
  final Future<void> Function(V) toggleSub;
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
        onDoubleTap: () {
          if (!widget.isOn('liked', widget.video)) _toggle('liked');
        },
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
                  widget.isOn('liked', widget.video) ? Icons.thumb_up : Icons.thumb_up_outlined,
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
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CircleAvatar(
                    radius: 18,
                    backgroundColor: kGreen,
                    child: Text(widget.video.author.characters.take(1).toString().toUpperCase(),
                        style: const TextStyle(color: Colors.black))),
                const SizedBox(width: 8),
                Flexible(
                    child: Text(widget.video.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            shadows: [Shadow(blurRadius: 6)]))),
                const SizedBox(width: 10),
                FilledButton(
                    onPressed: () async {
                      await widget.toggleSub(widget.video);
                      if (mounted) setState(() {});
                    },
                    child: Text(widget.isSub(widget.video) ? 'Suscrito' : 'Suscribirse')),
              ]),
              Text(widget.video.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, shadows: [Shadow(blurRadius: 6)])),
            ]),
          ),
          if (ready)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: StreamBuilder<Duration>(
                stream: player.stream.position,
                builder: (_, s) => LinearProgressIndicator(
                    minHeight: 3,
                    value: player.state.duration.inMilliseconds == 0
                        ? 0
                        : (s.data ?? Duration.zero).inMilliseconds /
                            player.state.duration.inMilliseconds),
              ),
            ),
        ]),
      );
}
