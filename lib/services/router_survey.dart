import 'dart:convert';

import 'router_http.dart';

/// Script run inside the router's own page, after the owner has logged in
/// there, so the app can learn a firmware it does not know yet. It returns
/// the names of all pages, and the code of the pages about devices, Wi-Fi and
/// filters with every value masked.
///
/// It only opens what the router's own menu opens: pages and "view" screens.
/// Anything that saves, removes, logs out or restarts is never requested.
class RouterSurvey {
  static const channel = 'NetBigSurvey';

  /// How the router answers this app with and without the saved login.
  static Future<String> loginFacts(String base, String user, String password) async {
    final basic = 'Basic ${base64Encode(utf8.encode('$user:$password'))}';
    final out = <String>[];
    for (final path in ['/', '/dhcpinfo.html', '/stcLoggedOffScreen.html']) {
      for (final login in [false, true]) {
        final http = RouterHttpClient(timeout: const Duration(seconds: 4));
        try {
          final r = await http.get(Uri.parse('$base$path'),
              headers: login ? {'Authorization': basic} : null, timeout: const Duration(seconds: 4));
          final cookies = http.cookieHeader.split(';').map((c) => c.split('=').first.trim()).where((c) => c.isNotEmpty);
          final macs = RegExp(r'([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}').allMatches(r.body).length;
          out.add('$path ${login ? 'basic' : 'plain'}: ${r.statusCode} ${r.body.length}'
              ' auth=${(r.headers['www-authenticate'] ?? '-').split(' ').first} cookies=${cookies.join(',')}'
              ' macs=$macs off=${r.body.contains(RegExp('LoggedOff|activatesession'))}');
        } catch (e) {
          out.add('$path ${login ? 'basic' : 'plain'}: ${e.runtimeType}');
        } finally {
          http.close();
        }
      }
    }
    return out.join('\n');
  }

