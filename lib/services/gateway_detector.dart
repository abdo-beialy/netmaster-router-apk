import 'dart:io';

import 'package:network_info_plus/network_info_plus.dart';

/// Automatically detects the active Wi-Fi router's Gateway IP on Android.
/// Uses 3 layered methods so it finds the real gateway (e.g. 192.168.100.1)
/// even when Android restricts one of the APIs.
class GatewayDetector {
  static Future<String?> detectGatewayIp() async {
    // 1. Android WifiManager / ConnectivityManager gateway IP
    try {
      final info = NetworkInfo();
      final gw = await info.getWifiGatewayIP();
      if (_isValidPrivateIp(gw)) return gw!.trim();
    } catch (_) {}

    // 2. Linux/Android routing table (/proc/net/route) default gateway
    try {
      final routeFile = File('/proc/net/route');
      if (await routeFile.exists()) {
        final lines = await routeFile.readAsLines();
        for (final line in lines.skip(1)) {
          final cols = line.trim().split(RegExp(r'\s+'));
          if (cols.length >= 3 && cols[1] == '00000000' && cols[2] != '00000000') {
            final parsed = parseHexRouteIp(cols[2]);
            if (_isValidPrivateIp(parsed)) return parsed;
          }
        }
      }
    } catch (_) {}

    // 3. Derive .1 gateway from the phone's current Wi-Fi IPv4 (e.g. 192.168.100.15 -> 192.168.100.1)
    try {
      final info = NetworkInfo();
      final ip = await info.getWifiIP();
      if (_isValidPrivateIp(ip)) {
        final parts = ip!.trim().split('.');
        if (parts.length == 4) {
          return '${parts[0]}.${parts[1]}.${parts[2]}.1';
        }
      }
    } catch (_) {}

    return null;
  }

  /// Parses an 8-char little-endian hex IPv4 from /proc/net/route (e.g. "0164A8C0" -> "192.168.100.1").
  static String? parseHexRouteIp(String hex) {
    if (hex.length != 8) return null;
    try {
      final b0 = int.parse(hex.substring(6, 8), radix: 16);
      final b1 = int.parse(hex.substring(4, 6), radix: 16);
      final b2 = int.parse(hex.substring(2, 4), radix: 16);
      final b3 = int.parse(hex.substring(0, 2), radix: 16);
      return '$b0.$b1.$b2.$b3';
    } catch (_) {
      return null;
    }
  }

  static bool _isValidPrivateIp(String? ip) {
    if (ip == null) return false;
    final clean = ip.trim();
    if (clean.isEmpty || clean == '0.0.0.0') return false;
    return RegExp(r'^(192\.168|10\.|172\.(1[6-9]|2\d|3[0-1]))\.\d{1,3}\.\d{1,3}$').hasMatch(clean);
  }
}
