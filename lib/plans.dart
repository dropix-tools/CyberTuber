import 'package:flutter/material.dart';

import 'donate.dart';
import 'main.dart';

/// Vitrina de planes. No cobra nada: falta el servidor que verifique pagos.
class PlansPage extends StatefulWidget {
  const PlansPage({super.key});
  @override
  State<PlansPage> createState() => _PlansPageState();
}

class _PlansPageState extends State<PlansPage> with SingleTickerProviderStateMixin {
  static const plans = [
    ('Agente Free', 'Gratis'),
    ('Fin de Semana 48 h', '0.49 USDT'),
    ('Agente Lite 7 días', '0.99 USDT'),
    ('Agente VIP 30 días', '2.99 USDT'),
    ('Cyber Elite 90 días', '6.99 USDT'),
    ('Escuadrón 4 cuentas 30 días', '7.99 USDT'),
    ('Root Vitalicio', '24.99 USDT'),
  ];
  late final anim = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();

  @override
  void dispose() {
    anim.dispose();
    super.dispose();
  }

  Widget _card(String name, String price, bool best) => AnimatedBuilder(
        animation: anim,
        builder: (_, __) {
          final t = anim.value;
          final glow = (t < 0.5 ? t : 1 - t) * 2;
          return Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: best ? kCyan : kGreen),
              boxShadow: [
                BoxShadow(
                    color: (best ? kCyan : kGreen).withAlpha(20 + (70 * glow).round()),
                    blurRadius: 18)
              ],
              // Destello que recorre la tarjeta.
              gradient: LinearGradient(
                begin: Alignment(-3 + 6 * t, -1),
                end: Alignment(-2 + 6 * t, 1),
                colors: const [kCard, Color(0xFF223246), kCard],
              ),
            ),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (best) const Text('★ RECOMENDADO', style: TextStyle(color: kCyan)),
                  Text(name),
                  Text(price, style: const TextStyle(color: kGreen, fontSize: 20)),
                ]),
              ),
              const Text('Pronto'),
            ]),
          );
        },
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('> planes')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Los planes aún no están a la venta. No envíes pagos por ellos.',
              style: TextStyle(color: kCyan)),
          const SizedBox(height: 12),
          for (final p in plans) _card(p.$1, p.$2, p.$1.startsWith('Agente VIP')),
          OutlinedButton(
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const DonatePage())),
              child: const Text('Donación voluntaria')),
        ]),
      );
}
