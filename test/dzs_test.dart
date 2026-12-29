import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:netmaster_router/models/router_models.dart';
import 'package:netmaster_router/services/dzs_driver.dart';
import 'package:netmaster_router/services/router_driver.dart';
import 'package:netmaster_router/services/router_http.dart';

/// Behaves like the STC ZNID-GPON-2428B1: one session, a new key on every
/// page, a separate block list per network, and pages written in script.
class FakeZnid {
  late HttpServer server;
  String? session;
  int key = 1000, logins = 0;
  String network = 'wl0';
  final radioOn = {'wl0': true, 'wl1': true};
  final modes = <String, String>{};
  final lists = <String, List<String>>{};
  final requests = <String>[];
  bool ignoreCommands = false;

  static const son = '9A:11:9B:22:33:44', wife = 'A8:11:22:33:4B:55';

  Future<void> start() async {
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen(_answer);
  }

  String get host => '127.0.0.1:${server.port}';

  String get filter => '''<html><script>
var numWlAdaptor=2
var wlRefresh = '0';
if ( wlRefresh == '1' ) { var code = 'location="wlmacflt.cmd?action=refreshAll&sessionKey=${++key}"'; eval(code); }
function pageRefresh() { with ( document.forms[0] ) {
 var loc = 'wlmacflt.cmd?action=refreshAll'
 loc += '&sessionKey=$key';
 var code = 'location="' + loc
 + submitSelect(wlSsidIdx) + '"';
 eval(code);
} }
function frmLoad() { with ( document.forms[0] ) {
 setSelect(wlSsidIdx, '$network');
 if ( '${modes[network] ?? 'disabled'}' == 'disabled' )
 wlFltMacMode[0].checked = true;
 else if ( '${modes[network] ?? 'disabled'}' == 'allow' )
 wlFltMacMode[1].checked = true;
 else
 wlFltMacMode[2].checked = true;
} }
function addClick() {
 var loc = 'wlmacflt.cmd?action=add'; if ( '${radioOn[network.substring(0, 3)]! ? 1 : 0}' == '0' ) {
 alert('Cannot apply the change since wireless is currently disabled.');
 return;
 }
 with ( document.forms[0] ) {
 if ( isValidMacAddress(wlFltMacAddr.value) == false ) {
 msg = 'MAC address "' + wlFltMacAddr.value + '" is {invalid.'; alert(msg);
 return;
 } loc += '&wlFltMacAddr=' + wlFltMacAddr.value;
 }
 loc += '&view=viewAll';
 loc += '&wlSyncNvram=1';
 loc += '&sessionKey=$key';var code = 'location="' + loc + '"';
 eval(code);}
function removeClick(rml) {
 if ( '${radioOn[network.substring(0, 3)]! ? 1 : 0}' == '0' ) { alert('disabled'); return; }
 var lst = '';
 if (rml.length > 0) for (i = 0; i < rml.length; i++) { if ( rml[i].checked == true ) lst += rml[i].value + ', '; }
 else if ( rml.checked == true ) lst = rml.value;
 var loc = 'wlmacflt.cmd?action=remove&rmLst=' + lst;
 loc += '&sessionKey=$key';
 loc += '&view=viewAll';
 var code = 'location="' + loc + '"';
 eval(code);
}
function modeClick() {
 var loc = 'wlmacflt.cmd?action=save';
 if ( '1' == '0' ) { alert('disabled'); return; }
 with ( document.forms[0] ) {
 if ( wlFltMacMode[0].checked == true ) loc += '&wlFltMacMode=disabled';
 else if ( wlFltMacMode[1].checked == true ) loc += '&wlFltMacMode=allow';
 else loc += '&wlFltMacMode=deny';
 }
 loc += '&view=viewAll';
 loc += '&sessionKey=$key';
 var code = 'location="' + loc + '"';
 eval(code);
}
</script><body><form><select name='wlSsidIdx' onChange='pageRefresh()'><option value='wl0'>Home 4G</option>
<option value='wl0_1'>Guest1</option><option value='wl1'>Home 5G</option><option value='wl1_1'>Guest1_5G</option></select>
<td>MAC format: xx:xx:xx:xx:xx:xx</td><table id='macfilter'>
${(lists[network] ?? []).map((m) => "<tr><td align='center'>$m</td><td><input type='checkbox' name='rml' value='$m'></td></tr>").join('\n')}
</table></form></body></html>''';

