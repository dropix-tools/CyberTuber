import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'main.dart';

/// Puntos, check-in de 7 dias y misiones. Todo se guarda solo en el celular.
class Rewards {
  static const daily = [10, 15, 20, 25, 30, 40, 60];
  static const missions = {
    'video': ('Reproduce un video', 20, 'Toca cualquier video en Inicio.'),
    'search': ('Haz una búsqueda', 10, 'Usa el buscador de arriba.'),
    'shorts': ('Mira Shorts', 15, 'Abre la pestaña Shorts y toca uno.'),
  };
  static Map<String, dynamic> data = {};
  static Future<void>? _loading;

  static Future<File> get _file async =>
      File('${(await getApplicationSupportDirectory()).path}/rewards.json');

  static String _day(DateTime d) => '${d.year}-${d.month}-${d.day}';
  static String get today => _day(DateTime.now());
  static String get yesterday {
    final n = DateTime.now();
    return _day(DateTime(n.year, n.month, n.day - 1));
  }

  static Future<void> load() async {
    await (_loading ??= () async {
      try {
        final f = await _file;
        if (await f.exists()) data = Map<String, dynamic>.from(jsonDecode(await f.readAsString()));
      } catch (e) {
        debugPrint('Premios: $e');
      }
    }());
    if (data['day'] != today) {
      data['day'] = today;
      data['done'] = <String>[];
      data['paid'] = <String>[];
    }
  }

  static Future<void> _save() async => (await _file).writeAsString(jsonEncode(data));

  static int get points => data['points'] ?? 0;
  static bool get claimedToday => data['last'] == today;
  // Dias seguidos ya cobrados dentro del ciclo de 7.
  static int get streak {
    final s = (data['streak'] ?? 0) as int;
    if (claimedToday) return s;
    return data['last'] == yesterday && s < 7 ? s : 0;
  }

  static bool done(String k) => (data['done'] as List? ?? []).contains(k);
  static bool paid(String k) => (data['paid'] as List? ?? []).contains(k);

  static Future<void> mark(String k) async {
    await load();
    if (done(k)) return;
    data['done'] = [...data['done'], k];
    await _save();
  }

  static Future<void> checkIn() async {
    await load();
    if (claimedToday) return;
    final s = streak;
    data['points'] = points + daily[s];
    data['streak'] = s + 1;
    data['last'] = today;
    await _save();
  }

  static Future<void> claim(String k) async {
    await load();
    if (!done(k) || paid(k)) return;
    data['paid'] = [...data['paid'], k];
    data['points'] = points + missions[k]!.$2;
    await _save();
  }
}

class RewardsPage extends StatefulWidget {
  const RewardsPage({super.key});
  @override
  State<RewardsPage> createState() => _RewardsPageState();
}

class _RewardsPageState extends State<RewardsPage> {
  @override
  void initState() {
    super.initState();
    _run(Rewards.load);
  }

  Future<void> _run(Future<void> Function() task) async {
    await task();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('> recompensas')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text('${Rewards.points} Ciber-Puntos',
              style: const TextStyle(color: kGreen, fontSize: 28)),
          const SizedBox(height: 16),
          const Text('Check-in de 7 días'),
          Wrap(spacing: 6, children: [
            for (var i = 0; i < 7; i++)
              Chip(
                  backgroundColor: i < Rewards.streak ? kGreen : kCard,
                  label: Text('D${i + 1} +${Rewards.daily[i]}',
                      style: TextStyle(color: i < Rewards.streak ? kBg : Colors.white))),
          ]),
          FilledButton(
              onPressed: Rewards.claimedToday ? null : () => _run(Rewards.checkIn),
              child: Text(Rewards.claimedToday ? 'Hecho hoy' : 'Recibir')),
          const SizedBox(height: 16),
          const Text('Misiones de hoy'),
          for (final m in Rewards.missions.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(m.value.$1),
              subtitle: Text('+${m.value.$2} puntos'),
              trailing: Rewards.paid(m.key)
                  ? const Text('Hecho', style: TextStyle(color: kCyan))
                  : Rewards.done(m.key)
                      ? FilledButton(
                          onPressed: () => _run(() => Rewards.claim(m.key)),
                          child: const Text('Recibir'))
                      : OutlinedButton(
                          onPressed: () {
                            ScaffoldMessenger.of(context)
                                .showSnackBar(SnackBar(content: Text(m.value.$3)));
                            Navigator.pop(context);
                          },
                          child: const Text('Ir')),
            ),
        ]),
      );
}
