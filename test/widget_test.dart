import 'package:flutter_test/flutter_test.dart';
import 'package:netmaster_router/models/router_models.dart';
import 'package:netmaster_router/services/oui_lookup.dart';

void main() {
  test('OUI vendor lookup and category inference works for common devices', () {
    expect(OuiLookup.lookupVendor('A4:83:E7:2B:91:04'), 'Apple');
    expect(OuiLookup.lookupVendor('70:9E:29:44:C1:88'), 'Sony PlayStation');
    expect(OuiLookup.inferCategory('PlayStation-5', 'Sony PlayStation'), DeviceCategory.console);
    expect(OuiLookup.inferCategory('iPhone-16', 'Apple'), DeviceCategory.phone);
  });

  test('RouterType defaults match Egypt and KSA routers', () {
    expect(RouterType.huaweiEg8145v5Ftth.defaultGateway, '192.168.100.1');
    expect(RouterType.dzsZnidFtth.defaultGateway, '192.168.1.1');
    expect(RouterType.zteVdsl.defaultGateway, '192.168.1.1');
    expect(RouterType.huawei5gHilink.defaultGateway, '192.168.8.1');
  });
}
