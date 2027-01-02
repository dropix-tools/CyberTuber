import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Plan B: la pagina oficial de YouTube, para lo que el motor no puede abrir.
class OfficialPage extends StatefulWidget {
  const OfficialPage({super.key, required this.id});
  final String id;
  @override
  State<OfficialPage> createState() => _OfficialPageState();
}

class _OfficialPageState extends State<OfficialPage> {
  late final web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..loadRequest(Uri.https('m.youtube.com', '/watch', {'v': widget.id}));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reproductor oficial')),
        body: WebViewWidget(controller: web),
      );
}
