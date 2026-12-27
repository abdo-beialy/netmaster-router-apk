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

  static String kindLabel(DeviceCategory category, {required bool arabic}) => switch (category) {
        DeviceCategory.phone => arabic ? 'موبايل' : 'Phone',
        DeviceCategory.tablet => arabic ? 'تابلت' : 'Tablet',
        DeviceCategory.laptop => arabic ? 'كمبيوتر' : 'Computer',
        DeviceCategory.tv => arabic ? 'تلفزيون' : 'TV',
        DeviceCategory.console => arabic ? 'جهاز ألعاب' : 'Game console',
        DeviceCategory.iot => arabic ? 'جهاز ذكي' : 'Smart device',
        DeviceCategory.unknown => arabic ? 'جهاز' : 'Device',
      };

  /// Fallback label from maker + kind, e.g. "تلفزيون Samsung" / "Samsung TV".
  static String fallbackLabel(String vendor, DeviceCategory category, {required bool arabic}) {
    final kind = kindLabel(category, arabic: arabic);
    if (vendor.isEmpty) return kind;
    return arabic ? '$kind $vendor' : '$vendor $kind';
  }

  /// The one name shown for a device everywhere in the app.
  static String nameOf(ConnectedDevice d, {required bool arabic}) {
    final custom = d.customName?.trim() ?? '';
    if (custom.isNotEmpty) return custom;
    if (isUsableName(d.hostname, d.ip)) return d.hostname;
    return fallbackLabel(d.vendor, d.category, arabic: arabic);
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

  /// Fill name/maker/kind for a device. [upnp] is what the device announced
  /// about itself (TVs, consoles, speakers), the most specific source we have.
  static Future<ConnectedDevice> enrich(ConnectedDevice d, {UpnpIdentity? upnp}) async {
    final oui = d.hasRealMac ? OuiLookup.lookupVendor(d.mac) : '';
    final vendor = oui.isNotEmpty ? oui : (upnp?.maker.isNotEmpty == true ? upnp!.maker : d.vendor);
    var host = isUsableName(d.hostname, d.ip) ? cleanName(d.hostname) : '';
    if (host.isEmpty && upnp != null) host = upnp.name;
    if (host.isEmpty && d.isOnline) host = await resolveName(d.ip) ?? '';
    final guess = OuiLookup.inferCategory('$host ${upnp?.name ?? ''} ${upnp?.model ?? ''} ${upnp?.type ?? ''}', vendor);
    return d.copyWith(
      hostname: host,
      vendor: vendor,
      category: guess != DeviceCategory.unknown ? guess : d.category,
    );
  }
}

class UpnpIdentity {
  final String name;
  final String model;
  final String maker;
  final String type;

  const UpnpIdentity({this.name = '', this.model = '', this.maker = '', this.type = ''});

  static UpnpIdentity parse(String xml) {
    String tag(String t) =>
        RegExp('<$t>([^<]*)</$t>', caseSensitive: false).firstMatch(xml)?.group(1)?.replaceAll('&amp;', '&').trim() ?? '';
    return UpnpIdentity(
        name: tag('friendlyName'), model: tag('modelName'), maker: tag('manufacturer'), type: tag('deviceType'));
  }

  /// Asks every UPnP device on the network to introduce itself.
  static Future<Map<String, UpnpIdentity>> discover({Duration wait = const Duration(milliseconds: 1800)}) async {
    final locations = <String, Uri>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final s = socket;
      final sub = s.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = s.receive();
        if (dg == null) return;
        final loc = RegExp(r'^location:\s*(\S+)', caseSensitive: false, multiLine: true)
            .firstMatch(utf8.decode(dg.data, allowMalformed: true))
            ?.group(1);
        final uri = Uri.tryParse(loc ?? '');
        // Only follow a link that points back at the device that sent it.
        if (uri != null && uri.scheme == 'http' && uri.host == dg.address.address) {
          locations.putIfAbsent(uri.host, () => uri);
        }
      });
      final query = ascii.encode('M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n'
          'MAN: "ssdp:discover"\r\nMX: 1\r\nST: upnp:rootdevice\r\n\r\n');
      s.send(query, InternetAddress('239.255.255.250'), 1900);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      s.send(query, InternetAddress('239.255.255.250'), 1900);
      await Future<void>.delayed(wait);
      await sub.cancel();
    } catch (_) {
    } finally {
      socket?.close();
    }
    final out = <String, UpnpIdentity>{};
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    await Future.wait(locations.entries.map((e) async {
      try {
        final res = await (await client.getUrl(e.value)).close().timeout(const Duration(seconds: 3));
        final body = await res.transform(const Utf8Decoder(allowMalformed: true)).join().timeout(const Duration(seconds: 3));
        out[e.key] = parse(body);
      } catch (_) {}
    }));
    client.close(force: true);
    return out;
  }
}
