import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

class RouterHttpResponse {
  final int statusCode;
  final String body;
  final Map<String, String> headers;
  final Uri? finalUri;

  const RouterHttpResponse({
    required this.statusCode,
    required this.body,
    required this.headers,
    this.finalUri,
  });

  bool get isOk => statusCode >= 200 && statusCode < 400;
}

class ParsedHtmlLoginForm {
  final String actionPath;
  final String? usernameField;
  final String? passwordField;
  final Map<String, String> hiddenFields;

  const ParsedHtmlLoginForm({
    required this.actionPath,
    this.usernameField,
    this.passwordField,
    required this.hiddenFields,
  });
}

/// Lightweight HTTP/HTTPS client tailored for local home routers:
/// - Accepts self-signed certificates on private LAN gateways
/// - Auto-detects HTTPS vs HTTP scheme and follows redirects
/// - Supports HTTP Basic, HTTP Digest (RFC 2617), and HTML login form parsing
/// - Maintains session cookies across requests
class RouterHttpClient {
  final HttpClient _client;
  final Map<String, String> _cookies = {};

  RouterHttpClient({Duration timeout = const Duration(seconds: 6)}) : _client = HttpClient() {
    _client.connectionTimeout = timeout;
    // Home routers sign their own certificates; nothing else may.
    _client.badCertificateCallback = (X509Certificate cert, String host, int port) => isHomeAddress(host);
  }

  static bool isHomeAddress(String host) {
    final p = host.split('.').map(int.tryParse).toList();
    if (p.length != 4 || p.contains(null)) return false;
    return p[0] == 10 || p[0] == 127 || (p[0] == 192 && p[1] == 168) || (p[0] == 172 && p[1]! >= 16 && p[1]! < 32);
  }

  void clearCookies() => _cookies.clear();

  void setCookie(String key, String value) {
    _cookies[key] = value;
  }

  String get cookieHeader => _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  /// Detects whether the router responds over HTTPS or HTTP (following HTTP->HTTPS redirects).
  Future<String> detectScheme(String gatewayIp) async {
    try {
      final res = await get(Uri.parse('http://$gatewayIp/'), timeout: const Duration(seconds: 3));
      if (res.finalUri != null && res.finalUri!.scheme == 'https') {
        return 'https';
      }
      final loc = res.headers['location'] ?? '';
      if (loc.toLowerCase().startsWith('https://')) {
        return 'https';
      }
      if (res.statusCode > 0) return 'http';
    } catch (_) {}

    try {
      final res = await get(Uri.parse('https://$gatewayIp/'), timeout: const Duration(seconds: 3));
      if (res.statusCode > 0) return 'https';
    } catch (_) {}

    return 'http';
  }

