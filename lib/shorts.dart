import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'main.dart';

/// Shorts a pantalla completa: se desliza hacia arriba para pasar al siguiente.
class ShortsScreen extends StatefulWidget {
  const ShortsScreen({super.key, required this.list, required this.start});
  final List<V> list;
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
                key: ValueKey(widget.list[i].id.value), video: widget.list[i], active: i == index),
          ),
          const SafeArea(child: BackButton(color: Colors.white)),
        ]),
      );
}

class _Short extends StatefulWidget {
  const _Short({super.key, required this.video, required this.active});
  final V video;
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

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: player.playOrPause,
        child: Stack(fit: StackFit.expand, children: [
          if (ready)
            mkv.Video(controller: controller, controls: mkv.NoVideoControls, fit: BoxFit.cover)
          else
            Center(child: error == null ? const CircularProgressIndicator() : Text(error!)),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: Text('${widget.video.author}\n${widget.video.title}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, shadows: [Shadow(blurRadius: 6)])),
          ),
        ]),
      );
}
