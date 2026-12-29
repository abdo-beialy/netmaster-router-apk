import 'dart:async';
import 'dart:convert';

import '../models/router_models.dart';
import 'device_naming.dart';
import 'house_dns.dart';
import 'oui_lookup.dart';
import 'router_driver.dart';
import 'usage.dart';
import 'router_http.dart';

/// Reads the address a router page would open from the page's own script, so
/// commands carry exactly the fields and the key this firmware expects.
class PageScript {
  /// The code between the braces of `function name(...) {...}`.
  static String? functionBody(String page, String name) {
    final start = RegExp('function\\s+$name\\s*\\([^)]*\\)\\s*\\{').firstMatch(page);
    if (start == null) return null;
    var depth = 1;
    String? quote;
    for (var i = start.end; i < page.length; i++) {
      final ch = page[i];
      if (quote != null) {
        if (ch == r'\') {
          i++;
        } else if (ch == quote) {
          quote = null;
        }
      } else if (ch == '"' || ch == "'") {
        quote = ch;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}' && --depth == 0) {
        return page.substring(start.end, i);
      }
    }
    return null;
  }

  /// Joins every `loc = ...` and `loc += ...` of [function]. [value] answers
  /// for the parts that are not plain text; when it does not know one, there
  /// is no command. Texts refused by [keep] are left out.
  static String? command(String page, String function,
      {String? Function(String expression)? value, bool Function(String text)? keep}) {
    final body = functionBody(page, function);
    if (body == null) return null;
    final term = RegExp(r'''\s*(?:'((?:\\.|[^'\\])*)'|"((?:\\.|[^"\\])*)"|([\w.\[\]()]+))''');
    final more = RegExp(r'\s*\+(?!=)');
    var loc = '';
    for (final m in RegExp(r'\bloc\s*(\+?)=(?!=)').allMatches(body)) {
      if (m.group(1)!.isEmpty) loc = '';
      var at = m.end;
      while (true) {
        final t = term.matchAsPrefix(body, at);
        if (t == null) return null;
        final text = t.group(1) ?? t.group(2);
        if (text != null) {
          if (keep == null || keep(text)) loc += text;
        } else {
          final v = value?.call(t.group(3)!);
          if (v == null) return null;
          loc += v;
        }
        final plus = more.matchAsPrefix(body, t.end);
        if (plus == null) break;
        at = plus.end;
      }
    }
    return loc.isEmpty ? null : loc.replaceAll(' ', '%20');
  }

  /// Pages print `if ('0' == '0') { alert(...); return; }` when the router
  /// will not take the command now, for example because the radio is off.
  static bool refuses(String page, String function) =>
      RegExp(r'''if\s*\(\s*'([^']*)'\s*==\s*'([^']*)'\s*\)\s*\{\s*alert''')
          .allMatches(functionBody(page, function) ?? '')
          .any((m) => m.group(1) == m.group(2));

  static String? variable(String page, String name) {
    final m = RegExp('\\bvar\\s+$name\\s*=\\s*(?:\'((?:\\\\.|[^\'\\\\])*)\'|"((?:\\\\.|[^"\\\\])*)")').firstMatch(page);
    return m == null ? null : _text(m);
  }

  static String _text(RegExpMatch m) =>
      unescapeJs(m.group(1) ?? m.group(2)!).replaceAllMapped(RegExp(r'\\(.)'), (e) => e.group(1)!);
}

/// The Wi-Fi block list of one network (`wl0`, `wl1`, `wl0_1`...).
class MacFilterPage {
  final String page;
  final String? network;
  final List<String> networks;

  /// `disabled`, `allow` or `deny`.
  final String? mode;
  final Set<String> macs;

  const MacFilterPage._(this.page, this.network, this.networks, this.mode, this.macs);

  static MacFilterPage? parse(String page) {
    if (!page.contains('wlFltMacMode')) return null;
    final mode = RegExp(r'''if\s*\(\s*'(\w*)'\s*==\s*'\w+'\s*\)\s*\{?\s*wlFltMacMode''').firstMatch(page)?.group(1);
    return MacFilterPage._(
      page,
      RegExp(r'''setSelect\(\s*wlSsidIdx\s*,\s*['"](\w+)['"]''').firstMatch(page)?.group(1),
      RegExp(r'''<option[^>]*value\s*=\s*['"]?(wl\d(?:_\d)?)\b''', caseSensitive: false)
          .allMatches(page)
          .map((m) => m.group(1)!)
          .toSet()
          .toList(),
      mode == null ? null : (mode.toLowerCase().startsWith('deny') ? 'deny' : mode.toLowerCase()),
      // Only rows that can be ticked: the page also shows a sample MAC.
      {
        for (final row in page.split(RegExp('<tr', caseSensitive: false)))
          if (RegExp(r'''<input[^>]*\bname\s*=\s*['"]?rml\b''', caseSensitive: false).hasMatch(row)) ...extractMacs(row),
      },
    );
  }

  String? _key(String expression) =>
      expression == 'sessionKey' ? DzsZnidFtthDriver.sessionKeyOf(page) : null;

  String? open(String network) {
    final loc = PageScript.command(page, 'pageRefresh', value: _key);
    return loc == null ? null : '$loc&wlSsidIdx=$network';
  }

  String? add(String mac) => PageScript.command(page, 'addClick',
      value: (e) => e.startsWith('wlFltMacAddr') ? normalizeMac(mac) : _key(e));