  void _answer(HttpRequest q) async {
    final u = q.uri;
    requests.add('$u');
    final body = await utf8.decodeStream(q);
    final r = q.response..headers.contentType = ContentType.html;
    void send(String s) {
      r.write(s);
      r.close();
    }

    if (u.path == '/activatesession.cmd') {
      logins++;
      final f = Uri.splitQueryString(body);
      final ok = f['userid'] == 'admin' && utf8.decode(base64Decode(f['password']!)) == 'p@ss w0rd/+';
      if (ok && session == null) {
        session = 'S$logins';
        r.headers.add('Set-Cookie', 'SESSIONID=$session; path=/');
        return send("<script>top.location='/stcLogonMain.html'</script>");
      }
      return send("<script>alert('Wrong user or password')</script><!-- activatesession -->");
    }
    if (u.path == '/' || u.path == '/util.js') {
      return send(u.path == '/' ? "<frame src='stcLoggedOffScreen.html'>" : "var k='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';");
    }
    if (session == null || !q.cookies.any((c) => c.value == session)) {
      return send("<script>headerfrm.location.replace('stcButtonsOff.html');</script>");
    }
    switch (u.path) {
      case '/stclogout.cmd':
        session = null;
        send('bye');
      case '/dhcpinfo.html':
        send('''<table id='diag'><tr><td>Interface</td><td>Hostname</td><td>MAC Address</td><td>IP Address</td><td>Expires In</td></tr>
<tr><td>brvlan10</td><td>Sons-Phone</td><td>9a:11:9b:22:33:44</td><td>192.168.100.4</td><td>0</td><td>Static</td><td>wl0</td><td>x</td><td>android-dhcp-13</td></tr>
<tr><td>brvlan10</td><td></td><td>a8:11:22:33:4b:55</td><td>192.168.100.5</td><td>11:22:33</td><td>Dynamic</td><td>wl1</td><td>x</td><td></td></tr>
<tr><td>brvlan10</td><td>DESK1</td><td>00:11:22:33:4b:99</td><td>192.168.100.12</td><td>11:22:33</td><td>Dynamic</td><td>eth</td><td>x</td><td>MSFT 5.0</td></tr></table>''');
      case '/wlstationlist.cmd':
        send(u.queryParameters['curRadio'] == '1' ? '<table><tr><td>A8:11:22:33:4B:55&nbsp</td></tr></table>' : '<table></table>');
      case '/arpview.cmd':
        send('<table><tr><td>9a:11:9b:22:33:44</td></tr><tr><td>00:11:22:33:4b:99</td></tr></table>');
      case '/zhnwlcfg.cmd':
        final five = u.queryParameters['curRadio'] == '1';
        send("<script>var ssid_2 = 'no'; var ssid = '${five ? "Home 5G" : r"Abo\'s 4G"}'; var enbl_radio = '1'; var enbl = '1'; var hide = '0';</script>"
            "<input type='checkbox' name='wlEnbl_wl0v1' value='ON' ${five ? '' : 'checked'}><input type='checkbox' name='wlEnbl_wl1v1'>");
      case '/zhnwlsecurity.cmd':
        send("<script>var wpaPskKey = 'key12345';</script>");
      case '/stcFiberStatus.html':
        send("<script>var rxLvl='1'; var rxLvlDbm = '-19.50'; var txLvlDbm='2.10';</script>");
      case '/stcButtons.html':
        send("<script>function reboot() { var loc = 'stclogout.cmd?reboot=1'; if (confirm('sure?')) { eval(loc); } }</script>");
      case '/wlmacflt.cmd':
        final p = u.queryParameters;
        final a = p['action'];
        if (a != 'viewAll') {
          if (p['sessionKey'] != '$key') return send('<html>bad key</html>');
          if (a == 'refreshAll') network = p['wlSsidIdx'] ?? network;
          if (!ignoreCommands) {
            if (a == 'add') (lists[network] ??= []).add(p['wlFltMacAddr']!);
            if (a == 'remove') lists[network]?.removeWhere((m) => p['rmLst']!.split(', ').contains(m));
            if (a == 'save') modes[network] = p['wlFltMacMode']!;
          }
        }
        send(filter);
      default:
        r.statusCode = 404;
        send('');
    }
  }
}

