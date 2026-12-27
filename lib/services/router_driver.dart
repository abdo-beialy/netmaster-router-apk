import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:network_info_plus/network_info_plus.dart';

import '../models/router_models.dart';
import 'device_naming.dart';
import 'oui_lookup.dart';
import 'router_http.dart';

class DriverAuthResult {
  final bool success;
  final String message;

  const DriverAuthResult({required this.success, required this.message});
}

abstract class RouterDriver {
  final RouterProfile profile;

  RouterDriver(this.profile);

  RouterCapabilities get capabilities => profile.type.capabilities;

  Future<DriverAuthResult> connect();
  Future<List<ConnectedDevice>> fetchDevices();
  Future<LineStats> fetchLineStats();
  Future<WifiConfig> fetchWifiConfig();
  Future<List<RouterSms>> fetchSms() async => [];
  Future<bool> setDeviceBlocked(String mac, bool block);
  Future<bool> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps);
  Future<bool> updateWifiConfig(WifiConfig config);
  Future<bool> setWifiChannel(int channel, {bool is5Ghz = false}) async => false;
  Future<bool> reboot();
  void dispose() {}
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

  /// Auto-detects the local gateway IP and fingerprints the router brand/model
  static Future<({String gatewayIp, RouterType detectedType, String banner})> autoDetectRouter() async {
    String? gw;
    try {
      final info = NetworkInfo();
      gw = await info.getWifiGatewayIP();
    } catch (_) {}

    final candidates = <String>[
      if (gw != null && gw.isNotEmpty) gw,
      '192.168.100.1',
      '192.168.1.1',
      '192.168.8.1',
      '192.168.0.1',
    ].toSet().toList();

    final http = RouterHttpClient(timeout: const Duration(seconds: 2));
    try {
      for (final ip in candidates) {
        try {
          final res = await http.get(Uri.parse('http://$ip/'), timeout: const Duration(seconds: 2));
          final body = res.body.toLowerCase();
          final headers = res.headers.values.join(' ').toLowerCase();
          final combined = '$body $headers';

          if (combined.contains('eg8145') ||
              combined.contains('hg8245') ||
              combined.contains('getrandcount.asp') ||
              combined.contains('ont')) {
            return (gatewayIp: ip, detectedType: RouterType.huaweiEg8145v5Ftth, banner: 'Huawei EG8145V5');
          }
          if (combined.contains('znid') || combined.contains('zhone') || combined.contains('dzs') || combined.contains('dasan')) {
            return (gatewayIp: ip, detectedType: RouterType.dzsZnidFtth, banner: 'DZS ZNID GPON');
          }
          if (combined.contains('hilink') || combined.contains('mobilewifi') || combined.contains('sestokinfo')) {
            return (gatewayIp: ip, detectedType: RouterType.huawei5gHilink, banner: 'Huawei 5G CPE');
          }
          if (combined.contains('mc801') || combined.contains('mc888') || combined.contains('goform_get_cmd_process')) {
            return (gatewayIp: ip, detectedType: RouterType.zte5gCpe, banner: 'ZTE 5G CPE');
          }
          if (combined.contains('h168n') || combined.contains('h188a') || combined.contains('zxhn') || combined.contains('zte')) {
            return (gatewayIp: ip, detectedType: RouterType.zteVdsl, banner: 'ZTE ZXHN H168N / H188A');
          }
          if (combined.contains('hg630') || combined.contains('hg633') || combined.contains('dg8045') || combined.contains('huawei')) {
            return (gatewayIp: ip, detectedType: RouterType.huaweiVdsl, banner: 'Huawei HG630 / DG8045');
          }
          if (combined.contains('tp-link') || combined.contains('archer') || combined.contains('vn020')) {
            return (gatewayIp: ip, detectedType: RouterType.tpLink, banner: 'TP-Link');
          }
          if (res.isOk) {
            return (gatewayIp: ip, detectedType: RouterType.genericLan, banner: 'Router ($ip)');
          }
        } catch (_) {}
      }
    } finally {
      http.close();
    }

    return (
      gatewayIp: gw ?? '192.168.100.1',
      detectedType: RouterType.genericLan,
      banner: 'Router (${gw ?? '192.168.100.1'})',
    );
  }
}

