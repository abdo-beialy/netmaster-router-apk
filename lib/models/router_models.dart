import 'dart:typed_data';

import 'router_images.dart';

enum RouterType {
  huaweiEg8145v5Ftth,
  dzsZnidFtth,
  zteVdsl,
  huaweiVdsl,
  huawei5gHilink,
  zte5gCpe,
  tpLink,
  genericLan,
}

extension RouterTypeMeta on RouterType {
  String get displayName {
    switch (this) {
      case RouterType.huaweiEg8145v5Ftth:
        return 'Huawei EG8145V5 / HG8245 (FTTH)';
      case RouterType.dzsZnidFtth:
        return 'DZS ZNID GPON (FTTH)';
      case RouterType.zteVdsl:
        return 'ZTE ZXHN H168N / H188A (WE VDSL)';
      case RouterType.huaweiVdsl:
        return 'Huawei HG630 / DG8045 (WE VDSL)';
      case RouterType.huawei5gHilink:
        return 'Huawei / Brovi 5G CPE (HiLink)';
      case RouterType.zte5gCpe:
        return 'ZTE 5G CPE MC801A / MC888';
      case RouterType.tpLink:
        return 'TP-Link Archer / VN020-F3';
      case RouterType.genericLan:
        return 'Universal LAN Scanner + WebView';
    }
  }

  Uint8List? get imageBytes {
    switch (this) {
      case RouterType.huaweiEg8145v5Ftth:
        return huaweiEg8145v5Photo;
      case RouterType.dzsZnidFtth:
        return dzsZnidPhoto;
      default:
        return null;
    }
  }

  bool get supportsChannelSwitch =>
      this == RouterType.huaweiEg8145v5Ftth ||
      this == RouterType.dzsZnidFtth ||
      this == RouterType.zteVdsl ||
      this == RouterType.huawei5gHilink ||
      this == RouterType.zte5gCpe;

  String get defaultGateway {
    switch (this) {
      case RouterType.huaweiEg8145v5Ftth:
      case RouterType.dzsZnidFtth:
        return '192.168.100.1';
      case RouterType.huawei5gHilink:
        return '192.168.8.1';
      case RouterType.zte5gCpe:
        return '192.168.0.1';
      case RouterType.zteVdsl:
      case RouterType.huaweiVdsl:
      case RouterType.tpLink:
      case RouterType.genericLan:
        return '192.168.1.1';
    }
  }

  String get defaultUsername {
    switch (this) {
      case RouterType.huaweiEg8145v5Ftth:
        return 'telecomadmin';
      case RouterType.dzsZnidFtth:
      case RouterType.zteVdsl:
      case RouterType.huaweiVdsl:
      case RouterType.huawei5gHilink:
      case RouterType.zte5gCpe:
      case RouterType.tpLink:
      case RouterType.genericLan:
        return 'admin';
    }
  }

  String get lineType {
    switch (this) {
      case RouterType.huaweiEg8145v5Ftth:
      case RouterType.dzsZnidFtth:
        return 'FTTH';
      case RouterType.zteVdsl:
      case RouterType.huaweiVdsl:
      case RouterType.tpLink:
        return 'VDSL';
      case RouterType.huawei5gHilink:
      case RouterType.zte5gCpe:
        return '5G';
      case RouterType.genericLan:
        return 'LAN';
    }
  }

