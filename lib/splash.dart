import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'account.dart';
import 'home.dart';
import 'main.dart';

class Splash extends StatefulWidget {
  const Splash({super.key});
  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with SingleTickerProviderStateMixin {
  late final anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  final logo = rootBundle.loadString('assets/logo.txt').then((s) => base64Decode(s.trim()));

  @override
  void initState() {
    super.initState();
    anim.forward();
    final session = Account.load();
    Future.delayed(const Duration(milliseconds: 2400), () async {
      final logged = await session;
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => logged ? const HomeScreen() : const AuthScreen()));
    });
  }

  @override
  void dispose() {
    anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: FadeTransition(
            opacity: CurvedAnimation(parent: anim, curve: const Interval(0, 0.6)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ScaleTransition(
                scale: Tween(begin: 0.4, end: 1.0)
                    .animate(CurvedAnimation(parent: anim, curve: Curves.elasticOut)),
                child: FutureBuilder<Uint8List>(
                  future: logo,
                  builder: (_, s) => SizedBox(
                      width: 140, height: 140, child: s.hasData ? Image.memory(s.data!) : null),
                ),
              ),
              const SizedBox(height: 24),
              const Text('CyberTuber',
                  style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      color: kGreen,
                      shadows: [Shadow(color: kCyan, blurRadius: 16)])),
              const SizedBox(height: 8),
              const Text('Created by dropix tools', style: TextStyle(color: kCyan)),
              const SizedBox(height: 32),
              const SizedBox(width: 160, child: LinearProgressIndicator(color: kGreen)),
            ]),
          ),
        ),
      );
}
