import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/router_models.dart';

/// Embedded Smart Admin Panel for accessing 100% of any router's official web settings
/// (especially useful for ISP-locked FTTH ONTs like Huawei EG8145V5 & DZS ZNID).
class AdminWebViewScreen extends StatefulWidget {
  final RouterProfile profile;
  final bool isArabic;

  const AdminWebViewScreen({
    super.key,
    required this.profile,
    required this.isArabic,
  });

  @override
  State<AdminWebViewScreen> createState() => _AdminWebViewScreenState();
}

class _AdminWebViewScreenState extends State<AdminWebViewScreen> {
  late final WebViewController _controller;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) => setState(() => _loading = true),
          onPageFinished: (_) => setState(() => _loading = false),
        ),
      )
      ..loadRequest(Uri.parse('http://${widget.profile.gatewayIp}/'));
  }

  Future<void> _autoFillLogin() async {
    final u = widget.profile.username.replaceAll("'", "\\'");
    final p = widget.profile.password.replaceAll("'", "\\'");
    await _controller.runJavaScript('''
      (function() {
        var inputs = document.querySelectorAll('input');
        for (var i = 0; i < inputs.length; i++) {
          var t = (inputs[i].type || '').toLowerCase();
          var n = ((inputs[i].name || '') + (inputs[i].id || '')).toLowerCase();
          if (t === 'password') {
            inputs[i].value = '$p';
            inputs[i].dispatchEvent(new Event('input', { bubbles: true }));
          } else if (t === 'text' && (n.includes('user') || n.includes('name') || n.includes('login') || i === 0)) {
            inputs[i].value = '$u';
            inputs[i].dispatchEvent(new Event('input', { bubbles: true }));
          }
        }
      })();
    ''');
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(widget.isArabic ? 'تم ملء بيانات الدخول المحفوظة' : 'Filled saved router credentials'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.profile.gatewayIp} • Admin'),
        actions: [
          if (widget.profile.password.isNotEmpty)
            IconButton(
              tooltip: widget.isArabic ? 'ملء تلقائي' : 'Auto-Fill Login',
              icon: const Icon(Icons.key_rounded),
              onPressed: _autoFillLogin,
            ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _controller.reload(),
          ),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}