/// Real local subnet scanner that discovers phones, TVs, consoles, and laptops on Android
/// using fast batched ICMP ping + `ip neigh` / ARP table lookup (excluding the router gateway).
class LocalLanScanner {
  static Future<List<ConnectedDevice>> scanLocalSubnet(String gatewayIp) async {
    final ipToMac = <String, String>{};
    final aliveIps = <String>{};

    // 1. Fast batched ICMP ping sweep across common DHCP range (.2..254)
    final parts = gatewayIp.split('.');
    if (parts.length == 4) {
      final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
      const batchSize = 32;
      for (var start = 2; start <= 254; start += batchSize) {
        final end = (start + batchSize - 1).clamp(2, 254);
        final batch = <Future<void>>[];
        for (var i = start; i <= end; i++) {
          final ip = '$prefix.$i';
          if (ip == gatewayIp) continue;
          batch.add(_pingHost(ip).then((alive) {
            if (alive) aliveIps.add(ip);
          }));
        }
        await Future.wait(batch);
      }
    }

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
    final devices = <ConnectedDevice>[];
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
    // Resolve real names in parallel (reverse DNS + mDNS + NetBIOS),
    // Arabic vendor label when nothing answers.
    devices.addAll(await Future.wait(raw.map(DeviceNaming.enrich)));

    return devices;
  }

