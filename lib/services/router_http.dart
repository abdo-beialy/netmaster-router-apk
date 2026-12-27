import 'dart:convert';
import 'dart:io';

class RouterHttpResponse {
  final int statusCode;
  final String body;
  final Map<String, String> headers;

  const RouterHttpResponse({
    required this.statusCode,
    required this.body,
    required this.headers,
  });

  bool get isOk => statusCode >= 200 && statusCode < 400;
}

/// Lightweight HTTP/HTTPS client tailored for local home routers:
/// - Accepts self-signed certificates on private LAN gateways
/// - Maintains session cookies across requests
/// - Uses short timeouts so unreachable gateways fail cleanly
class RouterHttpClient {
  final HttpClient _client;
  final Map<String, String> _cookies = {};

  RouterHttpClient({Duration timeout = const Duration(seconds: 6)}) : _client = HttpClient() {
    _client.connectionTimeout = timeout;
    _client.badCertificateCallback = (X509Certificate cert, String host, int port) => true;
  }

  void clearCookies() => _cookies.clear();

  void setCookie(String key, String value) {
    _cookies[key] = value;
  }

  String get cookieHeader => _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  Future<RouterHttpResponse> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final req = await _client.getUrl(uri).timeout(timeout);
    _applyHeaders(req, headers);
    final res = await req.close().timeout(timeout);
    return _readResponse(res);
  }

  Future<RouterHttpResponse> post(
    Uri uri, {
    Map<String, String>? headers,
    String? body,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final req = await _client.postUrl(uri).timeout(timeout);
    _applyHeaders(req, headers);
    if (body != null) {
      final bytes = utf8.encode(body);
      req.headers.set(HttpHeaders.contentLengthHeader, bytes.length);
      req.add(bytes);
    }
    final res = await req.close().timeout(timeout);
    return _readResponse(res);
  }

  void _applyHeaders(HttpClientRequest req, Map<String, String>? extra) {
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Android; NetMaster/1.0)');
    if (_cookies.isNotEmpty) {
      req.headers.set(HttpHeaders.cookieHeader, cookieHeader);
    }
    extra?.forEach((k, v) => req.headers.set(k, v));
  }

  Future<RouterHttpResponse> _readResponse(HttpClientResponse res) async {
    for (final cookie in res.cookies) {
      _cookies[cookie.name] = cookie.value;
    }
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
    return RouterHttpResponse(
      statusCode: res.statusCode,
      body: body,
      headers: hdrs,
    );
  }

  void close() => _client.close(force: true);
}