class FakeBrowser implements RouterBrowser {
  final BrowserLogin login;
  final paths = <String>[];
  FakeBrowser(this.login);
  @override
  Future<BrowserLogin> signIn(String base, String user, String password) async => login;
  @override
  Future<RouterHttpResponse> get(String path) async {
    paths.add(path);
    final radio = path.endsWith('1') ? 1 : 0;
    final body = path.contains('zhnwladv')
        ? "var channel = '${channels[radio]}';"
        : path.contains('zhnwlsecurity')
            ? "var ssidIdx = 'wl$radio'; var wpaPskKey = 'key12345';"
            : path.contains('zhnwlcfg')
                ? "var ssid = 'Home$radio'; var enbl='1'; var enbl_radio='1'; var hide='0';"
                : "var rxLvlDbm = '-20';";
    return RouterHttpResponse(statusCode: 200, body: body, headers: const {});
  }

  final channels = ['1', '36'];
  final saved = <String>[];
  String? refuse;
  bool guestOn = false;

  @override
  Future<RouterPage> read(String path, {String? network}) async => (
        vars: {'mode': network == 'wl0_1' ? 'open' : 'psk2', 'wpaPskKey': network == 'wl0_1' ? 'guest1234' : 'key12345'},
        text: '',
        controls: [
          (name: 'wlEnbl_wl0v1', type: 'checkbox', value: 'on', on: guestOn),
          (name: 'wlSsid_wl0v1', type: 'text', value: 'Guest1', on: false),
        ],
      );

  @override
  Future<void> fill(String path, List<PageField> fields, {String? network}) async {
    if (refuse != null) throw StateError(refuse!);
    saved.add('$path ${network ?? ''} ${fields.map((f) => '${f.name}=${f.value}').join(' ')}');
    if (path.contains('zhnwladv')) channels[path.endsWith('1') ? 1 : 0] = fields.single.value;
    if (fields.any((f) => f.name.contains('Enbl_wl0v1'))) guestOn = true;
  }

  final lists = <String, Set<String>>{'wl0': {}, 'wl0_1': {}, 'wl1': {}};
  String radioOffSays = '';
  Set<String> old = {};

  @override
  Future<FilterResult> filter(String mac, bool block, {Iterable<String> skip = const [], bool dropOld = false, bool ready = false, String first = 'wl0'}) async {
    if (refuse case final why?) {
      if (why.contains('signed out')) refuse = null;
      throw StateError(why);
    }
    if (old.isNotEmpty && !dropOld) return (done: <String>[], refused: <String, String>{}, old: old, trace: 'old list');
    final off = radioOffSays.isEmpty ? <String>[] : ['wl1'];
    final on = lists.keys.where((n) => !skip.contains(n) && !off.contains(n)).toList();
    for (final n in on) {
      block ? lists[n]!.add(mac) : lists[n]!.remove(mac);
    }
    return (done: on, refused: {for (final n in off) n: radioOffSays}, old: <String>{}, trace: '');
  }

  @override
  void close() {}
}

