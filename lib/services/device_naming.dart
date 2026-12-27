import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/router_models.dart';
import 'oui_lookup.dart';

/// Best-effort real device names on the LAN:
/// reverse DNS, mDNS PTR (Apple TVs / iPhones / printers), NetBIOS node
/// status (Windows PCs), then an Arabic vendor/category label as fallback.
class DeviceNaming {
  static bool isUsableName(String? name, String ip) {
    if (name == null) return false;
    final n = name.trim();
    if (n.isEmpty || n == ip) return false;
    final lower = n.toLowerCase();
    if (lower == 'connected device' || lower == 'unknown device' || lower == 'unknown vendor') return false;
    if (RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(n)) return false;
    return true;
  }

  static String cleanName(String raw) {
    var n = raw.trim();
    n = n.replaceAll(RegExp(r'\.(local|lan|home|internal)\.?$', caseSensitive: false), '');
    n = n.replaceAll('_', ' ').trim();
    return n;
  }

  /// Arabic fallback label from vendor + category, e.g. "تلفزيون Samsung".
  static String arabicLabel(String vendor, DeviceCategory category) {
    final v = (vendor == 'Unknown Device' || vendor == 'Unknown Vendor' || vendor == 'Connected Device') ? '' : vendor;
    final kind = switch (category) {
      DeviceCategory.phone => 'موبايل',
      DeviceCategory.tablet => 'تابلت',
      DeviceCategory.laptop => 'لابتوب',
      DeviceCategory.tv => 'تلفزيون',
      DeviceCategory.console => 'جهاز ألعاب',
      DeviceCategory.iot => 'جهاز ذكي',
      DeviceCategory.unknown => 'جهاز',
    };
    return v.isEmpty ? kind : '$kind $v';
  }

  static Future<String?> resolveName(String ip) async {
    final results = await Future.wait<String?>([
      _reverseDns(ip),
      _mdnsPtr(ip),
      _netbiosName(ip),
    ]);
    for (final r in results) {
      if (isUsableName(r, ip)) return cleanName(r!);
    }
    return null;
  }

  static Future<String?> _reverseDns(String ip) async {
    try {
      final rev = await InternetAddress(ip).reverse().timeout(const Duration(milliseconds: 400));
      return rev.host;
    } catch (_) {
      return null;
    }
  }

