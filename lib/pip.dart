import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Ventana flotante (solo Android).
class Pip {
  static const _channel = MethodChannel('cybertuber/pip');
  static final active = ValueNotifier(false);
  static bool _auto = false;
  static bool _ready = false;

  static void init() {
    if (_ready) return;
    _ready = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') active.value = call.arguments == true;
    });
  }

  static Future<void> _call(String method, [Object? arg]) async {
    try {
      await _channel.invokeMethod(method, arg);
    } catch (e) {
      debugPrint('PiP: $e');
    }
  }

  static void auto(bool value) {
    if (value == _auto) return;
    _auto = value;
    _call('auto', value);
  }

  static Future<void> enter() => _call('enter');
}
