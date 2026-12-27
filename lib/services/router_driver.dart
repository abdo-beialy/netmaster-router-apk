import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../models/router_models.dart';
import 'device_naming.dart';
import 'oui_lookup.dart';
import 'router_http.dart';

class DriverAuthResult {
  final bool success;
  final String message;

  /// The router answers, but the admin login could not be confirmed (or this
  /// model has no login support), so control commands may not work.
  final bool limited;

  const DriverAuthResult({required this.success, required this.message, this.limited = false});
}

/// What really happened to a command sent to the router.
enum CommandResult {
  /// The router was read again and reports the new state.
  confirmed,

  /// The router accepted the request but its state could not be read back.
  sent,

  /// The router refused, or still reports the old state.
  failed,

  /// This router/firmware has no such feature.
  unsupported;

  bool get accepted => this == confirmed || this == sent;
}

final _macPattern = RegExp(r'(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}');

String normalizeMac(String mac) => mac.toUpperCase().replaceAll('-', ':');

Set<String> extractMacs(String body) =>
    _macPattern.allMatches(body).map((m) => normalizeMac(m.group(0)!)).toSet();

/// Huawei pages escape punctuation in JS strings (`\x2d`, `\x3a`...).
String unescapeJs(String v) => v.replaceAllMapped(
    RegExp(r'\\x([0-9a-fA-F]{2})'), (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)));

String escapeXml(String v) => v
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String unescapeXml(String v) => v
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&');

String _form(Map<String, String> fields) => fields.entries
    .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
    .join('&');

const _formHeader = {'Content-Type': 'application/x-www-form-urlencoded'};

abstract class RouterDriver {
  final RouterProfile profile;

  RouterDriver(this.profile);

  RouterCapabilities get capabilities => profile.type.capabilities;

  Future<DriverAuthResult> connect();
  Future<List<ConnectedDevice>> fetchDevices();
  Future<LineStats> fetchLineStats();
  Future<WifiConfig> fetchWifiConfig();
  Future<List<RouterSms>> fetchSms() async => [];

  /// MACs the router itself reports as blocked; null when it cannot be read.
  Future<Set<String>?> fetchBlockedMacs() async => null;
  Future<CommandResult> setDeviceBlocked(String mac, bool block);
  Future<CommandResult> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps);

  /// Sends only the fields that differ between [current] and [next].
  /// Returns whether the router accepted every request; the caller re-reads
  /// the configuration to find out what was really applied.
  Future<bool> updateWifiConfig(WifiConfig current, WifiConfig next);
  Future<CommandResult> setWifiChannel(int channel, {bool is5Ghz = false}) async => CommandResult.unsupported;
  Future<bool> reboot();
  void dispose() {}

  /// Never claims a block/unblock worked unless the router's own list agrees.
  Future<CommandResult> verifyBlock(String mac, bool block) async {
    final macs = await fetchBlockedMacs();
    if (macs == null) return CommandResult.sent;
    return macs.contains(normalizeMac(mac)) == block ? CommandResult.confirmed : CommandResult.failed;
  }
}

class RouterDriverFactory {
  static RouterDriver create(RouterProfile profile) {
    if (profile.isDemo) {
      return DemoRouterDriver(profile);
    }
    switch (profile.type) {
      case RouterType.huaweiEg8145v5Ftth:
        return HuaweiFtthDriver(profile);
      case RouterType.dzsZnidFtth:
        return DzsZnidFtthDriver(profile);
      case RouterType.zteVdsl:
        return ZteVdslDriver(profile);
      case RouterType.huaweiVdsl:
        return HuaweiVdslDriver(profile);
      case RouterType.huawei5gHilink:
        return HuaweiHilinkDriver(profile);
      case RouterType.zte5gCpe:
        return Zte5gDriver(profile);
      case RouterType.tpLink:
        return TpLinkDriver(profile);
      case RouterType.genericLan:
        return GenericLanDriver(profile);
    }
  }
}

/// Real local subnet scanner that discovers phones, TVs, consoles, and laptops on Android
/// using fast batched ICMP ping + `ip neigh` / ARP table lookup (excluding the router gateway).
class LocalLanScanner {
  static Future<List<ConnectedDevice>> scanLocalSubnet(String gatewayIp) async {
    final ipToMac = <String, String>{};
    // Hundreds of tiny jobs: on the main thread they made the screen stutter.
    final aliveIps = await Isolate.run(() => _sweep(gatewayIp));

    // 2. Read neighbor table via `ip neigh` (works on modern Android even when /proc/net/arp is restricted)
    try {
      final res = await Process.run('ip', ['neigh']).timeout(const Duration(seconds: 2));
      if (res.exitCode == 0) {
        final out = '${res.stdout}';
        for (final line in out.split('\n')) {
          final m = RegExp(r'^(\d+\.\d+\.\d+\.\d+)\s+.*lladdr\s+([0-9a-fA-F:]{17})').firstMatch(line.trim());
          if (m != null) {
            final ip = m.group(1)!;
            final mac = m.group(2)!.toUpperCase();
            if (ip != gatewayIp && mac != '00:00:00:00:00:00') {
              ipToMac[ip] = mac;
              aliveIps.add(ip);
            }
          }
        }
      }
    } catch (_) {}

    // 3. Fallback: read /proc/net/arp if readable
    try {
      final arpFile = File('/proc/net/arp');
      if (await arpFile.exists()) {
        final lines = await arpFile.readAsLines();
        for (final line in lines.skip(1)) {
          final cols = line.trim().split(RegExp(r'\s+'));
          if (cols.length >= 4) {
            final ip = cols[0];
            final mac = cols[3].toUpperCase();
            if (ip != gatewayIp && mac != '00:00:00:00:00:00' && mac.contains(':')) {
              ipToMac[ip] = mac;
              aliveIps.add(ip);
            }
          }
        }
      }
    } catch (_) {}

    // 4. Build clean device list with OUI vendor + reverse DNS hostname where available
    final sortedIps = aliveIps.toList()
      ..sort((a, b) {
        final la = int.tryParse(a.split('.').last) ?? 0;
        final lb = int.tryParse(b.split('.').last) ?? 0;
        return la.compareTo(lb);
      });

    final raw = <ConnectedDevice>[
      for (final ip in sortedIps)
        ConnectedDevice(
          mac: ipToMac[ip] ?? 'IP-$ip',
          ip: ip,
          hostname: '',
          vendor: ipToMac.containsKey(ip) ? OuiLookup.lookupVendor(ipToMac[ip]!) : '',
          category: DeviceCategory.unknown,
          isOnline: true,
          connectionType: 'Wi-Fi / LAN',
        ),
    ];
    return raw;
  }

  static Future<Set<String>> _sweep(String gatewayIp) async {
    final alive = <String>{};
    final parts = gatewayIp.split('.');
    if (parts.length != 4) return alive;
    final prefix = parts.take(3).join('.');
    const batch = 48;
    for (var start = 2; start <= 254; start += batch) {
      await Future.wait([
        for (var i = start; i < start + batch && i <= 254; i++)
          if ('$prefix.$i' != gatewayIp)
            _pingHost('$prefix.$i').then((ok) {
              if (ok) alive.add('$prefix.$i');
            }),
      ]);
    }
    return alive;
  }

  /// Many devices ignore ping but still refuse a connection, which is an
  /// answer too, so both are asked at the same time.
  static Future<bool> _pingHost(String ip) async {
    Future<bool> ping() async {
      try {
        final res = await Process.run('ping', ['-c', '1', '-W', '1', ip]).timeout(const Duration(milliseconds: 1500));
        return res.exitCode == 0;
      } catch (_) {
        return false;
      }
    }

    Future<bool> knock() async {
      try {
        (await Socket.connect(ip, 80, timeout: const Duration(milliseconds: 1200))).destroy();
        return true;
      } on SocketException catch (e) {
        return e.osError?.errorCode == 111;
      } catch (_) {
        return false;
      }
    }

    return (await Future.wait([ping(), knock()])).contains(true);
  }
}

/// 1. Huawei FTTH ONT Driver (EG8145V5 / HG8245W5 / HG8245Q2)
class HuaweiFtthDriver extends RouterDriver {
  final RouterHttpClient _http = RouterHttpClient();
  String _scheme = 'http';
  String _randToken = '';

  HuaweiFtthDriver(super.profile);

  Uri _uri(String path) => Uri.parse('$_scheme://${profile.gatewayIp}$path');

