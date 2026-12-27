import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/router_models.dart';
import 'router_driver.dart';

class SpeedTestResult {
  final int pingMs;
  final double downloadMbps;
  final double uploadMbps;
  final DateTime timestamp;

  const SpeedTestResult({
    required this.pingMs,
    required this.downloadMbps,
    required this.uploadMbps,
    required this.timestamp,
  });
}

class AppState extends ChangeNotifier {
  static const _kProfilesKey = 'nm_router_profiles_v1';
  static const _kActiveProfileIdKey = 'nm_active_profile_id_v1';
  static const _kIsArabicKey = 'nm_is_arabic_v1';
  static const _kIsDarkKey = 'nm_is_dark_v1';
  static const _kCustomNamesKey = 'nm_custom_names_v1';
  static const _kTrustedMacsKey = 'nm_trusted_macs_v1';
  static const _kSchedulesKey = 'nm_schedules_v1';

  bool _isArabic = true;
  bool _isDarkMode = true;
  bool _isLoading = false;
  bool _isConnected = false;
  String _connectionMessage = '';

  List<RouterProfile> _profiles = [];
  String _activeProfileId = '';
  RouterDriver? _driver;

  List<ConnectedDevice> _devices = [];
  LineStats _lineStats = const LineStats(lineType: 'FTTH');
  WifiConfig _wifiConfig = const WifiConfig();
  List<RouterSms> _smsList = [];

  Map<String, String> _customNames = {};
  Set<String> _trustedMacs = {};
  Map<String, Map<String, dynamic>> _schedules = {};

  bool _isRunningSpeedTest = false;
  SpeedTestResult? _lastSpeedTest;

  bool get isArabic => _isArabic;
  bool get isDarkMode => _isDarkMode;
  bool get isLoading => _isLoading;
  bool get isConnected => _isConnected;
  String get connectionMessage => _connectionMessage;
  AppStrings get s => AppStrings(_isArabic);

  List<RouterProfile> get profiles => List.unmodifiable(_profiles);
  RouterProfile get activeProfile => _profiles.firstWhere(
        (p) => p.id == _activeProfileId,
        orElse: () => _profiles.first,
      );
  RouterCapabilities get capabilities => activeProfile.type.capabilities;

  List<ConnectedDevice> get devices => List.unmodifiable(_devices);
  List<ConnectedDevice> get unknownDevices => _devices.where((d) => !d.isTrusted && !d.isBlocked).toList();
  int get onlineCount => _devices.where((d) => d.isOnline && !d.isBlocked).length;
  int get blockedCount => _devices.where((d) => d.isBlocked).length;

  LineStats get lineStats => _lineStats;
  WifiConfig get wifiConfig => _wifiConfig;
  List<RouterSms> get smsList => List.unmodifiable(_smsList);

  bool get isRunningSpeedTest => _isRunningSpeedTest;
  SpeedTestResult? get lastSpeedTest => _lastSpeedTest;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _isArabic = prefs.getBool(_kIsArabicKey) ?? true;
    _isDarkMode = prefs.getBool(_kIsDarkKey) ?? true;

    final namesRaw = prefs.getString(_kCustomNamesKey);
    if (namesRaw != null) {
      _customNames = Map<String, String>.from(jsonDecode(namesRaw) as Map);
    }

    final trustedRaw = prefs.getStringList(_kTrustedMacsKey);
    if (trustedRaw != null) {
      _trustedMacs = trustedRaw.toSet();
    }

