import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netmaster_router/models/router_models.dart';
import 'package:netmaster_router/screens/wifi_screen.dart' show wifiQrPayload;
import 'package:netmaster_router/services/app_state.dart';
import 'package:netmaster_router/services/dzs_driver.dart';
import 'package:netmaster_router/services/house_dns.dart';
import 'package:netmaster_router/services/oui_lookup.dart';
import 'package:netmaster_router/services/router_driver.dart';
import 'package:netmaster_router/services/router_identifier.dart';
import 'package:netmaster_router/services/router_http.dart';
import 'package:netmaster_router/services/speed_test.dart';
import 'package:netmaster_router/services/usage.dart';
import 'package:netmaster_router/services/update_service.dart';
import 'package:netmaster_router/services/wifi_channel_analyzer.dart';
import 'package:netmaster_router/widgets/speed_gauge.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Router that forgets blocked devices from its client list, like real ones.
class TwinRouter extends FakeRouter {
  @override
  Future<List<ConnectedDevice>> fetchDevices() async => [
        for (final (mac, ip, name, on) in [
          ('C6:50:30:42:0D:01', '192.0.2.4', 'HONOR-Magic-V5', true),
          ('3E:BF:C3:6E:00:01', '192.0.2.7', 'HONOR-Magic-V5', false),
          ('9A:BF:C3:6E:00:02', '192.0.2.9', 'Other-Phone-X', true),
        ])
          ConnectedDevice(mac: mac, ip: ip, hostname: name, vendor: '', category: DeviceCategory.phone, isOnline: on),
      ];
}

class DnsRouter extends FakeRouter implements HouseDnsControl {
  HouseDns dns;
  DnsRouter(this.dns);
  @override
  Future<HouseDns> fetchHouseDns() async => dns;
  @override
  Future<bool> setHouseDns(HouseDns d) async {
    dns = d;
    return true;
  }
}

class FakeRouter implements RouterDriver {
  final Set<String> blocked = {};
  final Set<String> offline = {};
  int signedOut = 0;
  bool connectHangs = false, refuse = false, onlyAddresses = false;
  static const tv = 'AA:BB:CC:00:00:01', pc = 'AC:BB:CC:00:00:02';

  @override
  Future<DriverAuthResult> connect() async {
    if (connectHangs) await Completer<void>().future;
    return DriverAuthResult(success: true, limited: refuse, retry: refuse, message: 'ok');
  }

  @override
  Future<List<ConnectedDevice>> fetchDevices() async => onlyAddresses ? const [ConnectedDevice(mac: '', ip: '192.0.2.49', hostname: '', vendor: '', category: DeviceCategory.unknown)] : [
        for (final (m, n) in [(tv, 'LivingRoomTV'), (pc, 'Work-Laptop')])
          if (!blocked.contains(m)) ConnectedDevice(mac: m, ip: '192.0.2.${m.codeUnitAt(16)}', hostname: n, vendor: '', category: DeviceCategory.unknown, isOnline: !offline.contains(m)),
      ];

  @override
  Future<Set<String>?> fetchBlockedMacs() async => null;

  @override
  Future<CommandResult> setDeviceBlocked(String mac, bool block) async {
    block ? blocked.add(mac) : blocked.remove(mac);
    return CommandResult.confirmed;
  }

