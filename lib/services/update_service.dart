import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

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

/// Checks GitHub Releases for a newer NetMaster APK and opens its download.
class AppUpdateService {
  /// Fallback only, kept in sync with pubspec; the real installed version
  /// is read from the platform so the update check can never loop.
  static const String currentVersion = '1.10.2';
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

  /// The file named after its version, else the fixed name; never the one
  /// under the app's old name.
  static String? pickApkUrl(List assets) {
    String? fixed;
    for (final a in assets) {
      final name = '${a['name']}', url = a['browser_download_url'] as String?;
      if (RegExp(r'^NetBig-\d+\.\d+\.\d+\.apk$').hasMatch(name)) return url;
      if (name == 'NetBig-latest.apk') fixed = url;
    }
    return fixed;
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

  /// Opens the download in the phone's browser, which then offers to install
  /// it. The app itself needs no right to install anything.
  static Future<bool> openDownload(String downloadUrl) async {
    try {
      return await launchUrl(Uri.parse(downloadUrl), mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