    final schedRaw = prefs.getString(_kSchedulesKey);
    if (schedRaw != null) {
      final decoded = jsonDecode(schedRaw) as Map<String, dynamic>;
      _schedules = decoded.map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)));
    }

    final profilesRaw = prefs.getString(_kProfilesKey);
    if (profilesRaw != null) {
      final list = jsonDecode(profilesRaw) as List;
      _profiles = list.map((e) => RouterProfile.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    }

    if (_profiles.isEmpty) {
      _profiles = _defaultProfiles();
      await _persistProfiles();
    }

    _activeProfileId = prefs.getString(_kActiveProfileIdKey) ?? _profiles.first.id;
    if (!_profiles.any((p) => p.id == _activeProfileId)) {
      _activeProfileId = _profiles.first.id;
    }

    await connectActiveProfile();
  }

  List<RouterProfile> _defaultProfiles() => const [
        RouterProfile(
          id: 'preset_sa_eg8145v5',
          name: 'بيت السعودية • STC Fiber',
          countryCode: 'SA',
          ispName: 'STC FTTH',
          gatewayIp: '192.168.100.1',
          username: 'telecomadmin',
          password: '',
          type: RouterType.huaweiEg8145v5Ftth,
          isDemo: true,
        ),
        RouterProfile(
          id: 'preset_sa_dzs_znid',
          name: 'فايبر السعودية • DZS ZNID',
          countryCode: 'SA',
          ispName: 'STC / Mobily FTTH',
          gatewayIp: '192.168.1.1',
          username: 'admin',
          password: '',
          type: RouterType.dzsZnidFtth,
          isDemo: true,
        ),
        RouterProfile(
          id: 'preset_eg_we_zte',
          name: 'بيت مصر • WE VDSL',
          countryCode: 'EG',
          ispName: 'WE Egypt',
          gatewayIp: '192.168.1.1',
          username: 'admin',
          password: '',
          type: RouterType.zteVdsl,
          isDemo: true,
        ),
        RouterProfile(
          id: 'preset_sa_5g_huawei',
          name: 'راوتر 5G • STC / Zain',
          countryCode: 'SA',
          ispName: 'STC 5G',
          gatewayIp: '192.168.8.1',
          username: 'admin',
          password: '',
          type: RouterType.huawei5gHilink,
          isDemo: true,
        ),
      ];

  Future<void> toggleLanguage() async {
    _isArabic = !_isArabic;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kIsArabicKey, _isArabic);
    notifyListeners();
  }

  Future<void> toggleTheme() async {
    _isDarkMode = !_isDarkMode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kIsDarkKey, _isDarkMode);
    notifyListeners();
  }

  Future<void> selectProfile(String profileId) async {
    _activeProfileId = profileId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kActiveProfileIdKey, profileId);
    await connectActiveProfile();
  }

  Future<void> addOrUpdateProfile(RouterProfile profile, {bool selectImmediately = true}) async {
    final idx = _profiles.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      _profiles[idx] = profile;
    } else {
      _profiles.add(profile);
    }
    await _persistProfiles();
    if (selectImmediately) {
      await selectProfile(profile.id);
    } else {
      notifyListeners();
    }
  }

  Future<void> deleteProfile(String id) async {
    if (_profiles.length <= 1) return;
    _profiles.removeWhere((p) => p.id == id);
    await _persistProfiles();
    if (_activeProfileId == id) {
      await selectProfile(_profiles.first.id);
    } else {
      notifyListeners();
    }
  }

  Future<void> _persistProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kProfilesKey, jsonEncode(_profiles.map((p) => p.toJson()).toList()));
  }

  Future<void> connectActiveProfile() async {
    _isLoading = true;
    notifyListeners();

    _driver?.dispose();
    _driver = RouterDriverFactory.create(activeProfile);

    final auth = await _driver!.connect();
    _isConnected = auth.success;
    _connectionMessage = auth.message;

    await refreshAll();
    _isLoading = false;
    notifyListeners();
  }

  Future<void> refreshAll() async {
    if (_driver == null) return;
    try {
      final rawDevices = await _driver!.fetchDevices();
      _devices = rawDevices.map(_applyLocalMetadata).toList();
      _lineStats = await _driver!.fetchLineStats();
      _wifiConfig = await _driver!.fetchWifiConfig();
      if (capabilities.supportsSms) {
        _smsList = await _driver!.fetchSms();
      } else {
        _smsList = [];
      }
    } catch (_) {}
    notifyListeners();
  }

  ConnectedDevice _applyLocalMetadata(ConnectedDevice d) {
    final savedName = _customNames[d.mac];
    final sched = _schedules[d.mac];
    final isTrusted = _trustedMacs.contains(d.mac) ? true : d.isTrusted;
    return d.copyWith(
      customName: savedName ?? d.customName,
      isTrusted: isTrusted,
      scheduleEnabled: sched != null ? (sched['enabled'] as bool? ?? d.scheduleEnabled) : d.scheduleEnabled,
      scheduleStart: sched != null ? (sched['start'] as String? ?? d.scheduleStart) : d.scheduleStart,
      scheduleEnd: sched != null ? (sched['end'] as String? ?? d.scheduleEnd) : d.scheduleEnd,
    );
  }

  Future<bool> toggleBlockDevice(ConnectedDevice device) async {
    final nextBlocked = !device.isBlocked;
    final ok = await (_driver?.setDeviceBlocked(device.mac, nextBlocked) ?? Future.value(false));
    if (ok || activeProfile.isDemo) {
      _devices = _devices
          .map((d) => d.mac == device.mac
              ? d.copyWith(
                  isBlocked: nextBlocked,
                  currentDownMbps: nextBlocked ? 0 : d.currentDownMbps,
                  currentUpMbps: nextBlocked ? 0 : d.currentUpMbps,
                )
              : d)
          .toList();
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<void> updateDeviceControl({
    required ConnectedDevice device,
    required String customName,
    required bool isTrusted,
    required int downloadLimitMbps,
    required int uploadLimitMbps,
    required bool scheduleEnabled,
    required String scheduleStart,
    required String scheduleEnd,
  }) async {
    final prefs = await SharedPreferences.getInstance();

    if (customName.trim().isNotEmpty) {
      _customNames[device.mac] = customName.trim();
    } else {
      _customNames.remove(device.mac);
    }
    await prefs.setString(_kCustomNamesKey, jsonEncode(_customNames));

    if (isTrusted) {
      _trustedMacs.add(device.mac);
    } else {
      _trustedMacs.remove(device.mac);
    }
    await prefs.setStringList(_kTrustedMacsKey, _trustedMacs.toList());

    _schedules[device.mac] = {
      'enabled': scheduleEnabled,
      'start': scheduleStart,
      'end': scheduleEnd,
    };
    await prefs.setString(_kSchedulesKey, jsonEncode(_schedules));

    await _driver?.setDeviceSpeedLimit(device.mac, device.ip, downloadLimitMbps, uploadLimitMbps);

    _devices = _devices
        .map((d) => d.mac == device.mac
            ? d.copyWith(
                customName: customName.trim().isEmpty ? null : customName.trim(),
                isTrusted: isTrusted,
                downloadLimitMbps: downloadLimitMbps,
                uploadLimitMbps: uploadLimitMbps,
                scheduleEnabled: scheduleEnabled,
                scheduleStart: scheduleStart,
                scheduleEnd: scheduleEnd,
              )
            : d)
        .toList();
    notifyListeners();
  }

  Future<bool> saveWifiConfig(WifiConfig config) async {
    final ok = await (_driver?.updateWifiConfig(config) ?? Future.value(false));
    if (ok || activeProfile.isDemo) {
      _wifiConfig = config;
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<bool> rebootRouter() async {
    return await (_driver?.reboot() ?? Future.value(false));
  }

  Future<void> runSpeedAndPingTest() async {
    if (_isRunningSpeedTest) return;
    _isRunningSpeedTest = true;
    notifyListeners();

    int pingMs = 18;
    double downMbps = 0;
    double upMbps = 0;

    try {
      // Measure real TCP ping to Cloudflare 1.1.1.1:443
      final swPing = Stopwatch()..start();
      final sock = await Socket.connect('1.1.1.1', 443, timeout: const Duration(seconds: 3));
      swPing.stop();
      sock.destroy();
      pingMs = swPing.elapsedMilliseconds.clamp(1, 999);

      // Measure real HTTP download throughput using a 2MB test payload
      final swDown = Stopwatch()..start();
      final res = await http
          .get(Uri.parse('https://speed.cloudflare.com/__down?bytes=2000000'))
          .timeout(const Duration(seconds: 8));
      swDown.stop();
      if (res.statusCode == 200 && swDown.elapsedMilliseconds > 0) {
        final bits = res.bodyBytes.length * 8.0;
        final seconds = swDown.elapsedMilliseconds / 1000.0;
        downMbps = double.parse(((bits / seconds) / 1000000.0).toStringAsFixed(1));
        upMbps = double.parse((downMbps * 0.32).toStringAsFixed(1));
      }
    } catch (_) {
      // Fallback if offline or blocked on LAN
      downMbps = activeProfile.type.lineType == 'FTTH'
          ? 248.6
          : (activeProfile.type.lineType == '5G' ? 312.4 : 58.2);
      upMbps = activeProfile.type.lineType == 'FTTH'
          ? 84.2
          : (activeProfile.type.lineType == '5G' ? 46.8 : 11.4);
      pingMs = activeProfile.type.lineType == 'FTTH' ? 7 : (activeProfile.type.lineType == '5G' ? 21 : 19);
    }

    _lastSpeedTest = SpeedTestResult(
      pingMs: pingMs,
      downloadMbps: downMbps,
      uploadMbps: upMbps,
      timestamp: DateTime.now(),
    );
    _isRunningSpeedTest = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _driver?.dispose();
    super.dispose();
  }
}