void main() {
  late FakeZnid znid;
  late DzsZnidFtthDriver driver;
  DzsZnidFtthDriver make([String password = 'p@ss w0rd/+']) => DzsZnidFtthDriver(RouterProfile(
      id: 'z', name: 'STC', countryCode: 'SA', ispName: 'STC', type: RouterType.dzsZnidFtth, gatewayIp: znid.host, username: 'admin', password: password));

  setUp(() async {
    znid = FakeZnid();
    await znid.start();
    driver = make();
  });
  tearDown(() async {
    DzsZnidFtthDriver.openBrowser = null;
    await driver.signOut();
    driver.dispose();
    await znid.server.close(force: true);
  });

  test('logs in like the router page and reads devices, Wi-Fi and fiber', () async {
    final r = await driver.connect();
    expect((r.success, r.limited), (true, false), reason: r.message);
    final (devices, wifi, line) = await (driver.fetchDevices(), driver.fetchWifiConfig(), driver.fetchLineStats()).wait;
    expect(devices.map((d) => (d.mac, d.ip, d.hostname, d.isOnline)), [
      (FakeZnid.son, '192.168.100.4', 'Sons-Phone', false),
      (FakeZnid.wife, '192.168.100.5', '', true),
      ('00:11:22:33:4B:99', '192.168.100.12', 'DESK1', true),
    ]);
    expect(devices[1].connectionType, 'Wi-Fi 5 GHz');
    expect((wifi.ssid24, wifi.ssid5, wifi.password24, wifi.enabled5), ("Abo's 4G", 'Home 5G', 'key12345', true));
    expect((line.opticalRxDbm, line.opticalTxDbm), (-19.5, 2.1));
    expect(znid.logins, 1);
  });

  test('blocks on every network that is on, and releases again', () async {
    await driver.connect();
    expect(await driver.setDeviceBlocked(FakeZnid.son, true), CommandResult.confirmed);
    expect(znid.lists, {'wl0': [FakeZnid.son], 'wl0_1': [FakeZnid.son], 'wl1': [FakeZnid.son]});
    expect(znid.modes, {'wl0': 'deny', 'wl0_1': 'deny', 'wl1': 'deny'});
    expect(await driver.setDeviceBlocked(FakeZnid.wife, true), CommandResult.confirmed);
    expect(await driver.fetchBlockedMacs(), {FakeZnid.son, FakeZnid.wife});
    expect(await driver.setDeviceBlocked(FakeZnid.son, false), CommandResult.confirmed);
    expect(await driver.fetchBlockedMacs(), {FakeZnid.wife});
  });

  test('a radio that is off does not stop the block', () async {
    znid.radioOn['wl1'] = false;
    await driver.connect();
    expect(await driver.setDeviceBlocked(FakeZnid.son, true), CommandResult.confirmed);
    expect(znid.lists.containsKey('wl1'), isFalse);
  });

  test('never claims a block the router did not keep', () async {
    znid.ignoreCommands = true;
    await driver.connect();
    expect(await driver.setDeviceBlocked(FakeZnid.son, true), CommandResult.failed);
  });

  test('leaves an allow list and an old switched-off list alone', () async {
    await driver.connect();
    znid.modes['wl1'] = 'allow';
    expect(await driver.setDeviceBlocked(FakeZnid.son, true), CommandResult.failed);
    znid.modes.clear();
    znid.lists['wl1'] = [FakeZnid.wife];
    expect(await driver.setDeviceBlocked(FakeZnid.son, true), CommandResult.failed);
    expect(znid.requests.where((r) => r.contains(RegExp('action=(add|remove|save)'))), isEmpty);
  });

  test('signs in again when the session ended, and gives it back', () async {
    await driver.connect();
    znid.session = null;
    expect(await driver.fetchBlockedMacs(), isEmpty);
    expect(znid.logins, 2);
    await driver.signOut();
    expect(znid.session, isNull);
  });

  test('a wrong password is tried once and explained', () async {
    final wrong = make('nope');
    final r = await wrong.connect();
    expect((r.success, r.limited), (true, true));
    expect(r.message, contains('Wrong user or password'));
    expect(await wrong.setDeviceBlocked(FakeZnid.son, true), CommandResult.failed);
    expect(znid.logins, 1);
    wrong.dispose();
  });

  test('the router page gets the session while it is open', () async {
    await driver.connect();
    await DzsZnidFtthDriver.lendSession();
    expect(znid.session, isNull);
    final waiting = driver.fetchBlockedMacs();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(znid.logins, 1);
    DzsZnidFtthDriver.takeBackSession();
    expect(await waiting, isEmpty);
  });

  test('goes through the router page when the app has one', () async {
    final page = FakeBrowser((ok: true, tried: true, says: ''));
    DzsZnidFtthDriver.openBrowser = () => page;
    expect((await driver.connect()).limited, isFalse);
    expect((await driver.fetchLineStats()).opticalRxDbm, -20);
    expect(page.paths, ['/stcFiberStatus.html']);
    expect(await driver.setWifiChannel(6), CommandResult.confirmed);
    expect(await driver.setWifiChannel(44, is5Ghz: true), CommandResult.confirmed);
    expect(page.channels, ['6', '44']);
    expect(znid.logins, 0);
  });

  test('fills the Wi-Fi pages, and a guest network always gets a password', () async {
    final page = FakeBrowser((ok: true, tried: true, says: ''));
    DzsZnidFtthDriver.openBrowser = () => page;
    await driver.connect();
    final now = await driver.fetchWifiConfig();
    expect((now.ssid24, now.ssid5, now.guestSsid, now.guestEnabled), ('Home0', 'Home1', 'Guest1', false));
    expect(await driver.updateWifiConfig(now, now.copyWith(guestSsid: 'Visitors', guestPassword: 'guest1234', guestEnabled: true)), isTrue);
    expect(page.saved, [
      '/zhnwlsecurity.cmd?curRadio=0 wl0_1 ^wlAuthMode\$=psk2 wpa_?psk|psk_?key|passphrase=guest1234',
      r'/zhnwlcfg.cmd?curRadio=0  ^wlEnbl_wl0v1$=1 ^wl\w*ssid\w*_wl0v1$=Visitors',
    ]);
    expect((await driver.fetchWifiConfig()).guestPassword, 'guest1234');
    page.saved.clear();
    expect(await driver.updateWifiConfig(now, now.copyWith(ssid24: 'New', password5: 'other5678')), isTrue);
    expect(page.saved, [
      '/zhnwlsecurity.cmd?curRadio=1 wl1 wpa_?psk|psk_?key|passphrase=other5678',
      r'/zhnwlcfg.cmd?curRadio=0  ^wlSsid$=New',
    ]);
    page.refuse = 'Not allowed';
    expect(await driver.setWifiChannel(11), CommandResult.failed);
    expect(driver.problem, 'Not allowed');
  });

  test('fiber levels from variables or from the written page', () {
    expect(DzsZnidFtthDriver.fiberLevels({'rxLvl': '120', 'rxLvlDbm': '-19.5', 'txLvlDbm': '2.1'}, ''), (-19.5, 2.1));
    expect(DzsZnidFtthDriver.fiberLevels({}, 'Rx Power Level: -21.30 dBm Tx Power Level: 2.5 dBm'), (-21.3, 2.5));
    expect(DzsZnidFtthDriver.fiberLevels({'rxLvlDbm': ''}, 'nothing'), (null, null));
  });

  test('a login the page refused is not sent a second time', () async {
    DzsZnidFtthDriver.openBrowser = () => FakeBrowser((ok: false, tried: true, says: 'Invalid user'));
    final r = await driver.connect();
    expect(r.limited, isTrue);
    expect(r.message, contains('Invalid user'));
    expect(znid.logins, 0);
  });

  test('logs in by itself when the page does not open', () async {
    DzsZnidFtthDriver.openBrowser = () => FakeBrowser((ok: false, tried: false, says: 'no login form'));
    expect((await driver.connect()).limited, isFalse);
    expect(znid.logins, 1);
  });

  test('restart uses the address of the router button', () async {
    await driver.connect();
    expect(await driver.reboot(), isTrue);
    expect(znid.requests, contains('/stclogout.cmd?reboot=1'));
  });

  test('blocks with the buttons of the router page and says why it cannot', () async {
    final page = FakeBrowser((ok: true, tried: true, says: ''));
    DzsZnidFtthDriver.openBrowser = () => page;
    const mac = '5A:00:00:00:00:09';
    expect(await driver.setDeviceBlocked(mac, true), CommandResult.confirmed);
    // The guest network is off, so nobody can join it.
    expect(page.lists, {'wl0': {mac}, 'wl0_1': <String>{}, 'wl1': {mac}});
    expect(await driver.setDeviceBlocked(mac, false), CommandResult.confirmed);
    page.radioOffSays = 'cannot be changed now';
    expect(await driver.setDeviceBlocked(mac, true), CommandResult.failed);
    expect(driver.problem, 'wl1: cannot be changed now');
    page.radioOffSays = '';
    // A session that ended is opened again without bothering anyone.
    page.refuse = 'signed out';
    expect(await driver.setDeviceBlocked(mac, true), CommandResult.confirmed);
    page.old = {'5A:00:00:00:00:01'};
    expect(await driver.setDeviceBlocked(mac, true), CommandResult.failed);
    expect(driver.oldBlocks, {'5A:00:00:00:00:01'});
    driver.dropOldBlocks = true;
    expect(await driver.setDeviceBlocked(mac, true), CommandResult.confirmed);
    expect(driver.oldBlocks, isEmpty);
    page.refuse = 'wl0 on: disabled/0';
    expect(await driver.setDeviceBlocked(mac, true), CommandResult.failed);
    expect(driver.problem, 'wl0 on: disabled/0');
  });

  test('a busy router is asked again at once, and leaving drops unread pages', () async {
    const says = 'SESSION LOGGED OFF User ID: There is another user logged on to this account.';
    DzsZnidFtthDriver.openBrowser = () => FakeBrowser((ok: false, tried: true, says: says));
    final r = await driver.connect();
    expect((r.limited, r.retry, isRouterBusy(r.message)), (true, true, true));
    DzsZnidFtthDriver.openBrowser = null;
    final other = make();
    expect((await other.connect()).limited, false);
    final logins = znid.logins;
    final reads = [for (var i = 0; i < 4; i++) other.fetchLineStats().then((_) => true, onError: (_) => false)];
    await other.signOut();
    expect((await Future.wait(reads)).skip(1), everyElement(isFalse));
    expect((znid.session, znid.logins), (null, logins));
    other.dispose();
  });

  test('the firewall help keeps the words and hides keys and MACs', () {
    final text = DzsZnidFtthDriver.readable('''<script>var sessionKey='123'; var accessListAll = '@br0|LAN|Disable|#';
if ( 'x' == 'y' ) alert('no');</script><td>BlackList blocks&nbsp;5a:00:00:00:00:09 mask ff:ff:ff:00:00:00</td><option value=a>TCP''');
    expect(text, contains('accessListAll = @br0|LAN|Disable|#'));
    expect(text, contains('BlackList blocks 5a:..:09 mask ff:ff:ff:00:00:00 | TCP'));
    expect(text, isNot(contains('123')));
  });

  test('the sample MAC on the block page is not a device', () {
    final f = MacFilterPage.parse('''<script>if ( 'deny' == 'disabled' ) wlFltMacMode[0].checked = true;</script>
<tr><td><input name=wlFltMacAddr></td><td>format: AA:BB:CC:DD:EE:FF</td></tr>
<tr><td>5A:00:00:00:00:09</td><td><input type=checkbox name=rml value='5A:00:00:00:00:09'></td></tr>''')!;
    expect(f.macs, {'5A:00:00:00:00:09'});
  });
}
