/// Script run inside the router's own page, after the owner has logged in
/// there. It lists which pages, forms and commands this firmware has, so the
/// app can learn a router it does not know yet.
///
/// It only reads: just page files are requested, never commands, and nothing
/// named like a restart or a reset. Only names are collected. Values such as
/// passwords, network names, addresses and session keys are left out.
class RouterSurvey {
  static const channel = 'NetBigSurvey';

  static const script = r'''
(async () => {
  const say = (o) => window.NetBigSurvey.postMessage(JSON.stringify(o));
  const good = /wl|wifi|wire|mac|filter|dhcp|lan|client|host|qos|rate|limit|guest|parent|fire|sched|menu/i;
  const never = /log_?(out|off)|reboot|restart|reset|restore|default|upgrade|update|upload|delete|remove|factory|\.min\.js|jquery/i;
  const uniq = (a, n) => [...new Set(a)].slice(0, n);
  const all = (t, re) => [...t.matchAll(re)].map((m) => m[1]);
  // Query values are dropped, except the plain word after "action=".
  const clean = (u) => u.split('?')[0] + (u.includes('?')
    ? '?' + u.split('?').slice(1).join('?').split('&').filter(Boolean).map((p) => {
        const [k, v] = p.split('=');
        return /^action$/i.test(k) && /^[a-z_]{1,20}$/i.test(v || '') ? k + '=' + v : k.replace(/\W/g, '') + '=';
      }).join('&') : '');
  const queue = [], seen = new Set(), out = [], commands = new Set();
  const add = (raw, base) => {
    let u;
    try { u = new URL(raw, base); } catch (e) { return; }
    if (u.origin !== location.origin) return;
    const page = /\.(html?|asp|js)$/i.test(u.pathname) || u.pathname === '/' ||
      (/\.cmd$/i.test(u.pathname) && /^\?action=view$/i.test(u.search));
    if (!page) { commands.add(clean(u.pathname + u.search)); return; }
    const key = /\.cmd$/i.test(u.pathname) ? u.pathname + u.search : u.pathname;
    if (never.test(key) || seen.has(key)) return;
    seen.add(key);
    queue.push({ key, url: u.href });
  };
  const links = (text, base) => {
    for (const u of all(text, /["'(=\s]((?:https?:\/\/[^\/"'\s]+)?[\w\/.\-]+\.(?:html?|asp|js|cmd|cgi|wl|json|php|lua)(?:\?[^"'\s<>)]*)?)/gi)) add(u, base);
  };
  const walk = (w) => {
    try {
      add(w.location.href, w.location.href);
      links(w.document.documentElement.outerHTML, w.location.href);
      for (let i = 0; i < w.frames.length; i++) walk(w.frames[i]);
    } catch (e) {}
  };
  walk(window);
  const end = Date.now() + 45000;
  let done = 0;
  const one = async (p) => {
    const stop = new AbortController();
    const timer = setTimeout(() => stop.abort(), 5000);
    try {
      const r = await fetch(p.url, { credentials: 'include', signal: stop.signal });
      const t = await r.text();
      if (r.ok) links(t, p.url);
      const js = /\.js$/i.test(p.key);
      const inputs = [...t.matchAll(/<(input|select|textarea)\b[^>]*>/gi)].map((m) => {
        const n = /\bname\s*=\s*["']?([\w.\-\[\]]+)/i.exec(m[0]) || /\bid\s*=\s*["']?([\w.\-]+)/i.exec(m[0]);
        const k = /\btype\s*=\s*["']?(\w+)/i.exec(m[0]);
        return n ? n[1] + ':' + (k ? k[1] : m[1]).toLowerCase() : null;
      }).filter(Boolean);
      const part = (name, list) => (list.length ? '\n  ' + name + ': ' + list.join(' ') : '');
      out.push({ good: good.test(p.key), text: p.key + ' ' + r.status + ' ' + t.length +
        part('forms', uniq(all(t, /<form\b[^>]*\baction\s*=\s*["']([^"']+)/gi).map(clean), 6)) +
        part('inputs', uniq(inputs, 40)) +
        part('keys', uniq(all(t, /[&?](\w{2,40})=/g), 40)) +
        part('vars', js ? [] : uniq(all(t, /\bvar\s+(\w{2,40})\s*=/g), 40)) +
        part('paths', uniq(all(t, /["'](\/[\w\-\/.]{3,60})["']/g), 25)) });
    } catch (e) {
      out.push({ good: false, text: p.key + ' failed' });
    }
    clearTimeout(timer);
    say({ progress: ++done });
  };
  while (queue.length && done < 90 && Date.now() < end) {
    queue.sort((a, b) => good.test(b.key) - good.test(a.key));
    await Promise.all(queue.splice(0, 2).map(one));
  }
  out.sort((a, b) => b.good - a.good);
  const report = 'Pages: ' + done + ', left: ' + queue.length + '\nCommands: ' + uniq([...commands], 150).join(' ') +
    '\n\n' + out.map((o) => o.text).join('\n');
  say({ pages: done, report: report.slice(0, 30000) });
})();
''';
}