  /// mDNS PTR query for x.x.x.x.in-addr.arpa against the device itself.
  static Future<String?> _mdnsPtr(String ip) async {
    RawDatagramSocket? socket;
    try {
      final parts = ip.split('.');
      if (parts.length != 4) return null;
      final qname = '${parts.reversed.join('.')}.in-addr.arpa';
      final query = _buildDnsQuery(qname, 12); // PTR
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0)
          .timeout(const Duration(milliseconds: 300));
      socket.send(query, InternetAddress(ip), 5353);
      final completer = Completer<String?>();
      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final dg = socket!.receive();
          if (dg != null && !completer.isCompleted) {
            completer.complete(_parsePtrAnswer(dg.data));
          }
        }
      });
      final result = await completer.future.timeout(const Duration(milliseconds: 600), onTimeout: () => null);
      await sub.cancel();
      return result;
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }

  static Uint8List _buildDnsQuery(String qname, int qtype) {
    final bytes = BytesBuilder();
    bytes.add([0x12, 0x34, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]);
    for (final label in qname.split('.')) {
      bytes.addByte(label.length);
      bytes.add(ascii.encode(label));
    }
    bytes.addByte(0);
    bytes.add([(qtype >> 8) & 0xff, qtype & 0xff, 0x00, 0x01]);
    return bytes.toBytes();
  }

  static String? _parsePtrAnswer(Uint8List data) {
    try {
      if (data.length < 12) return null;
      final qd = (data[4] << 8) | data[5];
      final an = (data[6] << 8) | data[7];
      if (an == 0) return null;
      var offset = 12;
      String readName(int start) {
        final labels = <String>[];
        var i = start;
        var jumped = false;
        var guard = 0;
        while (i < data.length && guard++ < 40) {
          final len = data[i];
          if (len == 0) {
            i++;
            break;
          }
          if ((len & 0xc0) == 0xc0) {
            if (i + 1 >= data.length) break;
            final ptr = ((len & 0x3f) << 8) | data[i + 1];
            if (!jumped) offset = i + 2;
            jumped = true;
            i = ptr;
            continue;
          }
          if (i + 1 + len > data.length) break;
          labels.add(utf8.decode(data.sublist(i + 1, i + 1 + len), allowMalformed: true));
          i += 1 + len;
        }
        if (!jumped) offset = i;
        return labels.join('.');
      }

      for (var q = 0; q < qd; q++) {
        readName(offset);
        offset += 4;
      }
      for (var a = 0; a < an && offset < data.length; a++) {
        readName(offset);
        if (offset + 10 > data.length) break;
        final type = (data[offset] << 8) | data[offset + 1];
        final rdlen = (data[offset + 8] << 8) | data[offset + 9];
        final rdataStart = offset + 10;
        if (type == 12) {
          final saved = offset;
          final name = readName(rdataStart);
          offset = saved;
          if (name.isNotEmpty) return name;
        }
        offset = rdataStart + rdlen;
      }
    } catch (_) {}
    return null;
  }

  /// NetBIOS node status query (UDP 137) — Windows PCs answer with their name.
  static Future<String?> _netbiosName(String ip) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0)
          .timeout(const Duration(milliseconds: 300));
      // NBSTAT query for the wildcard name "*".
      final query = Uint8List.fromList([
        0x80, 0x94, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x20, 0x43, 0x4b, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41,
        0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41,
        0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x00, 0x00, 0x21,
        0x00, 0x01,
      ]);
      socket.send(query, InternetAddress(ip), 137);
      final completer = Completer<String?>();
      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final dg = socket!.receive();
          if (dg != null && !completer.isCompleted) {
            completer.complete(_parseNetbios(dg.data));
          }
        }
      });
      final result = await completer.future.timeout(const Duration(milliseconds: 600), onTimeout: () => null);
      await sub.cancel();
      return result;
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }

  static String? _parseNetbios(Uint8List data) {
    try {
      // Answer RDATA: 1 byte name count, then 18-byte entries (15 name + type + flags).
      if (data.length < 57) return null;
      var offset = 12;
      // Skip question name (33 bytes) + type/class (4).
      offset += 37;
      // Skip answer name pointer/labels.
      if (data[offset] & 0xc0 == 0xc0) {
        offset += 2;
      } else {
        while (offset < data.length && data[offset] != 0) {
          offset += data[offset] + 1;
        }
        offset += 1;
      }
      offset += 8; // type, class, ttl
      if (offset + 2 > data.length) return null;
      final rdlen = (data[offset] << 8) | data[offset + 1];
      offset += 2;
      if (rdlen < 1 || offset >= data.length) return null;
      final count = data[offset];
      offset += 1;
      for (var i = 0; i < count && offset + 18 <= data.length; i++) {
        final nameBytes = data.sublist(offset, offset + 15);
        final type = data[offset + 15];
        final flags = (data[offset + 16] << 8) | data[offset + 17];
        final isGroup = (flags & 0x8000) != 0;
        final name = ascii.decode(nameBytes, allowInvalid: true).trim();
        if (!isGroup && type == 0x00 && name.isNotEmpty) return name;
        offset += 18;
      }
    } catch (_) {}
    return null;
  }

  /// Fill hostname/vendor/category for a device that only has IP (+ maybe MAC).
  static Future<ConnectedDevice> enrich(ConnectedDevice d) async {
    final vendor = d.mac.contains(':') ? OuiLookup.lookupVendor(d.mac) : d.vendor;
    var host = isUsableName(d.hostname, d.ip) ? cleanName(d.hostname) : '';
    if (host.isEmpty || host == vendor) {
      host = await resolveName(d.ip) ?? '';
    }
    final category = OuiLookup.inferCategory(host, vendor);
    return d.copyWith(
      hostname: host.isNotEmpty ? host : arabicLabel(vendor, category),
      vendor: vendor,
      category: category,
    );
  }
}
