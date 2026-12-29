import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/router_models.dart';
import 'device_naming.dart';
import 'dzs_driver.dart';
import 'house_dns.dart';
import 'router_work.dart';
import 'oui_lookup.dart';
import 'router_driver.dart';
import 'schedule_alarm.dart';
import 'speed_test.dart';
import 'usage.dart';

class SpeedTestResult {
  final int? pingMs;
  final int? jitterMs;
  final double? downloadMbps;
  final double? uploadMbps;
  final DateTime timestamp;

  const SpeedTestResult({this.pingMs, this.jitterMs, this.downloadMbps, this.uploadMbps, required this.timestamp});

  Map<String, dynamic> toJson() => {
        'ping': pingMs,
        'jitter': jitterMs,
        'down': downloadMbps,
        'up': uploadMbps,
        'at': timestamp.toIso8601String(),
      };

  factory SpeedTestResult.fromJson(Map<String, dynamic> j) => SpeedTestResult(
        pingMs: j['ping'] as int?,
        jitterMs: j['jitter'] as int?,
        downloadMbps: (j['down'] as num?)?.toDouble(),
        uploadMbps: (j['up'] as num?)?.toDouble(),
        timestamp: DateTime.tryParse('${j['at']}') ?? DateTime.now(),
      );
}

/// How far the app got with the active router.
enum RouterLink {
  connecting,

  /// Logged in: everything the router supports can be controlled.
  full,

  /// The router answers but the login is not confirmed.
  limited,
  offline,
}

/// Result of saving Wi-Fi settings, after reading them back.
enum WifiSaveOutcome { confirmed, unconfirmed, failed }

class AppState extends ChangeNotifier {
  static const _kProfilesKey = 'nm_router_profiles_v2';
  static const _kActiveProfileIdKey = 'nm_active_profile_id_v2';
  static const _kIsArabicKey = 'nm_is_arabic_v2';
  static const _kCustomNamesKey = 'nm_custom_names_v2';
  static const _kCustomKindsKey = 'nm_custom_kinds_v1';
  static const _kTrustedMacsKey = 'nm_trusted_macs_v2';
  static const _kSchedulesKey = 'nm_schedules_v2';
  static const _kThemeKey = 'nm_theme_v1';
  static const _kSpeedKey = 'nm_last_speed_v1';
  static const _kPwdPrefix = 'nm_router_pwd_';
  // Per router (suffix = profile id).
  static const _kBlocksPrefix = 'nm_blocks_v1_';
  static const _kLimitsPrefix = 'nm_limits_v1_';
  static const _kDevicesPrefix = 'nm_devices_v1_';
  static const _kLinkPrefix = 'nm_link_v1_';
  static const _kTrustCleanedKey = 'nm_trust_cleaned_v1';

  final FlutterSecureStorage _secureStorage;
  final RouterDriver Function(RouterProfile) _createDriver;

  AppState({FlutterSecureStorage? secureStorage, RouterDriver Function(RouterProfile)? createDriver})
      : _secureStorage = secureStorage ?? const FlutterSecureStorage(),
        _createDriver = createDriver ?? RouterDriverFactory.create;

  bool _ready = false;
  bool _disposed = false;
  bool _isArabic = true;
  ThemeMode _themeMode = ThemeMode.system;
  bool _isRefreshing = false;

  /// The login in progress. Commands wait for it instead of failing.
  Future<DriverAuthResult>? _login;

  /// Updating in the background while the last known state is on screen.
  bool _quiet = false;
  DateTime? _refreshedAt;
  RouterLink _link = RouterLink.offline;
  String _connectionMessage = '';
  String? _myIp;

  /// Set in tests.
  static String? debugMyIp;

  List<RouterProfile> _profiles = [];
  String? _activeProfileId;
  RouterDriver? _driver;

  /// Bumped on every router switch so late answers from the previous router
  /// are dropped.
  int _generation = 0;

  List<ConnectedDevice> _devices = [];
  LineStats _lineStats = const LineStats(lineType: 'LAN');
  WifiConfig _wifiConfig = const WifiConfig(loadedFromRouter: false);
  bool _isLoadingWifi = false;
  bool? _hasInternet;
  List<RouterSms> _smsList = [];

  Map<String, String> _customNames = {};
  Map<String, String> _customKinds = {};
  Set<String> _trustedMacs = {};
  Map<String, Map<String, dynamic>> _schedules = {};

  /// Devices this app blocked: MAC -> device snapshot + 'by' (user|schedule).
  /// Kept so a blocked device can still be found and released after it drops
  /// off the network, and after the app restarts.
  Map<String, Map<String, dynamic>> _blocks = {};
  Map<String, List<int>> _limits = {};
  Timer? _scheduleTimer;
  bool _enforcing = false;

  SpeedProgress _speed = const SpeedProgress();
  StreamSubscription<SpeedProgress>? _speedSub;
  SpeedTestResult? _lastSpeedTest;

  /// False until saved settings are read (a few milliseconds at launch).
  bool get isReady => _ready;
  bool get isArabic => _isArabic;
  ThemeMode get themeMode => _themeMode;
  bool get isRefreshing => _isRefreshing;

  /// Whether the user should see that the app is working.
  bool get isBusy => !_quiet && _waiting;

  /// Over as soon as the devices are shown; the rest arrives by itself.
  bool get _waiting => _login != null || (_isRefreshing && !_devicesShown);
  bool _devicesShown = false;

  /// Seconds the last login and the first device list took.
  int? loginSeconds, devicesSeconds, blockSeconds;

  /// Blocks (true) and releases (false) the router is still working on.
  final pendingBlocks = <String, bool>{};

