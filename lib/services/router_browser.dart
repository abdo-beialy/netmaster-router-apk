import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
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
  void Function()? _onStep;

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
        if (boxes.length === 1 && w.document.readyState !== 'loading') return w;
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

  /// Works the block list the way a person does, on every network but [skip]:
  /// types the MAC and presses the page's own buttons. The router forgets the
  /// list's on/off choice unless something is saved after it, so the list is
  /// switched on before the MAC is added, and then read again.
  static String useFilter(String mac, bool block, {Iterable<String> skip = const [], bool dropOld = false, bool ready = false, String first = 'wl0'}) => '''
    const mac = ${jsonEncode(mac)}, block = $block, skip = ${jsonEncode([...skip])}, dropOld = $dropOld, ready = $ready, first = ${jsonEncode(first)};
    const f = document.createElement('iframe');
    let seen = null, said = '', trace = [], clock = Date.now();
    window.nbTrace = trace;
    const lap = () => { const s = ((Date.now() - clock) / 1000).toFixed(1); clock = Date.now(); return ' ' + s + 's'; };
    f.style.cssText = 'position:absolute;left:-3000px;width:1000px;height:1000px';
    document.documentElement.appendChild(f);
    const pick = () => { try { return f.contentWindow.document.querySelector('select[name=wlSsidIdx]'); } catch (e) { return null; } };
    // Works as soon as the new page can be used, without its pictures: one
    // that hangs would hold up every step. A page that says wlRefresh 1 is
    // about to load itself once more.
    // After a command the router first answers with a page that only waits for
    // it to be applied, which takes seconds; asking again meanwhile makes it
    // slower and shows the old list. [patience] is how long such a page gets.
    const settled = async (limit, patience = 700) => {
      const end = Date.now() + limit;
      let last = seen, since = Date.now();
      while (Date.now() < end) {
        await sleep(40);
        let d = null, w = null;
        try { w = f.contentWindow; d = w.document; } catch (e) {}
        if (!d || d === seen || d.URL === 'about:blank' || d.readyState === 'loading') continue;
        if (d !== last) { last = d; since = Date.now(); }
        const quiet = Date.now() - since;
        const again = String(w.wlRefresh) === '1';
        if (pick() ? !again || quiet > 4000 : d.readyState === 'complete' && quiet > (gone(d) ? 0 : patience)) {
          seen = d;
          // The page marks its network and choices once the pictures are in.
          if (pick() && d.readyState !== 'complete' && typeof w.frmLoad === 'function') try { w.frmLoad(); } catch (e) {}
          return true;
        }
      }
      return false;
    };
    const gone = (d) => /stcLoggedOff|stcButtonsOff|activatesession/i.test(d.documentElement.outerHTML);
    const page = () => {
      const w = f.contentWindow;
      w.alert = (m) => { said = String(m); };
      w.confirm = () => true;
      w.onerror = (m) => { said = 'script: ' + m; };
      return w;
    };
    // Wi-Fi may drop for a moment after a change, so this keeps trying.
    const open = async () => {
      for (let tries = 0; tries < 8; tries++) {
        f.src = '/wlmacflt.cmd?action=viewAll';
        if (await settled(10000) && pick()) { trace.push('open' + lap()); return; }
        let t = '';
        try { t = f.contentWindow.document.documentElement.outerHTML; } catch (e) {}
        if (/stcLoggedOff|stcButtonsOff|activatesession/i.test(t)) throw 'signed out';
        await sleep(1000);
      }
      throw 'the block page did not open';
    };
    const go = async (n) => {
      for (let tries = 0; tries < 4; tries++) {
        const s = pick();
        if (!s) { await open(); continue; }
        if (s.value === n) return;
        s.value = n;
        page().pageRefresh();
        await settled(10000);
        trace.push(n + ' shown' + lap());
      }
      throw n + ' did not open';
    };
    const find = (t) => (t.match(/([0-9a-f]{2}[:-]){5}[0-9a-f]{2}/gi) || []).map((m) => m.toUpperCase().replace(/-/g, ':'));
    const owner = (e) => find(e.value + ' ' + (e.closest('tr') || e).textContent);
    const read = () => {
      const w = page(), d = w.document;
      const modes = [...String(w.modeClick).matchAll(/wlFltMacMode=(\\w+)/g)].map((m) => m[1].toLowerCase()).map((m) => m.startsWith('deny') ? 'deny' : m);
      const names = modes.length === 3 ? modes : ['disabled', 'allow', 'deny'];
      const radios = [...d.querySelectorAll('input[name=wlFltMacMode]')];
      const ticks = [...d.querySelectorAll('input[name=rml]')];
      const table = d.getElementById('macfilter');
      const macs = [...new Set([...ticks.flatMap(owner), ...find(table ? table.textContent : '')])];
      const mode = names[radios.findIndex((r) => r.checked)] || 'unknown';
      return { mode, deny: radios[names.indexOf('deny')], ticks, macs, others: macs.filter((m) => m !== mac) };
    };
    const press = async (n, step, act) => {
      said = '';
      act(page());
      const came = said ? true : await settled(25000, 12000);
      if (!said && !pick()) {
        let d = null;
        try { d = f.contentWindow.document; } catch (e) {}
        trace.push(n + ' ' + step + ' left a page of ' + (d ? d.documentElement.outerHTML.length : 0) + lap());
      }
      if (!said) { if (!came) await open(); await go(n); }
      const now = read();
      trace.push(n + ' ' + step + (came ? '' : ' (no answer)') + ': ' + (said || now.mode + '/' + now.macs.length) + lap());
      return now;
    };
    // Adds to the page's own command the "save for good" its add button sends.
    const saving = (w, name) => {
      const code = String(w[name]), key = /(\\w+)(\\s*\\+=\\s*['"]&sessionKey)/;
      if (code.includes('wlSyncNvram')) return;
      if (key.test(code)) w.eval(name + ' = ' + code.replace(key, "\$1 += '&wlSyncNvram=1'; \$1\$2"));
      else trace.push(name + ' has no place to ask for saving');
    };
    const remove = (n, gone, plain) => press(n, plain ? 'remove again' : 'remove', (w) => {
      if (!plain) saving(w, 'removeClick');
      for (const e of read().ticks) e.checked = owner(e).some((m) => gone.includes(m));
      w.removeClick(w.document.forms[0].rml);
    });
    const add = (n) => press(n, 'add', (w) => {
      w.document.querySelector('input[name=wlFltMacAddr]').value = mac;
      w.addClick();
    });
    const right = (now) => (now.mode === 'deny' && now.macs.includes(mac)) === block;
    try {
      await open();
      const names = [...pick().options].map((o) => o.value).filter((n) => !skip.includes(n));
      const order = [...names.filter((n) => n.startsWith(first)), ...names.filter((n) => !n.startsWith(first))];
      const refused = {}, check = [], old = new Set();
      // Look before touching anything.
      if (block && !dropOld && !ready) {
        // Ends on the network to change first.
        for (const n of [...order].reverse()) {
          await go(n);
          const now = read();
          if (now.mode === 'allow') throw n + ' is set to let in only the devices on its list';
          if (now.mode !== 'deny') now.others.forEach((m) => old.add(m));
        }
        if (old.size) return { done: [], refused, old: [...old], trace: 'a switched-off list has other devices' };
      }
      for (const n of order) {
        await go(n);
        let now = read();
        if (now.mode === 'allow') throw n + ' is set to let in only the devices on its list';
        const had = now.macs.includes(mac);
        said = '';
        if (block && now.mode !== 'deny') {
          if (now.others.length) {
            if (!dropOld) return { done: [], refused, old: now.others, trace: 'a switched-off list has other devices' };
            now = await remove(n, now.others);
          }
          if (!said) { now = await press(n, 'on', () => read().deny.click()); check.push([n, had]); }
        }
        if (!said && now.macs.includes(mac) !== block) {
          now = block ? await add(n) : await remove(n, [mac]);
          // Each network has its own list, and what the page shows right after
          // a change is not always what the router keeps.
          if (!check.some((c) => c[0] === n)) check.push([n, had]);
        }
        if (said) refused[n] = said;
        else if (n === order[0] && order.length > 1 && right(now)) tell(n);
      }
      const held = {};
      if (check.length) {
        await open();
        for (const [n] of check) {
          if (refused[n]) continue;
          await go(n);
          let now = read();
          trace.push(n + ' kept: ' + now.mode + '/' + now.macs.length);
          if (block && now.mode !== 'deny' && !now.others.length) {
            // Same press, saved for good the way the page saves a new MAC.
            now = await press(n, 'on+save', (w) => {
              saving(w, 'modeClick');
              read().deny.click();
            });
            await open();
            await go(n);
            now = read();
          }
          if (now.macs.includes(mac) !== block) {
            await (block ? add(n) : remove(n, [mac], true));
            await open();
            await go(n);
            now = read();
          }
          held[n] = right(now);
          trace.push(n + ' end: ' + now.mode + '/' + now.macs.length);
        }
      }
      const done = [], names2 = names.filter((n) => !refused[n]);
      let failed = false;
      for (const n of names2) {
        if (check.some((c) => c[0] === n) && !held[n]) { failed = true; continue; }
        done.push(n);
      }
      // Leave no name behind on a list that did not switch on.
      if (failed && block) {
        for (const [n, had] of check) {
          await go(n);
          const now = read();
          if (now.mode !== 'deny' && now.macs.includes(mac)) await remove(n, [mac]);
        }
      }
      return { done: failed ? [] : done, refused, old: [], trace: trace.join('\\n') };
    } catch (e) {
      throw [...trace, e].join('\\n');
    } finally {
      setTimeout(() => f.remove(), 0);
    }''';

  @override
  Future<FilterResult> filter(String mac, bool block,
      {Iterable<String> skip = const [], bool dropOld = false, bool ready = false, String first = 'wl0', void Function()? onStep}) async {
    final Map v;
    _onStep = onStep;
    try {
      v = await _ask(useFilter(mac, block, skip: skip, dropOld: dropOld, ready: ready, first: first), const Duration(seconds: 75)) as Map;
    } on TimeoutException {
      Object? reached;
      try {
        reached = await _ask("return (window.nbTrace || []).join('\\n');", const Duration(seconds: 3));
      } catch (_) {}
      throw StateError('stopped after 75s\n${reached ?? 'the page does not answer'}');
    } finally {
      _onStep = null;
    }
    return (
      done: [for (final n in v['done'] as List) '$n'],
      refused: {for (final e in (v['refused'] as Map).entries) '${e.key}': '${e.value}'},
      old: {for (final m in v['old'] as List) '$m'},
      trace: '${v['trace']}',
    );
  }

  /// Runs [body] in the page and posts what it returns.
  static String wrap(int id, String body) => '''
(async () => {
  let out;
  // Nobody sees this page, and hidden pages get their timers slowed down to
  // one a second or even one a minute. A worker's timers are left alone.
  const run = window.nbRun = $id;
  if (!window.nbTick) {
    const waiting = new Map();
    let next = 0, worker = null;
    try {
      worker = new Worker(URL.createObjectURL(new Blob(['onmessage = (e) => setTimeout(() => postMessage(e.data[0]), e.data[1])'])));
      worker.onmessage = (e) => { const r = waiting.get(e.data); waiting.delete(e.data); if (r) r(); };
    } catch (e) {}
    window.nbTick = (ms) => new Promise((r) => {
      setTimeout(r, ms);
      if (worker) { waiting.set(++next, r); worker.postMessage([next, ms]); }
    });
  }
  // News before the answer.
  const tell = (step) => $_channel.postMessage(JSON.stringify({ id: $id, step }));
  const sleep = async (ms) => {
    await window.nbTick(ms);
    // A newer request means nobody waits for this one any more.
    if (window.nbRun !== run) throw 'stopped';
  };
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
        if (data['step'] != null) {
          if (_waiting.containsKey(data['id'])) _onStep?.call();
          return;
        }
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
    final fresh = _web == null;
    final web = await _open();
    if (fresh) await _takeUpSession();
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
      await _loaded!.future.timeout(const Duration(seconds: 2), onTimeout: () {});

      var sent = false;
      var end = DateTime.now().add(const Duration(seconds: 8));
      while (DateTime.now().isBefore(end)) {
        try {
          switch (await _ask(loginStep(user, password, press: !sent), const Duration(seconds: 5))) {
            case 'in':
              await _keepSession();
              return (ok: true, tried: pressed, says: '');
            case 'sent':
              sent = pressed = true;
              _alert = '';
              end = DateTime.now().add(const Duration(seconds: 9));
            case 'wait' when sent:
              final shown = '${await _ask(shownText, const Duration(seconds: 3))}';
              // Someone holds the only session; pressing again changes nothing.
              if (isRouterBusy('$_alert $shown')) return (ok: false, tried: true, says: '$_alert $shown'.trim());
          }
        } catch (_) {
          // The page was changing at that moment.
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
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

  static const _store = FlutterSecureStorage();
  static const _kSession = 'router_session';

  /// Android can end the app before it signs out. The router would then keep
  /// us out as "another user", so the session is kept to be taken up again.
  Future<void> _keepSession() async {
    try {
      final cookie = await _ask('return document.cookie;', const Duration(seconds: 3));
      await _store.write(key: _kSession, value: jsonEncode({'base': _base, 'cookie': '$cookie'}));
    } catch (_) {}
  }

  Future<void> _takeUpSession() async {
    try {
      final kept = jsonDecode(await _store.read(key: _kSession) ?? '{}') as Map;
      if (kept['base'] != _base) return;
      for (final part in '${kept['cookie']}'.split(';')) {
        final at = part.indexOf('=');
        if (at < 1) continue;
        await WebViewCookieManager().setCookie(WebViewCookie(
            name: part.substring(0, at).trim(), value: part.substring(at + 1).trim(), domain: _base));
      }
    } catch (_) {}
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
