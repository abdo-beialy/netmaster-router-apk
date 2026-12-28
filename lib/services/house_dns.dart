import 'dart:async';
import 'dart:io';
import 'dart:math';

/// Where the router gets its answers for site names, as its own page has it.
/// [source] is one of the page's choices (`Static`, `PPPoE`, `DHCP`, `OMCI`).
typedef HouseDns = ({String source, String interface, String primary, String secondary});

/// A router whose name server can be read and changed.
abstract interface class HouseDnsControl {
  Future<HouseDns> fetchHouseDns();
  Future<bool> setHouseDns(HouseDns dns);
}

/// Ready name servers for the whole house. Some also give no address for the
/// sites they block.
enum HouseFilter {
  off('', ''),
  google('8.8.8.8', '8.8.4.4'),
  cloudflare('1.1.1.1', '1.0.0.1'),
  quad9('9.9.9.9', '149.112.112.112'),
  adguard('94.140.14.14', '94.140.15.15'),

  /// Telecom Egypt's own, for its lines.
  we('163.121.128.134', '163.121.128.135'),
  social('76.76.2.3', '76.76.10.3', 'www.tiktok.com'),
  family('1.1.1.3', '1.0.0.3', 'nudity.testcategory.com');

  final String primary, secondary;

  /// A name that must be blocked for this choice to be of any use. Cloudflare
  /// keeps one just for this test.
  final String proof;
  const HouseFilter(this.primary, this.secondary, [this.proof = '']);
  bool get blocks => proof.isNotEmpty;

  static HouseFilter of(HouseDns dns) => values.firstWhere(
      (f) => f != off && dns.source == 'Static' && dns.primary == f.primary,
      orElse: () => off);
}

enum HouseFilterResult {
  done,

  /// Saved on the router, but its answers have not changed yet.
  saved,

  /// The filter's server does not answer from here.
  noAnswer,

  /// The server answers but still lets the site through.
  notBlocked,

  /// Internet names stopped working, so the old setting was put back.
  undone,

  /// The setting from before is not known, so it cannot be put back.
  unknownBefore,
  failed,
  unsupported,
}

/// Asks one name server directly, whatever server the phone itself uses.
class DnsProbe {
  /// Whether [server] gives an address for [name]; null when it stays silent.
  static Future<bool?> resolves(String server, String name, {int port = 53}) async {
    for (var tries = 0; tries < 2; tries++) {
      RawDatagramSocket? socket;
      try {
        socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        final id = Random().nextInt(65536);
        final answer = Completer<bool?>();
        socket.listen((e) {
          final data = e == RawSocketEvent.read ? socket?.receive()?.data : null;
          if (data != null && data.length > 12 && data[0] << 8 | data[1] == id && !answer.isCompleted) {
            answer.complete(hasAddress(data));
          }
        }, onError: (_) {});
        socket.send(question(id, name), InternetAddress(server), port);
        final r = await answer.future.timeout(const Duration(seconds: 3), onTimeout: () => null);
        if (r != null) return r;
      } catch (_) {
      } finally {
        socket?.close();
      }
    }
    return null;
  }

  static List<int> question(int id, String name) => [
        id >> 8, id & 255, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, //
        for (final part in name.split('.')) ...[part.length, ...part.codeUnits],
        0, 0, 1, 0, 1,
      ];

  /// Whether a reply holds a usable IPv4 address. Null for a server fault,
  /// which says nothing about the site.
  static bool? hasAddress(List<int> d) {
    final code = d[3] & 15;
    if (code != 0 && code != 3) return code == 5 ? false : null;
    int skipName(int i) {
      while (d[i] != 0) {
        if (d[i] >= 192) return i + 2;
        i += d[i] + 1;
      }
      return i + 1;
    }

    try {
      var i = 12;
      for (var q = d[4] << 8 | d[5]; q > 0; q--) {
        i = skipName(i) + 4;
      }
      for (var n = d[6] << 8 | d[7]; n > 0; n--) {
        i = skipName(i);
        final type = d[i] << 8 | d[i + 1], length = d[i + 8] << 8 | d[i + 9];
        i += 10;
        if (type == 1 && length == 4 && d[i] != 0 && d[i] != 127) return true;
        i += length;
      }
      return false;
    } on RangeError {
      return null;
    }
  }
}