  static Future<bool> _pingHost(String ip) async {
    try {
      final res = await Process.run('ping', ['-c', '1', '-W', '1', ip]).timeout(const Duration(milliseconds: 1200));
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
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
          .map((v) => v.group(1)!.replaceAll(r'\x2e', '.').replaceAll(r'\x2f', '/'))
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

  Map<String, String>? _rowForBand(List<Map<String, String>> rows, bool is5Ghz) {
    for (final r in rows) {
      final ch = int.tryParse(r['Channel'] ?? '') ?? 0;
      if (is5Ghz ? ch > 14 : (ch >= 1 && ch <= 14)) return r;
    }
    return rows.isEmpty ? null : (is5Ghz && rows.length > 1 ? rows[1] : rows.first);
  }

  @override
  Future<bool> setWifiChannel(int channel, {bool is5Ghz = false}) async {
    try {
      final row = _rowForBand(await _wlanRows(), is5Ghz);
      final domain = row?['domain'] ?? row?['Domain'];
      if (domain == null || domain.isEmpty) return false;
      _randToken = await _fetchToken();
      final res = await _http.post(
        _uri('/set.cgi?x=${Uri.encodeComponent(domain)}&RequestFile=html/amp/wlaninfo/wlaninfo.asp'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'x.Channel=$channel&x.AutoChannelEnable=0&x.X_HW_Token=${Uri.encodeComponent(_randToken)}',
      );
      if (!res.isOk) return false;
      // Verify by re-reading: only claim success if the router reports the new channel.
      final after = _rowForBand(await _wlanRows(), is5Ghz);
      return int.tryParse(after?['Channel'] ?? '') == channel;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() async {
    try {
      final res = await _http.get(_uri('/html/bbsp/common/GetLanUserDevInfo.asp'));
      final matches = RegExp(r'new\s+USERDevice\(([^)]+)\)', caseSensitive: false).allMatches(res.body);
      final list = <ConnectedDevice>[];
      for (final m in matches) {
        final fields = m.group(1)!.split(',').map((s) => s.replaceAll('"', '').replaceAll("'", '').trim()).toList();
        if (fields.length >= 6) {
          final ip = fields[1];
          final mac = fields[2].toUpperCase();
          final portType = fields[3];
          final host = fields.length > 9 ? fields[9] : '';
          final online = fields[5].toLowerCase() == 'online';
          final vendor = OuiLookup.lookupVendor(mac);
          list.add(ConnectedDevice(
            mac: mac,
            ip: ip,
            hostname: host.isNotEmpty ? host : vendor,
            vendor: vendor,
            category: OuiLookup.inferCategory(host, vendor),
            isOnline: online,
            connectionType: portType.toUpperCase().contains('WIFI') ? 'Wi-Fi' : 'LAN',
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
      final rows = parseStWlanRows(res.body);
      final pskMatches = RegExp(r'new\s+stPreSharedKey\([^,]+,"([^"]+)"', caseSensitive: false).allMatches(res.body).toList();
      final row24 = _rowForBand(rows, false);
      final row5 = rows.length > 1 ? _rowForBand(rows, true) : null;
      final ssid24 = row24?['ssid'] ?? row24?['SSID'];
      if (ssid24 == null || ssid24.isEmpty) return const WifiConfig(loadedFromRouter: false);
      return WifiConfig(
        loadedFromRouter: true,
        ssid24: ssid24,
        password24: pskMatches.isNotEmpty ? pskMatches.first.group(1) : null,
        enabled24: (row24?['enable'] ?? '1') == '1',
        ssid5: row5?['ssid'] ?? row5?['SSID'],
        password5: pskMatches.length > 1 ? pskMatches[1].group(1) : null,
        enabled5: row5 != null && (row5['enable'] ?? '1') == '1',
      );
    } catch (_) {
      return const WifiConfig(loadedFromRouter: false);
    }
  }

  @override
  Future<bool> setDeviceBlocked(String mac, bool block) async {
    try {
      final path = block
          ? '/html/bbsp/macfilter/add.cgi?x=InternetGatewayDevice.X_HW_Security.MacFilter&RequestFile=html/bbsp/macfilter/macfilter.asp'
          : '/html/bbsp/macfilter/del.cgi?RequestFile=html/bbsp/macfilter/macfilter.asp';
      final res = await _http.post(
        _uri(path),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'x.SourceMACAddress=${Uri.encodeComponent(mac)}&x.X_HW_Token=${Uri.encodeComponent(_randToken)}',
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async {
    try {
      final res = await _http.post(
        _uri('/html/bbsp/qossmart/set.cgi?RequestFile=html/bbsp/qossmart/qossmart.asp'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'x.SourceIP=$ip&x.DownRate=${downMbps * 1024}&x.UpRate=${upMbps * 1024}&x.X_HW_Token=${Uri.encodeComponent(_randToken)}',
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async {
    if (config.ssid24 == null || config.password24 == null) return false;
    try {
      final rows = await _wlanRows();
      final row24 = _rowForBand(rows, false);
      final domain = row24?['domain'] ?? row24?['Domain'];
      if (domain == null || domain.isEmpty) return false;
      _randToken = await _fetchToken();
      final res = await _http.post(
        _uri('/set.cgi?x=${Uri.encodeComponent(domain)}&RequestFile=html/amp/wlanbasic/WlanBasic.asp'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'x.SSID=${Uri.encodeComponent(config.ssid24!)}'
            '&x.PreSharedKey=${Uri.encodeComponent(config.password24!)}'
            '&x.Enable=${config.enabled24 ? 1 : 0}'
            '&x.X_HW_Token=${Uri.encodeComponent(_randToken)}',
      );
      return res.isOk;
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
    return WifiConfig(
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
    final attempts = <(String, String, String)>[
      ('/api/login', 'application/json', '{"username":"$user","password":"$pass"}'),
      ('/api/auth/login', 'application/json', '{"username":"$user","password":"$pass"}'),
      ('/cgi-bin/login.cgi', 'application/x-www-form-urlencoded',
          'username=${Uri.encodeComponent(user)}&password=${Uri.encodeComponent(pass)}'),
      ('/login.json', 'application/json', '{"user":"$user","pass":"$pass"}'),
      ('/GponForm/LoginForm', 'application/x-www-form-urlencoded',
          'XWebPageName=index&username=${Uri.encodeComponent(user)}&password=${Uri.encodeComponent(pass)}'),
      ('/login.cgi', 'application/x-www-form-urlencoded',
          'username=${Uri.encodeComponent(user)}&password=${Uri.encodeComponent(pass)}'),
    ];
    for (final (path, type, body) in attempts) {
      try {
        final res = await _http.post(_uri(path),
            headers: {'Content-Type': type, 'Referer': '$_scheme://${profile.gatewayIp}/'},
            body: body, timeout: const Duration(seconds: 4));
        final lower = res.body.toLowerCase();
        final rejected = lower.contains('incorrect') || lower.contains('invalid') ||
            lower.contains('login fail') || lower.contains('wrong password') ||
            lower.contains('"success":false') || lower.contains('"result":false');
        if (res.isOk && !rejected && _http.cookieHeader.isNotEmpty) return true;
        if (res.isOk && !rejected && (lower.contains('success') || lower.contains('token') || lower.contains('session'))) {
          final tokenM = RegExp(r'"(?:token|sessionId|session)"\s*:\s*"([^"]+)"').firstMatch(res.body);
          if (tokenM != null) _authHeaders = {'Authorization': 'Bearer ${tokenM.group(1)}'};
          return true;
        }
      } catch (_) {}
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
        return DriverAuthResult(success: true, message: 'Router reachable, probing data endpoints ($_scheme)');
      }

      return DriverAuthResult(
        success: false,
        message: 'Login failed ($_scheme://${profile.gatewayIp} HTTP ${probe.statusCode})',
      );
    } catch (e) {
      return DriverAuthResult(success: false, message: 'Cannot reach ${profile.gatewayIp} ($e)');
    }
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() async {
    for (final endpoint in dhcpEndpoints) {
      try {
        final res = await _http.get(_uri(endpoint),
            headers: _headersFor('GET', endpoint), timeout: const Duration(seconds: 4));
        if (!res.isOk || _looksLikeLoginPage(res.body)) continue;
        final list = parseDhcpBody(res.body);
        if (list.isNotEmpty) return await Future.wait(list.map(DeviceNaming.enrich));
      } catch (_) {}
    }
    return LocalLanScanner.scanLocalSubnet(profile.gatewayIp);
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
    // Make sure we attempted login at least once (JS firmware has no form).
    if (_authHeaders.isEmpty && _digestChallenge == null) {
      try {
        _scheme = await _http.detectScheme(profile.gatewayIp);
        await _tryJsonLogin();
      } catch (_) {}
    }
    for (final endpoint in wifiEndpoints) {
      for (final headers in [_headersFor('GET', endpoint), _basicAuth]) {
        try {
          final res = await _http.get(_uri(endpoint), headers: headers,
              timeout: const Duration(seconds: 4));
          if (!res.isOk || _looksLikeLoginPage(res.body)) continue;
          final parsed = parseWifiBody(res.body);
          if (parsed != null) return parsed;
        } catch (_) {}
      }
    }
    return const WifiConfig(loadedFromRouter: false);
  }

  @override
  Future<bool> setDeviceBlocked(String mac, bool block) async {
    try {
      final res = await _http.get(
        _uri('/wlmacflt.cmd?action=${block ? 'add' : 'remove'}&wlFltMacAddr=${Uri.encodeComponent(mac)}'),
        headers: _headersFor('GET', '/wlmacflt.cmd'),
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async {
    try {
      final res = await _http.post(
        _uri('/qoscls.cmd'),
        headers: {..._headersFor('POST', '/qoscls.cmd'), 'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'action=add&srcIp=$ip&rateDown=${downMbps * 1024}&rateUp=${upMbps * 1024}',
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async {
    if (config.ssid24 == null || config.password24 == null) return false;
    try {
      final res = await _http.post(
        _uri('/wlcfg.wl'),
        headers: {..._headersFor('POST', '/wlcfg.wl'), 'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'wlSsid=${Uri.encodeComponent(config.ssid24!)}&wlWpaPsk=${Uri.encodeComponent(config.password24!)}',
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setWifiChannel(int channel, {bool is5Ghz = false}) async {
    // ZNID web UI is Broadcom-derived: wlChannel / wlNChanspec on wlBasicCfg.
    // 5 GHz radio is usually wl1 (wlUnit=1) when present.
    try {
      final unit = is5Ghz ? 1 : 0;
      final body = 'wlUnit=$unit&wlChannel=$channel&wlAutoChannel=0&wlNmode=auto';
      for (final endpoint in ['/wlBasicCfg.wl', '/wlcfg.wl']) {
        final res = await _http.post(
          _uri(endpoint),
          headers: {..._headersFor('POST', endpoint), 'Content-Type': 'application/x-www-form-urlencoded'},
          body: body,
        );
        if (!res.isOk) continue;
        final check = await _http.get(_uri('/wlcfg.html'), headers: _headersFor('GET', '/wlcfg.html'));
        final m = RegExp(r'wlChannel\s*=\s*["\x27]?(\d+)').firstMatch(check.body);
        if (m != null) return int.tryParse(m.group(1)!) == channel;
        return true; // accepted, firmware does not echo channel back
      }
      return false;
    } catch (_) {
      return false;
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
      return DriverAuthResult(
        success: loginRes.isOk,
        message: loginRes.isOk ? 'Connected to ZTE ZXHN VDSL' : 'Login failed — check credentials',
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
          list.add(ConnectedDevice(
            mac: mac,
            ip: ip,
            hostname: vendor,
            vendor: vendor,
            category: OuiLookup.inferCategory(vendor, vendor),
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

  @override
  Future<WifiConfig> fetchWifiConfig() async {
    try {
      final res = await _http.get(_uri('/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua'));
      if (!res.isOk) return const WifiConfig(loadedFromRouter: false);
      String? pickStr(String key) =>
          RegExp('<ParaName>$key</ParaName><ParaValue>([^<]*)</ParaValue>').firstMatch(res.body)?.group(1);
      final ssid = pickStr('ESSID');
      final pass = pickStr('KeyPassphrase');
      if (ssid == null || ssid.isEmpty) return const WifiConfig(loadedFromRouter: false);
      return WifiConfig(
        loadedFromRouter: true,
        ssid24: ssid,
        password24: pass,
        enabled24: true,
      );
    } catch (_) {
      return const WifiConfig(loadedFromRouter: false);
    }
  }

  @override
  Future<bool> setDeviceBlocked(String mac, bool block) async {
    try {
      final res = await _http.post(
        _uri('/?_type=menuData&_tag=accessdev_macfilter_lua.lua'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'IF_ACTION=${block ? 'Apply' : 'Delete'}&MacAddr=${Uri.encodeComponent(mac)}',
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async {
    try {
      final res = await _http.post(
        _uri('/?_type=menuData&_tag=qos_speed_lua.lua'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'IF_ACTION=Apply&IpAddr=$ip&DownBandWidth=${downMbps * 1024}&UpBandWidth=${upMbps * 1024}',
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async {
    if (config.ssid24 == null || config.password24 == null) return false;
    try {
      final res = await _http.post(
        _uri('/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'IF_ACTION=Apply&ESSID=${Uri.encodeComponent(config.ssid24!)}&KeyPassphrase=${Uri.encodeComponent(config.password24!)}',
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setWifiChannel(int channel, {bool is5Ghz = false}) async {
    try {
      final res = await _http.post(
        _uri('/?_type=menuData&_tag=wlan_wlanbasicadconf_lua.lua'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'IF_ACTION=Apply&Channel=$channel&AutoChannelEnable=0',
      );
      return res.isOk;
    } catch (_) {
      return false;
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
            hostname: host.isNotEmpty ? host : vendor,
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
  Future<bool> setDeviceBlocked(String mac, bool block) async => false;

  @override
  Future<bool> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async => false;

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async => false;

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
    return m?.group(1)?.trim() ?? '';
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
          hostname: host.isNotEmpty ? host : vendor,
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

  @override
  Future<bool> setDeviceBlocked(String mac, bool block) async {
    try {
      await _refreshSession();
      final res = await _http.post(
        _uri('/api/wlan/multi-macfilter-settings'),
        headers: {'__RequestVerificationToken': _csrfToken},
        body: '<?xml version="1.0" encoding="UTF-8"?><request><Ssids><Ssid><WifiMacFilterStatus>${block ? 2 : 0}</WifiMacFilterStatus><WifiMacFilterMac0>$mac</WifiMacFilterMac0></Ssid></Ssids></request>',
      );
      return res.body.contains('OK');
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async => false;

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async {
    if (config.ssid24 == null || config.password24 == null) return false;
    try {
      await _refreshSession();
      final res = await _http.post(
        _uri('/api/wlan/basic-settings'),
        headers: {'__RequestVerificationToken': _csrfToken},
        body: '<?xml version="1.0" encoding="UTF-8"?><request><WifiSsid>${config.ssid24}</WifiSsid><WifiWpapsk>${config.password24}</WifiWpapsk><WifiEnable>${config.enabled24 ? 1 : 0}</WifiEnable></request>',
      );
      return res.body.contains('OK');
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setWifiChannel(int channel, {bool is5Ghz = false}) async {
    try {
      await _refreshSession();
      final res = await _http.post(
        _uri('/api/wlan/basic-settings'),
        headers: {'__RequestVerificationToken': _csrfToken},
        body: '<?xml version="1.0" encoding="UTF-8"?><request><WifiChannel>$channel</WifiChannel><WifiAutoChannel>0</WifiAutoChannel></request>',
      );
      return res.body.contains('OK');
    } catch (_) {
      return false;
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
            hostname: host.isNotEmpty ? host : vendor,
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

  @override
  Future<bool> setDeviceBlocked(String mac, bool block) async {
    try {
      final res = await _http.post(
        _uri('/goform/goform_set_cmd_process'),
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Referer': 'http://${profile.gatewayIp}/index.html',
        },
        body: 'isTest=false&goformId=ACL_SET&acl_mode=${block ? 'black' : 'disable'}&mac_list=$mac',
      );
      return res.isOk;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async => false;

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async {
    if (config.ssid24 == null || config.password24 == null) return false;
    try {
      final res = await _http.post(
        _uri('/goform/goform_set_cmd_process'),
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Referer': 'http://${profile.gatewayIp}/index.html',
        },
        body: 'isTest=false&goformId=SET_WIFI_INFO&ssid=${Uri.encodeComponent(config.ssid24!)}'
            '&WPAPSK1=${Uri.encodeComponent(config.password24!)}&security_mode=WPA2PSK&cipher=1&show_qrcode_flag=0',
      );
      return res.isOk && res.body.contains('"result":"success"');
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setWifiChannel(int channel, {bool is5Ghz = false}) async {
    try {
      final res = await _http.post(
        _uri('/goform/goform_set_cmd_process'),
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Referer': 'http://${profile.gatewayIp}/index.html',
        },
        body: 'isTest=false&goformId=SET_WIFI_INFO&${is5Ghz ? 'm_channel' : 'channel'}=$channel',
      );
      return res.isOk && res.body.contains('"result":"success"');
    } catch (_) {
      return false;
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
  Future<bool> setDeviceBlocked(String mac, bool block) async => false;

  @override
  Future<bool> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async => false;

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async => false;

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
    return DriverAuthResult(success: true, message: 'LAN Scanner ready on ${profile.gatewayIp}');
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() => LocalLanScanner.scanLocalSubnet(profile.gatewayIp);

  @override
  Future<LineStats> fetchLineStats() async => const LineStats(lineType: 'LAN');

  @override
  Future<WifiConfig> fetchWifiConfig() async => const WifiConfig(loadedFromRouter: false);

  @override
  Future<bool> setDeviceBlocked(String mac, bool block) async => false;

  @override
  Future<bool> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async => false;

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async => false;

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
      guestSpeedLimitMbps: 10,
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
  Future<bool> setDeviceBlocked(String mac, bool block) async {
    _devices = _devices.map((d) => d.mac == mac ? d.copyWith(isBlocked: block) : d).toList();
    return true;
  }

  @override
  Future<bool> setDeviceSpeedLimit(String mac, String ip, int downMbps, int upMbps) async {
    _devices = _devices
        .map((d) => d.mac == mac ? d.copyWith(downloadLimitMbps: downMbps, uploadLimitMbps: upMbps) : d)
        .toList();
    return true;
  }

  @override
  Future<bool> updateWifiConfig(WifiConfig config) async {
    _wifi = config.copyWith(loadedFromRouter: true);
    return true;
  }

  @override
  Future<bool> setWifiChannel(int channel, {bool is5Ghz = false}) async => true;

  @override
  Future<bool> reboot() async => true;
}