  String? remove(String mac) {
    final row = page
        .split(RegExp('<tr', caseSensitive: false))
        .where((r) => extractMacs(r).contains(normalizeMac(mac)))
        .firstOrNull;
    final tick = RegExp(r'<input[^>]*\brml\b[^>]*>', caseSensitive: false).firstMatch(row ?? '')?.group(0) ?? '';
    final v = RegExp(r'''value\s*=\s*(?:'([^']*)'|"([^"]*)"|([^\s>]+))''').firstMatch(tick);
    final id = v?.group(1) ?? v?.group(2) ?? v?.group(3) ?? mac;
    // The page itself writes a list with commas once there is more than one.
    return PageScript.command(page, 'removeClick',
        value: (e) => e == 'lst' ? (macs.length > 1 ? '$id, ' : id) : _key(e));
  }

  /// Turns the list into "everyone except these".
  String? denyListed() {
    final loc = PageScript.command(page, 'modeClick',
        value: _key, keep: (text) => !RegExp(r'=(disabled?|allow)$', caseSensitive: false).hasMatch(text));
    return loc != null && RegExp(r'=deny\b', caseSensitive: false).hasMatch(loc) ? loc : null;
  }
}

/// Words routers use when the user name or password is wrong. Repeating such a
/// login can lock the router, so it is never sent again by itself.
bool isWrongPassword(String says) => RegExp(
        r'invalid|incorrect|wrong|not match|denied|locked|fail(ed|ure)|غير صحيح|خاط|خطأ',
        caseSensitive: false)
    .hasMatch(says);

/// The router lets one user in at a time, and someone is in.
bool isRouterBusy(String says) =>
    RegExp(r'another user|already logged|مستخدم آخر|مستخدم اخر', caseSensitive: false).hasMatch(says);

/// `tried` tells whether the login was really sent to the router.
typedef BrowserLogin = ({bool ok, bool tried, String says});

/// A field on a router page: [name] is a pattern for its name.
typedef PageField = ({String name, String value, bool secret});
typedef PageControl = ({String name, String type, String value, bool on});
typedef RouterPage = ({Map<String, String> vars, String text, List<PageControl> controls});

/// What pressing the block page's buttons led to: the networks where it holds,
/// those that refused and why, and devices found on a list that is off.
typedef FilterResult = ({List<String> done, Map<String, String> refused, Set<String> old, String trace});

/// A router whose block list can be off and still hold devices from before.
abstract interface class OldBlockList {
  /// Found at the last refused block. Switching the list on would cut them off.
  Set<String> get oldBlocks;

  /// Takes them off the list at the next block.
  set dropOldBlocks(bool drop);
}

/// The router's own web page, used as the way in.
abstract class RouterBrowser {
  Future<BrowserLogin> signIn(String base, String user, String password);
  Future<RouterHttpResponse> get(String path);

  /// What a page shows after its own script has run.
  Future<RouterPage> read(String path, {String? network});

  /// Fills the page's form and saves it. Throws the router's own words when
  /// it refuses.
  Future<void> fill(String path, List<PageField> fields, {String? network});

  /// Puts [mac] on the block list of every network but [skip], or takes it off.
  Future<FilterResult> filter(String mac, bool block, {Iterable<String> skip, bool dropOld, bool ready, String first});
  void close();
}

/// DZS ZNID fiber routers, written from the real pages of the
/// ZNID-GPON-2428B1 that STC installs. It allows one session at a time, so
/// requests run one by one and the session is given back when idle.
class DzsZnidFtthDriver extends RouterDriver implements HouseDnsControl, OldBlockList, TrafficCounter {
  final RouterHttpClient _http = RouterHttpClient();
  String _scheme = 'https';
  String? _digest;
  bool _basic = false, _signedIn = false, _closed = false;
  String _loginResult = '';

  /// Set by the app; without it the driver logs in by itself.
  static RouterBrowser Function()? openBrowser;

  /// Called when the router's page was closed and the app may go on.
  static void Function()? onSessionBack;
  RouterBrowser? _browser;
  bool _viaBrowser = false;
  Timer? _idle;

  DzsZnidFtthDriver(super.profile);

  // ---- one request at a time, for every driver object of the app ----

  static DzsZnidFtthDriver? _live;
  static Completer<void>? _lent;

  /// Jobs waiting for their turn. What the user asked for goes [first], ahead
  /// of pages that are only being refreshed.
  static final List<Future<void> Function()> _jobs = [];
  static bool _working = false;

  /// Counts sign-outs; reads asked for before the last one are dropped.
  int _leaving = 0;

  Future<T> _alone<T>(Future<T> Function() job, {bool first = false}) {
    final done = Completer<T>();
    final born = _leaving;
    Future<void> run() async {
      try {
        // Reading for a screen nobody looks at would only open a new session.
        if (!first && born != _leaving) throw StateError('left the router');
        await _lent?.future;
        _idle?.cancel();
        done.complete(await job());
      } catch (e, st) {
        done.completeError(e, st);
      } finally {
        if (_signedIn && !_closed) _idle = Timer(const Duration(minutes: 2), signOut);
      }
    }

    first ? _jobs.insert(0, run) : _jobs.add(run);
    if (!_working) _work();
    return done.future;
  }

  static Future<void> _work() async {
    _working = true;
    while (_jobs.isNotEmpty) {
      await _jobs.removeAt(0)();
    }
    _working = false;
  }

  /// The slowest page so far, to see where the time goes.
  (String, Duration)? slowest;

  /// Leaves the router free while its own page is open inside the app.
  static Future<void> lendSession() async {
    if (_lent != null) return;
    await _live?.signOut();
    _lent ??= Completer<void>();
  }

