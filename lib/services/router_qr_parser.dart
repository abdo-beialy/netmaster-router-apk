import '../models/router_models.dart';

class ParsedRouterQr {
  final RouterType? detectedType;
  final String? gatewayIp;
  final String? username;
  final String? password;
  final String? ssid;
  final String rawText;

  const ParsedRouterQr({
    this.detectedType,
    this.gatewayIp,
    this.username,
    this.password,
    this.ssid,
    required this.rawText,
  });

  bool get hasUsefulData =>
      detectedType != null || gatewayIp != null || username != null || password != null || ssid != null;
}

/// Parses QR codes commonly printed on the back stickers of routers
/// (Huawei EG8145V5, DZS ZNID, ZTE H168N/H188A, STC/WE Wi-Fi QR stickers).
class RouterQrParser {
  static ParsedRouterQr parse(String raw) {
    final text = raw.trim();
    final upper = text.toUpperCase();

    String? ssid;
    String? password;
    String? username;
    String? gatewayIp;
    RouterType? type;

    // 1. Standard Wi-Fi QR format: WIFI:T:WPA;S:MySSID;P:MyPassword;;
    if (upper.startsWith('WIFI:')) {
      ssid = RegExp(r'S:([^;]+)').firstMatch(text)?.group(1);
      password = RegExp(r'P:([^;]+)').firstMatch(text)?.group(1);
    }

    // 2. Extract Gateway IP if present on sticker
    final ipMatch = RegExp(r'\b192\.168\.\d{1,3}\.\d{1,3}\b').firstMatch(text);
    if (ipMatch != null) {
      gatewayIp = ipMatch.group(0);
    }

    // 3. Extract labeled fields from multi-line / key-value sticker QRs
    username ??= RegExp(r'(?:user(?:name)?|account|login)\s*[:=]\s*([^\s;,]+)', caseSensitive: false)
        .firstMatch(text)
        ?.group(1);
    password ??= RegExp(r'(?:pass(?:word)?|pwd|key|psk)\s*[:=]\s*([^\s;,]+)', caseSensitive: false)
        .firstMatch(text)
        ?.group(1);
    ssid ??= RegExp(r'(?:ssid|wifi)\s*[:=]\s*([^\s;,]+)', caseSensitive: false).firstMatch(text)?.group(1);

    // 4. Infer RouterType from model numbers, SSID prefixes, or gateway IP
    if (upper.contains('EG8145') || upper.contains('HG8245') || upper.contains('HG8145')) {
      type = RouterType.huaweiEg8145v5Ftth;
    } else if (upper.contains('ZNID') || upper.contains('DZS') || upper.contains('ZHONE')) {
      type = RouterType.dzsZnidFtth;
    } else if (upper.contains('H168N') || upper.contains('H188A') || upper.contains('H108N')) {
      type = RouterType.zteVdsl;
    } else if (upper.contains('HG630') || upper.contains('HG633') || upper.contains('DG8045') || upper.contains('DN8245')) {
      type = RouterType.huaweiVdsl;
    } else if (upper.contains('H122') || upper.contains('H138') || upper.contains('H155') || upper.contains('B535')) {
      type = RouterType.huawei5gHilink;
    } else if (upper.contains('MC801') || upper.contains('MC888')) {
      type = RouterType.zte5gCpe;
    } else if (upper.contains('TP-LINK') || upper.contains('TPLINK') || upper.contains('ARCHER') || upper.contains('VN020')) {
      type = RouterType.tpLink;
    } else if (gatewayIp == '192.168.100.1') {
      type = RouterType.huaweiEg8145v5Ftth;
    } else if (gatewayIp == '192.168.8.1') {
      type = RouterType.huawei5gHilink;
    } else if ((ssid ?? '').toUpperCase().startsWith('STC')) {
      type = RouterType.dzsZnidFtth;
    } else if ((ssid ?? '').toUpperCase().startsWith('WE_') || (ssid ?? '').toUpperCase().startsWith('TEDATA')) {
      type = RouterType.zteVdsl;
    }

    return ParsedRouterQr(
      detectedType: type,
      gatewayIp: gatewayIp ?? type?.defaultGateway,
      username: username ?? type?.defaultUsername,
      password: password,
      ssid: ssid,
      rawText: text,
    );
  }
}