  /// Of those, the ones already done on the first network.
  final halfDone = <String>{};

  /// Blocked on one Wi-Fi name but still free on the other.
  bool isPartlyBlocked(ConnectedDevice d) =>
      d.isBlocked && switch (_driver) { DzsZnidFtthDriver z => z.partBlocks.contains(d.mac), _ => false };

  /// Every step of the last block and its time.
  String get blockTimes => switch (_driver) { DzsZnidFtthDriver d => d.blockTimes, _ => '' };

  String? get connectionTimes {
    if (loginSeconds == null || devicesSeconds == null || (activeProfile?.isDemo ?? true)) return null;
    final slow = switch (_driver) { DzsZnidFtthDriver d => d.slowest, _ => null };
    return [
      t('الدخول $loginSeconds ث', 'Login ${loginSeconds}s'),
      t('الأجهزة $devicesSeconds ث', 'Devices ${devicesSeconds}s'),
      if (blockSeconds != null) t('آخر وقف $blockSeconds ث', 'Last block ${blockSeconds}s'),
      if (slow != null) '\u2066${slow.$1} ${(slow.$2.inMilliseconds / 1000).toStringAsFixed(1)}s\u2069',
    ].join(' · ');
  }

  /// What is shown is from last time and is being checked now.
  bool get isUpdatingQuietly => _quiet && _waiting;
  bool get isLoadingWifi => _isLoadingWifi;
  RouterLink get link => _link;
  String get connectionMessage => _connectionMessage;
  String get commandProblem => _driver?.problem ?? '';
  String? get myIp => _myIp;
  AppStrings get s => AppStrings(_isArabic);
  String t(String ar, String en) => _isArabic ? ar : en;

  bool get hasProfiles => _profiles.isNotEmpty;
  List<RouterProfile> get profiles => List.unmodifiable(_profiles);
  RouterProfile? get activeProfile {
    if (_profiles.isEmpty) return null;
    return _profiles.where((p) => p.id == _activeProfileId).firstOrNull ?? _profiles.first;
  }

  RouterCapabilities get capabilities => activeProfile?.type.capabilities ?? RouterType.genericLan.capabilities;

  /// Without the address this phone used on the router's other network.
  List<ConnectedDevice> get devices => List.unmodifiable(_devices.where((d) => d.isOnline || d.isBlocked || !isMyTwin(d)));
  List<ConnectedDevice> get unknownDevices => _devices.where(isUnknown).toList();

  /// A phone shows a different private MAC to each network name, so the
  /// router lists it once per name. Same full name and private MAC as this
  /// phone means most likely this phone.
  bool isMyTwin(ConnectedDevice d) {
    final me = _devices.where(isMyPhone).firstOrNull;
    return me != null &&
        d.mac != me.mac &&
        d.hasPrivateMac &&
        me.hasPrivateMac &&
        d.hostname.length >= 8 &&
        d.hostname == me.hostname &&
        !_customNames.containsKey(d.mac);
  }

  /// Asked about only while it is connected: that is when its owner can tell
  /// whose it is.
  bool isUnknown(ConnectedDevice d) => !d.isTrusted && !d.isBlocked && d.isOnline && !isMyPhone(d) && !isMyTwin(d);

  /// The router did not let us in and the app will try again by itself.
  /// Someone else holds the router's only session.
  bool get routerBusy => _link == RouterLink.limited && isRouterBusy(_connectionMessage);

  bool get willRetryLogin => _retry?.isActive ?? false;
  Timer? _retry;
  int _retries = 0;
  bool _retryable = false;
  int get onlineCount => devices.where((d) => d.isOnline && !d.isBlocked).length;
  int get blockedCount => _devices.where((d) => d.isBlocked).length;
  ConnectedDevice? deviceByMac(String mac) => _devices.where((d) => d.mac == mac).firstOrNull;
  String nameOf(ConnectedDevice d) => DeviceNaming.nameOf(d, arabic: _isArabic);
  bool isMyPhone(ConnectedDevice d) => _myIp != null && d.ip == _myIp;