  RouterCapabilities get capabilities {
    switch (this) {
      case RouterType.huaweiEg8145v5Ftth:
        return const RouterCapabilities(
          supportsPerDeviceSpeedLimit: true,
          supportsBlockDevice: true,
          supportsWifiControl: true,
          supportsGuestWifi: true,
          supportsLineStats: true,
          supportsSms: false,
          supportsReboot: true,
          lineType: 'FTTH',
        );
      case RouterType.dzsZnidFtth:
        // Speed limits are per port on this router, not per device.
        return const RouterCapabilities(
          supportsPerDeviceSpeedLimit: false,
          supportsBlockDevice: true,
          supportsWifiControl: true,
          supportsGuestWifi: true,
          supportsLineStats: true,
          supportsSms: false,
          supportsReboot: true,
          lineType: 'FTTH',
        );
      case RouterType.zteVdsl:
        return const RouterCapabilities(
          supportsPerDeviceSpeedLimit: true,
          supportsBlockDevice: true,
          supportsWifiControl: true,
          supportsGuestWifi: true,
          supportsLineStats: true,
          supportsSms: false,
          supportsReboot: true,
          lineType: 'VDSL',
        );
      case RouterType.huaweiVdsl:
      case RouterType.tpLink:
        return const RouterCapabilities(
          supportsPerDeviceSpeedLimit: false,
          supportsBlockDevice: false,
          supportsWifiControl: false,
          supportsGuestWifi: false,
          supportsLineStats: false,
          supportsSms: false,
          supportsReboot: true,
          lineType: 'VDSL',
        );
      case RouterType.huawei5gHilink:
      case RouterType.zte5gCpe:
        return const RouterCapabilities(
          supportsPerDeviceSpeedLimit: false,
          supportsBlockDevice: true,
          supportsWifiControl: true,
          supportsGuestWifi: false,
          supportsLineStats: true,
          supportsSms: true,
          supportsReboot: true,
          lineType: '5G',
        );
      case RouterType.genericLan:
        return const RouterCapabilities(
          supportsPerDeviceSpeedLimit: false,
          supportsBlockDevice: false,
          supportsWifiControl: false,
          supportsGuestWifi: false,
          supportsLineStats: false,
          supportsSms: false,
          supportsReboot: false,
          lineType: 'LAN',
        );
    }
  }
}

class RouterCapabilities {
  final bool supportsPerDeviceSpeedLimit;
  final bool supportsBlockDevice;
  final bool supportsWifiControl;
  final bool supportsGuestWifi;
  final bool supportsLineStats;
  final bool supportsSms;
  final bool supportsReboot;
  final String lineType;

  const RouterCapabilities({
    required this.supportsPerDeviceSpeedLimit,
    required this.supportsBlockDevice,
    required this.supportsWifiControl,
    required this.supportsGuestWifi,
    required this.supportsLineStats,
    required this.supportsSms,
    required this.supportsReboot,
    required this.lineType,
  });
}

class RouterProfile {
  final String id;
  final String name;
  final String countryCode; // 'SA' or 'EG'
  final String ispName;
  final String gatewayIp;
  final String username;
  final String password; // Stored ONLY in FlutterSecureStorage, NEVER serialized in SharedPreferences JSON
  final RouterType type;
  final bool isDemo;

  const RouterProfile({
    required this.id,
    required this.name,
    required this.countryCode,
    required this.ispName,
    required this.gatewayIp,
    required this.username,
    required this.password,
    required this.type,
    this.isDemo = false,
  });

  RouterProfile copyWith({
    String? id,
    String? name,
    String? countryCode,
    String? ispName,
    String? gatewayIp,
    String? username,
    String? password,
    RouterType? type,
    bool? isDemo,
  }) {
    return RouterProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      countryCode: countryCode ?? this.countryCode,
      ispName: ispName ?? this.ispName,
      gatewayIp: gatewayIp ?? this.gatewayIp,
      username: username ?? this.username,
      password: password ?? this.password,
      type: type ?? this.type,
      isDemo: isDemo ?? this.isDemo,
    );
  }

  /// Intentionally excludes [password] so credentials are never written in plain text.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'countryCode': countryCode,
        'ispName': ispName,
        'gatewayIp': gatewayIp,
        'username': username,
        'type': type.name,
        'isDemo': isDemo,
      };

  factory RouterProfile.fromJson(Map<String, dynamic> json, {String password = ''}) {
    final typeName = json['type'] as String? ?? 'genericLan';
    final matchedType = RouterType.values.firstWhere(
      (t) => t.name == typeName,
      orElse: () => RouterType.genericLan,
    );
    return RouterProfile(
      id: json['id'] as String? ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: json['name'] as String? ?? 'My Router',
      countryCode: json['countryCode'] as String? ?? 'SA',
      ispName: json['ispName'] as String? ?? '',
      gatewayIp: json['gatewayIp'] as String? ?? matchedType.defaultGateway,
      username: json['username'] as String? ?? matchedType.defaultUsername,
      password: password,
      type: matchedType,
      isDemo: json['isDemo'] as bool? ?? false,
    );
  }
}

