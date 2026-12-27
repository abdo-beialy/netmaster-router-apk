import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class AppUpdateInfo {
  final String latestVersion;
  final String downloadUrl;
  final String releaseNotes;

  const AppUpdateInfo({
    required this.latestVersion,
    required this.downloadUrl,
    required this.releaseNotes,
  });
}

/// Checks GitHub Releases for a newer NetMaster APK and installs it in-app.
class AppUpdateService {
  /// Fallback only, kept in sync with pubspec; the real installed version
  /// is read from the platform so the update check can never loop.
  static const String currentVersion = '1.4.2';
  static String? _installedVersion;

  static Future<String> installedVersion() async {
    if (_installedVersion != null) return _installedVersion!;
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) {
        _installedVersion = info.version;
        return info.version;
      }
    } catch (_) {}
    return currentVersion;
  }
  static const String _releaseApiUrl =
      'https://api.github.com/repos/abdo-beialy/netmaster-router-apk/releases/tags/latest';

  /// Returns [AppUpdateInfo] if a newer semantic version exists on GitHub Releases, otherwise null.
  static Future<AppUpdateInfo?> checkForUpdate() async {
    try {
      final res = await http.get(
        Uri.parse(_releaseApiUrl),
        headers: {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 8));

      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final title = data['name'] as String? ?? '';
      final body = data['body'] as String? ?? '';
      final assets = data['assets'] as List? ?? [];

      final apkUrl = pickApkUrl(assets);
      if (apkUrl == null) return null;

      final verMatch = RegExp(r'v?(\d+\.\d+\.\d+)').firstMatch('$title $body');
      final remoteVersion = verMatch?.group(1);
      if (remoteVersion == null) return null;

      if (isNewerVersion(remoteVersion, await installedVersion())) {
        return AppUpdateInfo(
          latestVersion: remoteVersion,
          downloadUrl: apkUrl,
          releaseNotes: body,
        );
      }
    } catch (_) {}
    return null;
  }

  /// The release also carries an APK under the app's old name; always take
  /// the one published for this version, not whichever is listed first.
  static String? pickApkUrl(List assets) {
    for (final a in assets) {
      if (a['name'] == 'NetBig-latest.apk') return a['browser_download_url'] as String?;
    }
    return null;
  }

  static bool isNewerVersion(String remote, String current) {
    final rParts = remote.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final cParts = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    while (rParts.length < 3) {
      rParts.add(0);
    }
    while (cParts.length < 3) {
      cParts.add(0);
    }
    for (var i = 0; i < 3; i++) {
      if (rParts[i] > cParts[i]) return true;
      if (rParts[i] < cParts[i]) return false;
    }
    return false;
  }

  /// Downloads the APK with progress updates and opens Android's package installer.
  static Future<bool> downloadAndInstall(
    String downloadUrl, {
    required void Function(double progress) onProgress,
  }) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(downloadUrl));
      final response = await client.send(request).timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) return false;

      final dir = await getTemporaryDirectory();
      final apkFile = File('${dir.path}/NetMaster-update.apk');
      final sink = apkFile.openWrite();

      final total = response.contentLength ?? 0;
      var received = 0;

      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          onProgress((received / total).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();

      final result = await OpenFilex.open(
        apkFile.path,
        type: 'application/vnd.android.package-archive',
      );
      return result.type == ResultType.done;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }
}