  /// Null until checked.
  bool? get hasInternet => _hasInternet;
  LineStats get lineStats => _lineStats;
  WifiConfig get wifiConfig => _wifiConfig;
  List<RouterSms> get smsList => List.unmodifiable(_smsList);
  SpeedProgress get speed => _speed;
  SpeedTestResult? get lastSpeedTest => _lastSpeedTest;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  static Map<String, dynamic> _readMap(SharedPreferences prefs, String key) {
    try {
      final raw = prefs.getString(key);
      return raw == null ? {} : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  /// Reads saved settings only. The router is contacted afterwards, in the
  /// background, so the first screen never waits for the network.
  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _isArabic = prefs.getBool(_kIsArabicKey) ?? true;
    _themeMode = ThemeMode.values.asNameMap()[prefs.getString(_kThemeKey)] ?? ThemeMode.system;
    _customNames = _readMap(prefs, _kCustomNamesKey).map((k, v) => MapEntry(k, '$v'));
    _customKinds = _readMap(prefs, _kCustomKindsKey).map((k, v) => MapEntry(k, '$v'));
    _trustedMacs = (prefs.getStringList(_kTrustedMacsKey) ?? const []).toSet();
    if (!(prefs.getBool(_kTrustCleanedKey) ?? false)) {
      // Earlier versions took everyone on the router's list as known, also
      // those long gone. Only devices named here stay known; the rest are
      // asked about when they connect.
      _trustedMacs.removeWhere((mac) => !_customNames.containsKey(mac) && !_customKinds.containsKey(mac));
      await prefs.setStringList(_kTrustedMacsKey, _trustedMacs.toList());
      await prefs.setBool(_kTrustCleanedKey, true);
    }
    _schedules = _readMap(prefs, _kSchedulesKey).map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)));
    final speed = _readMap(prefs, _kSpeedKey);
    if (speed.isNotEmpty) _lastSpeedTest = SpeedTestResult.fromJson(speed);

    final profilesRaw = prefs.getString(_kProfilesKey);
    if (profilesRaw != null) {
      final maps = (jsonDecode(profilesRaw) as List).map((e) => Map<String, dynamic>.from(e as Map));
      _profiles = await Future.wait(maps.map((map) async {
        String pwd = '';
        try {
          pwd = await _secureStorage
                  .read(key: '$_kPwdPrefix${map['id']}')
                  .timeout(const Duration(seconds: 3)) ??
              '';
        } catch (_) {}
        return RouterProfile.fromJson(map, password: pwd);
      }));
    }
    _activeProfileId = prefs.getString(_kActiveProfileIdKey);
    if (activeProfile != null) {
      _loadSession(prefs, activeProfile!.id);
      final last = prefs.getString('$_kLinkPrefix${activeProfile!.id}');
      _link = RouterLink.values.asNameMap()[last] ?? RouterLink.connecting;
    }
    _scheduleTimer?.cancel();
    _scheduleTimer = Timer.periodic(const Duration(minutes: 1), (_) => enforceSchedules());
    _ready = true;
    notifyListeners();
    unawaited(OuiLookup.load());
    unawaited(ScheduleAlarm.init().then((_) async => ScheduleAlarm.arm(await nextAlarm())));
    if (activeProfile != null) unawaited(connectActiveProfile(quiet: _link != RouterLink.connecting));
  }

  void _clearSession() {
    _devices = [];
    _blocks = {};
    _limits = {};
    _lineStats = LineStats(lineType: activeProfile?.type.lineType ?? 'LAN');
    _wifiConfig = const WifiConfig(loadedFromRouter: false);
    _smsList = [];
    _hasInternet = null;
    _usage = null;
    _usageProblem = '';
  }

  /// Shows what was known last time right away, until the router answers.
  void _loadSession(SharedPreferences prefs, String id) {
    _clearSession();
    _blocks = _readMap(prefs, '$_kBlocksPrefix$id').map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)));
    _usage = UsagePlan.fromJson(_readMap(prefs, '$_kUsagePrefix$id'));
    _limits = _readMap(prefs, '$_kLimitsPrefix$id').map((k, v) => MapEntry(k, List<int>.from(v as List)));
    _devices = _readMap(prefs, '$_kDevicesPrefix$id')
        .entries
        .map((e) => _decorate(_deviceFromJson(e.key, Map<String, dynamic>.from(e.value as Map), online: true), null))
        .toList();
  }

  static Map<String, dynamic> _deviceToJson(ConnectedDevice d) =>
      {'ip': d.ip, 'host': d.hostname, 'vendor': d.vendor, 'kind': d.category.name, 'link': d.connectionType, 'on': d.isOnline};

  static ConnectedDevice _deviceFromJson(String mac, Map<String, dynamic> j, {bool online = false}) => ConnectedDevice(
        mac: mac,
        ip: '${j['ip'] ?? ''}',
        hostname: '${j['host'] ?? ''}',
        vendor: '${j['vendor'] ?? ''}',
        category: DeviceCategory.values.asNameMap()['${j['kind']}'] ?? DeviceCategory.unknown,
        connectionType: '${j['link'] ?? ''}',
        isOnline: online && j['on'] == true,
      );

  Future<void> _save(String key, Object value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(value));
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
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kIsArabicKey, _isArabic);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kThemeKey, mode.name);
  }

  Future<void> selectProfile(String profileId) async {
    _activeProfileId = profileId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kActiveProfileIdKey, profileId);
    _loadSession(prefs, profileId);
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
    final prefs = await SharedPreferences.getInstance();
    for (final k in [_kBlocksPrefix, _kLimitsPrefix, _kDevicesPrefix, _kUsagePrefix, _kLinkPrefix]) {
      await prefs.remove('$k$id');
    }

    if (_profiles.isEmpty) {
      _activeProfileId = null;
      _generation++;
      _driver?.dispose();
      _driver = null;
      _clearSession();
      _link = RouterLink.offline;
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

  /// With [quiet] the last known state stays on screen meanwhile.
  Future<void> connectActiveProfile({bool quiet = false}) async {
    final profile = activeProfile;
    if (profile == null) return;
    final gen = ++_generation;
    _houseFilter = null;
    _retry?.cancel();
    if (!quiet) _retries = 0;
    _quiet = quiet;
    if (!quiet) _link = RouterLink.connecting;
    _isRefreshing = false;

    _driver?.dispose();
    final driver = _driver = _createDriver(profile);
    DriverAuthResult auth;
    try {
      final login = _login = driver.connect().timeout(
          // The one that logs in through the router's page has to load it first.
          Duration(seconds: profile.type == RouterType.dzsZnidFtth ? 80 : 15));
      notifyListeners();
      final clock = Stopwatch()..start();
      auth = await login;
      loginSeconds = clock.elapsed.inSeconds;
    } catch (e) {
      auth = DriverAuthResult(success: false, message: '$e');
    }
    if (gen != _generation) return;
    _login = null;
    _link = !auth.success ? RouterLink.offline : (auth.limited ? RouterLink.limited : RouterLink.full);
    _connectionMessage = auth.message;
    _retryable = auth.retry;
    final busy = routerBusy;
    if (auth.retry && _retries < (busy ? 40 : 5)) {
      _retries++;
      _retry = Timer(busy ? const Duration(seconds: 20) : Duration(minutes: _retries), () => connectActiveProfile(quiet: true));
    }
    notifyListeners();
    await refreshAll();
  }

  /// Pull to refresh. Reconnects first when the last attempt failed.
  Future<void> reload() {
    _quiet = false;
    return _link == RouterLink.full ? refreshAll() : connectActiveProfile();
  }

  /// Each part shows up as soon as it is ready instead of waiting for all.
  Future<void> refreshAll() async {
    final driver = _driver;
    if (driver == null || _isRefreshing) return;
    final gen = _generation;
    _isRefreshing = true;
    _devicesShown = false;
    notifyListeners();
    try {
      _myIp = debugMyIp ?? await NetworkInfo().getWifiIP().timeout(const Duration(seconds: 2));
    } catch (_) {}
    await Future.wait([
      _refreshDevices(driver, gen),
      _guard(gen, driver.fetchLineStats, (v) => _lineStats = v),
      refreshWifiConfig(),
      _guard(gen, _checkInternet, (v) => _hasInternet = v),
      _refreshUsage(driver, gen),
      if (capabilities.supportsSms) _guard(gen, driver.fetchSms, (v) => _smsList = v),
    ]);
    if (gen != _generation) return;
    // A login that lets us read nothing is not a login.
    if (_link == RouterLink.full &&
        !activeProfile!.isDemo &&
        !_wifiConfig.loadedFromRouter &&
        !_devices.any((d) => d.hasRealMac)) {
      _link = RouterLink.limited;
    }
    _isRefreshing = false;
    _quiet = false;
    _refreshedAt = DateTime.now();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    final key = '$_kLinkPrefix${activeProfile!.id}';
    // Being out of the house says nothing about the next launch.
    _link == RouterLink.offline ? await prefs.remove(key) : await prefs.setString(key, _link.name);
  }

  /// Any one of these answering means the line works.
  Future<bool> _checkInternet() async {
    if (_driver is DemoRouterDriver) return true;
    final tries = await Future.wait(['1.1.1.1', '8.8.8.8'].map((ip) async {
      try {
        (await Socket.connect(ip, 443, timeout: const Duration(seconds: 3))).destroy();
        return true;
      } catch (_) {
        return false;
      }
    }));
    return tries.contains(true);
  }

  Future<void> _guard<T>(int gen, Future<T> Function() load, void Function(T) apply) async {
    try {
      final v = await load();
      if (gen != _generation) return;
      apply(v);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _refreshDevices(RouterDriver driver, int gen) async {
    try {
      final clock = Stopwatch()..start();
      // Asked together, but the list does not wait for the block pages.
      final blocks = driver.fetchBlockedMacs().then<Set<String>?>((v) => v, onError: (_) => null);
      var raw = await driver.fetchDevices();
      if (gen != _generation) return;
      // Without the router's own list only addresses are seen. That says who
      // is here now, but must not wipe out the devices already known.
      if (!raw.any((d) => d.hasRealMac) && _devices.any((d) => d.hasRealMac)) {
        final here = {for (final d in raw) d.ip};
        raw = [
          for (final d in _devices)
            if (d.hasRealMac) d.copyWith(isOnline: here.contains(d.ip)),
        ];
      }
      final known = {for (final d in _devices) d.mac: d};
      _devices = _merge([
        for (final d in raw)
          if (known[d.mac] case final old? when !DeviceNaming.isUsableName(d.hostname, d.ip))
            d.copyWith(hostname: old.hostname, vendor: old.vendor, category: old.category)
          else
            d,
      ], null);
      _devicesShown = true;
      devicesSeconds = clock.elapsed.inSeconds;
      notifyListeners();
      final blocked = await blocks;
      if (gen != _generation) return;
      final id = activeProfile!.id;

      if (blocked != null) {
        // The router's own list is the truth; forget anything released elsewhere.
        _blocks.removeWhere((mac, _) => !blocked.contains(mac));
        await _save('$_kBlocksPrefix$id', _blocks);
      }
      if (gen != _generation) return;

      // Keep names already discovered while the new lookup runs.
      final before = {for (final d in _devices) d.mac: d};
      _devices = _merge(
          raw.map((d) {
            final old = before[d.mac];
            if (old == null || DeviceNaming.isUsableName(d.hostname, d.ip)) return d;
            return d.copyWith(hostname: old.hostname, vendor: old.vendor, category: old.category);
          }).toList(),
          blocked);
      notifyListeners();

      final upnp = driver is DemoRouterDriver ? const <String, UpnpIdentity>{} : await UpnpIdentity.discover();
      final named = driver is DemoRouterDriver
          ? raw
          : await Future.wait(_devices.map((d) => DeviceNaming.enrich(d, upnp: upnp[d.ip])));
      if (gen != _generation) return;
      final now = {for (final d in _devices) d.mac: d};
      // Blocks or limits may have changed while names were being looked up.
      _devices = [
        for (final d in named)
          if (now[d.mac] case final cur?) cur.copyWith(hostname: d.hostname, vendor: d.vendor, category: _kindFor(d)),
        for (final d in _devices)
          if (!named.any((n) => n.mac == d.mac)) d,
      ];
      notifyListeners();
      await _save('$_kDevicesPrefix$id',
          {for (final d in _devices) d.mac: _deviceToJson(d)});
      await enforceSchedules();
    } catch (_) {}
  }

  List<ConnectedDevice> _merge(List<ConnectedDevice> raw, Set<String>? blocked) {
    final seen = raw.map((d) => d.mac).toSet();
    return [
      ...raw.map((d) => _decorate(d, blocked)),
      // Blocked devices usually vanish from the router's client list.
      for (final e in _blocks.entries)
        if (!seen.contains(e.key)) _decorate(_deviceFromJson(e.key, e.value), blocked),
      for (final mac in blocked ?? const <String>{})
        if (!seen.contains(mac) && !_blocks.containsKey(mac))
          _decorate(_deviceFromJson(mac, {'vendor': OuiLookup.lookupVendor(mac)}), blocked),
    ];
  }

  DeviceCategory _kindFor(ConnectedDevice d) =>
      DeviceCategory.values.asNameMap()[_customKinds[d.mac]] ?? d.category;

  /// Adds what only this app knows: names, kind, block, limits, schedule.
  ConnectedDevice _decorate(ConnectedDevice d, Set<String>? blocked) {
    final sched = _schedules[d.mac];
    final limits = _limits[d.mac];
    return d.copyWith(
      customName: _customNames[d.mac] ?? d.customName,
      category: _kindFor(d),
      isTrusted: !d.hasRealMac || _trustedMacs.contains(d.mac) || _blocks.containsKey(d.mac),
      isBlocked: blocked?.contains(d.mac) ?? _blocks.containsKey(d.mac),
      downloadLimitMbps: limits?[0],
      uploadLimitMbps: limits?[1],
      scheduleEnabled: sched?['enabled'] as bool?,
      scheduleStart: sched?['start'] as String?,
      scheduleEnd: sched?['end'] as String?,
      scheduleDays: (sched?['days'] as List?)?.map((e) => (e as num).toInt()).toList(),
    );
  }

  void _replace(String mac, ConnectedDevice Function(ConnectedDevice) change) {
    _devices = [for (final d in _devices) d.mac == mac ? change(d) : d];
    notifyListeners();
  }

  Future<void> refreshWifiConfig() async {
    final driver = _driver;
    if (driver == null) return;
    final gen = _generation;
    _isLoadingWifi = true;
    notifyListeners();
    WifiConfig? next;
    try {
      next = await driver.fetchWifiConfig();
    } catch (_) {}
    if (gen != _generation) return;
    _wifiConfig = next ?? const WifiConfig(loadedFromRouter: false);
    _isLoadingWifi = false;
    notifyListeners();
  }

  // ---- usage ----

  static const _kUsagePrefix = 'nm_usage_';

  /// Null until the user sets it up.
  UsagePlan? get usage => _usage;
  UsagePlan? _usage;
  String get usageProblem => _usageProblem;
  String _usageProblem = '';
  bool get supportsUsage => _driver is TrafficCounter;

  Future<void> _refreshUsage(RouterDriver driver, int gen) async {
    if (driver is! TrafficCounter || _usage == null) return;
    try {
      final now = await (driver as TrafficCounter).fetchTraffic();
      final plan = _usage;
      if (gen != _generation || plan == null) return;
      _usage = plan.add(now, DateTime.now());
      _usageProblem = '';
      await _save('$_kUsagePrefix${activeProfile!.id}', _usage!.toJson());
    } catch (e) {
      if (gen != _generation) return;
      _usageProblem = '$e'.replaceFirst('Bad state: ', '');
    }
    notifyListeners();
  }

  Future<void> setUsagePlan({required double limitGb, required double usedGb, required DateTime renews}) async {
    final profile = activeProfile, driver = _driver;
    if (profile == null || driver == null) return;
    // Counting restarts from the figure just typed in.
    _usage = UsagePlan(renews: renews).edited(limitGb: limitGb, usedGb: usedGb, renews: renews);
    await _save('$_kUsagePrefix${profile.id}', _usage!.toJson());
    notifyListeners();
    unawaited(_refreshUsage(driver, _generation));
  }

  // ---- sites for the whole house ----

  static const _kDnsBeforePrefix = 'nm_dns_before_';

  /// Replaced in tests.
  static Future<bool?> Function(String server, String name) probe = DnsProbe.resolves;
  static Duration dnsSettle = const Duration(seconds: 3);

  /// Null until read from the router.
  HouseFilter? get houseFilter => _houseFilter;
  HouseFilter? _houseFilter;
  bool get houseFilterFailed => _houseFilterFailed;
  bool _houseFilterFailed = false;
  bool get supportsHouseFilter => _driver is HouseDnsControl;

  /// How long each name server takes to answer this phone, in milliseconds;
  /// null when it does not answer, missing while it is being asked.
  Map<HouseFilter, int?> get dnsTimes => _dnsTimes;
  Map<HouseFilter, int?> _dnsTimes = {};

  Future<void> measureDns() async {
    _dnsTimes = {};
    await Future.wait([
      for (final f in HouseFilter.values.skip(1))
        () async {
          int? best;
          // The first answer may be slow only because nothing was cached.
          for (var i = 0; i < 3; i++) {
            final clock = Stopwatch()..start();
            if (await probe(f.primary, 'www.wikipedia.org') != true) break;
            final ms = clock.elapsedMilliseconds;
            if (best == null || ms < best) best = ms;
          }
          _dnsTimes = {..._dnsTimes, f: best};
          if (!_disposed) notifyListeners();
        }(),
    ]);
  }

  Future<void> refreshHouseFilter() async {
    final driver = _driver;
    if (driver is! HouseDnsControl) return;
    final gen = _generation;
    _houseFilterFailed = false;
    try {
      if (!await _loggedIn()) throw StateError('login');
      final now = HouseFilter.of(await (driver as HouseDnsControl).fetchHouseDns());
      if (gen != _generation) return;
      _houseFilter = now;
    } catch (_) {
      if (gen != _generation) return;
      _houseFilterFailed = true;
    }
    notifyListeners();
  }

  /// Nothing is changed unless the filter is seen working from this network,
  /// and the old setting comes back if names stop resolving.
  Future<HouseFilterResult> setHouseFilter(HouseFilter filter) async {
    final driver = _driver;
    final profile = activeProfile;
    if (driver is! HouseDnsControl || profile == null || !await _loggedIn()) return HouseFilterResult.unsupported;
    final router = driver as HouseDnsControl;
    const everyday = 'www.wikipedia.org';
    if (filter != HouseFilter.off) {
      if (await probe(filter.primary, everyday) != true) return HouseFilterResult.noAnswer;
      if (filter.blocks && await probe(filter.primary, filter.proof) != false) return HouseFilterResult.notBlocked;
    }
    final prefs = await SharedPreferences.getInstance();
    final key = '$_kDnsBeforePrefix${profile.id}';
    final HouseDns now;
    try {
      now = await router.fetchHouseDns();
    } catch (_) {
      return HouseFilterResult.failed;
    }
    if (HouseFilter.of(now) == HouseFilter.off) {
      await prefs.setStringList(key, [now.source, now.interface, now.primary, now.secondary]);
    }
    final saved = prefs.getStringList(key);
    final before = saved == null ? null : (source: saved[0], interface: saved[1], primary: saved[2], secondary: saved[3]);
    if (before == null && filter == HouseFilter.off) return HouseFilterResult.unknownBefore;

    final answered = await probe(profile.gatewayIp, everyday) == true;
    final ok = await router.setHouseDns(filter == HouseFilter.off
        ? before!
        : (source: 'Static', interface: now.interface, primary: filter.primary, secondary: filter.secondary));
    if (!ok) {
      await refreshHouseFilter();
      return HouseFilterResult.failed;
    }
    _houseFilter = filter;
    notifyListeners();
    // A router that never answered names itself cannot be judged this way.
    if (!answered) return HouseFilterResult.saved;
    var works = false;
    for (var tries = 0; tries < 5; tries++) {
      await Future<void>.delayed(dnsSettle);
      works = await probe(profile.gatewayIp, everyday) == true;
      if (!works) continue;
      if (!filter.blocks || await probe(profile.gatewayIp, filter.proof) == false) return HouseFilterResult.done;
    }
    if (works) return HouseFilterResult.saved;
    final back = await router.setHouseDns(now);
    await refreshHouseFilter();
    return back ? HouseFilterResult.undone : HouseFilterResult.failed;
  }

  Future<bool> _loggedIn() async {
    final login = _login;
    if (login == null) return true;
    try {
      return (await login).success;
    } catch (_) {
      return false;
    }
  }

  /// Names of devices sitting on a switched-off block list in the router.
  List<String> get oldBlocks => switch (_driver) {
        final OldBlockList d => [
            for (final mac in d.oldBlocks)
              _devices.where((e) => e.mac == mac).map(nameOf).firstOrNull ?? '\u2066$mac\u2069'
          ],
        _ => const [],
      };

  Future<CommandResult> setBlocked(ConnectedDevice device, bool block, {String by = 'user', bool dropOld = false}) async {
    final driver = _driver;
    if (driver == null || !device.hasRealMac) return CommandResult.failed;
    final gen = _generation;
    if (!await _loggedIn()) return CommandResult.failed;
    final id = activeProfile!.id;
    if (driver case final OldBlockList d) d.dropOldBlocks = dropOld;
    final clock = Stopwatch()..start();
    pendingBlocks[device.mac] = block;
    if (driver case final DzsZnidFtthDriver d) {
      d.onFirstNetwork = (mac) {
        for (final m in pendingBlocks.keys) {
          if (normalizeMac(m) == mac) halfDone.add(m);
        }
        notifyListeners();
      };
    }
    notifyListeners();
    final name = nameOf(device);
    RouterWork.start(block ? t('الراوتر بيوقف $name', 'Blocking $name') : t('الراوتر بيرجّع $name', 'Releasing $name'));
    var result = CommandResult.failed;
    try {
      result = await driver.setDeviceBlocked(device.mac, block);
    } finally {
      pendingBlocks.remove(device.mac);
      halfDone.remove(device.mac);
      blockSeconds = clock.elapsed.inSeconds;
      if (pendingBlocks.isEmpty) {
        RouterWork.stop(!_away
            ? ''
            : !result.accepted
                ? t('الراوتر منفذش الأمر على $name', 'The router did not apply it to $name')
                : block
                    ? t('النت اتوقف عن $name', 'Internet is off for $name')
                    : t('النت رجع لـ $name', 'Internet is back for $name'));
      }
      notifyListeners();
    }
    if (!result.accepted || gen != _generation) return result;
    if (block) {
      _blocks[device.mac] = {..._deviceToJson(device), 'by': by};
    } else {
      _blocks.remove(device.mac);
    }
    await _save('$_kBlocksPrefix$id', _blocks);
    _replace(device.mac, (d) => d.copyWith(isBlocked: block));
    return result;
  }

  Future<CommandResult> setSpeedLimit(ConnectedDevice device, int downMbps, int upMbps) async {
    final driver = _driver;
    if (driver == null) return CommandResult.failed;
    final gen = _generation;
    if (!await _loggedIn()) return CommandResult.failed;
    final id = activeProfile!.id;
    final result = await driver.setDeviceSpeedLimit(device.mac, device.ip, downMbps, upMbps);
    if (!result.accepted || gen != _generation) return result;
    if (downMbps == 0 && upMbps == 0) {
      _limits.remove(device.mac);
    } else {
      _limits[device.mac] = [downMbps, upMbps];
    }
    await _save('$_kLimitsPrefix$id', _limits);
    _replace(device.mac, (d) => d.copyWith(downloadLimitMbps: downMbps, uploadLimitMbps: upMbps));
    return result;
  }

  Future<void> saveIdentity(ConnectedDevice device, {required String name, required DeviceCategory kind}) async {
    final clean = name.trim();
    if (clean.isEmpty || clean == nameOf(device.copyWith(customName: ''))) {
      _customNames.remove(device.mac);
    } else {
      _customNames[device.mac] = clean;
    }
    _customKinds[device.mac] = kind.name;
    _replace(device.mac, (d) => d.copyWith(customName: _customNames[device.mac] ?? '', category: kind));
    await _save(_kCustomNamesKey, _customNames);
    await _save(_kCustomKindsKey, _customKinds);
    await trustDevice(device);
  }

  Future<void> trustDevice(ConnectedDevice device) async {
    _trustedMacs.add(device.mac);
    _replace(device.mac, (d) => d.copyWith(isTrusted: true));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kTrustedMacsKey, _trustedMacs.toList());
  }

  Future<void> saveSchedule(
    ConnectedDevice device, {
    required bool enabled,
    required String start,
    required String end,
    required List<int> days,
  }) async {
    _schedules[device.mac] = {'enabled': enabled, 'start': start, 'end': end, 'days': days};
    _replace(
        device.mac,
        (d) => d.copyWith(scheduleEnabled: enabled, scheduleStart: start, scheduleEnd: end, scheduleDays: days));
    await _save(_kSchedulesKey, _schedules);
    await enforceSchedules();
    await ScheduleAlarm.arm(await nextAlarm());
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

  /// The next moment any schedule starts or ends, or null when none is on.
  static DateTime? nextChange(Map<String, Map<String, dynamic>> schedules, DateTime now) {
    DateTime? best;
    for (final s in schedules.values) {
      if (s['enabled'] != true) continue;
      bool active(DateTime t) => _isActive(s, t);
      for (var day = 0; day <= 8; day++) {
        for (final key in const ['start', 'end']) {
          final p = '${s[key]}'.split(':').map(int.tryParse).toList();
          if (p.length != 2 || p.contains(null)) continue;
          final t = DateTime(now.year, now.month, now.day + day, p[0]!, p[1]!);
          if (!t.isAfter(now) || (best != null && !t.isBefore(best))) continue;
          if (active(t) != active(t.subtract(const Duration(minutes: 1)))) best = t;
        }
      }
    }
    return best;
  }

  static bool _isActive(Map<String, dynamic> s, DateTime now) => isInScheduleWindow(
      enabled: s['enabled'] == true,
      start: '${s['start']}',
      end: '${s['end']}',
      days: ((s['days'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
      now: now);

  static Map<String, Map<String, dynamic>> _readNested(SharedPreferences prefs, String key) =>
      _readMap(prefs, key).map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)));

  /// Devices a schedule still has to block (true) or release (false).
  static Map<String, bool> _due(
          Map<String, Map<String, dynamic>> schedules, Map<String, Map<String, dynamic>> blocks, DateTime now) =>
      {
        for (final e in schedules.entries)
          if (_isActive(e.value, now) && !blocks.containsKey(e.key)) e.key: true,
        for (final e in blocks.entries)
          if (e.value['by'] == 'schedule' && !(schedules[e.key] != null && _isActive(schedules[e.key]!, now)))
            e.key: false,
      };

  /// When the alarm should ring: soon if something is still waiting (say, the
  /// phone was out of the house), otherwise at the next start or end.
  static Future<DateTime?> nextAlarm({DateTime? at}) async {
    final now = at ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final schedules = _readNested(prefs, _kSchedulesKey);
    final id = prefs.getString(_kActiveProfileIdKey);
    final waiting = _due(schedules, _readNested(prefs, '$_kBlocksPrefix$id'), now).isNotEmpty;
    return waiting ? now.add(ScheduleAlarm.retry) : nextChange(schedules, now);
  }

  /// Runs from the alarm with no screen open: only sends what is due.
  /// Returns false when it should be tried again shortly, e.g. the phone is
  /// not on the home Wi-Fi yet.
  static Future<bool> runSchedulesInBackground({
    required Future<String?> Function() gateway,
    DateTime? at,
    FlutterSecureStorage storage = const FlutterSecureStorage(),
    RouterDriver Function(RouterProfile) createDriver = RouterDriverFactory.create,
  }) async {
    final now = at ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final profiles = (jsonDecode(prefs.getString(_kProfilesKey) ?? '[]') as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (profiles.isEmpty) return true;
    final activeId = prefs.getString(_kActiveProfileIdKey);
    final map = profiles.where((p) => p['id'] == activeId).firstOrNull ?? profiles.first;
    final id = '${map['id']}';
    final schedules = _readNested(prefs, _kSchedulesKey);
    final blocks = _readNested(prefs, '$_kBlocksPrefix$id');
    final known = _readNested(prefs, '$_kDevicesPrefix$id');

    final due = _due(schedules, blocks, now);
    if (due.isEmpty) return true;

    final password = await storage.read(key: '$_kPwdPrefix$id') ?? '';
    final profile = RouterProfile.fromJson(map, password: password);
    // Never send the router login to some other network's router.
    if (!profile.isDemo && await gateway() != profile.gatewayIp) return false;

    final driver = createDriver(profile);
    var done = true;
    try {
      if (!(await driver.connect()).success) return false;
      for (final MapEntry(key: mac, value: block) in due.entries) {
        final r = await driver.setDeviceBlocked(mac, block);
        if (r == CommandResult.failed) done = false;
        if (!r.accepted) continue;
        // The app may be open too, so change the saved list, not a copy.
        await prefs.reload();
        final latest = _readNested(prefs, '$_kBlocksPrefix$id');
        block ? latest[mac] = {...?known[mac], 'by': 'schedule'} : latest.remove(mac);
        await prefs.setString('$_kBlocksPrefix$id', jsonEncode(latest));
      }
    } finally {
      // The process may end right after this, so the session is closed first.
      try {
        await driver.signOut().timeout(const Duration(seconds: 5));
      } catch (_) {}
      driver.dispose();
    }
    return done;
  }

  /// Picks up blocks the background alarm made while this screen was away.
  Future<void> _reloadBlocks() async {
    final id = activeProfile?.id;
    if (id == null) return;
    final gen = _generation;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    if (gen != _generation) return;
    final before = _blocks;
    _blocks = _readNested(prefs, '$_kBlocksPrefix$id');
    // Only what changed: the router may also block devices we did not.
    _devices = [
      for (final d in _devices)
        before.containsKey(d.mac) == _blocks.containsKey(d.mac) ? d : d.copyWith(isBlocked: _blocks.containsKey(d.mac)),
    ];
  }

  /// Android may end the app any time after this, and a session left open
  /// would lock everyone out of a router that allows only one.
  /// A quick look at another app keeps it.
  void onPaused({Duration after = const Duration(seconds: 2)}) {
    _away = true;
    _retry?.cancel();
    _leave?.cancel();
    _leave = Timer(after, () async {
      _cutShort = _isRefreshing;
      try {
        await _driver?.signOut();
      } catch (_) {}
    });
  }

  Timer? _leave;
  bool _away = false;

  /// Leaving stopped a refresh halfway.
  bool _cutShort = false;

  Future<void> onResumed() async {
    _away = false;
    _leave?.cancel();
    if (!_ready || activeProfile == null) return;
    await _reloadBlocks();
    notifyListeners();
    if (_login != null || _isRefreshing) return;
    // A short trip to another app must not look like a fresh start.
    final last = _refreshedAt;
    final cut = _cutShort;
    _cutShort = false;
    if (last != null && !cut && !_retryable && DateTime.now().difference(last) < const Duration(minutes: 2)) return;
    _quiet = true;
    _retryable || _link == RouterLink.offline ? await connectActiveProfile(quiet: true) : await refreshAll();
  }

  /// While the app is open it checks every minute; [ScheduleAlarm] does the
  /// same work when it is closed.
  Future<void> enforceSchedules({DateTime? at}) async {
    if (_enforcing || _driver == null || _login != null) return;
    _enforcing = true;
    try {
      await _reloadBlocks();
      final now = at ?? DateTime.now();
      for (final d in List.of(_devices)) {
        final inWindow = isInScheduleWindow(
            enabled: d.scheduleEnabled, start: d.scheduleStart, end: d.scheduleEnd, days: d.scheduleDays, now: now);
        if (inWindow && !d.isBlocked && !isMyPhone(d)) {
          await setBlocked(d, true, by: 'schedule');
        } else if (!inWindow && _blocks[d.mac]?['by'] == 'schedule') {
          await setBlocked(d, false);
        }
      }
    } finally {
      _enforcing = false;
    }
  }

  /// Saves, reads the settings back, and reports what the router really holds.
  Future<WifiSaveOutcome> saveWifiConfig(WifiConfig next, {Duration settle = const Duration(seconds: 3)}) async {
    final driver = _driver;
    if (driver == null) return WifiSaveOutcome.failed;
    final gen = _generation;
    final current = _wifiConfig;
    final accepted = await driver.updateWifiConfig(current, next);
    await Future<void>.delayed(settle);
    WifiConfig after;
    try {
      after = await driver.fetchWifiConfig();
    } catch (_) {
      after = const WifiConfig(loadedFromRouter: false);
    }
    if (gen != _generation) return WifiSaveOutcome.unconfirmed;
    if (after.loadedFromRouter) {
      _wifiConfig = after;
      notifyListeners();
      final matches = WifiBandChange.band24(after, next).isEmpty &&
          WifiBandChange.band5(after, next).isEmpty &&
          WifiBandChange.guest(after, next).isEmpty;
      if (matches) return WifiSaveOutcome.confirmed;
      return accepted ? WifiSaveOutcome.unconfirmed : WifiSaveOutcome.failed;
    }
    return accepted ? WifiSaveOutcome.unconfirmed : WifiSaveOutcome.failed;
  }

  Future<CommandResult> changeWifiChannel(int channel, {bool is5Ghz = false}) async =>
      await _driver?.setWifiChannel(channel, is5Ghz: is5Ghz) ?? CommandResult.failed;

  Future<bool> rebootRouter() async => await _driver?.reboot() ?? false;

  void startSpeedTest({SpeedTest? test}) {
    if (_speed.running) return;
    _speed = const SpeedProgress(phase: SpeedPhase.ping);
    notifyListeners();
    _speedSub = (test ?? SpeedTest()).run().listen((p) {
      _speed = p;
      if (p.phase == SpeedPhase.done) {
        _lastSpeedTest = SpeedTestResult(
          pingMs: p.pingMs,
          jitterMs: p.jitterMs,
          downloadMbps: p.downloadMbps,
          uploadMbps: p.uploadMbps,
          timestamp: DateTime.now(),
        );
        unawaited(_save(_kSpeedKey, _lastSpeedTest!.toJson()));
      }
      notifyListeners();
    });
  }

  void stopSpeedTest() {
    _speedSub?.cancel();
    _speedSub = null;
    if (_speed.running) {
      _speed = const SpeedProgress();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _scheduleTimer?.cancel();
    _retry?.cancel();
    _leave?.cancel();
    _speedSub?.cancel();
    _driver?.dispose();
    super.dispose();
  }
}
