import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Future<void> shareVideo(BuildContext context, String id) async {
  final text = 'Mira este video en CyberTuber 🎬\nhttps://youtu.be/$id\n'
      'Descarga la app: https://github.com/dropix-tools/CyberTuber/releases/latest';
  if (Platform.isAndroid) {
    try {
      await const MethodChannel('cybertuber/pip').invokeMethod('share', text);
      return;
    } catch (e) {
      debugPrint('Compartir: $e');
    }
  }
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copiado')));
}
