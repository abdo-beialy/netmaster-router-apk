import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import 'dzs_driver.dart';
import 'router_http.dart';

/// Talks to the router through its own web page, kept off screen. The page
/// does the login itself, so it works wherever it works for the owner.
class RouterWebBrowser implements RouterBrowser {
  static const _channel = 'NetBigPipe';

  WebViewController? _web;
  String _base = '';
  String _alert = '';
  int _next = 0;
  Completer<void>? _loaded;
  final _waiting = <int, Completer<Map<String, dynamic>>>{};

  /// Answers "in", "sent", "wait". Fills the login form and presses its own
  /// button, in whichever frame it is, only when [press] is true.
  static String loginStep(String user, String password, {required bool press}) => '''
    const r = await fetch('/dhcpinfo.html', { cache: 'no-store' });
    const t = await r.text();
    if (r.ok && t.trim() && !/stcLoggedOff|stcButtonsOff|activatesession/i.test(t)) return 'in';
    if (!$press) return 'wait';
    const find = (w) => {
      try {
        const boxes = w.document.querySelectorAll('input[type=password]');
        if (boxes.length === 1 && w.document.readyState === 'complete') return w;
        for (let i = 0; i < w.frames.length; i++) { const f = find(w.frames[i]); if (f) return f; }
      } catch (e) {}
      return null;
    };
    const w = find(window);
    if (!w) return 'wait';
    w.document.querySelector('input[name=userID], input[type=text], input:not([type])').value = ${jsonEncode(user)};
    w.document.querySelector('input[type=password]').value = ${jsonEncode(password)};
    if (typeof w.applyClick === 'function') w.applyClick();
    else w.document.querySelector('input[type=button], input[type=submit], button').click();
    return 'sent';''';

  static String fetchPage(String path) => '''
    const url = ${jsonEncode(path)};
    const r = await fetch(url, { cache: 'no-store', referrer: location.origin + url.split('?')[0] });
    return { status: r.status, body: await r.text() };''';

  /// Runs [body] in the page and posts what it returns.
  static String wrap(int id, String body) => '''
(async () => {
  let out;
  try { out = { id: $id, value: await (async () => { $body })() }; } catch (e) { out = { id: $id, error: String(e) }; }
  $_channel.postMessage(JSON.stringify(out));
})();''';

  Future<WebViewController> _open() async {
    if (_web case final web?) return web;
    final host = Uri.parse(_base).host;
    final web = WebViewController();
    await web.setJavaScriptMode(JavaScriptMode.unrestricted);
    await web.addJavaScriptChannel(_channel, onMessageReceived: (m) {
      try {
        final data = jsonDecode(m.message) as Map<String, dynamic>;
        _waiting.remove(data['id'])?.complete(data);
      } catch (_) {}
    });
    // Nobody can see this page, so its pop-ups are kept as an explanation.
    await web.setOnJavaScriptAlertDialog((r) async => _alert = r.message);
    await web.setOnJavaScriptConfirmDialog((_) async => false);
    await web.setNavigationDelegate(NavigationDelegate(
      onNavigationRequest: (r) {
        final uri = Uri.tryParse(r.url);
        final outside = uri != null && uri.scheme.startsWith('http') && uri.host != host;
        return outside ? NavigationDecision.prevent : NavigationDecision.navigate;
      },
      onSslAuthError: (e) => e.proceed(),
      onPageFinished: (_) {
        if (!(_loaded?.isCompleted ?? true)) _loaded!.complete();
      },
    ));
    return _web = web;
  }

  Future<Object?> _ask(String body, Duration limit) async {
    final id = _next++;
    final answer = _waiting[id] = Completer<Map<String, dynamic>>();
    try {
      await _web!.runJavaScript(wrap(id, body));
      final data = await answer.future.timeout(limit);
      if (data['error'] != null) throw StateError('${data['error']}');
      return data['value'];
    } finally {
      _waiting.remove(id);
    }
  }

  @override
  Future<BrowserLogin> signIn(String base, String user, String password) async {
    _base = base;
    _alert = '';
    final web = await _open();
    _loaded = Completer<void>();
    await web.loadRequest(Uri.parse('$base/'));
    await _loaded!.future.timeout(const Duration(seconds: 12), onTimeout: () {});

    var pressed = false;
    final end = DateTime.now().add(const Duration(seconds: 22));
    while (DateTime.now().isBefore(end)) {
      try {
        switch (await _ask(loginStep(user, password, press: !pressed), const Duration(seconds: 5))) {
          case 'in':
            return (ok: true, tried: pressed, says: '');
          case 'sent':
            pressed = true;
            _alert = '';
        }
      } catch (_) {
        // The page was changing at that moment.
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    return (ok: false, tried: pressed, says: _alert.isNotEmpty ? _alert : (pressed ? 'no answer' : 'no login form'));
  }

  @override
  Future<RouterHttpResponse> get(String path) async {
    final v = await _ask(fetchPage(path.startsWith('/') ? path : '/$path'), const Duration(seconds: 10)) as Map;
    return RouterHttpResponse(statusCode: v['status'] as int, body: v['body'] as String, headers: const {});
  }

  @override
  void close() {
    _web?.loadRequest(Uri.parse('about:blank')).catchError((_) {});
    _web = null;
  }
}
