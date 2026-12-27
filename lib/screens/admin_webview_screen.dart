import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/router_models.dart';
import '../services/dzs_driver.dart';
import '../services/router_http.dart';
import '../services/router_survey.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';

/// The router's own web page, opened inside the app.
class AdminWebViewScreen extends StatefulWidget {
  final RouterProfile profile;
  final bool isArabic;

  const AdminWebViewScreen({super.key, required this.profile, required this.isArabic});

  @override
  State<AdminWebViewScreen> createState() => _AdminWebViewScreenState();
}

class _AdminWebViewScreenState extends State<AdminWebViewScreen> {
  late final WebViewController _web;
  String _scheme = 'http';
  bool _loading = true;
  bool _sentLogin = false;
  String? _problem;

  /// How the router treated the app before the owner logged in here.
  String? _factsBefore;
  String _factsAfter = '';
  Timer? _blankCheck;

  /// Pages read so far while learning the router, null when not running.
  int? _learned;
  Timer? _learnLimit;

  bool get _oneSession => widget.profile.type == RouterType.dzsZnidFtth;

  String get _host => widget.profile.gatewayIp;
  String t(String ar, String en) => widget.isArabic ? ar : en;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..enableZoom(true)
      ..addJavaScriptChannel(RouterSurvey.channel, onMessageReceived: (m) => _onSurvey(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        // This view trusts the router's home-made certificate, so it must
        // never leave the router.
        onNavigationRequest: (r) {
          final uri = Uri.tryParse(r.url);
          final web = uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
          return !web || uri.host == _host ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onSslAuthError: (e) => e.proceed(),
        onHttpAuthRequest: (r) {
          // Offer the saved login once; a second request means it was refused.
          if (r.host == _host && !_sentLogin && widget.profile.password.isNotEmpty) {
            _sentLogin = true;
            r.onProceed(WebViewCredential(user: widget.profile.username, password: widget.profile.password));
          } else {
            r.onCancel();
            _fail(t('الراوتر رفض اسم المستخدم أو الباسورد المحفوظ.', 'The router refused the saved user name or password.'));
          }
        },
        onPageStarted: (_) => _set(() {
          _loading = true;
          _problem = null;
        }),
        onPageFinished: (_) {
          _set(() => _loading = false);
          _fillLogin();
          _blankCheck?.cancel();
          _blankCheck = Timer(const Duration(seconds: 4), _checkBlank);
        },
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? false) _fail(e.description);
        },
      ));
    _open();
  }

  @override
  void dispose() {
    _blankCheck?.cancel();
    _learnLimit?.cancel();
    if (_oneSession) {
      // Hand the router's only session back to the app.
      unawaited(_web.loadRequest(Uri.parse('$_scheme://$_host/stclogout.cmd')).catchError((_) {}));
      Timer(const Duration(seconds: 2), DzsZnidFtthDriver.takeBackSession);
    }
    super.dispose();
  }

  void _set(VoidCallback f) {
    if (mounted) setState(f);
  }

  void _fail(String why) => _set(() {
        _loading = false;
        _problem = why;
      });

  Future<void> _open([String? scheme]) async {
    _sentLogin = false;
    _set(() {
      _loading = true;
      _problem = null;
    });
    if (_oneSession) {
      await DzsZnidFtthDriver.lendSession();
      if (!mounted) return DzsZnidFtthDriver.takeBackSession();
    }
    if (scheme == null) {
      final http = RouterHttpClient(timeout: const Duration(seconds: 4));
      try {
        scheme = await http.detectScheme(_host);
      } finally {
        http.close();
      }
    }
    if (!mounted) return;
    _scheme = scheme;
    if (_factsBefore == null) {
      _factsBefore = '';
      _factsBefore = await _facts();
      if (!mounted) return;
    }
    await _web.loadRequest(Uri.parse('$scheme://$_host/'));
  }

  Future<String> _facts() => RouterSurvey.loginFacts('$_scheme://$_host', widget.profile.username, widget.profile.password)
      .timeout(const Duration(seconds: 10), onTimeout: () => 'timeout');

  Future<void> _checkBlank() async {
    if (!mounted || _loading) return;
    try {
      final r = await _web.runJavaScriptReturningResult(
          "String(document.querySelectorAll('frame,iframe,input,img,canvas,button').length + ((document.body && document.body.innerText) || '').trim().length)");
      if ('$r'.replaceAll('"', '') == '0') {
        _fail(t('الراوتر فتح صفحة فاضية.', 'The router opened an empty page.'));
      }
    } catch (_) {}
  }

  Future<void> _fillLogin() async {
    if (widget.profile.password.isEmpty) return;
    final user = jsonEncode(widget.profile.username), pass = jsonEncode(widget.profile.password);
    try {
      await _web.runJavaScript('''
(function() {
  function put(el, v) {
    if (el.value) return;
    el.value = v;
    ['input', 'change'].forEach(function(n) { el.dispatchEvent(new Event(n, { bubbles: true })); });
  }
  function fill(w) {
    try {
      var pass = w.document.querySelectorAll('input[type=password]');
      // Two password boxes is a "change password" page, not a login.
      if (pass.length === 1) {
        put(pass[0], $pass);
        var user = w.document.querySelector('input[type=text], input:not([type])');
        if (user) put(user, $user);
      }
      for (var i = 0; i < w.frames.length; i++) fill(w.frames[i]);
    } catch (e) {}
  }
  fill(window);
})();''');
    } catch (_) {}
  }

  Future<void> _learn() async {
    setState(() => _learned = 0);
    _learnLimit = Timer(const Duration(seconds: 90), () => _learnFailed());
    try {
      _factsAfter = await _facts();
      if (!mounted) return;
      await _web.runJavaScript(RouterSurvey.script);
    } catch (_) {
      _learnFailed();
    }
  }

  void _learnFailed() {
    _learnLimit?.cancel();
    if (!mounted || _learned == null) return;
    setState(() => _learned = null);
    toast(context, t('مقدرناش نقرا الصفحات. اتأكد إنك داخل على الراوتر وجرّب تاني.',
        'Could not read the pages. Check that you are logged in and try again.'));
  }

  void _onSurvey(String message) {
    if (!mounted || _learned == null) return;
    final Object? data;
    try {
      data = jsonDecode(message);
    } catch (_) {
      return;
    }
    if (data is! Map) return;
    if (data['progress'] case final int n) return setState(() => _learned = n);
    final report = data['report'];
    final pages = data['pages'];
    if (report is! String) return;
    _learnLimit?.cancel();
    setState(() => _learned = null);
    var full = 'NetBig router report 3 (${widget.profile.type.name}, $_scheme)\n'
        'Page asked for HTTP login: $_sentLogin\nBefore login:\n$_factsBefore\nAfter login:\n$_factsAfter\n$report';
    final secret = widget.profile.password;
    if (secret.length > 3) {
      for (final form in {secret, Uri.encodeComponent(secret), base64Encode(utf8.encode(secret))}) {
        full = full.replaceAll(form, '***');
      }
    }
    showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(t('قرينا $pages صفحة', 'Read $pages pages')),
        content: Text(t(
            'التقرير فيه كود صفحات الراوتر، وكل القيم اللي فيها زي الباسوردات وأسماء الشبكات متغطية. انسخه وابعته للي بيطوّر التطبيق.',
            'The report has the router page code with values such as passwords and network names masked. Copy it and send it to the developer.')),
        actions: [
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: full));
              if (dialog.mounted) Navigator.pop(dialog);
              if (mounted) toast(context, t('اتنسخ', 'Copied'));
            },
            child: Text(t('انسخ التقرير', 'Copy report')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final other = _scheme == 'http' ? 'https' : 'http';
    return Scaffold(
      appBar: AppBar(
        title: Text(t('صفحة الراوتر', 'Router page')),
        actions: [
          IconButton(tooltip: t('حمّل تاني', 'Reload'), icon: const Icon(Icons.refresh_rounded), onPressed: () => _open(_scheme)),
        ],
        bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: _loading ? const LinearProgressIndicator(minHeight: 3) : const SizedBox(height: 3)),
      ),
      body: _problem == null
          ? WebViewWidget(controller: _web)
          : ListView(padding: const EdgeInsets.all(16), children: [
              Notice(
                icon: Icons.error_outline_rounded,
                color: context.c.danger,
                title: t('صفحة الراوتر مفتحتش', 'The router page did not open'),
                body: '$_problem\n\u2066$_scheme://$_host\u2069',
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => _open(_scheme), child: Text(t('جرّب تاني', 'Try again'))),
              const SizedBox(height: 10),
              OutlinedButton(
                  onPressed: () => _open(other), child: Text(t('جرّب بـ $other', 'Try with $other'))),
            ]),
      bottomNavigationBar: _problem != null
          ? null
          : Material(
              color: context.c.card,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(
                        t('ادخل على الراوتر من هنا الأول، وبعدها خلّي التطبيق يتعلم صفحاته.',
                            'Log in to the router here first, then let the app learn its pages.'),
                        style: context.text.bodySmall),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: _loading || _learned != null ? null : _learn,
                      child: Text(_learned == null
                          ? t('اتعلم الراوتر ده', 'Learn this router')
                          : t('بنقرا الصفحات… $_learned', 'Reading pages… $_learned')),
                    ),
                  ]),
                ),
              ),
            ),
    );
  }
}
