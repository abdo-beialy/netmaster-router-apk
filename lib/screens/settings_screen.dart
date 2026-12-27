import 'package:flutter/material.dart';

import '../services/app_state.dart';
import '../services/router_http.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';

/// Dedicated Settings tab (Tab 4): App Updates, Language, and Router Diagnostics.
class SettingsScreen extends StatefulWidget {
  final AppState state;
  final AppUpdateInfo? availableUpdate;
  final bool isCheckingUpdate;
  final double? updateProgress;
  final VoidCallback onCheckUpdate;
  final VoidCallback onInstallUpdate;
  final String installedVersion;

  const SettingsScreen({
    super.key,
    required this.state,
    required this.availableUpdate,
    required this.isCheckingUpdate,
    required this.updateProgress,
    required this.onCheckUpdate,
    required this.onInstallUpdate,
    this.installedVersion = AppUpdateService.currentVersion,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _runningDiag = false;
  String? _diagOutput;

  Future<void> _runRouterDiagnostic() async {
    final profile = widget.state.activeProfile;
    if (profile == null) return;
    setState(() {
      _runningDiag = true;
      _diagOutput = null;
    });

    final http = RouterHttpClient(timeout: const Duration(seconds: 4));
    final lines = <String>[];
    try {
      final scheme = await http.detectScheme(profile.gatewayIp);
      final res = await http.get(Uri.parse('$scheme://${profile.gatewayIp}/'));
      final titleM = RegExp(r'<title[^>]*>(.*?)</title>', caseSensitive: false, dotAll: true).firstMatch(res.body);
      final title = titleM?.group(1)?.trim() ?? 'No title';
      final form = RouterHttpClient.parseHtmlLoginForm(res.body);
      final wwwAuth = res.headers['www-authenticate'] ?? 'none';
      lines.add('URL: $scheme://${profile.gatewayIp}/');
      lines.add('HTTP: ${res.statusCode}');
      lines.add('Title: $title');
      lines.add('Auth Header: $wwwAuth');
      lines.add('Login Form: ${form != null ? '${form.actionPath} (user=${form.usernameField}, pass=${form.passwordField})' : 'none'}');
      lines.add('Cookies: ${http.cookieHeader.isEmpty ? 'none' : http.cookieHeader.split(';').map((c) => c.split('=').first.trim()).join(', ')}');
      // JS assets of the login page reveal the real API paths.
      final scripts = RegExp(r'<script[^>]+src\s*=\s*["\x27]([^"\x27]+)["\x27]', caseSensitive: false)
          .allMatches(res.body).map((m) => m.group(1)!).take(8).toList();
      lines.add('Scripts: ${scripts.isEmpty ? 'none' : scripts.join(', ')}');
      final inlineApi = RegExp(r'["\x27](/[A-Za-z0-9_\-/]*(?:api|login|wireless|wlan|wifi|dhcp)[A-Za-z0-9_\-/]*)["\x27]',
              caseSensitive: false)
          .allMatches(res.body).map((m) => m.group(1)!).toSet().take(10).toList();
      if (inlineApi.isNotEmpty) lines.add('Page API paths: ${inlineApi.join(', ')}');
      // Probe known DZS/Broadcom data + login endpoints (status only).
      const probes = [
        '/wlcfg.html', '/wlBasicCfg.html', '/wlsecurity.html', '/dhcpinfo.html',
        '/api/wireless', '/api/wifi', '/api/devices', '/api/login',
        '/cgi-bin/login.cgi', '/GponForm/LoginForm', '/login.cgi',
        '/gpon_status.html', '/api/clients',
      ];
      lines.add('--- Endpoint probe ---');
      for (final path in probes) {
        try {
          final r = await http.get(Uri.parse('$scheme://${profile.gatewayIp}$path'),
              timeout: const Duration(seconds: 3));
          final hasSsid = r.body.toLowerCase().contains('ssid');
          lines.add('$path -> ${r.statusCode}${hasSsid ? ' (has SSID)' : ''}');
        } catch (e) {
          lines.add('$path -> error');
        }
        if (mounted) setState(() => _diagOutput = lines.join('\n'));
      }
    } catch (e) {
      lines.add('Error: $e');
    } finally {
      http.close();
      if (mounted) {
        setState(() {
          _diagOutput = lines.join('\n');
          _runningDiag = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.state.isArabic;

    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        // Updates section
        _SectionTitle(title: isAr ? 'تحديثات التطبيق' : 'App Updates'),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border)),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'NetBig v${widget.installedVersion}',
                          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.availableUpdate != null
                              ? (isAr
                                  ? 'تتوفر نسخة أحدث v${widget.availableUpdate!.latestVersion}'
                                  : 'New version v${widget.availableUpdate!.latestVersion} available')
                              : (isAr ? 'اضغط للفحص من صفحة الإصدارات' : 'Tap to check for new releases'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (widget.availableUpdate != null)
                    FilledButton(
                      onPressed: widget.updateProgress != null ? null : widget.onInstallUpdate,
                      child: Text(
                        widget.updateProgress != null
                            ? '${(widget.updateProgress! * 100).round()}%'
                            : (isAr ? 'تحديث الآن' : 'Update'),
                      ),
                    )
                  else
                    OutlinedButton(
                      onPressed: widget.isCheckingUpdate ? null : widget.onCheckUpdate,
                      child: Text(
                        widget.isCheckingUpdate
                            ? (isAr ? 'جاري الفحص...' : 'Checking...')
                            : (isAr ? 'فحص التحديثات' : 'Check'),
                      ),
                    ),
                ],
              ),
              if (widget.updateProgress != null) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: widget.updateProgress, minHeight: 5),
              ],
            ],
          ),
        ),

        // Language section
        _SectionTitle(title: isAr ? 'التفضيلات' : 'Preferences'),
        Container(
          color: AppColors.surface,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            title: Text(widget.state.s.language, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            trailing: Text(
              isAr ? 'العربية' : 'English',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.primary),
            ),
            onTap: widget.state.toggleLanguage,
          ),
        ),

        // Internet speed test (restored from v1 line-health screen)
        _SectionTitle(title: widget.state.s.speedTest),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border)),
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.state.lastSpeedTest != null) ...[
                Text(
                  widget.state.lastSpeedTest!.failed
                      ? widget.state.s.speedTestFailed
                      : 'Ping: ${widget.state.lastSpeedTest!.pingMs ?? '-'} ms • '
                          '↓ ${widget.state.lastSpeedTest!.downloadMbps?.toStringAsFixed(1) ?? '-'} Mbps',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
              ],
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton(
                  onPressed: widget.state.isRunningSpeedTest
                      ? null
                      : () => widget.state.runSpeedAndPingTest(),
                  child: Text(widget.state.isRunningSpeedTest
                      ? (isAr ? 'جاري القياس...' : 'Testing...')
                      : widget.state.s.runSpeedTest),
                ),
              ),
            ],
          ),
        ),

        // Router SMS inbox (restored from v1, 5G CPE)
        if (widget.state.smsList.isNotEmpty) ...[
          _SectionTitle(title: widget.state.s.smsInbox),
          Container(
            color: AppColors.surface,
            child: Column(
              children: [
                for (final sms in widget.state.smsList)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                    title: Text('${sms.sender} • ${sms.date}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    subtitle: Text(sms.content),
                  ),
              ],
            ),
          ),
        ],

        // Router Diagnostics (helps support exact ISP firmware like STC DZS ZNID)
        if (widget.state.activeProfile != null) ...[
          _SectionTitle(title: isAr ? 'تشخيص الاتصال بالراوتر' : 'Router Connection Diagnostics'),
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr
                      ? 'إذا لم تظهر بيانات راوترك، اضغط فحص لمعرفة نوع صفحة الدخول في راوترك الفعلي.'
                      : 'If router metrics show unavailable, run a probe to inspect your router’s login page.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton(
                    onPressed: _runningDiag ? null : _runRouterDiagnostic,
                    child: Text(_runningDiag
                        ? (isAr ? 'جاري الفحص...' : 'Probing...')
                        : (isAr ? 'فحص استجابة الراوتر' : 'Probe Router Response')),
                  ),
                ),
                if (_diagOutput != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: SelectableText(
                        _diagOutput!,
                        style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace'),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;

  const _SectionTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 10),
      child: Text(
        title,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textMuted),
      ),
    );
  }
}