  static const script = r'''
(async () => {
  const say = (o) => window.NetBigSurvey.postMessage(JSON.stringify(o));
  // Pages whose code is needed, most needed first.
  const want = [/zhnwlcfg|zhnwladv|zhnwlsecurity|fwaccessrules|urlfilter|dnsclient|fiberstatus|ratelimit|util\.js/i,
    /logged_?off|login|logon|index/i, /station|zhnwlcfg|wlcfg|wlsec|macflt|macfilter|dhcp|arpview|macview/i,
    /wireless|wlan|wifi|wl|security|parent|access|tod|sched|guest|rate|limit|qos|filter|firewall/i, /status|system|button|fiber|gpon|lan/i];
  const rank = (k) => { const i = want.findIndex((re) => re.test(k)); return i < 0 ? want.length : i; };
  const never = /log_?out|reboot|restart|reset|restore|default|upgrade|update|upload|delete|remove|factory|backup|\.min\.js/i;
  const skip = /\/help\/|\/wlvis\/|jquery|voice|voip|sip|mgcp|omci|t1e1|pwe|poe|power|charts/i;
  const shape = (s) => s.replace(/[A-Za-z\u0080-\uffff]/g, 'a').replace(/[0-9]/g, '9').replace(/a{4,}/g, 'aaa').replace(/9{4,}/g, '999').slice(0, 160);
  const all = (t, re) => [...t.matchAll(re)].map((m) => m[1]);
  // Query values are dropped, except the plain word after "action=".
  const clean = (u) => u.split('?')[0] + (u.includes('?')
    ? '?' + u.split('?').slice(1).join('?').split('&').filter(Boolean).map((p) => {
        const [k, v] = p.split('=');
        return /^action$/i.test(k) && /^[a-z_]{1,20}$/i.test(v || '') ? k + '=' + v : k.replace(/\W/g, '') + '=';
      }).join('&') : '');
  const viewable = (u) => {
    if (!/(list|view|cfg|security|flt|filter|adv|brg|tod|qos)\.(cmd|tod)$/i.test(u.pathname) || !u.search) return /arpview\.cmd$/i.test(u.pathname);
    return [...u.searchParams].every(([k, v]) => /^(action|view|curRadio|ampcurRadio|sort|type)$/i.test(k) &&
      (!/^action$/i.test(k) || /^view\w*$/i.test(v)));
  };
  const queue = [], seen = new Set(), names = new Set(), code = [], other = [];
  const add = (raw, base) => {
    let u;
    try { u = new URL(raw, base); } catch (e) { return; }
    if (u.origin !== location.origin) return;
    names.add(clean(u.pathname + u.search));
    const file = /\.(html?|asp|js)$/i.test(u.pathname) || u.pathname === '/';
    const key = file ? u.pathname : u.pathname + u.search;
    if (never.test(key) || skip.test(key) || seen.has(key) || !(file || viewable(u))) return;
    seen.add(key);
    queue.push({ key, url: u.href });
  };
  const links = (text, base) => {
    for (const u of all(text, /["'(=\s]((?:https?:\/\/[^\/"'\s]+)?[\w\/.\-]+\.(?:html?|asp|js|cmd|cgi|wl|tod|json)(?:\?[^"'\s<>)]*)?)/gi)) {
      add(u, base);
      // The page adds the radio number itself.
      if (/curRadio=$/i.test(u)) { add(u + '0', base); add(u + '1', base); }
    }
  };
  const mask = (text) => {
    const literal = (m, q, s, at, whole) => {
      if (/^[\w&?.\/=\-:]*\.(cmd|cgi|html?|asp|js|wl|tod)\b/i.test(s)) return q + clean(s) + q;
      // Field names are what the app has to learn; only values are secret.
      if (/^[&?]?\w{1,40}=[^&]+(&|$)/.test(s)) return q + s.replace(/=([^&]*)/g, (_, v) => '=' + shape(v)) + q;
      if (/^[&?]?\w{1,40}=$/.test(s) || s.length < 2) return m.length > 3 ? m : q + shape(s) + q;
      const before = whole.slice(Math.max(0, at - 60), at);
      const test = /([\w.\[\]]+)\s*[!=]==?\s*$/.exec(before);
      if (test && s.length < 11 && !/pass|pwd|psk|key|ssid|user|admin|name/i.test(test[1])) return m;
      if (/(getElementById|getElementsByName|getElement)\s*\(\s*$/.test(before) && /^\w+$/.test(s)) return m;
      return q + shape(s) + q;
    };
    const js = (s) => s.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[\s;{}])\/\/[^\n]*/g, '$1')
      .replace(/(["'])((?:\\.|(?!\1)[^\\\n])*)\1/g, literal).replace(/\b\d{4,}\b/g, '999');
    const parts = [];
    for (const m of text.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)) if (m[1].trim()) parts.push(js(m[1]));
    let html = text.replace(/<script\b[\s\S]*?<\/script>|<style\b[\s\S]*?<\/style>|<!--[\s\S]*?-->/gi, '');
    html = (/<body\b[\s\S]*/i.exec(html) || [html])[0];
    html = html.replace(/<(\w+)([^>]*)>/g, (m, tag, attrs) => {
      const keep = [...attrs.matchAll(/\b(name|id|type|action|method|onclick|onchange)\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)/gi)]
        .map((a) => a[1] + '=' + (/^on|action/i.test(a[1]) ? js(a[2].replace(/^["']|["']$/g, '')) : a[2].replace(/["']/g, '')));
      const v = /\bvalue\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)/i.exec(attrs);
      if (v) keep.push('value=' + shape(v[1].replace(/["']/g, '')));
      return '<' + [tag, ...keep].join(' ') + '>';
    }).replace(/>([^<]+)</g, (m, s) => '>' + (s.trim() ? shape(s.trim()) : '') + '<')
      .replace(/<\/?(font|b|br|center|p|div|span|img|tbody|thead)\b[^>]*>/gi, (m) => (/ (id|on\w+)=/.test(m) ? m : ''));
    return (parts.join('\n') + '\n' + html).replace(/[ \t]+/g, ' ').replace(/\s*\n\s*/g, '\n').trim();
  };
  const walk = (w) => {
    try {
      add(w.location.href, w.location.href);
      links(w.document.documentElement.outerHTML, w.location.href);
      for (let i = 0; i < w.frames.length; i++) walk(w.frames[i]);
    } catch (e) {}
  };
  walk(window);
  ['/stcLoggedOffScreen.html', '/dhcpinfo.html', '/stcStatusMenu.js', '/stcWirelessMenu.js', '/stcSecurityMenu.js',
    '/stcSystemMenu.js', '/stcAdvanceMenu.js', '/menuTree.js'].forEach((p) => add(p, location.href));
  const end = Date.now() + 50000;
  let done = 0;
  const one = async (p) => {
    const stop = new AbortController();
    const timer = setTimeout(() => stop.abort(), 5000);
    try {
      const r = await fetch(p.url, { credentials: 'include', signal: stop.signal });
      const t = await r.text();
      if (r.ok) links(t, p.url);
      const head = clean(p.key) + ' ' + r.status + ' ' + t.length;
      if (r.ok && t.trim() && rank(p.key) < want.length) {
        const body = /\.js$/i.test(p.key) ? mask('<script>' + t + '</script>') : mask(t);
        const page = p.key.split('?')[0];
        // The same page for another radio adds nothing new.
        if (code.some((c) => c.page === page)) other.push(head + ' same');
        else {
          // Long pages end with what matters: the code that saves, and the form.
          const save = body.search(/function (btnApply|encode_64)/);
          code.push({ rank: rank(p.key), page, text: '=== ' + head + '\n' +
            (body.length > 9000 && save > 0 ? body.slice(0, 1500) + '\n...\n' + body.slice(save, save + 9000) : body.slice(0, 9000)) });
        }
      } else other.push(head);
    } catch (e) {
      other.push(clean(p.key) + ' failed');
    }
    clearTimeout(timer);
    say({ progress: ++done });
  };
  while (queue.length && done < 100 && Date.now() < end) {
    queue.sort((a, b) => rank(a.key) - rank(b.key));
    await Promise.all(queue.splice(0, 2).map(one));
  }
  code.sort((a, b) => a.rank - b.rank);
  let report = 'Pages: ' + done + ', left: ' + queue.map((p) => clean(p.key)).join(' ') + '\nAll: ' + [...names].join(' ') +
    '\nOther: ' + other.join(', ') + '\n';
  for (const c of code) if (report.length + c.text.length < 90000) report += '\n' + c.text;
  say({ pages: done, report });
})();
''';
}
