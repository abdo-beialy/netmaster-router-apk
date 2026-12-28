import 'dart:convert';

/// One question a router page asked the router, and what came back.
typedef PageCall = ({String asked, String answer});

/// A router whose own pages may know more about each device.
abstract interface class DeviceDetailSource {
  Future<DeviceDetails> fetchDeviceDetails();
}

class DeviceDetails {
  /// What was said about each device, by MAC, in the router's own words.
  final Map<String, Map<String, String>> devices;

  /// The same answers for the developer, with private values covered.
  final String report;
  const DeviceDetails(this.devices, this.report);

  static final _mac = RegExp(r'(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}');
  static final _ip = RegExp(r'\b\d{1,3}(?:\.\d{1,3}){3}\b');
  static final _private = RegExp(r'pass|pwd|psk|key|token|session|ssid|user|host|name', caseSensitive: false);
  static final _number = RegExp(r'^\s*-?[\d.,]+\s*(%|[KMG]?(bps|B|bytes)|dBm)?\s*$', caseSensitive: false);

  factory DeviceDetails.from(Map<String, List<PageCall>> pages, {String notes = ''}) {
    final devices = <String, Map<String, String>>{};
    final macs = <String>[];
    final out = StringBuffer();
    pages.forEach((page, calls) {
      out.writeln('=== $page: ${calls.length} calls');
      for (final c in calls) {
        final answer = _decode(c.answer);
        _collect(answer, devices);
        out.writeln('> ${_cut(_covered(_decode(c.asked), macs, asked: true), 600)}');
        out.writeln('< ${_cut(_covered(answer, macs), 5000)}');
      }
    });
    if (notes.isNotEmpty) out.writeln('=== code\n${_plain(notes, macs)}');
    return DeviceDetails(devices, '$out');
  }

  static String _cut(Object? v, int most) {
    final s = v is String ? v : jsonEncode(v);
    return s.length > most ? '${s.substring(0, most)}… (${s.length})' : s;
  }

  /// JSON, also when it is packed as text inside other JSON.
  static Object? _decode(Object? v) {
    if (v is Map) return {for (final e in v.entries) '${e.key}': _decode(e.value)};
    if (v is List) return v.map(_decode).toList();
    if (v is! String || !RegExp(r'^\s*[\[{]').hasMatch(v)) return v;
    try {
      return _decode(jsonDecode(v));
    } on FormatException {
      return v;
    }
  }

  static String? _macIn(Object? v) => v is String && v.trim().length < 24 ? _mac.stringMatch(v)?.toUpperCase().replaceAll('-', ':') : null;

  static void _collect(Object? v, Map<String, Map<String, String>> into) {
    void add(String mac, Map<Object, Object?> fields) {
      for (final e in fields.entries) {
        final x = e.value;
        if (x == null || x is Map || x is List || _macIn(x) != null || '$x'.trim().isEmpty) continue;
        (into[mac] ??= {})['${e.key}'] = '$x';
      }
    }

    if (v is List) {
      // A bare row: the MAC and then its columns.
      final mac = v.map(_macIn).nonNulls.firstOrNull;
      if (mac != null && v.any((x) => x is num || (x is String && _number.hasMatch(x)))) {
        add(mac, {for (final (i, x) in v.indexed) '#${i + 1}': x});
      }
      for (final x in v) {
        _collect(x, into);
      }
    } else if (v is Map) {
      final own = v.values.map(_macIn).nonNulls.toSet();
      if (own.length == 1) add(own.single, v.cast<Object, Object?>());
      for (final e in v.entries) {
        final mac = _macIn(e.key);
        if (mac != null) {
          final x = e.value;
          add(mac, x is Map ? x.cast<Object, Object?>() : x is List ? {for (final (i, y) in x.indexed) '#${i + 1}': y} : {'value': x});
        }
        _collect(e.value, into);
      }
    }
  }

  static String _plain(String s, List<String> macs) => s.replaceAllMapped(_mac, (m) {
        final mac = m[0]!.toUpperCase().replaceAll('-', ':');
        if (!macs.contains(mac)) macs.add(mac);
        return 'MAC${macs.indexOf(mac) + 1}';
      }).replaceAll(_ip, 'IP');

  static String _shape(String s) => s.replaceAll(RegExp(r'[^\s\d\W]|[^\x00-\x7F]'), 'a').replaceAll(RegExp(r'\d'), '9');

  /// Field names and figures are what is needed; other text may be private.
  static Object? _covered(Object? v, List<String> macs, {String key = '', bool asked = false}) {
    if (v is Map) {
      return {for (final e in v.entries) _plain('${e.key}', macs): _covered(e.value, macs, key: '${e.key}', asked: asked)};
    }
    if (v is List) return v.map((x) => _covered(x, macs, key: key, asked: asked)).toList();
    if (v == null || v is bool) return v;
    final private = _private.hasMatch(key);
    if (v is num) return private ? 9 : v;
    final s = '$v';
    if (_mac.hasMatch(s) && s.trim().length < 24 || _ip.hasMatch(s) && s.trim().length < 16) return _plain(s, macs);
    if (!private) {
      if (_number.hasMatch(s)) return s;
      // The command's own name, such as "GetStations".
      if (RegExp(r'^(req|request|cmd|action|type|status|result)$', caseSensitive: false).hasMatch(key) && s.length < 40) return s;
    }
    return _shape(s);
  }
}
