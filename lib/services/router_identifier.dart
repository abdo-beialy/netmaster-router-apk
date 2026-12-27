import '../models/router_models.dart';
import 'router_http.dart';

/// Recognises the router from its public login page. Nothing is sent to it:
/// no username, no password, only the pages a browser would open.
class RouterIdentifier {
  static final _rules = <(RouterType, RegExp)>[
    (RouterType.dzsZnidFtth, RegExp(r'\bdzs\b|\bznid|dasan zhone|zhone', caseSensitive: false)),
    (RouterType.zte5gCpe, RegExp(r'\bMC(?:801|888|889)\w*|/goform/goform_get_cmd_process')),
    (RouterType.huawei5gHilink, RegExp(r'hilink|\b(?:H112|H122|H138|H155|H158)-\d+|/api/webserver/SesTokInfo', caseSensitive: false)),
    (RouterType.huaweiVdsl, RegExp(r'\b(?:HG630|HG633|DG8045|DN8245V|HG532)\w*', caseSensitive: false)),
    (RouterType.huaweiEg8145v5Ftth, RegExp(r'\b(?:EG|HG|HS|HN)8\d{3}\w*|/asp/GetRandCount\.asp|\bEchoLife\b', caseSensitive: false)),
    (RouterType.zteVdsl, RegExp(r'\bZXHN\b|login_module/login_page|_type=loginData', caseSensitive: false)),
    (RouterType.tpLink, RegExp(r'tp-?link|\bVN020|\bArcher\b', caseSensitive: false)),
  ];

  /// The type a page belongs to, or null when nothing in it is conclusive.
  static RouterType? fromPage(String text) {
    for (final (type, pattern) in _rules) {
      if (pattern.hasMatch(text)) return type;
    }
    return null;
  }

  static Future<RouterType?> identify(String gatewayIp) async {
    final http = RouterHttpClient(timeout: const Duration(seconds: 3));
    Future<String> read(String url) async {
      try {
        final res = await http.get(Uri.parse(url), timeout: const Duration(seconds: 4));
        return '${res.headers['www-authenticate'] ?? ''}\n${res.headers['server'] ?? ''}\n${res.finalUri ?? ''}\n${res.body}';
      } catch (_) {
        return '';
      }
    }

    try {
      final base = 'http://$gatewayIp';
      // The 5G routers answer these even when their page is an empty shell.
      final (home, hilink, zte) = await (
        read('$base/'),
        read('$base/api/webserver/SesTokInfo'),
        read('$base/goform/goform_get_cmd_process?isTest=false&cmd=modelname'),
      ).wait;
      if (RegExp(r'<SesInfo>|<TokInfo>').hasMatch(hilink)) return RouterType.huawei5gHilink;
      if (RegExp(r'\{\s*"modelname"\s*:').hasMatch(zte)) return RouterType.zte5gCpe;
      final direct = fromPage(home);
      if (direct != null) return direct;

      // Many pages only forward to the real one, or keep the name in a script.
      final next = RegExp(r'''(?:location(?:\.href)?\s*=\s*|url=|<i?frame[^>]+src=|<script[^>]+src=)["']?([^"'\s>;]+)''',
              caseSensitive: false)
          .allMatches(home)
          .map((m) => Uri.tryParse(m.group(1)!))
          .nonNulls
          .map(Uri.parse('$base/').resolveUri)
          .where((u) => u.host == Uri.parse(base).host)
          .toSet()
          .take(4);
      final more = await Future.wait([
        ...next.map((u) => read('$u')),
        if (home.isEmpty) read('https://$gatewayIp/'),
      ]);
      return more.map(fromPage).nonNulls.firstOrNull;
    } finally {
      http.close();
    }
  }
}
