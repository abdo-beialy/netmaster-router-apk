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

  static String lookupVendor(String mac) {
    final clean = mac.toUpperCase().replaceAll('-', ':');
    if (clean.length < 8) return 'Unknown Vendor';
    final prefix = clean.substring(0, 8);
    return _vendors[prefix] ?? 'Unknown Device';
  }

  static DeviceCategory inferCategory(String hostname, String vendor) {
    final text = '${hostname.toLowerCase()} ${vendor.toLowerCase()}';
    if (text.contains('iphone') ||
        text.contains('galaxy') ||
        text.contains('pixel') ||
        text.contains('xiaomi') ||
        text.contains('redmi') ||
        text.contains('oppo') ||
        text.contains('realme') ||
        text.contains('android') ||
        text.contains('huawei') && !text.contains('matebook')) {
      return DeviceCategory.phone;
    }
    if (text.contains('ipad') || text.contains('tab')) {
      return DeviceCategory.tablet;
    }
    if (text.contains('macbook') ||
        text.contains('laptop') ||
        text.contains('desktop') ||
        text.contains('pc') ||
        text.contains('dell') ||
        text.contains('hp') ||
        text.contains('lenovo') ||
        text.contains('asus') ||
        text.contains('intel') ||
        text.contains('msi')) {
      return DeviceCategory.laptop;
    }
    if (text.contains('tv') || text.contains('lg') || text.contains('bravia') || text.contains('roku') || text.contains('chromecast')) {
      return DeviceCategory.tv;
    }
    if (text.contains('playstation') || text.contains('ps5') || text.contains('ps4') || text.contains('xbox') || text.contains('nintendo')) {
      return DeviceCategory.console;
    }
    if (text.contains('espressif') ||
        text.contains('esp') ||
        text.contains('cam') ||
        text.contains('echo') ||
        text.contains('smart') ||
        text.contains('tuya') ||
        text.contains('raspberry')) {
      return DeviceCategory.iot;
    }
    if (vendor == 'Apple' || vendor == 'Samsung') return DeviceCategory.phone;
    return DeviceCategory.unknown;
  }
}