  static void takeBackSession() {
    if (_lent == null) return;
    _lent?.complete();
    _lent = null;
    onSessionBack?.call();
  }

  @override
  Future<void> signOut() {
    _leaving++;
    return _alone(() async {
        if (!_signedIn) return;
        _signedIn = false;
        if (_live == this) _live = null;
        try {
          await _raw('/stclogout.cmd');
        } catch (_) {}
        _http.clearCookies();
      });
  }

  @override
  void dispose() {
    _closed = true;
    _idle?.cancel();
    signOut().whenComplete(() {
      _http.close();
      _browser?.close();
    });
  }

  // ---- pages ----

  Uri _uri(String path) => Uri.parse('$_scheme://${profile.gatewayIp}${path.startsWith('/') ? path : '/$path'}');

  Map<String, String> _headers(String method, String path) {
    final referer = {'Referer': '${_uri('/')}'};
    if (_digest != null) {
      final auth = RouterHttpClient.buildDigestAuthHeader(
          wwwAuthenticate: _digest!, username: profile.username, password: profile.password, method: method, uriPath: path);
      if (auth != null) return {...referer, 'Authorization': auth};
    }
    if (_basic) {
      return {
        ...referer,
        'Authorization': 'Basic ${base64Encode(utf8.encode('${profile.username}:${profile.password}'))}',
      };
    }
    return referer;
  }

  Future<RouterHttpResponse> _raw(String path) =>
      _viaBrowser ? _browser!.get(path) : _http.get(_uri(path), headers: _headers('GET', path));

  static bool isSignedOut(String body) =>
      RegExp('stcLoggedOff|stcButtonsOff|activatesession', caseSensitive: false).hasMatch(body);

  /// A page behind the login; signs in again once when the session has ended.
  Future<String> _page(String path, {Duration limit = const Duration(seconds: 12)}) async {
    for (var again = false;; again = true) {
      if (!_signedIn && !await _signIn()) throw StateError(_loginResult);
      final clock = Stopwatch()..start();
      final r = await _raw(path).timeout(limit);
      if (slowest == null || clock.elapsed > slowest!.$2) slowest = (path.split('?').first, clock.elapsed);
      if (r.isOk && !isSignedOut(r.body)) return r.body;
      if (r.statusCode != 401 && !isSignedOut(r.body)) throw StateError('$path HTTP ${r.statusCode}');
      _signedIn = false;
      if (again) throw StateError('session ended');
    }
  }

  /// The login page sends the password through `encode_64`. The alphabet is
  /// taken from the router's own script, in case it is not the usual one.
  static String encodePassword(String password, String script) {
    const usual = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    final plain = base64Encode(utf8.encode(password));
    final own = RegExp(r'''['"]([A-Za-z0-9+/\-_.*]{64})=?['"]''')
        .allMatches(script)
        .map((m) => m.group(1)!)
        .where((s) => s.split('').toSet().length == 64)
        .firstOrNull;
    if (own == null || own == usual) return plain;
    return plain.split('').map((ch) => ch == '=' ? ch : own[usual.indexOf(ch)]).join();
  }

  DateTime? _refusedAt;
  String _pageProblem = '';