  @override
  Future<LineStats> fetchLineStats() async => const LineStats(lineType: 'FTTH');
  @override
  Future<WifiConfig> fetchWifiConfig() async => const WifiConfig(loadedFromRouter: false);
  @override
  Future<List<RouterSms>> fetchSms() async => [];
  @override
  void dispose() {}
  @override
  String get problem => '';
  @override
  Future<void> signOut() async => signedOut++;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const profile = RouterProfile(
    id: 'p1',
    name: 'Home',
    countryCode: 'SA',
    ispName: 'STC',
    gatewayIp: '192.0.2.1',
    username: 'admin',
    password: 'x',
    type: RouterType.huaweiEg8145v5Ftth);

Future<void> until(bool Function() ok) async {
  for (var i = 0; i < 150 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  expect(ok(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'), (_) async => null);
  });

  Future<AppState> open(FakeRouter r) async {
    final s = AppState(createDriver: (_) => r);
    await s.init();
    return s;
  }

  test('launch does not wait for a router that never answers', () async {
    final first = await open(FakeRouter());
    await first.addOrUpdateProfile(profile);
    await until(() => first.devices.length == 2 && !first.isRefreshing);
    first.dispose();

    final sw = Stopwatch()..start();
    final s = await open(FakeRouter()..connectHangs = true);
    expect(sw.elapsedMilliseconds, lessThan(1000));
    expect(s.isReady, isTrue);
    // Opens on the last known state; the login happens in the background.
    expect(s.link, RouterLink.full);
    expect(s.isBusy, isFalse);
    expect(s.isUpdatingQuietly, isTrue);
    expect(s.devices.map((d) => d.hostname), containsAll(['LivingRoomTV', 'Work-Laptop']));
    expect(s.onlineCount, 2);
    s.dispose();
  });

  test('a blocked device stays listed and can be released after a restart', () async {
    final router = FakeRouter();
    var s = await open(router);
    await s.addOrUpdateProfile(profile);
    await until(() => s.devices.length == 2 && !s.isRefreshing);
    await s.setBlocked(s.deviceByMac(FakeRouter.tv)!, true);
    await s.refreshAll();
    expect(s.deviceByMac(FakeRouter.tv)!.isBlocked, isTrue);
    s.dispose();

    s = await open(router);
    await until(() => s.link == RouterLink.full && !s.isRefreshing);
    final tv = s.deviceByMac(FakeRouter.tv)!;
    expect(tv.isBlocked, isTrue);
    expect(s.nameOf(tv), 'LivingRoomTV');
    await s.setBlocked(tv, false);
    expect(router.blocked, isEmpty);
    s.dispose();
  });

  test('schedule releases what it blocked, but never a manual block', () async {
    final router = FakeRouter();
    final s = await open(router);
    await s.addOrUpdateProfile(profile);
    await until(() => s.devices.length == 2 && !s.isRefreshing);
    final night = DateTime(2026, 12, 27, 23, 30), noon = DateTime(2026, 12, 28, 12);
    await s.setBlocked(s.deviceByMac(FakeRouter.pc)!, true);
    for (final m in [FakeRouter.tv, FakeRouter.pc]) {
      await s.saveSchedule(s.deviceByMac(m)!, enabled: true, start: '23:00', end: '07:00', days: const []);
    }
    await s.enforceSchedules(at: night);
    expect(router.blocked, {FakeRouter.tv, FakeRouter.pc});
    await s.refreshAll();
    await s.enforceSchedules(at: noon);
    expect(router.blocked, {FakeRouter.pc});
    s.dispose();
  });

  test('schedule runs with the app closed, only on the home network', () async {
    final router = FakeRouter();
    var s = await open(router);
    await s.addOrUpdateProfile(profile);
    await until(() => s.devices.length == 2 && !s.isRefreshing);
    // A window that is off right now, so the open app does nothing itself.
    final base = DateTime.now().add(const Duration(hours: 3));
    String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    await s.saveSchedule(s.deviceByMac(FakeRouter.tv)!,
        enabled: true, start: hhmm(base), end: hhmm(base.add(const Duration(hours: 2))), days: const []);
    s.dispose();
    Future<bool> alarm(Duration after, {String gw = '192.0.2.1'}) => AppState.runSchedulesInBackground(
        gateway: () async => gw, at: base.add(after), createDriver: (_) => router);

    expect(await alarm(const Duration(minutes: 5), gw: '10.0.0.1'), isFalse);
    expect(router.blocked, isEmpty);
    // Still waiting, so it comes back in minutes rather than at the end time.
    final t = base.add(const Duration(minutes: 5));
    expect((await AppState.nextAlarm(at: t))!.difference(t).inMinutes, 10);
    expect(await alarm(const Duration(minutes: 5)), isTrue);
    expect(router.blocked, {FakeRouter.tv});
    expect(await alarm(const Duration(hours: 2, minutes: 5)), isTrue);
    expect(router.blocked, isEmpty);
  });

  test('next schedule change', () {
    final sunday = DateTime(2026, 12, 27, 20);
    Map<String, Map<String, dynamic>> one(List<int> days, {bool on = true}) =>
        {'m': {'enabled': on, 'start': '23:00', 'end': '07:00', 'days': days}};
    expect(AppState.nextChange(one(const []), sunday), DateTime(2026, 12, 27, 23));
    expect(AppState.nextChange(one(const []), DateTime(2026, 12, 27, 23)), DateTime(2026, 12, 28, 7));
    expect(AppState.nextChange(one(const [3]), sunday), DateTime(2026, 12, 30, 23));
    expect(AppState.nextChange(one(const [], on: false), sunday), isNull);
  });

  test('asks about a device only while it is connected', () async {
    final router = FakeRouter()..offline.add(FakeRouter.pc);
    final s = await open(router);
    await s.addOrUpdateProfile(profile);
    await until(() => s.devices.length == 2 && !s.isRefreshing);
    expect(s.unknownDevices.map((d) => d.mac), [FakeRouter.tv]);
    await s.trustDevice(s.unknownDevices.single);
    expect(s.unknownDevices, isEmpty);
    router.offline.clear();
    await s.refreshAll();
    expect(s.unknownDevices.map((d) => d.mac), [FakeRouter.pc]);
    s.dispose();
  });

  test('a failed read of the router keeps the devices already known', () async {
    final router = FakeRouter();
    final s = await open(router);
    await s.addOrUpdateProfile(profile);
    await until(() => s.devices.length == 2 && !s.isRefreshing);
    router.onlyAddresses = true;
    await s.refreshAll();
    expect({for (final d in s.devices) d.mac}, {FakeRouter.tv, FakeRouter.pc});
    s.dispose();
  });

  test('leaving the app gives the router session back', () async {
    final router = FakeRouter();
    final s = await open(router);
    await s.addOrUpdateProfile(profile);
    await until(() => s.devices.isNotEmpty && !s.isRefreshing);
    s.onPaused(after: const Duration(milliseconds: 50));
    await s.onResumed();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(router.signedOut, 0);
    s.onPaused(after: Duration.zero);
    await until(() => router.signedOut == 1);
    s.dispose();
  });

  test('a refused login is tried again unless the password is wrong', () async {
    final router = FakeRouter()..refuse = true;
    final s = await open(router);
    await s.addOrUpdateProfile(profile);
    await until(() => !s.isRefreshing);
    expect((s.link, s.willRetryLogin), (RouterLink.limited, true));
    s.dispose();
    expect(isWrongPassword('Invalid username or password'), isTrue);
    expect(isWrongPassword('no answer'), isFalse);
    expect(isWrongPassword('Another user is logged in'), isFalse);
  });

  group('sites for the whole house', () {
    const isp = (source: 'PPPoE', interface: 'ppp0.1', primary: '10.0.0.1', secondary: '10.0.0.2');
    late DnsRouter router;
    late AppState s;
    Future<void> start({bool blocks = true, bool breaks = false}) async {
      router = DnsRouter(isp);
      s = await open(router);
      await s.addOrUpdateProfile(profile);
      await until(() => !s.isRefreshing);
      AppState.dnsSettle = Duration.zero;
      AppState.probe = (server, name) async {
        final via = server == profile.gatewayIp ? router.dns.primary : server;
        if (server == profile.gatewayIp && breaks && router.dns != isp) return null;
        return !(blocks && via == HouseFilter.social.primary && name.contains('tiktok'));
      };
    }

    tearDown(() {
      AppState.probe = DnsProbe.resolves;
      s.dispose();
    });

    test('blocks, and puts back what was there', () async {
      await start();
      await s.refreshHouseFilter();
      expect(s.houseFilter, HouseFilter.off);
      expect(await s.setHouseFilter(HouseFilter.social), HouseFilterResult.done);
      expect((router.dns.source, router.dns.primary, s.houseFilter), ('Static', '76.76.2.3', HouseFilter.social));
      expect(await s.setHouseFilter(HouseFilter.off), HouseFilterResult.done);
      expect(router.dns, isp);
    });

    test('plain name servers and their speed', () async {
      await start();
      await s.measureDns();
      expect(s.dnsTimes.length, HouseFilter.values.length - 1);
      expect(s.dnsTimes[HouseFilter.google], isNotNull);
      expect(await s.setHouseFilter(HouseFilter.google), HouseFilterResult.done);
      expect(router.dns.primary, '8.8.8.8');
      expect(await s.setHouseFilter(HouseFilter.off), HouseFilterResult.done);
      expect(router.dns, isp);
    });

    test('changes nothing when the service does not block', () async {
      await start(blocks: false);
      expect(await s.setHouseFilter(HouseFilter.social), HouseFilterResult.notBlocked);
      expect(router.dns, isp);
    });

    test('goes back when names stop working', () async {
      await start(breaks: true);
      expect(await s.setHouseFilter(HouseFilter.social), HouseFilterResult.undone);
      expect((router.dns, s.houseFilter), (isp, HouseFilter.off));
    });
  });

  test('counts usage across restarts and renewals', () {
    var p = UsagePlan(renews: DateTime(2027, 1, 31)).edited(limitGb: 200, usedGb: 68.2, renews: DateTime(2027, 1, 31));
    p = p.add((down: 50 * UsagePlan.gb, up: UsagePlan.gb, line: 'ppp0'), DateTime(2027, 1, 1));
    expect(p.usedGb, closeTo(68.2, .01));
    p = p.add((down: 60 * UsagePlan.gb, up: 2 * UsagePlan.gb, line: 'ppp0'), DateTime(2027, 1, 2));
    expect(p.usedGb, closeTo(79.2, .01));
    p = p.add((down: 3 * UsagePlan.gb, up: 0, line: 'ppp0'), DateTime(2027, 1, 3)); // restarted
    expect(p.usedGb, closeTo(82.2, .01));
    p = UsagePlan.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>)!;
    p = p.add((down: 4 * UsagePlan.gb, up: 0, line: 'ppp0'), DateTime(2027, 2, 1));
    expect((p.usedGb, p.renews), (1.0, DateTime(2027, 2, 28)));
    p = p.add((down: 900 * UsagePlan.gb, up: 0, line: 'gpon0'), DateTime(2027, 2, 2)); // another line
    expect((p.usedGb, p.down), (1.0, UsagePlan.gb));
  });

  test('finds the internet line in the counters', () {
    const html = '<table><tr><td>Interface</td><td colspan=4>Received</td><td colspan=4>Transmitted</td></tr>'
        '<tr><td></td><td>Bytes</td><td>Pkts</td><td>Errs</td><td>Drops</td><td>Bytes</td><td>Pkts</td><td>Errs</td><td>Drops</td></tr>'
        '<tr><td>eth0</td><td>9</td><td>1</td><td>0</td><td>0</td><td>9</td><td>1</td><td>0</td><td>0</td></tr>'
        '<tr><td>gpon0</td><td>9000</td><td>1</td><td>0</td><td>0</td><td>800</td><td>1</td><td>0</td><td>0</td></tr>PPP</table>';
    final rows = DzsZnidFtthDriver.tableRows(html);
    expect(parseTraffic(rows), (down: 9000, up: 800, line: 'gpon0'));
    expect(parseTraffic([...rows, ['1', 'x'], ['ppp0.1', '7,000', '1', '0', '0', '600', '1', '0', '0']]), (down: 7000, up: 600, line: 'ppp0.1'));
    expect(parseTraffic([['eth0', '1', '2', '3', '4']]), isNull);
  });

  test('reads name server replies', () async {
    final server = await RawDatagramSocket.bind('127.0.0.1', 0);
    server.listen((_) {
      final q = server.receive();
      if (q == null) return;
      final name = String.fromCharCodes(q.data);
      List<int> a(List<int> ip) => [
            ...q.data.sublist(0, 2), 0x81, 0x80, 0, 1, 0, 1, 0, 0, 0, 0, ...q.data.sublist(12), //
            0xC0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, ...ip
          ];
      if (name.contains('gone')) {
        server.send([...q.data.sublist(0, 2), 0x81, 0x83, 0, 1, 0, 0, 0, 0, 0, 0, ...q.data.sublist(12)], q.address, q.port);
      } else {
        server.send(a(name.contains('zero') ? [0, 0, 0, 0] : [93, 1, 2, 3]), q.address, q.port);
      }
    });
    Future<bool?> ask(String n) => DnsProbe.resolves('127.0.0.1', n, port: server.port);
    expect([await ask('www.open.com'), await ask('zero.com'), await ask('gone.com')], [true, false, false]);
    server.close();
  });

  group('speed test', () {
    test('ignores the slow start', () {
      final m = ThroughputMeter();
      var bytes = 0;
      for (var ms = 100; ms <= 10000; ms += 100) {
        bytes += ms <= 2000 ? 100000 : 3000000; // 8 then 240 Mbps
        m.add(ms, bytes);
      }
      expect(m.result, closeTo(240, 1));
      expect(m.live, closeTo(240, 1));
    });

    test('measures a server of known speed', () async {
      final server = await HttpServer.bind('127.0.0.1', 0);
      // The whole server sends 10 MB/s = 80 Mbps, shared by all connections.
      final active = <HttpResponse>{};
      // One connection may get all of it, before the others have joined.
      final chunk = List.filled(200000, 1);
      final timer = Timer.periodic(const Duration(milliseconds: 20), (_) {
        for (final r in active) {
          r.add(chunk.sublist(0, 200000 ~/ active.length));
        }
      });
      server.listen((q) async {
        if (q.uri.path == '/__up') {
          try {
            await q.drain<void>();
            await q.response.close();
          } catch (_) {} // the test cuts uploads off when time is up
        } else if (q.uri.path == '/cdn-cgi/trace') {
          await q.response.close();
        } else {
          q.response.bufferOutput = false;
          active.add(q.response);
          unawaited(q.response.done.then((_) {}, onError: (_) {}).whenComplete(() => active.remove(q.response)));
        }
      });
      final events = await SpeedTest(
              base: Uri.parse('http://127.0.0.1:${server.port}'),
              downloadTime: const Duration(seconds: 4),
              uploadTime: const Duration(seconds: 2),
              rampUp: const Duration(seconds: 1),
              streams: 4)
          .run()
          .toList();
      timer.cancel();
      await server.close(force: true);
      final end = events.last;
      expect(end.phase, SpeedPhase.done);
      expect(end.downloadMbps, closeTo(80, 16));
      expect(end.uploadMbps, greaterThan(0));
      expect(end.pingMs, lessThan(50));
      expect(events.where((e) => e.phase == SpeedPhase.download).length, greaterThan(20));
    });

    test('fails clearly when there is no internet', () async {
      final events = await SpeedTest(base: Uri.parse('http://127.0.0.1:1')).run().toList();
      expect(events.last.phase, SpeedPhase.failed);
    });

    test('gauge scale', () {
      expect(SpeedGauge.position(0), 0);
      expect(SpeedGauge.position(100), 0.5);
      expect(SpeedGauge.position(5000), 1);
    });
  });

  test('maker list loads and names devices', () async {
    final reg = OuiLookup.parseRegistry(File('assets/data/oui.txt').readAsStringSync());
    expect(reg.length, greaterThan(9000));
    expect(OuiLookup.parseRegistry('Foo\tAABBCC112233'), {'AABBCC': 'Foo', '112233': 'Foo'});
    for (final (host, vendor, kind) in [
      ('LivingRoomTV', '', DeviceCategory.tv),
      ('[TV] Samsung 7 Series', 'Samsung', DeviceCategory.tv),
      ('Ahmeds-iPhone', 'Apple', DeviceCategory.phone),
      ('iPad', 'Apple', DeviceCategory.tablet),
      ('DESKTOP-A1B2', 'Intel', DeviceCategory.laptop),
      ('PS5-123', 'Sony', DeviceCategory.console),
      ('ESP_12AB', 'Espressif', DeviceCategory.iot),
      ('Galaxy-S23', 'Samsung', DeviceCategory.phone),
      ('', '', DeviceCategory.unknown),
    ]) {
      expect(OuiLookup.inferCategory(host, vendor), kind, reason: host);
    }
  });

  test('QR escapes reserved characters', () {
    expect(wifiQrPayload(r'My;Net', r'a:b\c"d,e'), r'WIFI:T:WPA;S:My\;Net;P:a\:b\\c\"d\,e;;');
    expect(wifiQrPayload('Open', null), 'WIFI:T:nopass;S:Open;;');
  });

  test('updater picks this app, not the first apk', () {
    expect(
        AppUpdateService.pickApkUrl(jsonDecode(
            '[{"name":"NetMaster-latest.apk","browser_download_url":"old"},{"name":"NetBig-latest.apk","browser_download_url":"new"},{"name":"NetBig-9.9.9.apk","browser_download_url":"numbered"}]')),
        'numbered');
  });

  test('strange certificates are accepted from home addresses only', () {
    expect(['192.168.100.1', '10.0.0.1', '172.20.1.1'].every(RouterHttpClient.isHomeAddress), isTrue);
    expect(['8.8.8.8', '172.40.1.1', 'github.com', '192.168.1.evil.com'].any(RouterHttpClient.isHomeAddress), isFalse);
  });

  test('this phone is listed once, not once per network name', () async {
    final s = await open(TwinRouter());
    await s.addOrUpdateProfile(profile);
    await until(() => !s.isRefreshing);
    AppState.debugMyIp = '192.0.2.4';
    await s.reload();
    await until(() => !s.isRefreshing);
    AppState.debugMyIp = null;
    expect(s.devices.map((d) => d.ip), ['192.0.2.4', '192.0.2.9']);
    expect(s.unknownDevices.map((d) => d.ip), ['192.0.2.9']);
    s.dispose();
  });

  test('analyzer never suggests radar channels', () {
    final r = WifiChannelAnalyzer.analyzeNetworks(const [
      ScannedWifiAp(ssid: 'Mine', bssid: '1', frequencyMhz: 5180, channel: 42, primaryChannel: 36, channelWidthMhz: 80, levelDbm: -45, is5Ghz: true, isCurrentNetwork: true),
      ScannedWifiAp(ssid: 'N', bssid: '2', frequencyMhz: 5200, channel: 42, primaryChannel: 40, channelWidthMhz: 80, levelDbm: -55, is5Ghz: true),
    ]);
    expect(r.currentChannel5, 36);
    expect(r.bestChannel5, 149);
    expect(r.radar5.map((s) => (s.channel, s.interferenceScore)), [(52, 0), (100, 0), (132, 0)]);
    expect([36, 52, 100, 132, 149].map((ch) => WifiChannelAnalyzer.blockCenter(ch, 80)), [42, 58, 106, 138, 155]);
  });

  test('blocking one device on a 5G router keeps the others blocked', () {
    const a = 'AA:BB:CC:00:00:01', b = 'AA:BB:CC:00:00:02';
    final first = HuaweiHilinkDriver.buildMacFilter(const [], a, true)!;
    final second = HuaweiHilinkDriver.buildMacFilter(HuaweiHilinkDriver.parseMacFilter(first), b, true)!;
    expect(HuaweiHilinkDriver.parseMacFilter(second).single.macs, [a, b]);
    final released = HuaweiHilinkDriver.buildMacFilter(HuaweiHilinkDriver.parseMacFilter(second), a, false)!;
    expect(HuaweiHilinkDriver.parseMacFilter(released).single.macs, [b]);
  });

  test('Huawei guest network is the second 2.4 GHz one', () {
    final rows = HuaweiFtthDriver.parseStWlanRows('function stWlan(domain,ssid,enable,Channel) {}'
        'new stWlan("InternetGatewayDevice.LANDevice.1.WLANConfiguration.1","Home","1","9");'
        'new stWlan("InternetGatewayDevice.LANDevice.1.WLANConfiguration.2","Visitors","0","9");'
        'new stWlan("InternetGatewayDevice.LANDevice.1.WLANConfiguration.5","Home-5G","1","36");');
    expect(HuaweiFtthDriver.guestRow(rows)?['ssid'], 'Visitors');
  });

  test('router type is recognised from its page', () {
    for (final (page, type) in [
      ("<title>EG8145V5</title><script>var x='/asp/GetRandCount.asp'</script>", RouterType.huaweiEg8145v5Ftth),
      ('Basic realm="DZS ZNID-GPON-2726A1"', RouterType.dzsZnidFtth),
      ('<title>ZXHN H188A V6.0</title>', RouterType.zteVdsl),
      ('<title>HG630 V2</title>', RouterType.huaweiVdsl),
      ('<title>ZTE MC801A</title>', RouterType.zte5gCpe),
      ('<title>TP-Link Wireless Router</title>', RouterType.tpLink),
      ('<title>Login</title><input type="password">', null),
    ]) {
      expect(RouterIdentifier.fromPage(page), type, reason: page);
    }
  });

  test('router is recognised behind a page that only forwards', () async {
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((q) {
      q.response.headers.contentType = ContentType.html;
      switch (q.uri.path) {
        case '/':
          q.response.write('<script>window.location="/login.html";</script>');
        case '/login.html':
          q.response.write('<title>DZS ZNID</title>');
        default:
          q.response.statusCode = 404;
      }
      q.response.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      expect(await RouterIdentifier.identify('127.0.0.1:${server.port}'), RouterType.dzsZnidFtth);
    }, _RealHttp());
    await server.close(force: true);
  });
}

class _RealHttp extends HttpOverrides {}
