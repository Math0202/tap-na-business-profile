import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/app_constants.dart';

class CardWebFallbackPage extends StatefulWidget {
  const CardWebFallbackPage({super.key, required this.url});

  final String url;

  @override
  State<CardWebFallbackPage> createState() => _CardWebFallbackPageState();
}

class _CardWebFallbackPageState extends State<CardWebFallbackPage> {
  late final WebViewController _controller;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppConstants.cream)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!mounted) return;
            setState(() => _loaded = true);
          },
          onWebResourceError: (_) {
            if (!mounted) return;
            setState(() => _loaded = true);
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            final host = uri.host.toLowerCase();
            if (host == 'tapnam.com' ||
                host == 'www.tapnam.com' ||
                host.endsWith('.tapnam.com')) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: AppConstants.textColor(context),
        elevation: 0,
        title: const Text('Digital business card'),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (!_loaded)
            const Center(
              child: CircularProgressIndicator(),
            ),
        ],
      ),
    );
  }
}
