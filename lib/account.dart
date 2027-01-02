import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'home.dart';
import 'main.dart';
import 'supabase_config.dart';

class Account {
  static String? email;
  static bool guest = false;

  static Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/cuenta.json');

  static Future<bool> load() async {
    try {
      final j = jsonDecode(await (await _file()).readAsString());
      email = j['email'];
      guest = j['guest'] == true;
    } catch (_) {}
    return guest || email != null;
  }

  // Nunca se guarda la contraseña.
  static Future<void> save({String? user, String? token, bool asGuest = false}) async {
    email = user;
    guest = asGuest;
    await (await _file())
        .writeAsString(jsonEncode({'email': user, 'refresh': token, 'guest': asGuest}));
  }

  /// Devuelve null si entro, o el mensaje para mostrar.
  static Future<String?> auth(String user, String password, {required bool register}) async {
    if (supabaseUrl.isEmpty || supabaseKey.isEmpty) {
      return 'Las cuentas aun no estan configuradas. Entra como invitado.';
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final path = register ? 'signup' : 'token?grant_type=password';
      final req = await client.postUrl(Uri.parse('$supabaseUrl/auth/v1/$path'));
      req.headers.set('apikey', supabaseKey);
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'email': user, 'password': password})));
      final res = await req.close().timeout(const Duration(seconds: 20));
      final j = jsonDecode(await res.transform(utf8.decoder).join());
      if (res.statusCode >= 400) {
        return j['msg'] ?? j['error_description'] ?? 'Error ${res.statusCode}';
      }
      if (j['access_token'] == null) return 'Revisa tu correo para confirmar la cuenta.';
      await save(user: user, token: j['refresh_token']);
      return null;
    } catch (e) {
      return 'Sin conexion con el servidor.';
    } finally {
      client.close();
    }
  }
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final user = TextEditingController(), password = TextEditingController();
  bool register = false, busy = false;
  String? message;

  @override
  void dispose() {
    user.dispose();
    password.dispose();
    super.dispose();
  }

  void _enter() => Navigator.pushReplacement(
      context, MaterialPageRoute(builder: (_) => const HomeScreen()));

  Future<void> _submit() async {
    if (!user.text.contains('@') || password.text.length < 6) {
      setState(() => message = 'Escribe tu correo y una contraseña de 6 o mas caracteres.');
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    final error = await Account.auth(user.text.trim(), password.text, register: register);
    if (!mounted) return;
    if (error == null) return _enter();
    setState(() {
      busy = false;
      message = error;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(24), children: [
            const SizedBox(height: 40),
            Text(register ? 'Crear cuenta' : 'Iniciar sesión',
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: kGreen)),
            const SizedBox(height: 24),
            TextField(
                controller: user,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Correo')),
            TextField(
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Contraseña')),
            const SizedBox(height: 16),
            if (message != null) Text(message!, style: const TextStyle(color: kCyan)),
            const SizedBox(height: 16),
            FilledButton(
                onPressed: busy ? null : _submit,
                child: Text(busy ? 'Espera...' : register ? 'Registrarme' : 'Entrar')),
            TextButton(
                onPressed: () => setState(() => register = !register),
                child: Text(register ? 'Ya tengo cuenta' : 'Crear una cuenta')),
            OutlinedButton(
                onPressed: () async {
                  await Account.save(asGuest: true);
                  if (mounted) _enter();
                },
                child: const Text('Entrar como invitado')),
          ]),
        ),
      );
}

void showAccount(BuildContext context) => showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(Account.email ?? 'Invitado'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cerrar')),
          TextButton(
              onPressed: () async {
                await Account.save();
                if (!context.mounted) return;
                Navigator.pushAndRemoveUntil(context,
                    MaterialPageRoute(builder: (_) => const AuthScreen()), (_) => false);
              },
              child: Text(Account.email == null ? 'Iniciar sesión' : 'Cerrar sesión')),
        ],
      ),
    );