enum DeviceCategory { phone, laptop, tv, console, tablet, iot, unknown }

class ConnectedDevice {
  final String mac;
  final String ip;
  final String hostname;
  final String? customName;
  final String vendor;
  final DeviceCategory category;
  final bool isOnline;
  final bool isBlocked;
  final bool isTrusted;
  final int downloadLimitMbps; // 0 = unlimited
  final int uploadLimitMbps; // 0 = unlimited
  final double? currentDownMbps;
  final double? currentUpMbps;
  final String connectionType;
  final bool scheduleEnabled;
  final String scheduleStart;
  final String scheduleEnd;
  final List<int> scheduleDays;

  const ConnectedDevice({
    required this.mac,
    required this.ip,
    required this.hostname,
    this.customName,
    required this.vendor,
    required this.category,
    this.isOnline = true,
    this.isBlocked = false,
    this.isTrusted = true,
    this.downloadLimitMbps = 0,
    this.uploadLimitMbps = 0,
    this.currentDownMbps,
    this.currentUpMbps,
    this.connectionType = 'Wi-Fi / LAN',
    this.scheduleEnabled = false,
    this.scheduleStart = '23:00',
    this.scheduleEnd = '07:00',
    this.scheduleDays = const [],
  });

  bool get hasRealMac => mac.contains(':');

  /// Phones hide their factory MAC behind a random one per network, so the
  /// maker cannot be looked up (locally administered bit is set).
  bool get hasPrivateMac {
    if (!hasRealMac) return false;
    final first = int.tryParse(mac.substring(0, 2), radix: 16) ?? 0;
    return first & 0x02 != 0;
  }

  String get displayName =>
      (customName != null && customName!.trim().isNotEmpty) ? customName! : (hostname.isNotEmpty ? hostname : vendor);

  ConnectedDevice copyWith({
    String? mac,
    String? ip,
    String? hostname,
    String? customName,
    String? vendor,
    DeviceCategory? category,
    bool? isOnline,
    bool? isBlocked,
    bool? isTrusted,
    int? downloadLimitMbps,
    int? uploadLimitMbps,
    double? currentDownMbps,
    double? currentUpMbps,
    String? connectionType,
    bool? scheduleEnabled,
    String? scheduleStart,
    String? scheduleEnd,
    List<int>? scheduleDays,
  }) {
    return ConnectedDevice(
      mac: mac ?? this.mac,
      ip: ip ?? this.ip,
      hostname: hostname ?? this.hostname,
      customName: customName ?? this.customName,
      vendor: vendor ?? this.vendor,
      category: category ?? this.category,
      isOnline: isOnline ?? this.isOnline,
      isBlocked: isBlocked ?? this.isBlocked,
      isTrusted: isTrusted ?? this.isTrusted,
      downloadLimitMbps: downloadLimitMbps ?? this.downloadLimitMbps,
      uploadLimitMbps: uploadLimitMbps ?? this.uploadLimitMbps,
      currentDownMbps: currentDownMbps ?? this.currentDownMbps,
      currentUpMbps: currentUpMbps ?? this.currentUpMbps,
      connectionType: connectionType ?? this.connectionType,
      scheduleEnabled: scheduleEnabled ?? this.scheduleEnabled,
      scheduleStart: scheduleStart ?? this.scheduleStart,
      scheduleEnd: scheduleEnd ?? this.scheduleEnd,
      scheduleDays: scheduleDays ?? this.scheduleDays,
    );
  }
}

class LineStats {
  final String lineType; // 'FTTH', 'VDSL', '5G', 'LAN'
  final String? uptime;
  final String? wanIp;
  final String? firmwareVersion;

  // FTTH (Huawei EG8145V5 / DZS ZNID)
  final double? opticalRxDbm;
  final double? opticalTxDbm;
  final double? ontTempC;
  final String? gponState;

  // VDSL (WE ZTE H168N / Huawei HG630)
  final double? vdslDownSyncMbps;
  final double? vdslUpSyncMbps;
  final double? vdslMaxDownMbps;
  final double? vdslMaxUpMbps;
  final double? vdslDownSnrDb;
  final double? vdslUpSnrDb;
  final double? vdslDownAttenDb;
  final double? vdslUpAttenDb;

