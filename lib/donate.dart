import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'main.dart';

/// Donacion voluntaria en USDT: monto, red, QR y copiar direccion.
class DonatePage extends StatefulWidget {
  const DonatePage({super.key});
  @override
  State<DonatePage> createState() => _DonatePageState();
}

class _DonatePageState extends State<DonatePage> with SingleTickerProviderStateMixin {
  static const nets = {
    'TRON (TRC20)': 'TV6j86CBgQxKDd56FzVEtu55dK9XMDP92o',
    'Polygon': '0xAf83362c8f203ad9BdC1d51063301a3FFa3E1b9D',
    'BNB (BEP20)': '0xAf83362c8f203ad9BdC1d51063301a3FFa3E1b9D',
  };
  late final glow =
      AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
  String net = 'TRON (TRC20)';
  int? amount;

  @override
  void dispose() {
    glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final address = nets[net]!;
    return Scaffold(
      appBar: AppBar(title: const Text('> apoyar_el_proyecto')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Cantidad (USDT). Puedes enviar la que quieras.'),
        Wrap(spacing: 8, children: [
          for (final a in [1, 5, 10, 25])
            ChoiceChip(
                label: Text('$a'),
                selected: amount == a,
                onSelected: (on) => setState(() => amount = on ? a : null)),
        ]),
        const SizedBox(height: 12),
        const Text('Red'),
        Wrap(spacing: 8, children: [
          for (final n in nets.keys)
            ChoiceChip(
                label: Text(n), selected: net == n, onSelected: (_) => setState(() => net = n)),
        ]),
        const SizedBox(height: 16),
        AnimatedBuilder(
          animation: glow,
          builder: (_, child) => Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kCard,
              border: Border.all(color: kGreen),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(color: kGreen.withAlpha(30 + (90 * glow.value).round()), blurRadius: 24)
              ],
            ),
            child: child,
          ),
          child: Column(children: [
            QrImageView(data: address, size: 220, backgroundColor: Colors.white),
            const SizedBox(height: 12),
            SelectableText(address, textAlign: TextAlign.center),
          ]),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.copy),
          label: const Text('Copiar dirección'),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: address));
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('Dirección copiada')));
          },
        ),
        const SizedBox(height: 12),
        Text(
            'Envía ${amount == null ? '' : '$amount '}solo USDT por la red $net. '
            'Si usas otra red, el dinero se puede perder.',
            style: const TextStyle(color: kCyan)),
      ]),
    );
  }
}
