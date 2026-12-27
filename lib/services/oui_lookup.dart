import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import '../models/router_models.dart';

class OuiLookup {
  static const Map<String, String> _vendors = {
    '00:1A:11': 'Google',
    '3C:5A:B4': 'Google',
    'F4:F5:D8': 'Google',
    '28:CF:E9': 'Apple',
    '3C:22:FB': 'Apple',
    'A4:83:E7': 'Apple',
    'AC:BC:32': 'Apple',
    'D0:81:7A': 'Apple',
    'F0:18:98': 'Apple',
    '00:17:F2': 'Apple',
    '14:10:9F': 'Apple',
    '00:26:37': 'Samsung',
    '24:4B:03': 'Samsung',
    '50:01:BB': 'Samsung',
    '78:47:1D': 'Samsung',
    '8C:77:12': 'Samsung',
    'B4:79:A7': 'Samsung',
    'CC:07:AB': 'Samsung',
    '00:9E:C8': 'Xiaomi',
    '28:6C:07': 'Xiaomi',
    '64:CC:2E': 'Xiaomi',
    '7C:1D:D9': 'Huawei',
    '00:E0:FC': 'Huawei',
    '48:46:FB': 'Huawei',
    '88:CE:FA': 'Huawei',
    'D4:6A:A8': 'Huawei',
    '00:1E:10': 'Huawei',
    'F8:E8:11': 'Huawei',
    '54:25:EA': 'Huawei',
    '00:19:C6': 'ZTE',
    '34:4B:50': 'ZTE',
    '70:9F:2D': 'ZTE',
    'C8:64:C7': 'ZTE',
    '00:02:9B': 'DZS / Zhone',
    '00:23:6A': 'DZS / Zhone',
    '90:84:0D': 'Apple',
    'B8:27:EB': 'Raspberry Pi',
    'DC:A6:32': 'Raspberry Pi',
    '00:04:20': 'Logitech',
    '00:1B:63': 'Apple',
    '00:0C:29': 'VMware',
    '00:50:56': 'VMware',
    '00:D8:61': 'MSI',
    '04:D4:C4': 'ASUS',
    '18:31:BF': 'ASUS',
    '2C:56:DC': 'ASUS',
    '00:24:8C': 'ASUS',
    '50:C7:BF': 'TP-Link',
    'C0:25:E9': 'TP-Link',
    'E8:94:F6': 'TP-Link',
    '14:CC:20': 'TP-Link',
    '70:4F:57': 'TP-Link',
    '00:04:1F': 'Sony PlayStation',
    '28:0D:FC': 'Sony PlayStation',
    '70:9E:29': 'Sony PlayStation',
    'F8:D0:AC': 'Sony',
    '7C:ED:8D': 'Microsoft Xbox',
    '98:5F:D3': 'Microsoft',
    '00:1D:D8': 'Microsoft',
    '00:E0:91': 'LG Electronics',
    '10:68:3F': 'LG Smart TV',
    'A8:23:FE': 'LG Smart TV',
    '24:DF:6A': 'Oppo',
    'A4:3D:78': 'Oppo',
    '1C:77:F6': 'Realme',
    '24:0A:C4': 'Espressif IoT',
    '30:AE:A4': 'Espressif IoT',
    '5C:CF:7F': 'Espressif IoT',
    '3C:A9:F4': 'Intel',
    'A4:C3:F0': 'Intel',
    '00:1E:67': 'Intel',
    'B0:5A:DA': 'HP',
    '3C:D9:2B': 'HP',
    '18:66:DA': 'Dell',
    'F8:BC:12': 'Dell',
    '54:EE:75': 'Lenovo',
    '98:FA:9B': 'Lenovo',
    '44:65:0D': 'Amazon Echo',
    '74:C2:46': 'Amazon',
  };

  static Map<String, String> _registry = const {};

  /// Loads the bundled maker list (consumer brands from the public IEEE
  /// registry): one line per brand, "name<TAB>AABBCCDDEEFF...".
  static Future<void> load({AssetBundle? bundle}) async {
    if (_registry.isNotEmpty) return;
    try {
      _registry = parseRegistry(await (bundle ?? rootBundle).loadString('assets/data/oui.txt'));
    } catch (_) {}
  }

  static Map<String, String> parseRegistry(String text) {
    final out = <String, String>{};
    for (final line in text.split('\n')) {
      final tab = line.indexOf('\t');
      if (tab < 0) continue;
      final name = line.substring(0, tab);
      for (var i = tab + 1; i + 6 <= line.length; i += 6) {
        out[line.substring(i, i + 6)] = name;
      }
    }
    return out;
  }

  /// Maker name, or an empty string when unknown.
  static String lookupVendor(String mac) {
    final clean = mac.toUpperCase().replaceAll('-', ':');
    if (clean.length < 8) return '';
    final prefix = clean.substring(0, 8);
    return _vendors[prefix] ?? _registry[prefix.replaceAll(':', '')] ?? '';
  }

  static final _kinds = <(DeviceCategory, RegExp)>[
    (DeviceCategory.console, RegExp(r'playstation|\bps[345]\b|xbox|nintendo')),
    (
      DeviceCategory.tv,
      RegExp(r'\btv\b|tv$|\[tv\]|webos|bravia|roku|chromecast|shield|firetv|fire tv|aft[a-z]{1,3}\b|mediarenderer|tizen|androidtv|receiver')
    ),
    (DeviceCategory.tablet, RegExp(r'ipad|tablet|galaxy.?tab|matepad|\bsm-[tx]\d')),
    (
      DeviceCategory.laptop,
      RegExp(r'macbook|imac|mac.?mini|laptop|desktop|thinkpad|matebook|windows|\bpc\b|-pc\b|\bdell\b|\bhp\b|lenovo|asus|acer|\bmsi\b|gigabyte|\bintel\b|azurewave|liteon|hon hai|realtek|microsoft')
    ),
    (
      DeviceCategory.iot,
      RegExp(r'espressif|\besp[_-]?\d*|camera|\bcam\b|ipcam|echo|alexa|tuya|raspberry|printer|sonos|bose|\bhue\b|smart|midea|gree\b|haier|nest\b|homepod|garmin|fitbit|watch|bulb|plug')
    ),
    (
      DeviceCategory.phone,
      RegExp(r'iphone|galaxy|pixel|redmi|\bpoco\b|xiaomi|oppo|vivo|realme|oneplus|android|honor|infinix|tecno|motorola|nokia|phone|\bsm-[a-s]\d|huawei|samsung|apple')
    ),
  ];

  static DeviceCategory inferCategory(String hostname, String vendor) {
    // What the device calls itself wins over what its maker usually sells.
    for (final text in [hostname.toLowerCase().replaceAll('_', ' '), vendor.toLowerCase()]) {
      if (text.trim().isEmpty) continue;
      for (final (kind, pattern) in _kinds) {
        if (pattern.hasMatch(text.trim())) return kind;
      }
    }
    return DeviceCategory.unknown;
  }
}