  Future<bool> _signIn() async {
    // Wrong logins can lock the router, so they are not repeated in a row.
    final refused = _refusedAt;
    if (refused != null && DateTime.now().difference(refused) < const Duration(minutes: 1)) return false;

    if (_digest == null && !_basic && openBrowser != null) {
      var how = '';
      try {
        final login = await (_browser ??= openBrowser!())
            .signIn('$_scheme://${profile.gatewayIp}', profile.username, profile.password);
        _viaBrowser = _signedIn = login.ok;
        how = login.says;
        if (login.ok) {
          _live = this;
          _loginResult = 'Logged in through the router page ($_scheme)';
          return true;
        }
        if (login.tried) {
          _refusedAt = DateTime.now();
          _loginResult = 'The router page did not let the app in ($_scheme): $how';
          return false;
        }
      } catch (e) {
        how = '$e';
      }
      _viaBrowser = false;
      _pageProblem = 'page: $how; ';
    }

    var response = const RouterHttpResponse(statusCode: 0, body: '', headers: {});
    if (_digest == null && !_basic) {
      _http.clearCookies();
      var script = '';
      try {
        script = (await _raw('/util.js')).body;
      } catch (_) {}
      const path = '/activatesession.cmd?action=logon';
      response = await _http.post(
        _uri(path),
        headers: {..._headers('POST', path), 'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'userid=${Uri.encodeComponent(profile.username)}'
            '&password=${Uri.encodeComponent(encodePassword(profile.password, script))}',
      );
      // Some pages hand the session over in script instead of a header.
      for (final m in RegExp(r'''document\.cookie\s*=\s*['"]([\w-]+)=([^;'"]+)''').allMatches(response.body)) {
        _http.setCookie(m.group(1)!, m.group(2)!);
      }
    }
    bool open(RouterHttpResponse r) => r.isOk && r.body.trim().isNotEmpty && !isSignedOut(r.body);
    var check = await _raw('/dhcpinfo.html');
    if (!open(check)) {
      // The browser loads this page next; the session may start there.
      await _raw('/stcLogonMain.html');
      check = await _raw('/dhcpinfo.html');
    }
    _signedIn = open(check);
    _refusedAt = _signedIn ? null : DateTime.now();
    if (_signedIn) _live = this;
    final says = RegExp(r'''alert\(\s*['"]([^'"]{1,120})''').firstMatch(response.body)?.group(1);
    final cookies = _http.cookieHeader.split(';').map((c) => c.split('=').first.trim()).where((c) => c.isNotEmpty);
    _loginResult = _signedIn
        ? 'Logged in ($_scheme)'
        : 'Not logged in ($_scheme, ${_pageProblem}logon ${response.statusCode}/${response.body.length}, '
            'page ${check.statusCode}/${check.body.length}, cookies ${cookies.isEmpty ? '-' : cookies.join(',')}'
            '${says == null ? '' : ', "$says"'})';
    return _signedIn;
  }

  @override
  Future<DriverAuthResult> connect() => _alone(() async {
        try {
          _scheme = await _http.detectScheme(profile.gatewayIp);
          final home = await _http.get(_uri('/'));
          if (home.statusCode == 401) {
            final ask = home.headers['www-authenticate'] ?? '';
            ask.toLowerCase().startsWith('digest') ? _digest = ask : _basic = true;
          }
          final ok = await _signIn();
          return DriverAuthResult(
              success: true, limited: !ok, retry: !ok && !isWrongPassword(_loginResult), message: _loginResult);
        } catch (e) {
          return DriverAuthResult(success: false, message: 'Cannot reach ${profile.gatewayIp} ($e)');
        }
      });

  // ---- devices ----

  /// Name, MAC, address and time left of everyone the router gave an address.
  static List<({ConnectedDevice device, bool leased, bool wifi})> parseDhcp(String body) {
    final out = <({ConnectedDevice device, bool leased, bool wifi})>[];
    final seen = <String>{};
    String text(String s) => unescapeXml(s.replaceAll(RegExp('<[^>]*>'), ' '))
        .replaceAll(RegExp(r'&nbsp;?|\s+'), ' ')
        .trim();
    for (final row in body.split(RegExp('<tr', caseSensitive: false))) {
      final cells = row.split(RegExp(r'<td[^>]*>', caseSensitive: false)).skip(1).map(text).toList();
      final at = cells.indexWhere((c) => extractMacs(c).isNotEmpty);
      if (at < 0) continue;
      final mac = extractMacs(cells[at]).first;
      final ip = cells
          .map((c) => RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$').hasMatch(c) ? c : null)
          .nonNulls
          .firstOrNull;
      if (ip == null || !seen.add(mac)) continue;
      final host = at > 0 ? cells[at - 1] : '';
      final left = at + 2 < cells.length ? cells[at + 2] : '';
      final windows = cells.last.toUpperCase().startsWith('MSFT');
      final vendor = OuiLookup.lookupVendor(mac);
      final kind = OuiLookup.inferCategory(host, vendor);
      out.add((
        leased: RegExp('[1-9]').hasMatch(left),
        wifi: cells.skip(at).any((c) => RegExp(r'^wl\d', caseSensitive: false).hasMatch(c)),
        device: ConnectedDevice(
          mac: mac,
          ip: ip,
          hostname: DeviceNaming.isUsableName(host, ip) ? DeviceNaming.cleanName(host) : '',
          vendor: vendor,
          category: kind == DeviceCategory.unknown && windows ? DeviceCategory.laptop : kind,
        ),
      ));
    }
    return out;
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() async {
    try {
      return await _alone(() async {
        final leases = parseDhcp(await _page('/dhcpinfo.html'));
        var answered = 0;
        Future<Set<String>> macs(String path) async {
          try {
            final page = await _page(path, limit: const Duration(seconds: 4));
            answered++;
            return extractMacs(page);
          } catch (_) {
            return {};
          }
        }

        final on24 = await macs('/wlstationlist.cmd?view=0&curRadio=0');
        final on5 = await macs('/wlstationlist.cmd?view=1&curRadio=1');
        if (on5.isNotEmpty) _seenOn5 = on5;
        final stations = answered == 2;
        final seen = await macs('/arpview.cmd');
        // The address table remembers a phone for a while after it has left
        // or moved to the other network; the Wi-Fi lists do not.
        bool nearby(ConnectedDevice d, bool wifi) => seen.contains(d.mac) && !(stations && (wifi || d.hasPrivateMac));
        if (leases.isEmpty) throw StateError('no devices');
        return [
          for (final (:device, :leased, :wifi) in leases)
            device.copyWith(
              // An address stays reserved long after its device has left, so
              // that counts only when the router says nothing better.
              isOnline: (answered == 0 && leased) || on24.contains(device.mac) || on5.contains(device.mac) || nearby(device, wifi),
              connectionType: on5.contains(device.mac)
                  ? 'Wi-Fi 5 GHz'
                  : on24.contains(device.mac)
                      ? 'Wi-Fi 2.4 GHz'
                      : null,
            ),
        ];
      });
    } catch (_) {
      return LocalLanScanner.scanLocalSubnet(profile.gatewayIp);
    }
  }

  // ---- block ----

  static String? sessionKeyOf(String body) =>
      RegExp(r'sessionKey\s*=\s*["\x27]?(\w+)', caseSensitive: false).firstMatch(body)?.group(1);

  /// Guest networks that are switched on (`wl0_1`...); null until read.
  Set<String>? _guests;

  static Set<String> guestsOn(String page) => {
        for (final m in RegExp(r'<input[^>]*\bwlEnbl_wl(\d)v(\d)\b[^>]*>', caseSensitive: false).allMatches(page))
          if (RegExp(r'\bchecked\b', caseSensitive: false).hasMatch(m.group(0)!)) 'wl${m.group(1)}_${m.group(2)}',
      };

  static Set<String> _guestsIn(RouterPage page) => {
        for (final c in page.controls)
          if (c.on)
            if (RegExp(r'^wlEnbl_wl(\d)v(\d)$', caseSensitive: false).firstMatch(c.name) case final m?)
              'wl${m.group(1)}_${m.group(2)}',
      };

  Future<MacFilterPage> _filter(String network, [MacFilterPage? from]) async {
    from ??= MacFilterPage.parse(await _page('/wlmacflt.cmd?action=viewAll'));
    if (from?.network == network) return from!;
    final link = from?.open(network);
    final page = link == null ? null : MacFilterPage.parse(await _page(link));
    // Acting on the wrong network's list would be worse than doing nothing.
    if (page == null || page.network != network) throw StateError('filter of $network');
    return page;
  }

  Future<Set<String>> _guestsNow() async {
    if (_guests case final known?) return known;
    final on = <String>{};
    for (final radio in [0, 1]) {
      final path = '/zhnwlcfg.cmd?curRadio=$radio';
      final page = await _page(path);
      on.addAll(_viaBrowser ? _guestsIn(await _browser!.read(path)) : guestsOn(page));
    }
    return _guests = on;
  }

  /// The block list of every network a device could join.
  Future<List<MacFilterPage>> _filters() async {
    await _guestsNow();
    var last = MacFilterPage.parse(await _page('/wlmacflt.cmd?action=viewAll'));
    if (last == null) throw StateError('no filter');
    final out = <MacFilterPage>[];
    for (final n in last.networks.where((n) => !n.contains('_') || _guests!.contains(n))) {
      out.add(last = await _filter(n, last));
    }
    if (out.isEmpty) throw StateError('no networks');
    return out;
  }

  static Set<String> _denied(MacFilterPage f) => f.mode == 'deny' ? f.macs : const {};

  @override
  Future<Set<String>?> fetchBlockedMacs() async {
    try {
      return await _alone(() async {
        final all = await _filters();
        if (all.any((f) => f.mode == null || f.mode == 'allow')) return null;
        _listsOn = all.every((f) => f.mode == 'deny');
        partBlocks = {
          for (final f in all) ..._denied(f).where((m) => all.any((g) => !_denied(g).contains(m))),
        };
        return {for (final f in all) ..._denied(f)};
      });
    } catch (_) {
      return null;
    }
  }

  /// Runs a command taken from a page. Wi-Fi may drop for a moment while the
  /// router applies it, so a lost answer is asked for again.
  Future<void> _run(String command) async {
    for (var tries = 0;; tries++) {
      try {
        final body = await _page(command);
        if (PageScript.variable(body, 'wlRefresh') == '1') {
          final next = RegExp(r'''location\s*=\s*\\?"([^"\\]+)''').firstMatch(body)?.group(1);
          if (next != null && next.startsWith('wlmacflt')) {
            await Future<void>.delayed(const Duration(seconds: 1));
            await _page(next);
          }
        }
        return;
      } on StateError {
        rethrow;
      } catch (_) {
        if (tries == 2) rethrow;
        await Future<void>.delayed(const Duration(seconds: 3));
      }
    }
  }

  @override
  Set<String> oldBlocks = {};

  /// Blocked on one network but free on another.
  Set<String> partBlocks = {};
  @override
  bool dropOldBlocks = false;

  /// Who was last seen on 5 GHz; their list is changed first, so the block
  /// is felt before the rest is done.
  Set<String> _seenOn5 = {};

  /// Both lists were seen on, so there is nothing to look at first.
  bool _listsOn = false;

  /// Where the time of the last block went.
  String blockTimes = '';

  /// Presses the block page's own buttons on every network that is on.
  Future<CommandResult> _blockOnPage(String mac, bool block) async {
    final drop = dropOldBlocks;
    dropOldBlocks = false;
    oldBlocks = {};
    final clock = Stopwatch()..start();
    final guests = await _guestsNow();
    final skip = [for (final r in [0, 1]) for (final g in [1, 2, 3]) 'wl${r}_$g'].where((n) => !guests.contains(n));
    blockTimes += 'networks ${clock.elapsed.inSeconds}s';
    FilterResult r;
    try {
      r = await _browser!.filter(mac, block, skip: skip, dropOld: drop, ready: _listsOn, first: _seenOn5.contains(mac) ? 'wl1' : 'wl0');
    } on StateError catch (e) {
      if (!e.message.contains('signed out')) rethrow;
      _signedIn = false;
      await _page('/wlmacflt.cmd?action=viewAll');
      r = await _browser!.filter(mac, block, skip: skip, dropOld: drop, first: _seenOn5.contains(mac) ? 'wl1' : 'wl0');
    }
    oldBlocks = r.old;
    blockTimes += '\n${r.trace}';
    if (block) _listsOn = r.done.isNotEmpty && r.refused.isEmpty;
    for (final MapEntry(key: n, value: says) in r.refused.entries) {
      // Nobody can join a radio that is off, and its list cannot change.
      final radio = await _page(_wifiPage(n.startsWith('wl1') ? 1 : 0));
      if (PageScript.variable(radio, 'enbl_radio') != '0') throw StateError('$n: $says');
    }
    if (r.done.isEmpty) throw StateError(r.trace);
    partBlocks.remove(mac);
    return CommandResult.confirmed;
  }

  @override
  Future<CommandResult> setDeviceBlocked(String mac, bool block) async {
    mac = normalizeMac(mac);
    var sent = false;
    _problem = '';
    final asked = Stopwatch()..start();
    try {
      return await _alone(() async {
        blockTimes = 'waited ${asked.elapsed.inSeconds}s, ';
        final login = Stopwatch()..start();
        // The way in is known only after signing in.
        if (!_signedIn) await _page('/wlmacflt.cmd?action=viewAll');
        blockTimes += 'login ${login.elapsed.inSeconds}s, ';
        if (_viaBrowser) return await _blockOnPage(mac, block);
        final before = await _filters();
        // In "allow" mode the list is the only devices let in: adding or
        // removing there does the opposite. A switched-off list that already
        // has names would cut those off too.
        if (before.any((f) =>
            f.mode == null ||
            f.mode == 'allow' ||
            (block && f.mode == 'disabled' && f.macs.any((m) => m != mac)))) {
          return CommandResult.failed;
        }
        // Nobody can join a radio that is off, and its list cannot change.
        final targets = [
          for (final f in before)
            if (!PageScript.refuses(f.page, block ? 'addClick' : 'removeClick')) f.network!,
        ];
        if (targets.isEmpty) return CommandResult.failed;

        for (final n in targets) {
          final f = await _filter(n);
          if (f.macs.contains(mac) == block) continue;
          final command = block ? f.add(mac) : f.remove(mac);
          if (command == null) return CommandResult.unsupported;
          sent = true;
          await _run(command);
        }
        if (block) {
          for (final n in targets) {
            final f = await _filter(n);
            if (f.mode == 'deny') continue;
            final command = f.denyListed();
            if (command == null) return CommandResult.unsupported;
            sent = true;
            await _run(command);
          }
        }
        for (final n in targets) {
          if (_denied(await _filter(n)).contains(mac) != block) return CommandResult.failed;
        }
        return CommandResult.confirmed;
      }, first: true);
    } catch (e) {
      _problem = '$e'.replaceFirst('Bad state: ', '');
      return sent ? CommandResult.sent : CommandResult.failed;
    }
  }

  // ---- the rest ----

  /// Light levels out of a page, by variable or by what is written on it.
  static (double?, double?) fiberLevels(Map<String, String> vars, String text) {
    double? sane(String? s) {
      final v = double.tryParse(RegExp(r'-?\d+(?:\.\d+)?').firstMatch(s ?? '')?.group(0) ?? '');
      return v != null && v > -45 && v < 12 && v != 0 ? v : null;
    }

    double? pick(String side, String word) {
      for (final e in vars.entries) {
        if (RegExp('^$side\\w*dbm', caseSensitive: false).hasMatch(e.key)) {
          final v = sane(e.value);
          if (v != null) return v;
        }
      }
      final m = RegExp('\\b(?:$side|$word)\\w*\\b[^\\d-]{0,80}(-?\\d+(?:\\.\\d+)?)\\s*\\(?\\s*dbm', caseSensitive: false)
          .firstMatch(text);
      return sane(m?.group(1));
    }

    return (pick('rx', 'receive'), pick('tx', 'transmit'));
  }

  static Map<String, String> _plainVars(String page) => {
        for (final m in RegExp(r"""\bvar\s+(\w+)\s*=\s*['"]?([^'";\n]*)""").allMatches(page)) m.group(1)!: m.group(2)!,
      };

  @override
  Future<LineStats> fetchLineStats() => _alone(() async {
        double? rx, tx;
        for (final path in ['/stcFiberStatus.html', '/zhngponstatus.html', '/zhnsfpstatus.html']) {
          try {
            final page = await _page(path);
            final shown = _viaBrowser ? await _browser!.read(path) : null;
            final (r, t) = fiberLevels(
                {..._plainVars(page), ...?shown?.vars}, shown?.text ?? page.replaceAll(RegExp('<[^>]*>'), ' '));
            rx ??= r;
            tx ??= t;
            if (rx != null) break;
          } catch (_) {}
        }
        return LineStats(lineType: 'FTTH', opticalRxDbm: rx, opticalTxDbm: tx);
      });

  // ---- Wi-Fi ----

  static String _wifiPage(int radio) => '/zhnwlcfg.cmd?curRadio=$radio';
  static String _keyPage(int radio) => '/zhnwlsecurity.cmd?curRadio=$radio';
  static String _radioPage(int radio) => '/zhnwladv.cmd?curRadio=$radio';
  static const _guest = 'wl0_1';

  Future<String?> _wifiKey(int radio, String network) async {
    final page = await _page(_keyPage(radio));
    var key = PageScript.variable(page, 'wpaPskKey');
    final shown = PageScript.variable(page, 'ssidIdx');
    // The page remembers which name was opened last.
    if (_viaBrowser && shown != null && shown != network) {
      key = (await _browser!.read(_keyPage(radio), network: network)).vars['wpaPskKey'];
    }
    return key == null || key.isEmpty ? null : key;
  }

  @override
  Future<WifiConfig> fetchWifiConfig() => _alone(() async {
        final names = <String>[], keys = <String?>[], pages = <String>[];
        for (final radio in [0, 1]) {
          final page = await _page(_wifiPage(radio));
          final name = PageScript.variable(page, 'ssid');
          if (name == null || name.isEmpty) break;
          names.add(name);
          keys.add(await _wifiKey(radio, 'wl$radio'));
          pages.add(page);
        }
        if (names.isEmpty) return const WifiConfig(loadedFromRouter: false);
        bool on(int i) =>
            PageScript.variable(pages[i], 'enbl_radio') != '0' && PageScript.variable(pages[i], 'enbl') != '0';
        final has5 = names.length > 1;

        String? guestName, guestKey;
        var guestOn = false;
        if (_viaBrowser) {
          try {
            final form = await _browser!.read(_wifiPage(0));
            final name = form.controls
                .where((c) => RegExp(r'^wl\w*ssid\w*_wl0v1$', caseSensitive: false).hasMatch(c.name))
                .firstOrNull;
            if (name != null) {
              guestName = name.value;
              guestOn = _guestsIn(form).contains(_guest);
              if (guestOn) guestKey = await _wifiKey(0, _guest);
            }
          } catch (_) {}
        }
        return WifiConfig(
          loadedFromRouter: true,
          ssid24: names[0],
          password24: keys[0],
          enabled24: on(0),
          hidden24: PageScript.variable(pages[0], 'hide') == '1',
          ssid5: has5 ? names[1] : null,
          password5: has5 ? keys[1] : null,
          enabled5: has5 && on(1),
          guestSsid: guestName,
          guestPassword: guestKey,
          guestEnabled: guestOn,
        );
      });

  String _problem = '';
  @override
  String get problem => _problem;

  /// Waits for Wi-Fi to come back after the router restarted it.
  Future<String> _pageAgain(String path) async {
    final end = DateTime.now().add(const Duration(seconds: 40));
    while (true) {
      try {
        return await _page(path);
      } catch (_) {
        if (DateTime.now().isAfter(end)) rethrow;
        _refusedAt = null;
        await Future<void>.delayed(const Duration(seconds: 3));
      }
    }
  }

  Future<void> _fill(String path, List<PageField> fields, {String? network}) async {
    await _pageAgain(path);
    if (!_viaBrowser) throw StateError('router page not open');
    await _browser!.fill(path, fields, network: network);
  }

  static PageField _set(String name, String value) => (name: name, value: value, secret: false);
  static String _flag(bool on) => on ? '1' : '0';

  static List<PageField> _keyFields(String key) =>
      [(name: r'wpa_?psk|psk_?key|passphrase', value: key, secret: true)];

  Future<bool> _saving(Future<void> Function() job) async {
    _problem = '';
    try {
      await _alone(job, first: true);
      return true;
    } catch (e) {
      _problem = '$e'.replaceFirst('Bad state: ', '');
      return false;
    }
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig current, WifiConfig next) => _saving(() async {
        final guest = WifiBandChange.guest(current, next);
        if (!guest.isEmpty) {
          final names = [
            if (guest.enabled == true) _set(r'^wlEnbl_wl0v1$', '1'),
            if (guest.ssid != null) _set(r'^wl\w*ssid\w*_wl0v1$', guest.ssid!),
            if (guest.enabled == false) _set(r'^wlEnbl_wl0v1$', '0'),
          ];
          Future<void> key() async {
            final open = (await _browser!.read(_keyPage(0), network: _guest));
            final mode = open.vars['mode'] ?? '';
            await _fill(_keyPage(0), [
              // A guest network must never be left without a password.
              if (!mode.contains('psk')) _set(r'^wlAuthMode$', 'psk2'),
              ..._keyFields(guest.password!),
            ], network: _guest);
          }

          await _pageAgain(_wifiPage(0));
          if (!_viaBrowser) throw StateError('router page not open');
          var keyed = guest.password == null;
          if (!keyed) {
            try {
              await key();
              keyed = true;
            } catch (_) {
              // Some firmware only shows the network once it is on.
              if (guest.enabled != true) rethrow;
            }
          }
          if (names.isNotEmpty) await _fill(_wifiPage(0), names);
          if (!keyed) {
            try {
              await _pageAgain(_wifiPage(0));
              await key();
            } catch (_) {
              await _fill(_wifiPage(0), [_set(r'^wlEnbl_wl0v1$', '0')]);
              rethrow;
            }
          }
          _guests = null;
        }
        for (final (radio, c) in [
          (1, WifiBandChange.band5(current, next)),
          (0, WifiBandChange.band24(current, next)),
        ]) {
          final names = [
            if (c.enabled == true) ...[_set(r'^wlEnbl_radio$', '1'), _set(r'^wlEnbl_0$', '1')],
            if (c.ssid != null) _set(r'^wlSsid$', c.ssid!),
            if (c.hidden != null) _set(r'^wlHide$', _flag(c.hidden!)),
            if (c.enabled == false) _set(r'^wlEnbl_radio$', '0'),
          ];
          if (names.isNotEmpty) await _fill(_wifiPage(radio), names);
          if (c.password != null) await _fill(_keyPage(radio), _keyFields(c.password!), network: 'wl$radio');
        }
        // Everything is sent; give Wi-Fi time to return so it can be checked.
        try {
          await _pageAgain(_wifiPage(0));
        } catch (_) {}
      });

  // ---- firewall help ----

  /// The router's own words about its firewall lists, and how they are set
  /// now. Nothing is changed; the middle of every MAC is left out.
  Future<String> fetchFirewallHelp() => _alone(() async {
        final out = StringBuffer();
        for (final path in [
          '/help/zhnFwAccessList.html', '/help/zhnFwAccessRules.html', '/help/zhnFWGlobal.html', //
          '/zhnfwglobal.html', '/zhnfwaccesslist.html', '/zhnfwaccessrules.html',
        ]) {
          out.writeln('=== $path');
          try {
            out.writeln(readable(await _page(path)));
          } catch (e) {
            out.writeln('$e');
          }
        }
        return '$out';
      }, first: true);

  static String readable(String page) {
    final set = [
      for (final m in RegExp(r'''\bvar\s+(\w+)\s*=\s*'([^'\n]{1,1500})'\s*;''').allMatches(page))
        if (!RegExp('key|pass|psk|session', caseSensitive: false).hasMatch(m[1]!)) '${m[1]} = ${m[2]}',
    ];
    final checks = [
      for (final m in RegExp(r'''if\s*\(\s*'\w*'\s*[=!]=\s*'\w*'\s*\)[^\n]{0,80}''').allMatches(page)) m[0]!,
    ];
    final text = unescapeXml(page
            .replaceAll(RegExp(r'<(script|style)[\s\S]*?</\1>', caseSensitive: false), ' ')
            .replaceAll(RegExp('<option[^>]*>', caseSensitive: false), ' | ')
            .replaceAll(RegExp('<[^>]*>'), ' '))
        .replaceAll(RegExp(r'&nbsp;?|\s+'), ' ')
        .trim();
    return [...set, ...checks, text.length > 5000 ? text.substring(0, 5000) : text]
        .join('\n')
        .replaceAllMapped(RegExp(r'([0-9a-f]{2}):(?:[0-9a-f]{2}:){4}([0-9a-f]{2})', caseSensitive: false),
            (m) => {'00', 'ff'}.contains(m[1]!.toLowerCase()) ? m[0]! : '${m[1]}:..:${m[2]}');
  }

  // ---- usage ----

  static List<List<String>> tableRows(String html) => [
        for (final row in html.split(RegExp('<tr', caseSensitive: false)).skip(1))
          [
            for (final cell in row.split(RegExp(r'<t[dh][^>]*>', caseSensitive: false)).skip(1))
              unescapeXml(cell.split(RegExp('</t', caseSensitive: false)).first.replaceAll(RegExp('<[^>]*>'), ' ')).replaceAll(RegExp(r'&nbsp;?|\s+'), ' ').trim(),
          ],
      ];

  @override
  Future<Traffic> fetchTraffic() => _alone(() async {
        var seen = 'the page is empty';
        for (final path in ['/statsifc.html', '/zhnstatsifcMO.html']) {
          final rows = tableRows(await _page(path));
          final found = parseTraffic(rows);
          if (found != null) return found;
          // Tables built by the page's own script.
          final shown = _viaBrowser
              ? [for (final line in (await _browser!.read(path)).text.split('\n')) line.split('\t').map((c) => c.trim()).toList()]
              : <List<String>>[];
          final drawn = parseTraffic(shown);
          if (drawn != null) return drawn;
          final lines = (shown.isEmpty ? rows : shown).where((r) => r.length > 2).take(8).map((r) => r.take(6).join(' | '));
          if (lines.isNotEmpty) seen = '$path\n${lines.join('\n')}';
        }
        throw StateError(seen);
      });

  // ---- name server ----

  static const _dnsPage = '/zhndnsclient.html';

  /// `systemdns` holds source, interface and the two addresses.
  static HouseDns? parseDns(String page) {
    final p = PageScript.variable(page, 'systemdns')?.split('|');
    return p == null || p.length < 4 ? null : (source: p[0], interface: p[1], primary: p[2], secondary: p[3]);
  }

  @override
  Future<HouseDns> fetchHouseDns() => _alone(() async {
        // The page sometimes answers empty, and is fine a moment later.
        for (var tries = 0;; tries++) {
          final dns = parseDns(await _page(_dnsPage));
          if (dns != null) return dns;
          if (tries == 3) throw StateError('$_dnsPage is empty');
          await Future<void>.delayed(settle);
        }
      }, first: true);

  @override
  Future<bool> setHouseDns(HouseDns dns) => _saving(() async {
        await _fill(_dnsPage, [
          _set(r'^source$', dns.source),
          if (dns.source == 'Static') ...[_set(r'^primary$', dns.primary), _set(r'^secondary$', dns.secondary)],
          if (dns.source == 'PPPoE') _set(r'^pppName$', dns.interface),
          if (dns.source == 'DHCP') _set(r'^ifName$', dns.interface),
        ]);
        HouseDns? now;
        for (var tries = 0; tries < 5; tries++) {
          now = parseDns(await _pageAgain(_dnsPage));
          if (now != null && now.source == dns.source && (dns.source != 'Static' || now.primary == dns.primary)) return;
          await Future<void>.delayed(settle);
        }
        throw StateError('the router kept ${now?.source ?? 'its old name server'}');
      });

  @override
  Future<CommandResult> setWifiChannel(int channel, {bool is5Ghz = false}) async {
    final path = _radioPage(is5Ghz ? 1 : 0);
    if (!await _saving(() => _fill(path, [_set(r'^wlChannel$', '$channel')]))) return CommandResult.failed;
    try {
      return await _alone(() async {
        for (var tries = 0; tries < 6; tries++) {
          final page = await _pageAgain(path);
          for (final name in ['channel', 'wlCurrentChannel']) {
            final shown = RegExp(r'^\d+').firstMatch(PageScript.variable(page, name) ?? '')?.group(0);
            if (shown == '$channel') return CommandResult.confirmed;
          }
          await Future<void>.delayed(settle);
        }
        _problem = 'the router stayed on its old channel';
        return CommandResult.failed;
      }, first: true);
    } catch (_) {
      return CommandResult.sent;
    }
  }

  /// How long the router gets to show a new setting before it is read again.
  static Duration settle = const Duration(seconds: 2);

  @override
  Future<CommandResult> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async =>
      CommandResult.unsupported;

  @override
  Future<bool> reboot() async {
    try {
      return await _alone(() async {
        final command = PageScript.command(await _page('/stcButtons.html'), 'reboot');
        if (command == null) return false;
        try {
          await _raw(command);
        } on TimeoutException {
          // It goes down before it answers.
        }
        _signedIn = false;
        return true;
      }, first: true);
    } catch (_) {
      return false;
    }
  }
}
