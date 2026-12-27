import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/router_models.dart';
import 'device_naming.dart';
import 'router_driver.dart';

class SpeedTestResult {
  final int? pingMs;
  final double? downloadMbps;
  final double? uploadMbps;
  final bool failed;
  final DateTime timestamp;

  const SpeedTestResult({
    this.pingMs,
    this.downloadMbps,
    this.uploadMbps,
    this.failed = false,
    required this.timestamp,
  });
}

class AppState extends ChangeNotifier {
  static const _kProfilesKey = 'nm_router_profiles_v2';
  static const _kActiveProfileIdKey = 'nm_active_profile_id_v2';
  static const _kIsArabicKey = 'nm_is_arabic_v2';
  static const _kCustomNamesKey = 'nm_custom_names_v2';
  static const _kTrustedMacsKey = 'nm_trusted_macs_v2';
  static const _kSchedulesKey = 'nm_schedules_v2';
  static const _kPwdPrefix = 'nm_router_pwd_';

  final FlutterSecureStorage _secureStorage;

  AppState({FlutterSecureStorage? secureStorage})
      : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  bool _isArabic = true;
  bool _isLoading = false;
  bool _isConnected = false;
  String _connectionMessage = '';

  List<RouterProfile> _profiles = [];
  String? _activeProfileId;
  RouterDriver? _driver;

  List<ConnectedDevice> _devices = [];
  LineStats _lineStats = const LineStats(lineType: 'LAN');
  WifiConfig _wifiConfig = const WifiConfig(loadedFromRouter: false);
  bool _isLoadingWifi = false;
  List<RouterSms> _smsList = [];

  Map<String, String> _customNames = {};
  Set<String> _trustedMacs = {};
  Map<String, Map<String, dynamic>> _schedules = {};
  Timer? _scheduleTimer;
  final Set<String> _scheduleBlockedMacs = {};

  bool _isRunningSpeedTest = false;
  SpeedTestResult? _lastSpeedTest;

  bool get isArabic => _isArabic;
  bool get isLoading => _isLoading;
  bool get isLoadingWifi => _isLoadingWifi;
  bool get isConnected => _isConnected;
  String get connectionMessage => _connectionMessage;
  AppStrings get s => AppStrings(_isArabic);

  bool get hasProfiles => _profiles.isNotEmpty;
  List<RouterProfile> get profiles => List.unmodifiable(_profiles);
  RouterProfile? get activeProfile {
    if (_profiles.isEmpty) return null;
    if (_activeProfileId == null) return _profiles.first;
    final idx = _profiles.indexWhere((p) => p.id == _activeProfileId);
    return idx >= 0 ? _profiles[idx] : _profiles.first;
  }

  RouterCapabilities get capabilities => activeProfile?.type.capabilities ?? RouterType.genericLan.capabilities;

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

    _scheduleTimer?.cancel();
    _scheduleTimer = Timer.periodic(const Duration(minutes: 1), (_) => enforceSchedules());
    final profilesRaw = prefs.getString(_kProfilesKey);
    if (profilesRaw != null) {
      final list = jsonDecode(profilesRaw) as List;
      final loaded = <RouterProfile>[];
      for (final item in list) {
        final map = Map<String, dynamic>.from(item as Map);
        final id = map['id'] as String? ?? '';
        String pwd = '';
        try {
          pwd = await _secureStorage.read(key: '$_kPwdPrefix$id') ?? '';
        } catch (_) {}
        loaded.add(RouterProfile.fromJson(map, password: pwd));
      }
      _profiles = loaded;
    }

