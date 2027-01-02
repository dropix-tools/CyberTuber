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

import 'splash.dart';

const kBg = Color(0xFF0A0E14);
const kCard = Color(0xFF131A24);
const kGreen = Color(0xFF00FF88);
const kCyan = Color(0xFF00E5FF);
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
    for (final s in subs) {
      s.cancel();
    }
    subs.clear();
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
      fontFamily: 'monospace',
      scaffoldBackgroundColor: kBg,
      colorScheme: const ColorScheme.dark(primary: kGreen, secondary: kCyan, surface: kCard),
      appBarTheme: const AppBarTheme(backgroundColor: kBg, foregroundColor: kGreen),
    ),
    home: const Splash(),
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