  // 5G / 4G (STC / Zain / Mobily)
  final int? rsrpDbm;
  final int? rsrqDb;
  final int? sinrDb;
  final String? cellBand;
  final String? cellId;
  final String? networkMode;

  const LineStats({
    required this.lineType,
    this.uptime,
    this.wanIp,
    this.firmwareVersion,
    this.opticalRxDbm,
    this.opticalTxDbm,
    this.ontTempC,
    this.gponState,
    this.vdslDownSyncMbps,
    this.vdslUpSyncMbps,
    this.vdslMaxDownMbps,
    this.vdslMaxUpMbps,
    this.vdslDownSnrDb,
    this.vdslUpSnrDb,
    this.vdslDownAttenDb,
    this.vdslUpAttenDb,
    this.rsrpDbm,
    this.rsrqDb,
    this.sinrDb,
    this.cellBand,
    this.cellId,
    this.networkMode,
  });
}

class WifiConfig {
  final bool loadedFromRouter;
  final String? ssid24;
  final String? password24;
  final bool enabled24;
  final bool hidden24;
  final String? ssid5;
  final String? password5;
  final bool enabled5;
  final String? guestSsid;
  final String? guestPassword;
  final bool guestEnabled;

  const WifiConfig({
    this.loadedFromRouter = false,
    this.ssid24,
    this.password24,
    this.enabled24 = true,
    this.hidden24 = false,
    this.ssid5,
    this.password5,
    this.enabled5 = false,
    this.guestSsid,
    this.guestPassword,
    this.guestEnabled = false,
  });

  WifiConfig copyWith({
    bool? loadedFromRouter,
    String? ssid24,
    String? password24,
    bool? enabled24,
    bool? hidden24,
    String? ssid5,
    String? password5,
    bool? enabled5,
    String? guestSsid,
    String? guestPassword,
    bool? guestEnabled,
  }) {
    return WifiConfig(
      loadedFromRouter: loadedFromRouter ?? this.loadedFromRouter,
      ssid24: ssid24 ?? this.ssid24,
      password24: password24 ?? this.password24,
      enabled24: enabled24 ?? this.enabled24,
      hidden24: hidden24 ?? this.hidden24,
      ssid5: ssid5 ?? this.ssid5,
      password5: password5 ?? this.password5,
      enabled5: enabled5 ?? this.enabled5,
      guestSsid: guestSsid ?? this.guestSsid,
      guestPassword: guestPassword ?? this.guestPassword,
      guestEnabled: guestEnabled ?? this.guestEnabled,
    );
  }
}

/// The fields of one SSID that changed; null means "leave as it is".
class WifiBandChange {
  final String? ssid;
  final String? password;
  final bool? enabled;
  final bool? hidden;

  const WifiBandChange._(this.ssid, this.password, this.enabled, this.hidden);

  static T? _diff<T>(T? a, T? b) => b != null && a != b ? b : null;

  factory WifiBandChange.band24(WifiConfig a, WifiConfig b) => WifiBandChange._(_diff(a.ssid24, b.ssid24),
      _diff(a.password24, b.password24), _diff(a.enabled24, b.enabled24), _diff(a.hidden24, b.hidden24));
  factory WifiBandChange.band5(WifiConfig a, WifiConfig b) =>
      WifiBandChange._(_diff(a.ssid5, b.ssid5), _diff(a.password5, b.password5), _diff(a.enabled5, b.enabled5), null);
  factory WifiBandChange.guest(WifiConfig a, WifiConfig b) => WifiBandChange._(_diff(a.guestSsid, b.guestSsid),
      _diff(a.guestPassword, b.guestPassword), _diff(a.guestEnabled, b.guestEnabled), null);

  bool get isEmpty => ssid == null && password == null && enabled == null && hidden == null;
}

class RouterSms {
  final String id;
  final String sender;
  final String content;
  final String date;
  final bool unread;

  const RouterSms({
    required this.id,
    required this.sender,
    required this.content,
    required this.date,
    this.unread = false,
  });
}