    // Start empty if no real router has been added yet (no automatic demo routers).
    if (_profiles.isNotEmpty) {
      _activeProfileId = prefs.getString(_kActiveProfileIdKey) ?? _profiles.first.id;
      if (!_profiles.any((p) => p.id == _activeProfileId)) {
        _activeProfileId = _profiles.first.id;
      }
      await connectActiveProfile();
    } else {
      notifyListeners();
    }
  }

  /// Explicitly opt-in to Demo Mode when the user clicks the Demo button.
  Future<void> enableDemoMode() async {
    const demoId = 'explicit_demo_router';
    final existing = _profiles.any((p) => p.id == demoId);
    if (!existing) {
      final demo = RouterProfile(
        id: demoId,
        name: _isArabic ? 'راوتر تجريبي (بيانات وهمية)' : 'Demo Router (Simulated)',
        countryCode: 'SA',
        ispName: 'Demo',
        gatewayIp: '192.168.100.1',
        username: 'demo',
        password: '',
        type: RouterType.huaweiEg8145v5Ftth,
        isDemo: true,
      );
      await addOrUpdateProfile(demo, selectImmediately: true);
    } else {
      await selectProfile(demoId);
    }
  }

  Future<void> toggleLanguage() async {
    _isArabic = !_isArabic;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kIsArabicKey, _isArabic);
    notifyListeners();
  }

  Future<void> selectProfile(String profileId) async {
    _activeProfileId = profileId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kActiveProfileIdKey, profileId);
    await connectActiveProfile();
  }

  Future<void> addOrUpdateProfile(RouterProfile profile, {bool selectImmediately = true}) async {
    // Save password ONLY in encrypted secure storage
    try {
      if (profile.password.isNotEmpty) {
        await _secureStorage.write(key: '$_kPwdPrefix${profile.id}', value: profile.password);
      } else {
        await _secureStorage.delete(key: '$_kPwdPrefix${profile.id}');
      }
    } catch (_) {}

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
    _profiles.removeWhere((p) => p.id == id);
    try {
      await _secureStorage.delete(key: '$_kPwdPrefix$id');
    } catch (_) {}
    await _persistProfiles();

    if (_profiles.isEmpty) {
      _activeProfileId = null;
      _driver?.dispose();
      _driver = null;
      _isConnected = false;
      _devices = [];
      _lineStats = const LineStats(lineType: 'LAN');
      _wifiConfig = const WifiConfig(loadedFromRouter: false);
      _smsList = [];
      notifyListeners();
    } else if (_activeProfileId == id) {
      await selectProfile(_profiles.first.id);
    } else {
      notifyListeners();
    }
  }

  Future<void> _persistProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    // RouterProfile.toJson() strips password — never written to plain-text SharedPreferences
    await prefs.setString(_kProfilesKey, jsonEncode(_profiles.map((p) => p.toJson()).toList()));
  }

  Future<void> connectActiveProfile() async {
    final profile = activeProfile;
    if (profile == null) return;

    _isLoading = true;
    notifyListeners();

    _driver?.dispose();
    _driver = RouterDriverFactory.create(profile);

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
      final enriched = await Future.wait(rawDevices.map(DeviceNaming.enrich));
      _devices = enriched.map(_applyLocalMetadata).toList();
      await enforceSchedules();
      _lineStats = await _driver!.fetchLineStats();
      await refreshWifiConfig();
      if (capabilities.supportsSms) {
        _smsList = await _driver!.fetchSms();
      } else {
        _smsList = [];
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> refreshWifiConfig() async {
    if (_driver == null) return;
    _isLoadingWifi = true;
    notifyListeners();
    try {
      _wifiConfig = await _driver!.fetchWifiConfig();
    } catch (_) {
      _wifiConfig = const WifiConfig(loadedFromRouter: false);
    }
    _isLoadingWifi = false;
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
      scheduleDays: sched != null
          ? ((sched['days'] as List?)?.map((e) => (e as num).toInt()).toList() ?? d.scheduleDays)
          : d.scheduleDays,
    );
  }

  Future<bool> toggleBlockDevice(ConnectedDevice device) async {
    final nextBlocked = !device.isBlocked;
    final ok = await (_driver?.setDeviceBlocked(device.mac, nextBlocked) ?? Future.value(false));
    if (ok) {
      _devices = _devices
          .map((d) => d.mac == device.mac ? d.copyWith(isBlocked: nextBlocked) : d)
          .toList();
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<bool> updateDeviceControl({
    required ConnectedDevice device,
    required String customName,
    required bool isTrusted,
    required int downloadLimitMbps,
    required int uploadLimitMbps,
    required bool scheduleEnabled,
    required String scheduleStart,
    required String scheduleEnd,
    List<int> scheduleDays = const [],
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
      'days': scheduleDays,
    };
    await prefs.setString(_kSchedulesKey, jsonEncode(_schedules));

    var qosApplied = true;
    if (downloadLimitMbps != device.downloadLimitMbps || uploadLimitMbps != device.uploadLimitMbps) {
      qosApplied = await (_driver?.setDeviceSpeedLimit(device.mac, device.ip, downloadLimitMbps, uploadLimitMbps) ??
          Future.value(false));
    }

    _devices = _devices
        .map((d) => d.mac == device.mac
            ? d.copyWith(
                customName: customName.trim().isEmpty ? null : customName.trim(),
                isTrusted: isTrusted,
                downloadLimitMbps: qosApplied ? downloadLimitMbps : d.downloadLimitMbps,
                uploadLimitMbps: qosApplied ? uploadLimitMbps : d.uploadLimitMbps,
                scheduleEnabled: scheduleEnabled,
                scheduleStart: scheduleStart,
                scheduleEnd: scheduleEnd,
                scheduleDays: scheduleDays,
              )
            : d)
        .toList();
    notifyListeners();
    return qosApplied;
  }


  /// Parental schedule: is [now] inside the device's cut-off window?
  static bool isInScheduleWindow({
    required bool enabled,
    required String start,
    required String end,
    required List<int> days,
    required DateTime now,
  }) {
    if (!enabled) return false;
    int mins(String t) {
      final p = t.split(':');
      return (int.tryParse(p.first) ?? 0) * 60 + (p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
    }
    final s = mins(start), e = mins(end), n = now.hour * 60 + now.minute;
    bool dayOk(DateTime d) => days.isEmpty || days.contains(d.weekday);
    if (s == e) return false;
    if (s < e) return dayOk(now) && n >= s && n < e;
    // Overnight window (e.g. 23:00-07:00): evening part belongs to today,
    // after-midnight part belongs to yesterday's schedule day.
    if (n >= s) return dayOk(now);
    if (n < e) return dayOk(now.subtract(const Duration(days: 1)));
    return false;
  }

  /// App-side enforcement: while the app runs (and on every refresh) it
  /// blocks/unblocks scheduled devices through the router MAC filter.
  /// Honest limit: if the app is killed, the last state stays until reopened.
  Future<void> enforceSchedules() async {
    if (_driver == null || _devices.isEmpty) return;
    final now = DateTime.now();
    var changed = false;
    for (final d in _devices) {
      final inWindow = isInScheduleWindow(
        enabled: d.scheduleEnabled, start: d.scheduleStart,
        end: d.scheduleEnd, days: d.scheduleDays, now: now);
      if (inWindow && !d.isBlocked) {
        if (await _driver!.setDeviceBlocked(d.mac, true)) {
          _scheduleBlockedMacs.add(d.mac);
          changed = true;
        }
      } else if (!inWindow && d.isBlocked && _scheduleBlockedMacs.contains(d.mac)) {
        if (await _driver!.setDeviceBlocked(d.mac, false)) {
          _scheduleBlockedMacs.remove(d.mac);
          changed = true;
        }
      }
    }
    if (changed) {
      _devices = _devices
          .map((d) => d.copyWith(isBlocked: _scheduleBlockedMacs.contains(d.mac) ? true : d.isBlocked))
          .toList();
      notifyListeners();
    }
  }

  Future<bool> saveWifiConfig(WifiConfig config) async {
    final ok = await (_driver?.updateWifiConfig(config) ?? Future.value(false));
    if (ok) {
      _wifiConfig = config.copyWith(loadedFromRouter: true);
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<bool> changeWifiChannel(int channel, {bool is5Ghz = false}) async {
    return await (_driver?.setWifiChannel(channel, is5Ghz: is5Ghz) ?? Future.value(false));
  }

  Future<bool> rebootRouter() async {
    return await (_driver?.reboot() ?? Future.value(false));
  }

  /// Real network ping + download test; NEVER fabricates fallback numbers if offline.
  Future<void> runSpeedAndPingTest() async {
    if (_isRunningSpeedTest) return;
    _isRunningSpeedTest = true;
    notifyListeners();

    int? pingMs;
    double? downMbps;
    double? upMbps;
    bool failed = false;

    try {
      final swPing = Stopwatch()..start();
      final sock = await Socket.connect('1.1.1.1', 443, timeout: const Duration(seconds: 3));
      swPing.stop();
      sock.destroy();
      pingMs = swPing.elapsedMilliseconds.clamp(1, 999);

      final swDown = Stopwatch()..start();
      final res = await http
          .get(Uri.parse('https://speed.cloudflare.com/__down?bytes=2000000'))
          .timeout(const Duration(seconds: 8));
      swDown.stop();
      if (res.statusCode == 200 && swDown.elapsedMilliseconds > 0) {
        final bits = res.bodyBytes.length * 8.0;
        final seconds = swDown.elapsedMilliseconds / 1000.0;
        downMbps = double.parse(((bits / seconds) / 1000000.0).toStringAsFixed(1));
      } else {
        failed = true;
      }
    } catch (_) {
      failed = true;
    }

    _lastSpeedTest = SpeedTestResult(
      pingMs: pingMs,
      downloadMbps: downMbps,
      uploadMbps: upMbps, // Upload test not measured — honestly stays null ("غير متاح")
      failed: failed && pingMs == null && downMbps == null,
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