  Future<RouterHttpResponse> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final req = await _client.getUrl(uri).timeout(timeout);
    req.followRedirects = true;
    req.maxRedirects = 4;
    _applyHeaders(req, headers);
    final res = await req.close().timeout(timeout);
    return _readResponse(res, fallbackUri: uri);
  }

  Future<RouterHttpResponse> post(
    Uri uri, {
    Map<String, String>? headers,
    String? body,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final req = await _client.postUrl(uri).timeout(timeout);
    req.followRedirects = true;
    req.maxRedirects = 4;
    _applyHeaders(req, headers);
    if (body != null) {
      final bytes = utf8.encode(body);
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final res = await req.close().timeout(timeout);
    return _readResponse(res, fallbackUri: uri);
  }

  void _applyHeaders(HttpClientRequest req, Map<String, String>? extra) {
    // Dart writes names in small letters, which some router servers miss.
    void set(String name, String value) => req.headers.set(name, value, preserveHeaderCase: true);
    set('User-Agent', 'Mozilla/5.0 (Android; NetMaster/1.0)');
    if (_cookies.isNotEmpty) set('Cookie', cookieHeader);
    extra?.forEach(set);
  }

  Future<RouterHttpResponse> _readResponse(HttpClientResponse res, {Uri? fallbackUri}) async {
    final rawSetCookie = res.headers[HttpHeaders.setCookieHeader];
    if (rawSetCookie != null) {
      for (final line in rawSetCookie) {
        final pair = line.split(';').first.trim();
        final idx = pair.indexOf('=');
        if (idx > 0) {
          _cookies[pair.substring(0, idx).trim()] = pair.substring(idx + 1).trim();
        }
      }
    }
    final body = await res.transform(const Utf8Decoder(allowMalformed: true)).join();
    final hdrs = <String, String>{};
    res.headers.forEach((name, values) {
      hdrs[name.toLowerCase()] = values.join(', ');
    });
    final redirectedUri = res.redirects.isNotEmpty ? res.redirects.last.location : fallbackUri;
    return RouterHttpResponse(
      statusCode: res.statusCode,
      body: body,
      headers: hdrs,
      finalUri: redirectedUri,
    );
  }

  /// Builds an RFC 2617 HTTP Digest Authorization header from a WWW-Authenticate challenge.
  static String? buildDigestAuthHeader({
    required String wwwAuthenticate,
    required String username,
    required String password,
    required String method,
    required String uriPath,
  }) {
    if (!wwwAuthenticate.toLowerCase().startsWith('digest')) return null;

    String? extract(String key) {
      final m = RegExp('$key\\s*=\\s*"([^"]+)"', caseSensitive: false).firstMatch(wwwAuthenticate) ??
          RegExp('$key\\s*=\\s*([^,\\s]+)', caseSensitive: false).firstMatch(wwwAuthenticate);
      return m?.group(1);
    }

    final realm = extract('realm');
    final nonce = extract('nonce');
    if (realm == null || nonce == null) return null;
    final qop = extract('qop');
    final opaque = extract('opaque');

    String md5Hex(String s) => md5.convert(utf8.encode(s)).toString();
    final ha1 = md5Hex('$username:$realm:$password');
    final ha2 = md5Hex('$method:$uriPath');

    if (qop != null && qop.contains('auth')) {
      const nc = '00000001';
      const cnonce = 'nm2026abcd';
      final response = md5Hex('$ha1:$nonce:$nc:$cnonce:auth:$ha2');
      final opaquePart = opaque != null ? ', opaque="$opaque"' : '';
      return 'Digest username="$username", realm="$realm", nonce="$nonce", uri="$uriPath", qop=auth, nc=$nc, cnonce="$cnonce", response="$response"$opaquePart';
    } else {
      final response = md5Hex('$ha1:$nonce:$ha2');
      final opaquePart = opaque != null ? ', opaque="$opaque"' : '';
      return 'Digest username="$username", realm="$realm", nonce="$nonce", uri="$uriPath", response="$response"$opaquePart';
    }
  }

  /// Parses an HTML login form from a router's web page to find the real action URL and input names.
  static ParsedHtmlLoginForm? parseHtmlLoginForm(String html) {
    final formMatch = RegExp(r'<form[^>]*>(.*?)</form>', caseSensitive: false, dotAll: true).firstMatch(html);
    if (formMatch == null) return null;

    final fullFormTag = formMatch.group(0)!;
    final actionM = RegExp(r'action\s*=\s*["\x27]([^"\x27]+)["\x27]', caseSensitive: false).firstMatch(fullFormTag);
    final actionPath = actionM?.group(1)?.trim() ?? '/login.cgi';

    String? userField;
    String? passField;
    final hidden = <String, String>{};

    final inputs = RegExp(r'<input[^>]+>', caseSensitive: false).allMatches(fullFormTag);
    for (final m in inputs) {
      final tag = m.group(0)!;
      final type = RegExp(r'type\s*=\s*["\x27]?([a-zA-Z]+)', caseSensitive: false).firstMatch(tag)?.group(1)?.toLowerCase() ?? 'text';
      final name = RegExp(r'name\s*=\s*["\x27]([^"\x27]+)["\x27]', caseSensitive: false).firstMatch(tag)?.group(1);
      final value = RegExp(r'value\s*=\s*["\x27]([^"\x27]*)["\x27]', caseSensitive: false).firstMatch(tag)?.group(1) ?? '';
      if (name == null || name.isEmpty) continue;

      if (type == 'hidden') {
        hidden[name] = value;
      } else if (type == 'password') {
        passField ??= name;
      } else if (type == 'text' || type == 'email') {
        userField ??= name;
      }
    }

    if (passField == null && userField == null) return null;
    return ParsedHtmlLoginForm(
      actionPath: actionPath,
      usernameField: userField,
      passwordField: passField,
      hiddenFields: hidden,
    );
  }

  void close() => _client.close(force: true);
}