  @override
  Future<DriverAuthResult> connect() async {
    try {
      _scheme = await _http.detectScheme(profile.gatewayIp);
      final front = await _http.get(_uri('/'));
      if (front.body.contains("FailStat") && front.body.contains("'1'")) {
        return const DriverAuthResult(
            success: false, message: 'Login locked after bad attempts — wait a minute and retry');
      }
      _randToken = await _fetchToken();
      final encodedPass = base64Encode(utf8.encode(profile.password));
      final form = 'UserName=${Uri.encodeComponent(profile.username)}'
          '&PassWord=${Uri.encodeComponent(encodedPass)}'
          '&Language=english&x.X_HW_Token=${Uri.encodeComponent(_randToken)}';

      final loginRes = await _http.post(
        _uri('/login.cgi'),
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Referer': '$_scheme://${profile.gatewayIp}/',
        },
        body: form,
      );

      final bodyLower = loginRes.body.toLowerCase();
      // Real success signal on Huawei ONT firmware: a session cookie (sid=).
      // A 200 page alone is the login form again, not a login.
      final hasSession = _http.cookieHeader.contains('sid=');
      final ok = loginRes.isOk &&
          hasSession &&
          !bodyLower.contains('loginfail') &&
          !bodyLower.contains('password error');
      return DriverAuthResult(
        success: ok,
        message: ok
            ? 'Connected to Huawei FTTH ($_scheme)'
            : 'Authentication rejected ($_scheme://${profile.gatewayIp} HTTP ${loginRes.statusCode})',
      );
    } catch (e) {
      return DriverAuthResult(success: false, message: 'Cannot reach ${profile.gatewayIp} ($e)');
    }
  }

  Future<String> _fetchToken() async {
    for (final path in ['/html/ssmp/common/GetRandToken.asp', '/asp/GetRandCount.asp']) {
      try {
        final res = await _http.post(_uri(path));
        final t = res.body.trim();
        if (res.isOk && t.isNotEmpty && t.length < 128) return t;
      } catch (_) {}
    }
    return '';
  }

  /// Parses `new stWlan(...)` rows using the page's own function signature,
  /// so field order differences between firmwares do not break parsing.
  static List<Map<String, String>> parseStWlanRows(String body) {
    final sig = RegExp(r'function\s+stWlan\s*\(([^)]*)\)').firstMatch(body);
    if (sig == null) return [];
    final fields = sig.group(1)!.split(',').map((e) => e.trim()).toList();
    final rows = <Map<String, String>>[];
    for (final m in RegExp(r'new\s+stWlan\s*\(([^)]*)\)').allMatches(body)) {
      final values = RegExp(r'"((?:[^"\\]|\\.)*)"')
          .allMatches(m.group(1)!)
          .map((v) => unescapeJs(v.group(1)!))
          .toList();
      final row = <String, String>{};
      for (var i = 0; i < fields.length && i < values.length; i++) {
        row[fields[i]] = values[i];
      }
      if (row.isNotEmpty) rows.add(row);
    }
    return rows;
  }

  Future<List<Map<String, String>>> _wlanRows() async {
    for (final path in ['/html/amp/wlaninfo/wlaninfo.asp', '/html/amp/wlanbasic/WlanBasic.asp']) {
      try {
        final res = await _http.get(_uri(path));
        if (!res.isOk) continue;
        final rows = parseStWlanRows(res.body)
            .where((r) => (r['ssid'] ?? r['SSID'] ?? '').isNotEmpty)
            .toList();
        if (rows.isNotEmpty) return rows;
      } catch (_) {}
    }
    return [];
  }

  static int _wlanIndex(Map<String, String> row) =>
      int.tryParse(RegExp(r'WLANConfiguration\.(\d+)').firstMatch(row['domain'] ?? row['Domain'] ?? '')?.group(1) ?? '') ?? 0;

  static bool _rowIs5Ghz(Map<String, String> row) {
    final ch = int.tryParse(row['Channel'] ?? '') ?? 0;
    // Auto-channel radios can report 0; Huawei ONTs use SSID 5-8 for 5 GHz.
    return ch > 0 ? ch > 14 : _wlanIndex(row) >= 5;
  }

  static Map<String, String>? _rowForBand(List<Map<String, String>> rows, bool is5Ghz) =>
      rows.where((r) => _rowIs5Ghz(r) == is5Ghz).firstOrNull;

  /// The second 2.4 GHz SSID is what Huawei ONTs offer for guests.
  static Map<String, String>? guestRow(List<Map<String, String>> rows) =>
      rows.where((r) => !_rowIs5Ghz(r)).skip(1).firstOrNull;

  static String? _domainOf(Map<String, String>? row) {
    final d = row?['domain'] ?? row?['Domain'];
    return d == null || d.isEmpty ? null : d;
  }

  Future<RouterHttpResponse> _set(String path, Map<String, String> fields) async {
    // Tokens are single use: every write needs a fresh one.
    _randToken = await _fetchToken();
    return _http.post(_uri(path), headers: _formHeader, body: _form({...fields, 'x.X_HW_Token': _randToken}));
  }

  @override
  Future<CommandResult> setWifiChannel(int channel, {bool is5Ghz = false}) async {
    try {
      final domain = _domainOf(_rowForBand(await _wlanRows(), is5Ghz));
      if (domain == null) return CommandResult.failed;
      final res = await _set(
        '/set.cgi?x=${Uri.encodeComponent(domain)}&RequestFile=html/amp/wlaninfo/wlaninfo.asp',
        {'x.Channel': '$channel', 'x.AutoChannelEnable': '0'},
      );
      if (!res.isOk) return CommandResult.failed;
      final after = _rowForBand(await _wlanRows(), is5Ghz);
      if (after == null) return CommandResult.sent;
      return int.tryParse(after['Channel'] ?? '') == channel ? CommandResult.confirmed : CommandResult.failed;
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() async {
    try {
      final res = await _http.get(_uri('/html/bbsp/common/GetLanUserDevInfo.asp'));
      final list = parseUserDevices(res.body);
      if (list.isNotEmpty) return list;
    } catch (_) {}
    return LocalLanScanner.scanLocalSubnet(profile.gatewayIp);
  }

  /// Reads `new USERDevice(...)` rows. Uses the page's own signature when it
  /// is present because the column order differs between firmwares.
  static List<ConnectedDevice> parseUserDevices(String body) {
    final sig = RegExp(r'function\s+USERDevice\s*\(([^)]*)\)').firstMatch(body);
    final names = sig?.group(1)!.split(',').map((e) => e.trim().toLowerCase()).toList();
    final list = <ConnectedDevice>[];
    for (final m in RegExp(r'new\s+USERDevice\(([^)]+)\)', caseSensitive: false).allMatches(body)) {
      final f = m.group(1)!.split(',').map((e) => unescapeJs(e.replaceAll('"', '').replaceAll("'", '').trim())).toList();
      String at(List<String> keys, int fallback) {
        for (final k in keys) {
          final i = names?.indexOf(k) ?? -1;
          if (i >= 0 && i < f.length) return f[i];
        }
        return fallback < f.length ? f[fallback] : '';
      }

      final mac = extractMacs(f.join(' ')).firstOrNull;
      if (f.length < 6 || mac == null) continue;
      final host = at(['hostname'], 9);
      final port = '${at(['port'], 3)} ${at(['porttype'], 7)}'.toUpperCase();
      final vendor = OuiLookup.lookupVendor(mac);
      list.add(ConnectedDevice(
        mac: mac,
        ip: at(['ipaddr', 'ip'], 1),
        hostname: host == '--' ? '' : host,
        vendor: vendor,
        category: OuiLookup.inferCategory(host, vendor),
        isOnline: f.any((v) => v.toLowerCase() == 'online'),
        connectionType: port.contains('WIFI') || port.contains('SSID') ? 'Wi-Fi' : 'LAN',
      ));
    }
    return list;
  }

  @override
  Future<LineStats> fetchLineStats() async {
    try {
      final optRes = await _http.get(_uri('/html/bbsp/common/GetOpticalInfo.asp'));
      if (!optRes.isOk) return const LineStats(lineType: 'FTTH');
      final rxMatch = RegExp(r'rxPower["\s:=,]+(-?\d+\.?\d*)', caseSensitive: false).firstMatch(optRes.body);
      final txMatch = RegExp(r'txPower["\s:=,]+(-?\d+\.?\d*)', caseSensitive: false).firstMatch(optRes.body);
      final tempMatch = RegExp(r'temperature["\s:=,]+(\d+\.?\d*)', caseSensitive: false).firstMatch(optRes.body);
      final stateMatch = RegExp(r'status["\s:=,]+["\x27]?([A-Za-z0-9_]+)', caseSensitive: false).firstMatch(optRes.body);
      return LineStats(
        lineType: 'FTTH',
        opticalRxDbm: double.tryParse(rxMatch?.group(1) ?? ''),
        opticalTxDbm: double.tryParse(txMatch?.group(1) ?? ''),
        ontTempC: double.tryParse(tempMatch?.group(1) ?? ''),
        gponState: stateMatch?.group(1),
      );
    } catch (_) {
      return const LineStats(lineType: 'FTTH');
    }
  }

  @override
  Future<WifiConfig> fetchWifiConfig() async {
    try {
      final res = await _http.get(_uri('/html/amp/wlanbasic/WlanBasic.asp'));
      if (!res.isOk) return const WifiConfig(loadedFromRouter: false);
      return parseWifiPage(res.body);
    } catch (_) {
      return const WifiConfig(loadedFromRouter: false);
    }
  }

  static WifiConfig parseWifiPage(String body) {
    final rows = parseStWlanRows(body);
    final psks = RegExp(r'new\s+stPreSharedKey\s*\(\s*"([^"]*)"\s*,\s*"([^"]*)"', caseSensitive: false)
        .allMatches(body)
        .map((m) => (domain: unescapeJs(m.group(1)!), key: unescapeJs(m.group(2)!)))
        .toList();
    // Match each key to its own SSID by domain, never by list position.
    String? pskFor(Map<String, String>? row) {
      final d = _domainOf(row);
      if (d == null) return null;
      final key = psks.where((p) => p.domain.startsWith('$d.')).map((p) => p.key).firstOrNull;
      return key == null || key.isEmpty || RegExp(r'^\*+$').hasMatch(key) ? null : key;
    }

    String? ssidOf(Map<String, String>? r) => r?['ssid'] ?? r?['SSID'];
    bool on(Map<String, String>? r) => r != null && (r['enable'] ?? r['Enable'] ?? '1') == '1';
    bool hidden(Map<String, String>? r) =>
        (r?['SSIDAdvertisementEnabled'] ?? r?['wlHide'] ?? r?['BroadCast'] ?? '1') == '0';

    final r24 = _rowForBand(rows, false);
    final r5 = _rowForBand(rows, true);
    final guest = guestRow(rows);
    if ((ssidOf(r24) ?? '').isEmpty) return const WifiConfig(loadedFromRouter: false);
    return WifiConfig(
      loadedFromRouter: true,
      ssid24: ssidOf(r24),
      password24: pskFor(r24),
      enabled24: on(r24),
      hidden24: hidden(r24),
      ssid5: ssidOf(r5),
      password5: pskFor(r5),
      enabled5: on(r5),
      guestSsid: ssidOf(guest),
      guestPassword: pskFor(guest),
      guestEnabled: on(guest),
    );
  }

  static const _macPage = 'html/bbsp/macfilter/macfilter.asp';

  /// Filter rows as (domain, mac), plus whether the filter is on and whether
  /// it is a whitelist (adding a device there would cut off everyone else).
  static ({List<({String domain, String mac})> rows, bool enabled, bool whitelist})? parseMacFilter(String body) {
    if (!body.toLowerCase().contains('macfilter')) return null;
    final rows = <({String domain, String mac})>[];
    for (final m in RegExp(r'new\s+\w*MacFilter\w*\s*\(([^)]*)\)', caseSensitive: false).allMatches(body)) {
      final text = unescapeJs(m.group(1)!);
      final mac = extractMacs(text).firstOrNull;
      final domain = RegExp(r'InternetGatewayDevice[\w.]*MacFilter\.\d+').firstMatch(text)?.group(0);
      if (mac != null && domain != null) rows.add((domain: domain, mac: mac));
    }
    String? flag(String name) =>
        RegExp('(?:var\\s+)?$name\\s*=\\s*["\']?(\\d)', caseSensitive: false).firstMatch(body)?.group(1);
    return (rows: rows, enabled: flag('enableFilter') != '0', whitelist: flag('Mode') == '1');
  }

  Future<({List<({String domain, String mac})> rows, bool enabled, bool whitelist})?> _macFilter() async {
    final res = await _http.get(_uri('/$_macPage'));
    return res.isOk ? parseMacFilter(res.body) : null;
  }

  @override
  Future<Set<String>?> fetchBlockedMacs() async {
    try {
      final f = await _macFilter();
      if (f == null || f.whitelist) return null;
      return f.enabled ? f.rows.map((r) => r.mac).toSet() : <String>{};
    } catch (_) {
      return null;
    }
  }

  @override
  Future<CommandResult> setDeviceBlocked(String mac, bool block) async {
    try {
      final f = await _macFilter();
      if (f == null) return CommandResult.failed;
      if (f.whitelist) return CommandResult.failed;
      const node = 'InternetGatewayDevice.X_HW_Security';
      final row = f.rows.where((r) => r.mac == normalizeMac(mac)).firstOrNull;
      if (block) {
        if (row == null) {
          final res = await _set('/html/bbsp/macfilter/add.cgi?x=$node.MacFilter&RequestFile=$_macPage',
              {'x.SourceMACAddress': normalizeMac(mac)});
          if (!res.isOk) return CommandResult.failed;
        }
        if (!f.enabled) {
          await _set('/html/bbsp/macfilter/set.cgi?x=$node&RequestFile=$_macPage',
              {'x.MacFilterRight': '1', 'x.MacFilterPolicy': '0'});
        }
      } else if (row != null) {
        final res = await _set('/html/bbsp/macfilter/del.cgi?RequestFile=$_macPage', {row.domain: ''});
        if (!res.isOk) return CommandResult.failed;
      }
      return await verifyBlock(mac, block);
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<CommandResult> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async {
    try {
      const page = 'html/bbsp/qossmart/qossmart.asp';
      if (!(await _http.get(_uri('/$page'))).isOk) return CommandResult.unsupported;
      final res = await _set('/html/bbsp/qossmart/set.cgi?RequestFile=$page',
          {'x.SourceIP': ip, 'x.DownRate': '${downMbps * 1024}', 'x.UpRate': '${upMbps * 1024}'});
      if (!res.isOk) return CommandResult.failed;
      final after = unescapeJs((await _http.get(_uri('/$page'))).body);
      return after.contains(ip) && after.contains('${downMbps * 1024}') ? CommandResult.confirmed : CommandResult.sent;
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig current, WifiConfig next) async {
    try {
      final rows = await _wlanRows();
      var ok = true;
      Future<void> apply(Map<String, String>? row, WifiBandChange c) async {
        if (c.isEmpty) return;
        final domain = _domainOf(row);
        if (domain == null) {
          ok = false;
          return;
        }
        final x = Uri.encodeComponent(domain);
        final res = await _set(
          '/set.cgi?x=$x${c.password != null ? '&k=$x.PreSharedKey.1' : ''}&RequestFile=html/amp/wlanbasic/WlanBasic.asp',
          {
            if (c.ssid != null) 'x.SSID': c.ssid!,
            if (c.enabled != null) 'x.Enable': c.enabled! ? '1' : '0',
            if (c.hidden != null) 'x.SSIDAdvertisementEnabled': c.hidden! ? '0' : '1',
            if (c.password != null) 'k.PreSharedKey': c.password!,
          },
        );
        ok = ok && res.isOk;
      }

      // The main network goes last: changing it can drop this phone's Wi-Fi.
      await apply(guestRow(rows), WifiBandChange.guest(current, next));
      await apply(_rowForBand(rows, true), WifiBandChange.band5(current, next));
      await apply(_rowForBand(rows, false), WifiBandChange.band24(current, next));
      return ok;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> reboot() async {
    try {
      final res = await _http.post(
        _uri('/html/ssmp/set.cgi?x=InternetGatewayDevice.X_HW_DEBUG.SMP.DM.ResetBoard&RequestFile=html/ssmp/reset/reset.asp'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'x.X_HW_Token=${Uri.encodeComponent(_randToken)}',
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() => _http.close();
}

/// 2. DZS / Dasan Zhone ZNID FTTH Driver (STC Fiber 192.168.100.1 / 192.168.1.1)
class DzsZnidFtthDriver extends RouterDriver {
  final RouterHttpClient _http = RouterHttpClient();
  String _scheme = 'http';
  Map<String, String> _authHeaders = {};
  String? _digestChallenge;

  /// Digest nonces go stale and are bound to method+URI, so rebuild the
  /// Authorization header for every request instead of reusing the login one.
  Map<String, String> _headersFor(String method, String path) {
    if (_digestChallenge != null) {
      final digest = RouterHttpClient.buildDigestAuthHeader(
        wwwAuthenticate: _digestChallenge!,
        username: profile.username,
        password: profile.password,
        method: method,
        uriPath: path,
      );
      if (digest != null) return {'Authorization': digest};
    }
    return _authHeaders;
  }

  /// Commands need the key printed in the page they are sent from.
  static String? sessionKeyOf(String body) =>
      RegExp(r'sessionKey\s*=\s*["\x27]?(\w+)', caseSensitive: false).firstMatch(body)?.group(1);

  String _withKey(String path, String page) {
    final key = sessionKeyOf(page);
    return key == null ? path : '$path&sessionKey=$key';
  }

  /// The filter page as it is now; its session key changes on every load.
  Future<String> _filterPage() async {
    const path = '/wlmacflt.cmd?action=view';
    return (await _http.get(_uri(path), headers: _headersFor('GET', path))).body;
  }

  DzsZnidFtthDriver(super.profile);

  Uri _uri(String path) {
    final normalized = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$_scheme://${profile.gatewayIp}$normalized');
  }

  Map<String, String> get _basicAuth => {
        'Authorization': 'Basic ${base64Encode(utf8.encode('${profile.username}:${profile.password}'))}',
      };


  static const wifiEndpoints = [
    '/wlcfg.html', '/wlBasicCfg.html', '/wlsecurity.html', '/wlan.html',
    '/wireless/basic.html', '/wireless.html', '/html/wlan.html',
    '/cgi-bin/wireless.cgi', '/api/wireless', '/api/wifi', '/api/wlan',
    '/GponForm/WirelessForm', '/basic.html', '/wifi.html',
    '/config/wireless.html', '/net/wlan.html',
  ];
  static const dhcpEndpoints = [
    '/dhcpinfo.html', '/dhcp.html', '/lan/dhcp.html', '/api/dhcp',
    '/api/devices', '/api/clients', '/cgi-bin/dhcp.cgi',
    '/GponForm/DhcpForm', '/status/dhcp.html', '/connected.html',
  ];

  /// Generic SSID/password extraction from Broadcom/Zhone JS pages,
  /// JSON APIs, and HTML input values. Returns null when nothing real found.
  static WifiConfig? parseWifiBody(String body) {
    List<String> valuesFor(List<String> keys) {
      final out = <String>[];
      for (final key in keys) {
        final patterns = [
          RegExp('["\\x27]?$key["\\x27]?\\s*[:=]\\s*["\\x27]([^"\\x27]{1,64})["\\x27]', caseSensitive: false),
          RegExp('name\\s*=\\s*["\\x27][^"\\x27]*$key[^"\\x27]*["\\x27][^>]*value\\s*=\\s*["\\x27]([^"\\x27]{1,64})["\\x27]', caseSensitive: false),
          RegExp('value\\s*=\\s*["\\x27]([^"\\x27]{1,64})["\\x27][^>]*name\\s*=\\s*["\\x27][^"\\x27]*$key', caseSensitive: false),
        ];
        for (final re in patterns) {
          for (final m in re.allMatches(body)) {
            final v = m.group(1)!.trim();
            if (v.isNotEmpty && !out.contains(v) && !v.contains('<') && v.toLowerCase() != 'ssid') out.add(v);
          }
        }
        if (out.isNotEmpty) break;
      }
      return out;
    }

    final ssids = valuesFor(['wlSsid', 'wlSSID', 'ssid', 'networkName', 'wifiName', 'wlanName']);
    if (ssids.isEmpty) return null;
    final passes = valuesFor(['wlWpaPsk', 'wpaPsk', 'passphrase', 'wifiPassword', 'wlanPassword', 'psk']);
    // Broadcom firmwares expose the guest SSID as the wl0v1 virtual interface.
    String? named(String key) => RegExp('\\b$key["\']?\\s*[:=]\\s*["\']?([^"\';,}<]*)').firstMatch(body)?.group(1)?.trim();
    final guest = named('wlSsid_wl0v1');
    final hasGuest = guest != null && guest.isNotEmpty;
    if (hasGuest) ssids.remove(guest);
    if (ssids.isEmpty) return null;
    return WifiConfig(
      guestSsid: hasGuest ? guest : null,
      guestPassword: hasGuest ? named('wlWpaPsk_wl0v1') : null,
      guestEnabled: hasGuest && named('wlEnbl_wl0v1') == '1',
      hidden24: named('wlHide') == '1',
      loadedFromRouter: true,
      ssid24: ssids.first,
      password24: passes.isNotEmpty ? passes.first : null,
      enabled24: true,
      ssid5: ssids.length > 1 ? ssids[1] : null,
      password5: passes.length > 1 ? passes[1] : (passes.isNotEmpty ? passes.first : null),
      enabled5: ssids.length > 1,
    );
  }

  bool _looksLikeLoginPage(String body) {
    final lower = body.toLowerCase();
    return lower.contains('type="password"') ||
        lower.contains("type='password'") ||
        (lower.contains('login') && lower.contains('password') && !lower.contains('ssid'));
  }

  /// Try JS/JSON login endpoints used by newer STC firmware (no HTML form).
  Future<bool> _tryJsonLogin() async {
    final user = profile.username;
    final pass = profile.password;
    final ju = jsonEncode(user), jp = jsonEncode(pass);
    final attempts = <(String, String, String)>[
      ('/api/login', 'application/json', '{"username":$ju,"password":$jp}'),
      ('/api/auth/login', 'application/json', '{"username":$ju,"password":$jp}'),
      ('/cgi-bin/login.cgi', 'application/x-www-form-urlencoded',
          'username=${Uri.encodeComponent(user)}&password=${Uri.encodeComponent(pass)}'),
      ('/login.json', 'application/json', '{"user":$ju,"pass":$jp}'),
      ('/GponForm/LoginForm', 'application/x-www-form-urlencoded',
          'XWebPageName=index&username=${Uri.encodeComponent(user)}&password=${Uri.encodeComponent(pass)}'),
      ('/login.cgi', 'application/x-www-form-urlencoded',
          'username=${Uri.encodeComponent(user)}&password=${Uri.encodeComponent(pass)}'),
    ];
    // All at once: one after the other took up to 18 seconds at every launch.
    final answers = await Future.wait(attempts.map((a) async {
      final (path, type, body) = a;
      try {
        return await _http.post(_uri(path),
            headers: {'Content-Type': type, 'Referer': '$_scheme://${profile.gatewayIp}/'},
            body: body, timeout: const Duration(seconds: 3));
      } catch (_) {
        return null;
      }
    }));
    for (final res in answers.nonNulls) {
      final lower = res.body.toLowerCase();
      final rejected = lower.contains('incorrect') || lower.contains('invalid') ||
          lower.contains('login fail') || lower.contains('wrong password') ||
          lower.contains('"success":false') || lower.contains('"result":false');
      if (!res.isOk || rejected) continue;
      if (_http.cookieHeader.isNotEmpty) return true;
      if (lower.contains('success') || lower.contains('token') || lower.contains('session')) {
        final tokenM = RegExp(r'"(?:token|sessionId|session)"\s*:\s*"([^"]+)"').firstMatch(res.body);
        if (tokenM != null) _authHeaders = {'Authorization': 'Bearer ${tokenM.group(1)}'};
        return true;
      }
    }
    // Basic auth header may simply be accepted on data endpoints.
    try {
      final res = await _http.get(_uri(wifiEndpoints.first), headers: _basicAuth,
          timeout: const Duration(seconds: 4));
      if (res.isOk && !_looksLikeLoginPage(res.body)) {
        _authHeaders = _basicAuth;
        return true;
      }
    } catch (_) {}
    return false;
  }

  @override
  Future<DriverAuthResult> connect() async {
    try {
      _scheme = await _http.detectScheme(profile.gatewayIp);
      final probe = await _http.get(_uri('/'));

      // 1. Handle HTTP 401 Digest or Basic challenge
      if (probe.statusCode == 401) {
        final wwwAuth = probe.headers['www-authenticate'] ?? '';
        if (wwwAuth.toLowerCase().startsWith('digest')) {
          final digest = RouterHttpClient.buildDigestAuthHeader(
            wwwAuthenticate: wwwAuth,
            username: profile.username,
            password: profile.password,
            method: 'GET',
            uriPath: '/',
          );
          if (digest != null) {
            final res = await _http.get(_uri('/'), headers: {'Authorization': digest});
            if (res.isOk) {
              _digestChallenge = wwwAuth;
              _authHeaders = {'Authorization': digest};
              return DriverAuthResult(success: true, message: 'Connected via Digest ($_scheme)');
            }
          }
          return DriverAuthResult(success: false, message: 'Login rejected ($_scheme Digest 401)');
        }

        final basicRes = await _http.get(_uri('/'), headers: _basicAuth);
        if (basicRes.isOk) {
          _authHeaders = _basicAuth;
          return DriverAuthResult(success: true, message: 'Connected via Basic ($_scheme)');
        }
        return DriverAuthResult(success: false, message: 'Login rejected ($_scheme Basic ${basicRes.statusCode})');
      }

      // 2. Handle HTML login form (auto-parse action & input names from DZS/STC page)
      final form = RouterHttpClient.parseHtmlLoginForm(probe.body);
      if (form != null) {
        final fields = <String, String>{...form.hiddenFields};
        if (form.usernameField != null) fields[form.usernameField!] = profile.username;
        if (form.passwordField != null) fields[form.passwordField!] = profile.password;

        final encodedBody = fields.entries
            .map((e) => '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
            .join('&');

        final postRes = await _http.post(
          _uri(form.actionPath),
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded',
            'Referer': '$_scheme://${profile.gatewayIp}/',
          },
          body: encodedBody,
        );
        final lower = postRes.body.toLowerCase();
        final failed = lower.contains('incorrect') ||
            lower.contains('invalid') ||
            lower.contains('login fail') ||
            lower.contains('wrong password') ||
            lower.contains('type="password"');
        if (postRes.isOk && !failed) {
          return DriverAuthResult(success: true, message: 'Connected via Form (${form.actionPath})');
        }
        return DriverAuthResult(
          success: false,
          message: 'Login rejected (Form ${form.actionPath} HTTP ${postRes.statusCode})',
        );
      }

      // 3. JS-driven STC firmware: no form, no auth header -> JSON/API login
      if (await _tryJsonLogin()) {
        return DriverAuthResult(success: true, message: 'Connected via API login ($_scheme)');
      }
      // Even if login is not confirmed, data endpoints may answer with
      // basic auth; fetchWifiConfig/fetchDevices probe them directly.
      _authHeaders = _basicAuth;
      if (probe.isOk) {
        return DriverAuthResult(
            success: true, limited: true, message: 'Router reachable, login not confirmed ($_scheme)');
      }

      return DriverAuthResult(
        success: false,
        message: 'Login failed ($_scheme://${profile.gatewayIp} HTTP ${probe.statusCode})',
      );
    } catch (e) {
      return DriverAuthResult(success: false, message: 'Cannot reach ${profile.gatewayIp} ($e)');
    }
  }

  /// Page lists this firmware has none of, so they are searched only once.
  final Set<List<String>> _absent = Set.identity();
  String? _dhcpEndpoint;
  String? _wifiEndpoint;

  /// Finds the first page [parse] understands. Pages are asked four at a time
  /// (one by one took minutes when most of them do not exist on the firmware).
  Future<({String endpoint, T value})?> _firstUseful<T>(
      List<String> endpoints, String? known, T? Function(String body) parse) async {
    Future<({String endpoint, T value})?> ask(String endpoint) async {
      for (final headers in [
        _headersFor('GET', endpoint),
        if (_digestChallenge == null && _authHeaders.isNotEmpty && _authHeaders['Authorization'] != _basicAuth['Authorization'])
          _basicAuth,
      ]) {
        try {
          final res = await _http.get(_uri(endpoint), headers: headers, timeout: const Duration(seconds: 3));
          if (!res.isOk || _looksLikeLoginPage(res.body)) continue;
          final value = parse(res.body);
          if (value != null) return (endpoint: endpoint, value: value);
        } catch (_) {}
      }
      return null;
    }

    if (_absent.contains(endpoints)) return null;
    if (known != null) {
      final hit = await ask(known);
      if (hit != null) return hit;
    }
    for (var i = 0; i < endpoints.length; i += 4) {
      final hits = await Future.wait(endpoints.skip(i).take(4).map(ask));
      final hit = hits.nonNulls.firstOrNull;
      if (hit != null) return hit;
    }
    if (known == null) _absent.add(endpoints);
    return null;
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() async {
    final hit = await _firstUseful(dhcpEndpoints, _dhcpEndpoint, (body) {
      final list = parseDhcpBody(body);
      return list.isEmpty ? null : list;
    });
    _dhcpEndpoint = hit?.endpoint;
    return hit?.value ?? await LocalLanScanner.scanLocalSubnet(profile.gatewayIp);
  }

  /// Parse DHCP client tables / JSON: IP + MAC + hostname when the router
  /// provides it (the real device name, e.g. "iPhone-Abd", "LivingRoomTV").
  static List<ConnectedDevice> parseDhcpBody(String body) {
    final macRegex = RegExp(r'([0-9A-Fa-f]{2}[:-]){5}([0-9A-Fa-f]{2})');
    final ipRegex = RegExp(r'\b192\.168\.\d{1,3}\.\d{1,3}\b');
    final list = <ConnectedDevice>[];
    final seen = <String>{};
    // Split into rows/objects so hostname stays with its own IP/MAC.
    final chunks = body.split(RegExp(r'</tr>|\},\s*\{|\n'));
    for (final row in chunks) {
      final macM = macRegex.firstMatch(row);
      final ipM = ipRegex.firstMatch(row);
      if (macM == null || ipM == null) continue;
      final mac = macM.group(0)!.toUpperCase().replaceAll('-', ':');
      final ip = ipM.group(0)!;
      if (!seen.add(mac)) continue;
      String host = '';
      final jsonHost = RegExp(r'"(?:hostname|hostName|name|deviceName|clientName)"\s*:\s*"([^"]{1,64})"').firstMatch(row);
      if (jsonHost != null) {
        host = jsonHost.group(1)!.trim();
      } else {
        for (final m in RegExp(r'<td[^>]*>\s*([^<]{1,48})\s*</td>').allMatches(row)) {
          final t = m.group(1)!.trim();
          if (t.isEmpty || macRegex.hasMatch(t) || ipRegex.hasMatch(t)) continue;
          if (RegExp(r'^[\d\.:-]+$').hasMatch(t)) continue;
          if (['hostname','host name','mac address','ip address','name'].contains(t.toLowerCase())) continue;
          host = t;
          break;
        }
      }
      final vendor = OuiLookup.lookupVendor(mac);
      list.add(ConnectedDevice(
        mac: mac,
        ip: ip,
        hostname: DeviceNaming.isUsableName(host, ip) ? DeviceNaming.cleanName(host) : '',
        vendor: vendor,
        category: OuiLookup.inferCategory(host, vendor),
        isOnline: true,
        connectionType: 'Wi-Fi / LAN',
      ));
    }
    return list;
  }

  @override
  Future<LineStats> fetchLineStats() async {
    try {
      final res = await _http.get(_uri('/gpon_status.html'), headers: _headersFor('GET', '/gpon_status.html'));
      if (!res.isOk) return const LineStats(lineType: 'FTTH');
      final rxM = RegExp(r'Rx\s*Power[^-\d]*(-?\d+\.?\d*)', caseSensitive: false).firstMatch(res.body);
      final txM = RegExp(r'Tx\s*Power[^-\d]*(-?\d+\.?\d*)', caseSensitive: false).firstMatch(res.body);
      final tempM = RegExp(r'Temp[^-\d]*(\d+\.?\d*)', caseSensitive: false).firstMatch(res.body);
      return LineStats(
        lineType: 'FTTH',
        opticalRxDbm: double.tryParse(rxM?.group(1) ?? ''),
        opticalTxDbm: double.tryParse(txM?.group(1) ?? ''),
        ontTempC: double.tryParse(tempM?.group(1) ?? ''),
      );
    } catch (_) {
      return const LineStats(lineType: 'FTTH');
    }
  }

  @override
  Future<WifiConfig> fetchWifiConfig() async {
    final hit = await _firstUseful(wifiEndpoints, _wifiEndpoint, parseWifiBody);
    _wifiEndpoint = hit?.endpoint;
    return hit?.value ?? const WifiConfig(loadedFromRouter: false);
  }

  Future<RouterHttpResponse> _postForm(String endpoint, Map<String, String> fields) => _http.post(_uri(endpoint),
      headers: {..._headersFor('POST', endpoint), ..._formHeader}, body: _form(fields));

  /// Returns null when the page is not a readable MAC filter list.
  Future<({Set<String> macs, String? mode})?> _macFilter() async {
    const path = '/wlmacflt.cmd?action=view';
    final res = await _http.get(_uri(path), headers: _headersFor('GET', path));
    if (!res.isOk || _looksLikeLoginPage(res.body)) return null;
    return parseMacFilter(res.body);
  }

  static ({Set<String> macs, String? mode})? parseMacFilter(String body) {
    if (!RegExp(r'wlflt|macf', caseSensitive: false).hasMatch(body)) return null;
    final mode = RegExp(r'wlFltMacMode\s*=\s*["\x27]?(\w+)').firstMatch(body)?.group(1)?.toLowerCase();
    return (macs: extractMacs(body), mode: mode);
  }

  @override
  Future<Set<String>?> fetchBlockedMacs() async {
    try {
      final f = await _macFilter();
      if (f == null || f.mode == 'allow') return null;
      return f.mode == 'disabled' ? <String>{} : f.macs;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<CommandResult> setDeviceBlocked(String mac, bool block) async {
    try {
      final f = await _macFilter();
      // In "allow" mode the list is a whitelist: touching it could cut off everyone.
      if (f?.mode == 'allow') return CommandResult.failed;
      final m = Uri.encodeComponent(normalizeMac(mac));
      final path = _withKey(
          block ? '/wlmacflt.cmd?action=add&wlFltMacAddr=$m' : '/wlmacflt.cmd?action=remove&rmLst=$m', await _filterPage());
      final res = await _http.get(_uri(path), headers: _headersFor('GET', path));
      if (res.statusCode == 404) return CommandResult.unsupported;
      if (!res.isOk || _looksLikeLoginPage(res.body)) return CommandResult.failed;
      if (block && f?.mode == 'disabled') {
        final save = _withKey('/wlmacflt.cmd?action=save&wlFltMacMode=deny', await _filterPage());
        await _http.get(_uri(save), headers: _headersFor('GET', save));
      }
      return await verifyBlock(mac, block);
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<CommandResult> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async {
    try {
      final res = await _postForm('/qoscls.cmd',
          {'action': 'add', 'srcIp': ip, 'rateDown': '${downMbps * 1024}', 'rateUp': '${upMbps * 1024}'});
      if (res.statusCode == 404) return CommandResult.unsupported;
      if (!res.isOk || _looksLikeLoginPage(res.body)) return CommandResult.failed;
      const view = '/qoscls.cmd?action=view';
      final after = await _http.get(_uri(view), headers: _headersFor('GET', view));
      return after.isOk && after.body.contains(ip) && after.body.contains('${downMbps * 1024}')
          ? CommandResult.confirmed
          : CommandResult.sent;
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig current, WifiConfig next) async {
    try {
      var ok = true;
      Future<void> apply(WifiBandChange c, Map<String, String> target, [String suffix = '']) async {
        if (c.isEmpty) return;
        final res = await _postForm('/wlcfg.wl', {
          ...target,
          if (c.ssid != null) 'wlSsid$suffix': c.ssid!,
          if (c.password != null) 'wlWpaPsk$suffix': c.password!,
          if (c.enabled != null) 'wlEnbl$suffix': c.enabled! ? '1' : '0',
          if (c.hidden != null) 'wlHide$suffix': c.hidden! ? '1' : '0',
        });
        ok = ok && res.isOk && !_looksLikeLoginPage(res.body);
      }

      await apply(WifiBandChange.guest(current, next), {'wlUnit': '0'}, '_wl0v1');
      await apply(WifiBandChange.band5(current, next), {'wlUnit': '1'});
      await apply(WifiBandChange.band24(current, next), {'wlUnit': '0'});
      return ok;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<CommandResult> setWifiChannel(int channel, {bool is5Ghz = false}) async {
    // ZNID web UI is Broadcom-derived; the 5 GHz radio is usually wl1 (wlUnit=1).
    try {
      for (final endpoint in ['/wlBasicCfg.wl', '/wlcfg.wl']) {
        final res = await _postForm(endpoint,
            {'wlUnit': is5Ghz ? '1' : '0', 'wlChannel': '$channel', 'wlAutoChannel': '0', 'wlNmode': 'auto'});
        if (!res.isOk || _looksLikeLoginPage(res.body)) continue;
        final view = '/wlcfg.html${is5Ghz ? '?wlUnit=1' : ''}';
        final check = await _http.get(_uri(view), headers: _headersFor('GET', view));
        final m = RegExp(r'wlChannel\s*=\s*["\x27]?(\d+)').firstMatch(check.body);
        final shown = int.tryParse(m?.group(1) ?? '');
        // The page may show the other band's radio, which proves nothing.
        if (shown == null || (shown > 14) != is5Ghz) return CommandResult.sent;
        return shown == channel ? CommandResult.confirmed : CommandResult.failed;
      }
      return CommandResult.failed;
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<bool> reboot() async {
    try {
      final res = await _http.get(_uri('/rebootinfo.cgi'), headers: _headersFor('GET', '/rebootinfo.cgi'));
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() => _http.close();
}

/// 3. ZTE VDSL Driver (WE Egypt ZXHN H168N V3.1/V3.5 & H188A)
class ZteVdslDriver extends RouterDriver {
  final RouterHttpClient _http = RouterHttpClient();

  ZteVdslDriver(super.profile);

  Uri _uri(String path) => Uri.parse('http://${profile.gatewayIp}$path');

  @override
  Future<DriverAuthResult> connect() async {
    try {
      final tokenRes = await _http.get(_uri('/function_module/login_module/login_page/logintoken_lua.lua'));
      final tokenMatch = RegExp(r'<ajax_response_xml_root>(\d+)</ajax_response_xml_root>').firstMatch(tokenRes.body);
      final loginRand = tokenMatch?.group(1) ?? '';
      final passHash = sha256.convert(utf8.encode('${profile.password}$loginRand')).toString();

      final loginRes = await _http.post(
        _uri('/?_type=loginData&_tag=login_entry'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'action=login&Username=${Uri.encodeComponent(profile.username)}&Password=$passHash',
      );
      // A wrong password is also answered with HTTP 200; the reason is in the body.
      final error = RegExp(r'"loginErrMsg"\s*:\s*"([^"]+)"').firstMatch(loginRes.body)?.group(1);
      final ok = loginRes.isOk && error == null;
      return DriverAuthResult(
        success: ok,
        message: ok ? 'Connected to ZTE ZXHN VDSL' : 'Login failed — check credentials ${error ?? ''}',
      );
    } catch (_) {
      return DriverAuthResult(success: false, message: 'Cannot reach ${profile.gatewayIp}');
    }
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() async {
    try {
      final res = await _http.get(_uri('/?_type=menuData&_tag=accessdev_landev_lua.lua'));
      final macRegex = RegExp(r'([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}');
      final ipRegex = RegExp(r'192\.168\.\d{1,3}\.\d{1,3}');
      final list = <ConnectedDevice>[];
      for (final block in res.body.split('</Instance>')) {
        final macM = macRegex.firstMatch(block);
        final ipM = ipRegex.firstMatch(block);
        if (macM != null && ipM != null) {
          final mac = macM.group(0)!.toUpperCase();
          final ip = ipM.group(0)!;
          final vendor = OuiLookup.lookupVendor(mac);
          final host = parseInstance(block)['HostName'] ?? '';
          list.add(ConnectedDevice(
            mac: mac,
            ip: ip,
            hostname: host,
            vendor: vendor,
            category: OuiLookup.inferCategory(host, vendor),
            isOnline: true,
            connectionType: 'Wi-Fi',
          ));
        }
      }
      if (list.isNotEmpty) return list;
    } catch (_) {}
    return LocalLanScanner.scanLocalSubnet(profile.gatewayIp);
  }

  @override
  Future<LineStats> fetchLineStats() async {
    try {
      final res = await _http.get(_uri('/?_type=menuData&_tag=dsl_interface_status_lua.lua'));
      if (!res.isOk) return const LineStats(lineType: 'VDSL');
      double? pick(String key) {
        final m = RegExp('<ParaName>$key</ParaName><ParaValue>([^<]+)</ParaValue>').firstMatch(res.body);
        return double.tryParse(m?.group(1) ?? '');
      }

      final downCurr = pick('Downstream_curr_rate');
      final upCurr = pick('Upstream_curr_rate');
      final downMax = pick('Downstream_max_rate');
      final upMax = pick('Upstream_max_rate');
      final downSnr = pick('Downstream_noise_margin');
      final upSnr = pick('Upstream_noise_margin');
      final downAtt = pick('Downstream_attenuation');
      final upAtt = pick('Upstream_attenuation');

      return LineStats(
        lineType: 'VDSL',
        vdslDownSyncMbps: downCurr != null ? downCurr / 1000.0 : null,
        vdslUpSyncMbps: upCurr != null ? upCurr / 1000.0 : null,
        vdslMaxDownMbps: downMax != null ? downMax / 1000.0 : null,
        vdslMaxUpMbps: upMax != null ? upMax / 1000.0 : null,
        vdslDownSnrDb: downSnr != null ? downSnr / 10.0 : null,
        vdslUpSnrDb: upSnr != null ? upSnr / 10.0 : null,
        vdslDownAttenDb: downAtt != null ? downAtt / 10.0 : null,
        vdslUpAttenDb: upAtt != null ? upAtt / 10.0 : null,
      );
    } catch (_) {
      return const LineStats(lineType: 'VDSL');
    }
  }

  static Map<String, String> parseInstance(String block) => {
        for (final m in RegExp(r'<ParaName>([^<]*)</ParaName>\s*<ParaValue>([^<]*)</ParaValue>').allMatches(block))
          m.group(1)!: unescapeXml(m.group(2)!),
      };

  /// SSID instances keyed by access point number (AP1 = 2.4 GHz main,
  /// AP2 = 2.4 GHz guest, AP5 = 5 GHz main on dual-band ZXHN models).
  static Map<int, Map<String, String>> parseAccessPoints(String body) {
    final out = <int, Map<String, String>>{};
    for (final block in body.split('</Instance>')) {
      final p = parseInstance(block);
      if (p.isEmpty) continue;
      final n = int.tryParse(RegExp(r'AP(\d+)').firstMatch(p['_InstID'] ?? '')?.group(1) ?? '');
      final key = n ?? (p.containsKey('ESSID') && !out.containsKey(1) ? 1 : null);
      if (key == null) continue;
      // The passphrase lives in its own instance under the same AP.
      final merged = out.putIfAbsent(key, () => {});
      p.forEach((k, v) => merged.putIfAbsent(k, () => v));
    }
    out.removeWhere((_, v) => (v['ESSID'] ?? '').isEmpty);
    return out;
  }

  static CommandResult parseReply(RouterHttpResponse res) {
    if (!res.isOk) return CommandResult.failed;
    final err = RegExp(r'<IF_ERRORSTR>([^<]*)</IF_ERRORSTR>').firstMatch(res.body)?.group(1);
    if (err == null) return res.body.contains('SessionTimeout') ? CommandResult.failed : CommandResult.sent;
    return err.toUpperCase().contains('SUCC') ? CommandResult.confirmed : CommandResult.failed;
  }

  static const _wlanTag = 'wlan_wlanbasicadconf_lua.lua';
  static const _macTag = 'accessdev_macfilter_lua.lua';

  Future<RouterHttpResponse> _read(String tag) => _http.get(_uri('/?_type=menuData&_tag=$tag'));
  Future<CommandResult> _apply(String tag, Map<String, String> fields) async => parseReply(
      await _http.post(_uri('/?_type=menuData&_tag=$tag'), headers: _formHeader, body: _form(fields)));

  @override
  Future<WifiConfig> fetchWifiConfig() async {
    try {
      final res = await _read(_wlanTag);
      if (!res.isOk) return const WifiConfig(loadedFromRouter: false);
      final aps = parseAccessPoints(res.body);
      final main = aps[1], five = aps[5], guest = aps[2];
      if (main == null) return const WifiConfig(loadedFromRouter: false);
      bool on(Map<String, String>? a) => a != null && a['Enable'] != '0';
      return WifiConfig(
        loadedFromRouter: true,
        ssid24: main['ESSID'],
        password24: main['KeyPassphrase'],
        enabled24: on(main),
        hidden24: main['ESSIDHideEnable'] == '1',
        ssid5: five?['ESSID'],
        password5: five?['KeyPassphrase'],
        enabled5: on(five),
        guestSsid: guest?['ESSID'],
        guestPassword: guest?['KeyPassphrase'],
        guestEnabled: on(guest),
      );
    } catch (_) {
      return const WifiConfig(loadedFromRouter: false);
    }
  }

  Future<List<Map<String, String>>?> _macRules() async {
    final res = await _read(_macTag);
    if (!res.isOk || !res.body.contains('ajax_response_xml_root') || res.body.contains('SessionTimeout')) return null;
    return res.body.split('</Instance>').map(parseInstance).where((p) => extractMacs(p.values.join(' ')).isNotEmpty).toList();
  }

  @override
  Future<Set<String>?> fetchBlockedMacs() async {
    try {
      return (await _macRules())?.expand((r) => extractMacs(r.values.join(' '))).toSet();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<CommandResult> setDeviceBlocked(String mac, bool block) async {
    try {
      final m = normalizeMac(mac);
      final rule = (await _macRules())?.where((r) => extractMacs(r.values.join(' ')).contains(m)).firstOrNull;
      final res = await _apply(_macTag, {
        'IF_ACTION': block ? 'Apply' : 'Delete',
        if (rule?['_InstID'] != null) '_InstID': rule!['_InstID']! else if (block) '_InstID': '-1',
        'MacAddr': m,
      });
      return res.accepted ? await verifyBlock(mac, block) : res;
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<CommandResult> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async {
    try {
      return await _apply('qos_speed_lua.lua', {
        'IF_ACTION': 'Apply',
        'IpAddr': ip,
        'DownBandWidth': '${downMbps * 1024}',
        'UpBandWidth': '${upMbps * 1024}',
      });
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig current, WifiConfig next) async {
    try {
      final aps = parseAccessPoints((await _read(_wlanTag)).body);
      var ok = true;
      Future<void> apply(int ap, WifiBandChange c) async {
        if (c.isEmpty) return;
        if (aps[ap] == null) {
          ok = false;
          return;
        }
        final res = await _apply(_wlanTag, {
          'IF_ACTION': 'Apply',
          if (aps[ap]!['_InstID'] != null) '_InstID': aps[ap]!['_InstID']!,
          if (c.ssid != null) 'ESSID': c.ssid!,
          if (c.password != null) 'KeyPassphrase': c.password!,
          if (c.enabled != null) 'Enable': c.enabled! ? '1' : '0',
          if (c.hidden != null) 'ESSIDHideEnable': c.hidden! ? '1' : '0',
        });
        ok = ok && res.accepted;
      }

      await apply(2, WifiBandChange.guest(current, next));
      await apply(5, WifiBandChange.band5(current, next));
      await apply(1, WifiBandChange.band24(current, next));
      return ok;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<CommandResult> setWifiChannel(int channel, {bool is5Ghz = false}) async {
    try {
      final ap = parseAccessPoints((await _read(_wlanTag)).body)[is5Ghz ? 5 : 1];
      if (ap == null) return is5Ghz ? CommandResult.unsupported : CommandResult.failed;
      return await _apply(_wlanTag, {
        'IF_ACTION': 'Apply',
        if (ap['_InstID'] != null) '_InstID': ap['_InstID']!,
        'Channel': '$channel',
        'AutoChannelEnable': '0',
      });
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<bool> reboot() async {
    try {
      final res = await _http.post(
        _uri('/?_type=menuData&_tag=devmgr_restartmgr_lua.lua'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'IF_ACTION=Restart',
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() => _http.close();
}

/// 4. Huawei VDSL Driver (WE Egypt HG630 V2 / HG633 / DG8045)
class HuaweiVdslDriver extends RouterDriver {
  final RouterHttpClient _http = RouterHttpClient();

  HuaweiVdslDriver(super.profile);

  Uri _uri(String path) => Uri.parse('http://${profile.gatewayIp}$path');

  @override
  Future<DriverAuthResult> connect() async {
    try {
      final res = await _http.get(_uri('/'));
      return DriverAuthResult(
        success: res.isOk,
        limited: true,
        message: res.isOk ? 'Connected to Huawei VDSL' : 'Cannot connect to Huawei VDSL',
      );
    } catch (_) {
      return DriverAuthResult(success: false, message: 'Cannot reach ${profile.gatewayIp}');
    }
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() async {
    try {
      final res = await _http.get(_uri('/api/system/HostInfo'));
      final clean = res.body.replaceFirst("while(1); /*", '').replaceAll("*/", '').trim();
      final decoded = jsonDecode(clean);
      if (decoded is List) {
        return decoded.map((e) {
          final mac = (e['MACAddress'] as String? ?? '').toUpperCase();
          final ip = e['IPAddress'] as String? ?? '';
          final host = e['HostName'] as String? ?? '';
          final vendor = OuiLookup.lookupVendor(mac);
          return ConnectedDevice(
            mac: mac,
            ip: ip,
            hostname: host,
            vendor: vendor,
            category: OuiLookup.inferCategory(host, vendor),
            isOnline: e['Active'] == true,
            connectionType: (e['Layer2Interface'] as String? ?? '').contains('WLAN') ? 'Wi-Fi' : 'LAN',
          );
        }).toList();
      }
    } catch (_) {}
    return LocalLanScanner.scanLocalSubnet(profile.gatewayIp);
  }

  @override
  Future<LineStats> fetchLineStats() async => const LineStats(lineType: 'VDSL');

  @override
  Future<WifiConfig> fetchWifiConfig() async => const WifiConfig(loadedFromRouter: false);

  @override
  Future<CommandResult> setDeviceBlocked(String mac, bool block) async => CommandResult.unsupported;

  @override
  Future<CommandResult> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async =>
      CommandResult.unsupported;

  @override
  Future<bool> updateWifiConfig(WifiConfig current, WifiConfig next) async => false;

  @override
  Future<bool> reboot() async {
    try {
      final res = await _http.post(_uri('/api/service/reboot.cgi'), body: '{}');
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() => _http.close();
}

/// 5. Huawei / Brovi 5G & 4G CPE HiLink Driver
class HuaweiHilinkDriver extends RouterDriver {
  final RouterHttpClient _http = RouterHttpClient();
  String _csrfToken = '';

  HuaweiHilinkDriver(super.profile);

  Uri _uri(String path) => Uri.parse('http://${profile.gatewayIp}$path');

  String _extractXml(String xml, String tag) {
    final m = RegExp('<$tag>([^<]*)</$tag>').firstMatch(xml);
    return unescapeXml(m?.group(1)?.trim() ?? '');
  }

  Future<void> _refreshSession() async {
    final res = await _http.get(_uri('/api/webserver/SesTokInfo'));
    final ses = _extractXml(res.body, 'SesInfo');
    final tok = _extractXml(res.body, 'TokInfo');
    if (ses.isNotEmpty) {
      final parts = ses.split('=');
      if (parts.length == 2) _http.setCookie(parts[0], parts[1]);
    }
    if (tok.isNotEmpty) _csrfToken = tok;
  }

  @override
  Future<DriverAuthResult> connect() async {
    try {
      await _refreshSession();
      final passSha = sha256.convert(utf8.encode(profile.password)).toString();
      final passB64 = base64Encode(utf8.encode(passSha));
      final combined = sha256.convert(utf8.encode('${profile.username}$passB64$_csrfToken')).toString();
      final finalPass = base64Encode(utf8.encode(combined));

      final xml = '<?xml version="1.0" encoding="UTF-8"?>'
          '<request>'
          '<Username>${profile.username}</Username>'
          '<Password>$finalPass</Password>'
          '<password_type>4</password_type>'
          '</request>';

      final res = await _http.post(
        _uri('/api/user/login'),
        headers: {
          '__RequestVerificationToken': _csrfToken,
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        },
        body: xml,
      );
      if (res.headers['__requestverificationtoken'] != null) {
        _csrfToken = res.headers['__requestverificationtoken']!;
      }
      final ok = res.body.contains('<response>OK</response>');
      return DriverAuthResult(
        success: ok,
        message: ok ? 'Connected to Huawei 5G HiLink' : 'Login rejected — verify admin password',
      );
    } catch (_) {
      return DriverAuthResult(success: false, message: 'Cannot reach ${profile.gatewayIp}');
    }
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() async {
    try {
      final res = await _http.get(_uri('/api/wlan/host-list'));
      final hosts = RegExp(r'<Host>(.*?)</Host>', dotAll: true).allMatches(res.body);
      final list = <ConnectedDevice>[];
      for (final m in hosts) {
        final block = m.group(1)!;
        final mac = _extractXml(block, 'MacAddress').toUpperCase();
        final ip = _extractXml(block, 'IpAddress');
        final host = _extractXml(block, 'HostName');
        final vendor = OuiLookup.lookupVendor(mac);
        list.add(ConnectedDevice(
          mac: mac,
          ip: ip,
          hostname: host,
          vendor: vendor,
          category: OuiLookup.inferCategory(host, vendor),
          isOnline: true,
          connectionType: 'Wi-Fi',
        ));
      }
      if (list.isNotEmpty) return list;
    } catch (_) {}
    return LocalLanScanner.scanLocalSubnet(profile.gatewayIp);
  }

  @override
  Future<LineStats> fetchLineStats() async {
    try {
      final res = await _http.get(_uri('/api/device/signal'));
      if (!res.isOk) return const LineStats(lineType: '5G');
      int? parseDb(String tag) {
        final v = _extractXml(res.body, tag).replaceAll(RegExp(r'[^-\d]'), '');
        return int.tryParse(v);
      }

      final band = _extractXml(res.body, 'band');
      final cellId = _extractXml(res.body, 'cell_id');
      return LineStats(
        lineType: '5G',
        rsrpDbm: parseDb('nrrsrp') ?? parseDb('rsrp'),
        rsrqDb: parseDb('nrrsrq') ?? parseDb('rsrq'),
        sinrDb: parseDb('nrsinr') ?? parseDb('sinr'),
        cellBand: band.isNotEmpty ? 'n$band' : null,
        cellId: cellId.isNotEmpty ? cellId : null,
      );
    } catch (_) {
      return const LineStats(lineType: '5G');
    }
  }

  @override
  Future<WifiConfig> fetchWifiConfig() async {
    try {
      final res = await _http.get(_uri('/api/wlan/basic-settings'));
      if (!res.isOk) return const WifiConfig(loadedFromRouter: false);
      final ssid = _extractXml(res.body, 'WifiSsid');
      final pass = _extractXml(res.body, 'WifiWpapsk');
      if (ssid.isEmpty) return const WifiConfig(loadedFromRouter: false);
      return WifiConfig(
        loadedFromRouter: true,
        ssid24: ssid,
        password24: pass.isNotEmpty ? pass : null,
        enabled24: _extractXml(res.body, 'WifiEnable') != '0',
        hidden24: _extractXml(res.body, 'WifiHide') == '1',
      );
    } catch (_) {
      return const WifiConfig(loadedFromRouter: false);
    }
  }

  @override
  Future<List<RouterSms>> fetchSms() async {
    try {
      await _refreshSession();
      final res = await _http.post(
        _uri('/api/sms/sms-list'),
        headers: {'__RequestVerificationToken': _csrfToken},
        body: '<?xml version="1.0" encoding="UTF-8"?><request><PageIndex>1</PageIndex><ReadCount>10</ReadCount><BoxType>1</BoxType><SortType>0</SortType><Ascending>0</Ascending><UnreadPreferred>0</UnreadPreferred></request>',
      );
      final msgs = RegExp(r'<Message>(.*?)</Message>', dotAll: true).allMatches(res.body);
      return msgs.map((m) {
        final b = m.group(1)!;
        return RouterSms(
          id: _extractXml(b, 'Index'),
          sender: _extractXml(b, 'Phone'),
          content: _extractXml(b, 'Content'),
          date: _extractXml(b, 'Date'),
          unread: _extractXml(b, 'Smstat') == '0',
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  static const _macPath = '/api/wlan/multi-macfilter-settings';

  Future<bool> _postXml(String path, String inner) async {
    await _refreshSession();
    final res = await _http.post(_uri(path),
        headers: {'__RequestVerificationToken': _csrfToken},
        body: '<?xml version="1.0" encoding="UTF-8"?><request>$inner</request>');
    return res.body.contains('<response>OK</response>');
  }

  /// Per-SSID filter blocks: status (0 off, 1 whitelist, 2 blacklist) + MACs.
  static List<({String index, int status, List<String> macs})> parseMacFilter(String xml) => [
        for (final m in RegExp(r'<Ssid>(.*?)</Ssid>', dotAll: true).allMatches(xml))
          (
            index: RegExp(r'<Index>(\d+)</Index>').firstMatch(m.group(1)!)?.group(1) ?? '0',
            status: int.tryParse(
                    RegExp(r'<WifiMacFilterStatus>(\d+)').firstMatch(m.group(1)!)?.group(1) ?? '') ??
                0,
            macs: extractMacs(m.group(1)!).toList(),
          ),
      ];

  /// Rewrites the whole filter with [mac] added or removed, keeping every
  /// other blocked device. Null when the change would be unsafe or not fit.
  static String? buildMacFilter(
      List<({String index, int status, List<String> macs})> current, String mac, bool block) {
    final blocks = current.isEmpty ? [(index: '0', status: 0, macs: <String>[])] : current;
    if (blocks.any((b) => b.status == 1)) return null;
    final out = StringBuffer('<Ssids>');
    for (final b in blocks) {
      final macs = [...(b.status == 2 ? b.macs : const <String>[])]..remove(mac);
      if (block) macs.add(mac);
      if (macs.length > 10) return null;
      out.write('<Ssid><Index>${b.index}</Index><WifiMacFilterStatus>${macs.isEmpty ? 0 : 2}</WifiMacFilterStatus>');
      for (var i = 0; i < 10; i++) {
        out.write('<WifiMacFilterMac$i>${i < macs.length ? macs[i] : ''}</WifiMacFilterMac$i>');
      }
      out.write('</Ssid>');
    }
    out.write('</Ssids>');
    return out.toString();
  }

  @override
  Future<Set<String>?> fetchBlockedMacs() async {
    try {
      final res = await _http.get(_uri(_macPath));
      if (!res.isOk || res.body.contains('<error>')) return null;
      final blocks = parseMacFilter(res.body);
      if (blocks.isEmpty || blocks.any((b) => b.status == 1)) return null;
      return blocks.where((b) => b.status == 2).expand((b) => b.macs).toSet();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<CommandResult> setDeviceBlocked(String mac, bool block) async {
    try {
      final res = await _http.get(_uri(_macPath));
      // Without the current list a write would erase other blocked devices.
      if (!res.isOk || res.body.contains('<error>')) return CommandResult.failed;
      final xml = buildMacFilter(parseMacFilter(res.body), normalizeMac(mac), block);
      if (xml == null || !await _postXml(_macPath, xml)) return CommandResult.failed;
      return await verifyBlock(mac, block);
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<CommandResult> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async =>
      CommandResult.unsupported;

  @override
  Future<bool> updateWifiConfig(WifiConfig current, WifiConfig next) async {
    final c = WifiBandChange.band24(current, next);
    if (c.isEmpty) return true;
    try {
      return await _postXml(
          '/api/wlan/basic-settings',
          '<WifiSsid>${escapeXml(next.ssid24 ?? '')}</WifiSsid>'
          '${next.password24 != null ? '<WifiWpapsk>${escapeXml(next.password24!)}</WifiWpapsk>' : ''}'
          '<WifiHide>${next.hidden24 ? 1 : 0}</WifiHide>'
          '<WifiEnable>${next.enabled24 ? 1 : 0}</WifiEnable>');
    } catch (_) {
      return false;
    }
  }

  @override
  Future<CommandResult> setWifiChannel(int channel, {bool is5Ghz = false}) async {
    if (is5Ghz) return CommandResult.unsupported;
    try {
      final ok = await _postXml('/api/wlan/basic-settings',
          '<WifiChannel>$channel</WifiChannel><WifiAutoChannel>0</WifiAutoChannel>');
      if (!ok) return CommandResult.failed;
      final shown = _extractXml((await _http.get(_uri('/api/wlan/basic-settings'))).body, 'WifiChannel');
      if (shown.isEmpty) return CommandResult.sent;
      return shown == '$channel' ? CommandResult.confirmed : CommandResult.failed;
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<bool> reboot() async {
    try {
      await _refreshSession();
      final res = await _http.post(
        _uri('/api/device/control'),
        headers: {'__RequestVerificationToken': _csrfToken},
        body: '<?xml version="1.0" encoding="UTF-8"?><request><Control>1</Control></request>',
      );
      return res.body.contains('OK');
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() => _http.close();
}

/// 6. ZTE 5G CPE Driver (MC801A / MC888)
class Zte5gDriver extends RouterDriver {
  final RouterHttpClient _http = RouterHttpClient();

  Zte5gDriver(super.profile);

  Uri _uri(String path) => Uri.parse('http://${profile.gatewayIp}$path');

  @override
  Future<DriverAuthResult> connect() async {
    try {
      final passB64 = base64Encode(utf8.encode(profile.password));
      final res = await _http.post(
        _uri('/goform/goform_set_cmd_process'),
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Referer': 'http://${profile.gatewayIp}/index.html',
        },
        body: 'isTest=false&goformId=LOGIN&password=${Uri.encodeComponent(passB64)}',
      );
      final ok = res.isOk && res.body.contains('"result":"0"');
      return DriverAuthResult(
        success: ok,
        message: ok ? 'Connected to ZTE 5G CPE' : 'ZTE 5G login failed',
      );
    } catch (_) {
      return DriverAuthResult(success: false, message: 'Cannot reach ${profile.gatewayIp}');
    }
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() async {
    try {
      final res = await _http.get(
        _uri('/goform/goform_get_cmd_process?isTest=false&cmd=station_list&multi_data=1'),
        headers: {'Referer': 'http://${profile.gatewayIp}/index.html'},
      );
      final decoded = jsonDecode(res.body);
      final stations = decoded['station_list'] as List? ?? [];
      if (stations.isNotEmpty) {
        return stations.map((s) {
          final mac = (s['mac_addr'] as String? ?? '').toUpperCase();
          final ip = s['ip_addr'] as String? ?? '';
          final host = s['hostname'] as String? ?? '';
          final vendor = OuiLookup.lookupVendor(mac);
          return ConnectedDevice(
            mac: mac,
            ip: ip,
            hostname: host,
            vendor: vendor,
            category: OuiLookup.inferCategory(host, vendor),
            isOnline: true,
            connectionType: 'Wi-Fi',
          );
        }).toList();
      }
    } catch (_) {}
    return LocalLanScanner.scanLocalSubnet(profile.gatewayIp);
  }

  @override
  Future<LineStats> fetchLineStats() async {
    try {
      final res = await _http.get(
        _uri('/goform/goform_get_cmd_process?isTest=false&cmd=nr5g_rsrp,nr5g_rsrq,nr5g_snr,nr5g_action_band,network_type&multi_data=1'),
        headers: {'Referer': 'http://${profile.gatewayIp}/index.html'},
      );
      if (!res.isOk) return const LineStats(lineType: '5G');
      final d = jsonDecode(res.body);
      return LineStats(
        lineType: '5G',
        rsrpDbm: int.tryParse('${d['nr5g_rsrp']}'),
        rsrqDb: int.tryParse('${d['nr5g_rsrq']}'),
        sinrDb: int.tryParse('${d['nr5g_snr']}'),
        cellBand: (d['nr5g_action_band'] as String?)?.isNotEmpty == true ? '${d['nr5g_action_band']}' : null,
        networkMode: (d['network_type'] as String?)?.isNotEmpty == true ? '${d['network_type']}' : null,
      );
    } catch (_) {
      return const LineStats(lineType: '5G');
    }
  }

  @override
  Future<WifiConfig> fetchWifiConfig() async {
    try {
      final res = await _http.get(
        _uri('/goform/goform_get_cmd_process?isTest=false&cmd=SSID1,WPAPSK1_encode,m_SSID2,m_WPAPSK1_encode&multi_data=1'),
        headers: {'Referer': 'http://${profile.gatewayIp}/index.html'},
      );
      if (!res.isOk) return const WifiConfig(loadedFromRouter: false);
      final d = jsonDecode(res.body);
      final ssid = d['SSID1'] as String?;
      if (ssid == null || ssid.isEmpty) return const WifiConfig(loadedFromRouter: false);
      String? decodeOpt(dynamic raw) {
        if (raw is! String || raw.isEmpty) return null;
        try {
          return utf8.decode(base64Decode(raw));
        } catch (_) {
          return raw;
        }
      }

      return WifiConfig(
        loadedFromRouter: true,
        ssid24: ssid,
        password24: decodeOpt(d['WPAPSK1_encode']),
        enabled24: true,
        ssid5: (d['m_SSID2'] as String?)?.isNotEmpty == true ? d['m_SSID2'] as String : null,
        password5: decodeOpt(d['m_WPAPSK1_encode']),
        enabled5: (d['m_SSID2'] as String?)?.isNotEmpty == true,
      );
    } catch (_) {
      return const WifiConfig(loadedFromRouter: false);
    }
  }

  Future<RouterHttpResponse> _goform(Map<String, String> fields) => _http.post(
        _uri('/goform/goform_set_cmd_process'),
        headers: {..._formHeader, 'Referer': 'http://${profile.gatewayIp}/index.html'},
        body: _form({'isTest': 'false', ...fields}),
      );

  static bool _success(RouterHttpResponse r) => r.isOk && r.body.contains('"result":"success"');

  Future<({String mode, Set<String> macs})?> _acl() async {
    final res = await _http.get(
      _uri('/goform/goform_get_cmd_process?isTest=false&cmd=ACL_mode,wifi_mac_black_list&multi_data=1'),
      headers: {'Referer': 'http://${profile.gatewayIp}/index.html'},
    );
    if (!res.isOk) return null;
    final d = jsonDecode(res.body);
    if (d is! Map || !d.containsKey('wifi_mac_black_list')) return null;
    return (mode: '${d['ACL_mode'] ?? ''}', macs: extractMacs('${d['wifi_mac_black_list']}'));
  }

  @override
  Future<Set<String>?> fetchBlockedMacs() async {
    try {
      final acl = await _acl();
      if (acl == null || acl.mode == '1') return null;
      return acl.mode == '0' ? <String>{} : acl.macs;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<CommandResult> setDeviceBlocked(String mac, bool block) async {
    try {
      final acl = await _acl();
      // Unreadable list or whitelist mode: writing would affect other devices.
      if (acl == null || acl.mode == '1') return CommandResult.failed;
      final macs = {...acl.macs}..remove(normalizeMac(mac));
      if (block) macs.add(normalizeMac(mac));
      final res = await _goform({
        'goformId': 'WIFI_MAC_FILTER',
        'ACL_mode': macs.isEmpty ? '0' : '2',
        'macFilteringMode': macs.isEmpty ? '0' : '2',
        'wifi_mac_black_list': macs.map((m) => '$m;').join(),
      });
      return _success(res) ? await verifyBlock(mac, block) : CommandResult.failed;
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<CommandResult> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async =>
      CommandResult.unsupported;

  @override
  Future<bool> updateWifiConfig(WifiConfig current, WifiConfig next) async {
    try {
      var ok = true;
      final c5 = WifiBandChange.band5(current, next);
      if (!c5.isEmpty) {
        ok = _success(await _goform({
          'goformId': 'SET_WIFI_SSID2_SETTINGS',
          'm_ssid_enable': next.enabled5 ? '1' : '0',
          'm_SSID': next.ssid5 ?? '',
          if (next.password5 != null) 'm_WPAPSK1': base64Encode(utf8.encode(next.password5!)),
        }));
      }
      final c = WifiBandChange.band24(current, next);
      if (!c.isEmpty) {
        final res = await _goform({
          'goformId': 'SET_WIFI_INFO',
          'ssid': next.ssid24 ?? '',
          'broadcastSsidEnabled': next.hidden24 ? '1' : '0',
          if (next.password24 != null) 'WPAPSK1': next.password24!,
          'security_mode': 'WPA2PSK',
          'cipher': '1',
          'show_qrcode_flag': '0',
        });
        ok = _success(res) && ok;
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<CommandResult> setWifiChannel(int channel, {bool is5Ghz = false}) async {
    try {
      final res = await _goform({'goformId': 'SET_WIFI_INFO', is5Ghz ? 'm_channel' : 'channel': '$channel'});
      return _success(res) ? CommandResult.sent : CommandResult.failed;
    } catch (_) {
      return CommandResult.failed;
    }
  }

  @override
  Future<bool> reboot() async {
    try {
      final res = await _http.post(
        _uri('/goform/goform_set_cmd_process'),
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Referer': 'http://${profile.gatewayIp}/index.html',
        },
        body: 'isTest=false&goformId=REBOOT_DEVICE',
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() => _http.close();
}

/// 7. TP-Link Driver (LAN discovery + Admin Panel fallback; write APIs not yet implemented)
class TpLinkDriver extends RouterDriver {
  final RouterHttpClient _http = RouterHttpClient();

  TpLinkDriver(super.profile);

  @override
  Future<DriverAuthResult> connect() async {
    try {
      final res = await _http.get(Uri.parse('http://${profile.gatewayIp}/'));
      return DriverAuthResult(
        success: res.isOk,
        limited: true,
        message: res.isOk ? 'Connected to TP-Link Router' : 'Cannot reach TP-Link router',
      );
    } catch (_) {
      return DriverAuthResult(success: false, message: 'Cannot reach ${profile.gatewayIp}');
    }
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() => LocalLanScanner.scanLocalSubnet(profile.gatewayIp);

  @override
  Future<LineStats> fetchLineStats() async => const LineStats(lineType: 'VDSL');

  @override
  Future<WifiConfig> fetchWifiConfig() async => const WifiConfig(loadedFromRouter: false);

  @override
  Future<CommandResult> setDeviceBlocked(String mac, bool block) async => CommandResult.unsupported;

  @override
  Future<CommandResult> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async =>
      CommandResult.unsupported;

  @override
  Future<bool> updateWifiConfig(WifiConfig current, WifiConfig next) async => false;

  @override
  Future<bool> reboot() async => false;

  @override
  void dispose() => _http.close();
}

/// 8. Universal LAN Scanner Driver (Works on ANY router without credentials)
class GenericLanDriver extends RouterDriver {
  GenericLanDriver(super.profile);

  @override
  Future<DriverAuthResult> connect() async {
    return DriverAuthResult(success: true, limited: true, message: 'LAN Scanner ready on ${profile.gatewayIp}');
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() => LocalLanScanner.scanLocalSubnet(profile.gatewayIp);

  @override
  Future<LineStats> fetchLineStats() async => const LineStats(lineType: 'LAN');

  @override
  Future<WifiConfig> fetchWifiConfig() async => const WifiConfig(loadedFromRouter: false);

  @override
  Future<CommandResult> setDeviceBlocked(String mac, bool block) async => CommandResult.unsupported;

  @override
  Future<CommandResult> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async =>
      CommandResult.unsupported;

  @override
  Future<bool> updateWifiConfig(WifiConfig current, WifiConfig next) async => false;

  @override
  Future<bool> reboot() async => false;
}

/// Explicit Demo Mode Driver (ONLY used when the user deliberately chooses Demo Mode)
class DemoRouterDriver extends RouterDriver {
  final Random _rng = Random();
  late List<ConnectedDevice> _devices;
  late WifiConfig _wifi;

  DemoRouterDriver(super.profile) {
    _wifi = const WifiConfig(
      loadedFromRouter: true,
      ssid24: 'Demo_Home_WiFi',
      password24: 'DemoPass2026',
      enabled24: true,
      ssid5: 'Demo_Home_5G',
      password5: 'DemoPass2026',
      enabled5: true,
      guestSsid: 'Demo_Guest',
      guestPassword: 'Guest2026',
      guestEnabled: true,
    );

    _devices = [
      const ConnectedDevice(
        mac: 'A4:83:E7:2B:91:04',
        ip: '192.168.100.12',
        hostname: 'iPhone-Demo',
        customName: 'موبايل تجريبي',
        vendor: 'Apple',
        category: DeviceCategory.phone,
        isOnline: true,
        isTrusted: true,
        currentDownMbps: 18.4,
        currentUpMbps: 4.2,
        connectionType: 'Wi-Fi 5GHz',
      ),
      const ConnectedDevice(
        mac: '70:9E:29:44:C1:88',
        ip: '192.168.100.18',
        hostname: 'PlayStation-5',
        customName: 'PlayStation 5',
        vendor: 'Sony PlayStation',
        category: DeviceCategory.console,
        isOnline: true,
        isTrusted: true,
        downloadLimitMbps: 30,
        uploadLimitMbps: 10,
        currentDownMbps: 24.1,
        currentUpMbps: 2.5,
        connectionType: 'LAN',
      ),
      const ConnectedDevice(
        mac: '28:6C:07:AB:49:DE',
        ip: '192.168.100.44',
        hostname: 'Redmi-Unknown',
        vendor: 'Xiaomi',
        category: DeviceCategory.phone,
        isOnline: true,
        isTrusted: false,
        currentDownMbps: 9.2,
        currentUpMbps: 1.1,
        connectionType: 'Wi-Fi 2.4GHz',
      ),
      const ConnectedDevice(
        mac: 'A8:23:FE:10:7C:52',
        ip: '192.168.100.23',
        hostname: 'LGwebOSTV',
        vendor: 'LG Smart TV',
        category: DeviceCategory.tv,
        currentDownMbps: 12.7,
        currentUpMbps: 0.4,
        connectionType: 'Wi-Fi 5GHz',
      ),
      const ConnectedDevice(
        mac: '3C:A9:F4:5D:20:9B',
        ip: '192.168.100.31',
        hostname: 'DESKTOP-DEMO',
        vendor: 'Intel',
        category: DeviceCategory.laptop,
        currentDownMbps: 3.1,
        currentUpMbps: 0.9,
        connectionType: 'Wi-Fi 5GHz',
      ),
    ];
  }

  @override
  Future<DriverAuthResult> connect() async {
    return const DriverAuthResult(success: true, message: 'Demo Mode');
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() async {
    _devices = _devices.map((d) {
      if (d.isBlocked || !d.isOnline) {
        return d.copyWith(currentDownMbps: 0, currentUpMbps: 0);
      }
      final base = d.currentDownMbps ?? 5.0;
      final nextDown = (base + (_rng.nextDouble() - 0.5) * 2.0).clamp(0.5, 40.0);
      return d.copyWith(currentDownMbps: double.parse(nextDown.toStringAsFixed(1)));
    }).toList();
    return List.unmodifiable(_devices);
  }

  @override
  Future<LineStats> fetchLineStats() async => const LineStats(
        lineType: 'FTTH',
        uptime: '4d 12h',
        wanIp: '198.51.100.10',
        firmwareVersion: 'Demo Firmware',
        opticalRxDbm: -18.2,
        opticalTxDbm: 2.3,
        ontTempC: 44.0,
        gponState: 'O5 (Demo)',
      );

  @override
  Future<WifiConfig> fetchWifiConfig() async => _wifi;

  @override
  Future<Set<String>?> fetchBlockedMacs() async =>
      _devices.where((d) => d.isBlocked).map((d) => d.mac).toSet();

  @override
  Future<CommandResult> setDeviceBlocked(String mac, bool block) async {
    _devices = _devices.map((d) => d.mac == mac ? d.copyWith(isBlocked: block) : d).toList();
    return CommandResult.confirmed;
  }

  @override
  Future<CommandResult> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async {
    _devices = _devices
        .map((d) => d.mac == mac ? d.copyWith(downloadLimitMbps: downMbps, uploadLimitMbps: upMbps) : d)
        .toList();
    return CommandResult.confirmed;
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig current, WifiConfig next) async {
    _wifi = next.copyWith(loadedFromRouter: true);
    return true;
  }

  @override
  Future<CommandResult> setWifiChannel(int channel, {bool is5Ghz = false}) async => CommandResult.confirmed;

  @override
  Future<bool> reboot() async => true;
}
