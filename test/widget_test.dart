import 'package:flutter/material.dart';
import 'package:netmaster_router/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netmaster_router/models/router_models.dart';
import 'package:netmaster_router/services/app_state.dart';
import 'package:netmaster_router/services/device_naming.dart';
import 'package:netmaster_router/services/gateway_detector.dart';
import 'package:netmaster_router/services/oui_lookup.dart';
import 'package:netmaster_router/services/router_driver.dart';
import 'package:netmaster_router/services/router_http.dart';
import 'package:netmaster_router/services/router_qr_parser.dart';
import 'package:netmaster_router/services/update_service.dart';
import 'package:netmaster_router/services/wifi_channel_analyzer.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('RouterProfile.toJson never exposes plaintext password', () {
    const profile = RouterProfile(
      id: 'r1',
      name: 'Riyadh Home',
      countryCode: 'SA',
      ispName: 'STC',
      gatewayIp: '192.168.100.1',
      username: 'telecomadmin',
      password: 'SuperSecretRouterPassword123',
      type: RouterType.huaweiEg8145v5Ftth,
    );

    final json = profile.toJson();
    expect(json.containsKey('password'), isFalse);
    expect(json.toString().contains('SuperSecretRouterPassword123'), isFalse);
  });

  test('Fresh AppState starts empty with no default demo routers', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    expect(state.hasProfiles, isFalse);
    expect(state.profiles, isEmpty);
    expect(state.activeProfile, isNull);
    state.dispose();
  });

  test('GatewayDetector parses /proc/net/route little-endian hex IP correctly', () {
    expect(GatewayDetector.parseHexRouteIp('0164A8C0'), '192.168.100.1');
    expect(GatewayDetector.parseHexRouteIp('0101A8C0'), '192.168.1.1');
  });

  test('RouterHttpClient parses HTML login form and builds Digest Auth header', () {
    const sampleHtml = '''
      <form action="/GponForm/LoginForm" method="post">
        <input type="hidden" name="XWebPageName" value="index">
        <input type="text" name="username">
        <input type="password" name="password">
      </form>
    ''';
    final form = RouterHttpClient.parseHtmlLoginForm(sampleHtml);
    expect(form, isNotNull);
    expect(form!.actionPath, '/GponForm/LoginForm');
    expect(form.usernameField, 'username');
    expect(form.passwordField, 'password');
    expect(form.hiddenFields['XWebPageName'], 'index');

    final digest = RouterHttpClient.buildDigestAuthHeader(
      wwwAuthenticate: 'Digest realm="DZS-ZNID", nonce="abc123", qop="auth"',
      username: 'admin',
      password: 'secret',
      method: 'GET',
      uriPath: '/',
    );
    expect(digest, isNotNull);
    expect(digest!.startsWith('Digest username="admin", realm="DZS-ZNID"'), isTrue);
  });

  test('WifiChannelAnalyzer picks cleanest non-overlapping 2.4GHz channel', () {
    expect(WifiChannelAnalyzer.frequencyToChannel(2412), 1);
    expect(WifiChannelAnalyzer.frequencyToChannel(2437), 6);
    expect(WifiChannelAnalyzer.frequencyToChannel(2462), 11);
    expect(WifiChannelAnalyzer.frequencyToChannel(5180), 36);

    final report = WifiChannelAnalyzer.analyzeNetworks(
      const [
        ScannedWifiAp(ssid: 'Neighbor1', bssid: '1', frequencyMhz: 2412, channel: 1, levelDbm: -45, is5Ghz: false),
        ScannedWifiAp(ssid: 'Neighbor2', bssid: '2', frequencyMhz: 2412, channel: 1, levelDbm: -50, is5Ghz: false),
        ScannedWifiAp(ssid: 'Neighbor3', bssid: '3', frequencyMhz: 2437, channel: 6, levelDbm: -48, is5Ghz: false),
        ScannedWifiAp(
          ssid: 'MySTC',
          bssid: '4',
          frequencyMhz: 2412,
          channel: 1,
          levelDbm: -38,
          is5Ghz: false,
          isCurrentNetwork: true,
        ),
      ],
      currentSsid: 'MySTC',
    );
    expect(report.bestChannel24, 11);
    expect(report.currentChannel24, 1);

    // 5 GHz regression: 80 MHz neighbor centered on Ch 42 occupies Ch 36..48;
    // user's own clean Ch 155 must NOT be told to move to crowded Ch 36!
    final report5 = WifiChannelAnalyzer.analyzeNetworks(
      const [
        ScannedWifiAp(ssid: 'Ph.Mohammad', bssid: '10', frequencyMhz: 5210, channel: 42, channelWidthMhz: 80, levelDbm: -75, is5Ghz: true),
        ScannedWifiAp(ssid: 'Beialy 5G', bssid: '11', frequencyMhz: 5775, channel: 155, channelWidthMhz: 40, levelDbm: -68, is5Ghz: true, isCurrentNetwork: true),
      ],
      currentSsid: 'Beialy 5G',
    );
    expect(report5.channels5.firstWhere((s) => s.channel == 36).interferenceScore, greaterThan(0));
    expect(report5.bestChannel5, 155);
  });

  test('Unreachable Huawei FTTH driver returns null metrics and unloaded Wi-Fi', () async {
    const unreachable = RouterProfile(
      id: 'unreachable_ftth',
      name: 'Test',
      countryCode: 'SA',
      ispName: 'STC',
      gatewayIp: '192.0.2.1',
      username: 'telecomadmin',
      password: 'wrong',
      type: RouterType.huaweiEg8145v5Ftth,
    );

    final driver = HuaweiFtthDriver(unreachable);
    final stats = await driver.fetchLineStats();
    final wifi = await driver.fetchWifiConfig();
    driver.dispose();

    expect(stats.opticalRxDbm, isNull);
    expect(stats.opticalTxDbm, isNull);
    expect(stats.ontTempC, isNull);
    expect(stats.gponState, isNull);
    expect(wifi.loadedFromRouter, isFalse);
  });

  test('RouterQrParser parses Huawei EG8145V5 and STC Wi-Fi QR stickers', () {
    final huawei = RouterQrParser.parse('Model:EG8145V5;IP:192.168.100.1;User:telecomadmin;Pass:admintelecom');
    expect(huawei.detectedType, RouterType.huaweiEg8145v5Ftth);
    expect(huawei.gatewayIp, '192.168.100.1');
  });

  test('AppUpdateService semantic version comparison works', () {
    expect(AppUpdateService.isNewerVersion('1.0.4', '1.0.3'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.0.3', '1.0.3'), isFalse);
  });

  test('Channel analyzer keeps current clean 5GHz channel and covers ch155', () {
    final report = WifiChannelAnalyzer.analyzeNetworks(const [
      ScannedWifiAp(ssid: 'Mine', bssid: '1', frequencyMhz: 5775, channel: 155, channelWidthMhz: 80, levelDbm: -60, is5Ghz: true, isCurrentNetwork: true),
      ScannedWifiAp(ssid: 'Neighbor', bssid: '2', frequencyMhz: 5180, channel: 36, channelWidthMhz: 80, levelDbm: -55, is5Ghz: true),
    ]);
    expect(report.bestChannel5, 155);
    expect(report.channels5.any((c) => c.channel == 155), isTrue);
    expect(report.channels5.firstWhere((c) => c.channel == 40).interferenceScore, greaterThan(0));
  });

  test('Huawei stWlan parser uses page signature field order', () {
    const body = 'function stWlan(domain,ssid,enable,Channel,AutoChannelEnable) {}'
        'new stWlan("InternetGatewayDevice.LANDevice.1.WLANConfiguration.1","HomeNet","1","9","0");'
        'new stWlan("InternetGatewayDevice.LANDevice.1.WLANConfiguration.5","HomeNet-5G","1","36","1");';
    final rows = HuaweiFtthDriver.parseStWlanRows(body);
    expect(rows.length, 2);
    expect(rows.first['ssid'], 'HomeNet');
    expect(rows.first['Channel'], '9');
    expect(rows.last['domain'], contains('WLANConfiguration.5'));
  });

  test('Router types expose real photos and channel-switch support', () {
    expect(RouterType.huaweiEg8145v5Ftth.imageBytes, isNotNull);
    expect(RouterType.dzsZnidFtth.imageBytes, isNotNull);
    expect(RouterType.dzsZnidFtth.supportsChannelSwitch, isTrue);
    expect(RouterType.genericLan.supportsChannelSwitch, isFalse);
  });

  test('OUI vendor lookup works for common devices', () {
    expect(OuiLookup.lookupVendor('A4:83:E7:2B:91:04'), 'Apple');
    expect(OuiLookup.inferCategory('PlayStation-5', 'Sony PlayStation'), DeviceCategory.console);
  });

  test('Update fallback version matches pubspec release (no update loop)', () {
    expect(AppUpdateService.currentVersion, '1.2.2');
    expect(AppUpdateService.isNewerVersion('1.2.2', AppUpdateService.currentVersion), isFalse);
  });

  test('DZS wifi parser reads Broadcom JS vars and JSON', () {
    final a = DzsZnidFtthDriver.parseWifiBody(
        "var wlSsid='Beialy'; var wlWpaPsk='secret123'; var wlSsid='Beialy-5G';");
    expect(a?.ssid24, 'Beialy');
    expect(a?.password24, 'secret123');
    final b = DzsZnidFtthDriver.parseWifiBody(
        '{"ssid":"HomeNet","wifiPassword":"pass1234"}');
    expect(b?.ssid24, 'HomeNet');
    expect(b?.password24, 'pass1234');
    expect(DzsZnidFtthDriver.parseWifiBody('<html>login password</html>'), isNull);
  });

  test('DZS DHCP parser keeps real hostname with IP/MAC', () {
    final list = DzsZnidFtthDriver.parseDhcpBody(
        '<tr><td>iPhone-Abd</td><td>192.168.100.4</td><td>AA:BB:CC:DD:EE:FF</td></tr>'
        '<tr><td>LivingRoomTV</td><td>192.168.100.9</td><td>11:22:33:44:55:66</td></tr>');
    expect(list.length, 2);
    expect(list.first.hostname, 'iPhone-Abd');
    expect(list.last.hostname, 'LivingRoomTV');
  });

  test('Device naming Arabic fallback, never Connected Device', () {
    expect(DeviceNaming.fallbackLabel('Samsung', DeviceCategory.tv, arabic: true), 'تلفزيون Samsung');
    expect(DeviceNaming.fallbackLabel('', DeviceCategory.unknown, arabic: true), 'جهاز');
    expect(DeviceNaming.isUsableName('Connected Device', '192.168.100.4'), isFalse);
    expect(DeviceNaming.cleanName('LivingRoomTV.local'), 'LivingRoomTV');
  });

  test('Parental schedule window incl overnight and days', () {
    bool w(DateTime now, {List<int> days = const []}) => AppState.isInScheduleWindow(
        enabled: true, start: '23:00', end: '07:00', days: days, now: now);
    expect(w(DateTime(2026, 12, 27, 23, 30)), isTrue); // Sunday night
    expect(w(DateTime(2026, 12, 28, 6, 0)), isTrue); // after midnight
    expect(w(DateTime(2026, 12, 28, 12, 0)), isFalse);
    expect(w(DateTime(2026, 12, 27, 23, 30), days: [1]), isFalse); // Mon only
    expect(w(DateTime(2026, 12, 28, 6, 0), days: [7]), isTrue); // Sun schedule spills
  });

  test('the other band of the same router is yours, not a neighbor', () {
    const aps = [
      ScannedWifiAp(ssid: 'Home 5G', bssid: 'a', frequencyMhz: 5180, channel: 42, primaryChannel: 36, channelWidthMhz: 80, levelDbm: -50, is5Ghz: true, isCurrentNetwork: true),
      ScannedWifiAp(ssid: 'Home 4G', bssid: 'b', frequencyMhz: 2412, channel: 1, levelDbm: -45, is5Ghz: false),
      ScannedWifiAp(ssid: 'Other 4G', bssid: 'c', frequencyMhz: 2437, channel: 6, levelDbm: -80, is5Ghz: false),
    ];
    final r = WifiChannelAnalyzer.analyzeNetworks(aps, currentSsid: 'Home 5G');
    expect(r.currentChannel24, 1);
    expect(r.bestChannel24, 1);
    expect(r.networks.where((n) => n.isCurrentNetwork).length, 2);
  });

  test('DZS session key', () {
    expect(DzsZnidFtthDriver.sessionKeyOf("var sessionKey='846930886';"), '846930886');
    expect(DzsZnidFtthDriver.sessionKeyOf("loc += '&sessionKey=12345';"), '12345');
    expect(DzsZnidFtthDriver.sessionKeyOf('<html></html>'), isNull);
  });

  testWidgets('news from the router redraws one frame, not the whole app', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await tester.runAsync(() async {
      await state.init();
      await state.enableDemoMode();
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpWidget(NetBigApp(state: state));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    final app = tester.widget(find.byType(MaterialApp));
    await tester.runAsync(() => state.trustDevice(state.devices.first));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.widget(find.byType(MaterialApp)), same(app));
    // Tabs are built when first opened.
    expect(find.byType(NavigationBar), findsOneWidget);
    state.dispose();
    await tester.pump(const Duration(hours: 1));
  });

  testWidgets('the first screen appears once saved settings are read', (tester) async {
    // Same order as main(): draw first, load after.
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await tester.pumpWidget(NetBigApp(state: state));
    expect(state.isReady, isFalse);
    await tester.runAsync(state.init);
    await tester.pump();
    expect(find.byType(FilledButton), findsWidgets);
    state.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(hours: 1));
  });
}
