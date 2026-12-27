import 'package:flutter_test/flutter_test.dart';
import 'package:netmaster_router/models/router_models.dart';
import 'package:netmaster_router/services/app_state.dart';
import 'package:netmaster_router/services/oui_lookup.dart';
import 'package:netmaster_router/services/router_driver.dart';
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

  test('Unreachable Huawei FTTH driver returns null metrics and unloaded Wi-Fi (no fake numbers)', () async {
    const unreachable = RouterProfile(
      id: 'unreachable_ftth',
      name: 'Test',
      countryCode: 'SA',
      ispName: 'STC',
      gatewayIp: '192.0.2.1', // RFC 5737 TEST-NET-1 (unreachable)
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
    expect(wifi.ssid24, isNull);
    expect(wifi.password24, isNull);
  });

  test('OUI vendor lookup and category inference works for common devices', () {
    expect(OuiLookup.lookupVendor('A4:83:E7:2B:91:04'), 'Apple');
    expect(OuiLookup.lookupVendor('70:9E:29:44:C1:88'), 'Sony PlayStation');
    expect(OuiLookup.inferCategory('PlayStation-5', 'Sony PlayStation'), DeviceCategory.console);
    expect(OuiLookup.inferCategory('iPhone-16', 'Apple'), DeviceCategory.phone);
  });
}
