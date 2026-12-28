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

  /// What the router wrote after the login, from all its frames.
  static const shownText = '''
    const read = (w) => {
      let out = '';
      try {
        out = (w.document.body && w.document.body.innerText || '') + ' ';
        for (let i = 0; i < w.frames.length; i++) out += read(w.frames[i]);
      } catch (e) {}
      return out;
    };
    return read(window).replace(/\\s+/g, ' ').trim().slice(0, 160);''';

  static String fetchPage(String path) => '''
    const url = ${jsonEncode(path)};
    const r = await fetch(url, { cache: 'no-store', referrer: location.origin + url.split('?')[0] });
    return { status: r.status, body: await r.text() };''';

  /// Opens a settings page in a hidden frame and, with [fields], fills its own
  /// form and presses its own save button. `network` picks the Wi-Fi name the
  /// page is about, for pages that hold several.
  static String usePage(String path, String? network, List<PageField>? fields) => '''
    const network = ${jsonEncode(network)}, fields = ${jsonEncode(fields?.map((f) => {'name': f.name, 'value': f.value, 'secret': f.secret}).toList())};
    const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
    const f = document.createElement('iframe');
    let loads = 0;
    f.onload = () => { loads++; };
    f.src = ${jsonEncode(path)};
    f.style.cssText = 'position:absolute;left:-3000px;width:1000px;height:1000px';
    document.documentElement.appendChild(f);
    // Some pages reload themselves once, so wait until it stays quiet.
    const settled = async (from, limit) => {
      const end = Date.now() + limit;
      while (loads <= from) { if (Date.now() > end) return false; await sleep(100); }
      for (let n = -1; n !== loads;) { n = loads; await sleep(700); }
      return true;
    };
    try {
      if (!await settled(0, 9000)) throw 'the page did not open';
      let w = f.contentWindow;
      if (/stcLoggedOff|stcButtonsOff|activatesession/i.test(w.document.documentElement.outerHTML)) throw 'signed out';
      let said = '';
      const listen = () => { w.alert = (m) => { said = String(m); }; w.confirm = () => true; };
      listen();
      const controls = () => [...w.document.querySelectorAll('input, select, textarea')];
      if (network && w.ssidIdx && w.ssidIdx !== network) {
        const pick = controls().find((e) => e.tagName === 'SELECT' && [...e.options].some((o) => o.value === network));
        if (!pick) throw 'network ' + network + ' is not on the page';
        const from = loads;
        pick.value = network;
        pick.dispatchEvent(new Event('change', { bubbles: true }));
        if (!await settled(from, 9000)) throw 'network ' + network + ' did not open';
        w = f.contentWindow;
        listen();
        if (w.ssidIdx !== network) throw 'network ' + network + ' was not selected';
      }
      if (!fields) {
        const vars = {};
        for (const k of Object.keys(w)) if (/^(ssid|wpaPsk|auth_?mode|mode|enbl|channel|wlCurrent|link|rx|tx)/i.test(k) && /string|number/.test(typeof w[k])) vars[k] = String(w[k]);
        return { vars, text: (w.document.body.innerText || w.document.body.textContent || '').slice(0, 6000),
          controls: controls().filter((e) => e.name).map((e) => ({ name: e.name, type: e.type, value: e.value, on: !!e.checked })) };
      }
      for (const { name, value, secret } of fields) {
        const re = new RegExp(name, 'i');
        const e = controls().find((x) => re.test(x.name || '') || re.test(x.id || '')) ||
          (secret && w.wpaPskKey ? controls().find((x) => x.value === w.wpaPskKey) : null);
        if (!e) throw 'no field ' + name;
        const fire = (n) => e.dispatchEvent(new Event(n, { bubbles: true }));
        if (e.type === 'checkbox') {
          if (e.checked === (value === '1')) continue;
          if (e.disabled) throw name + ' is locked';
          e.click();
          if (e.checked !== (value === '1')) e.checked = value === '1';
        } else if (e.tagName === 'SELECT') {
          const o = [...e.options].find((x) => x.value === value) ||
            [...e.options].find((x) => /^\\s*\\d/.test(x.value) && parseInt(x.value) === Number(value)) ||
            [...e.options].find((x) => parseInt(x.text) === Number(value));
          if (!o) throw name + ' does not offer ' + value;
          if (e.disabled) throw name + ' is locked';
          e.selectedIndex = o.index;
          fire('change');
          // Some pages unlock their other fields on click instead.
          fire('click');
        } else {
          if (e.disabled || e.readOnly) throw name + ' is locked';
          e.value = value;
          fire('input');
          fire('change');
        }
      }
      if (said) throw said;
      const from = loads;
      const button = controls().find((e) => /button|submit/.test(e.type) && /apply|save/i.test((e.getAttribute('onclick') || '') + e.value));
      if (typeof w.btnApply === 'function') w.btnApply();
      else if (button) button.click();
      else throw 'no save button';
      await sleep(1200);
      if (said && loads === from) throw said;
      // Wi-Fi may drop while it saves, so a missing answer proves nothing.
      await settled(from, 6000);
      return 'sent';
    } finally {
      // The page may still be finishing the save.
      setTimeout(() => f.remove(), fields ? 15000 : 0);
    }''';

  /// Works the block list the way a person does: picks the network, types the
  /// MAC, presses the page's own buttons, then opens the page again and reads
  /// what the router kept. Without [mac] it only reads.
  static String useFilter(String? network, String? mac, bool block) => '''
    const network = ${jsonEncode(network)}, mac = ${jsonEncode(mac)}, block = $block;
    const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
    const f = document.createElement('iframe');
    let loads = 0, said = '', step = 'open';
    f.onload = () => { loads++; };
    f.style.cssText = 'position:absolute;left:-3000px;width:1000px;height:1000px';
    document.documentElement.appendChild(f);
    const settled = async (from, limit) => {
      const end = Date.now() + limit;
      while (loads <= from) { if (Date.now() > end) return false; await sleep(100); }
      for (let n = -1; n !== loads;) { n = loads; await sleep(600); }
      return true;
    };
    const pick = () => { try { return f.contentWindow.document.querySelector('select[name=wlSsidIdx]'); } catch (e) { return null; } };
    const page = () => {
      const w = f.contentWindow;
      w.alert = (m) => { said = String(m); };
      w.confirm = () => true;
      return w;
    };
    // Wi-Fi may drop for a moment after a change, so this keeps trying.
    const open = async () => {
      for (let tries = 0; tries < 5; tries++) {
        let from = loads;
        f.src = '/wlmacflt.cmd?action=viewAll';
        await settled(from, 6000);
        let s = pick();
        if (!s) {
          let t = '';
          try { t = f.contentWindow.document.documentElement.outerHTML; } catch (e) {}
          if (/stcLoggedOff|stcButtonsOff|activatesession/i.test(t)) throw 'signed out';
          await sleep(1500);
          continue;
        }
        if (!network || s.value === network) return;
        if (![...s.options].some((o) => o.value === network)) throw network + ' is not on the page';
        from = loads;
        s.value = network;
        page().pageRefresh();
        await settled(from, 6000);
        s = pick();
        if (s && s.value === network) return;
      }
      throw 'the block page did not open';
    };
    const press = async (go) => { const from = loads; go(page()); if (!said) await settled(from, 8000); };
    const read = () => {
      const w = page(), d = w.document;
      const modes = [...String(w.modeClick).matchAll(/wlFltMacMode=(\\w+)/g)].map((m) => m[1].toLowerCase());
      const names = modes.length === 3 ? modes : ['disabled', 'allow', 'deny'];
      const radios = [...d.querySelectorAll('input[name=wlFltMacMode]')];
      const find = (t) => (t.match(/([0-9a-f]{2}[:-]){5}[0-9a-f]{2}/gi) || []).map((m) => m.toUpperCase().replace(/-/g, ':'));
      const ticks = [...d.querySelectorAll('input[name=rml]')];
      const table = d.getElementById('macfilter');
      const macs = [...ticks.flatMap((e) => find(e.value + ' ' + (e.closest('tr') || e).textContent)), ...find(table ? table.textContent : '')];
      return { mode: names[radios.findIndex((r) => r.checked)] || 'unknown', deny: radios[names.indexOf('deny')], ticks, find, macs: [...new Set(macs)] };
    };
    try {
      await open();
      if (mac) {
        let now = read();
        if (now.mode === 'allow') throw 'the list is set to let in only the devices on it';
        if (block && now.mode !== 'deny' && now.macs.some((m) => m !== mac)) throw 'an old list with other devices is switched off';
        if (now.macs.includes(mac) !== block) {
          step = block ? 'add' : 'remove';
          await press((w) => {
            if (block) {
              w.document.querySelector('input[name=wlFltMacAddr]').value = mac;
              w.addClick();
            } else {
              for (const e of now.ticks) e.checked = now.find(e.value + ' ' + (e.closest('tr') || e).textContent).includes(mac);
              const form = w.document.forms[0];
              w.removeClick(form.rml);
            }
          });
          if (!said) { await open(); now = read(); }
        }
        if (!said && block && now.mode !== 'deny' && now.macs.includes(mac)) {
          step = 'switch on';
          await press(() => now.deny.click());
          if (!said) { await open(); now = read(); }
        }
      }
      const { mode, macs } = read();
      const s = pick();
      return { networks: [...s.options].map((o) => o.value), network: s.value, mode, macs, says: said };
    } catch (e) {
      throw step + ': ' + e;
    } finally {
      setTimeout(() => f.remove(), 0);
    }''';

  @override
  Future<FilterState> filter({String? network, String? mac, bool block = false}) async {
    final v = await _ask(useFilter(network, mac, block), const Duration(seconds: 60)) as Map;
    return (
      networks: [for (final n in v['networks'] as List) '$n'],
      network: '${v['network']}',
      mode: '${v['mode']}',
      macs: {for (final m in v['macs'] as List) '$m'},
      says: '${v['says']}',
    );
  }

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
    final web = await _open();
    var pressed = false;
    var says = 'no login form';
    // The router allows one session. One left open by an app that was closed
    // suddenly can keep us out for a while, so a silent refusal is tried again.
    for (var round = 0; round < 2; round++) {
      if (round > 0) {
        try {
          await _ask("await fetch('/stclogout.cmd'); return 1;", const Duration(seconds: 4));
        } catch (_) {}
        try {
          await WebViewCookieManager().clearCookies();
        } catch (_) {}
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      _alert = '';
      _loaded = Completer<void>();
      await web.loadRequest(Uri.parse('$base/'));
      await _loaded!.future.timeout(const Duration(seconds: 4), onTimeout: () {});

      var sent = false;
      var end = DateTime.now().add(const Duration(seconds: 8));
      while (DateTime.now().isBefore(end)) {
        try {
          switch (await _ask(loginStep(user, password, press: !sent), const Duration(seconds: 5))) {
            case 'in':
              return (ok: true, tried: pressed, says: '');
            case 'sent':
              sent = pressed = true;
              _alert = '';
              end = DateTime.now().add(const Duration(seconds: 9));
          }
        } catch (_) {
          // The page was changing at that moment.
        }
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
      if (!sent) continue;
      says = _alert;
      try {
        final shown = await _ask(shownText, const Duration(seconds: 3));
        says = [_alert, '$shown'].where((s) => s.trim().isNotEmpty).join(' / ');
      } catch (_) {}
      if (says.isEmpty) says = 'no answer';
      if (isWrongPassword(says)) break;
    }
    return (ok: false, tried: pressed, says: says);
  }

  @override
  Future<RouterHttpResponse> get(String path) async {
    final v = await _ask(fetchPage(path.startsWith('/') ? path : '/$path'), const Duration(seconds: 10)) as Map;
    return RouterHttpResponse(statusCode: v['status'] as int, body: v['body'] as String, headers: const {});
  }

  @override
  Future<RouterPage> read(String path, {String? network}) async {
    final v = await _ask(usePage(path, network, null), const Duration(seconds: 25)) as Map;
    return (
      vars: (v['vars'] as Map).map((k, x) => MapEntry('$k', '$x')),
      text: '${v['text']}',
      controls: [
        for (final c in v['controls'] as List)
          (name: '${c['name']}', type: '${c['type']}', value: '${c['value']}', on: c['on'] == true),
      ],
    );
  }

  @override
  Future<void> fill(String path, List<PageField> fields, {String? network}) async {
    try {
      await _ask(usePage(path, network, fields), const Duration(seconds: 30));
    } on TimeoutException {
      // The phone lost Wi-Fi during the save; the caller reads it back.
    }
  }

  @override
  void close() {
    _web?.loadRequest(Uri.parse('about:blank')).catchError((_) {});
    _web = null;
  }
}
