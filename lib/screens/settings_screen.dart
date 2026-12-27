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

  const SettingsScreen({
    super.key,
    required this.state,
    required this.availableUpdate,
    required this.isCheckingUpdate,
    required this.updateProgress,
    required this.onCheckUpdate,
    required this.onInstallUpdate,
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
    try {
      final scheme = await http.detectScheme(profile.gatewayIp);
      final res = await http.get(Uri.parse('$scheme://${profile.gatewayIp}/'));
      final titleM = RegExp(r'<title[^>]*>(.*?)</title>', caseSensitive: false, dotAll: true).firstMatch(res.body);
      final title = titleM?.group(1)?.trim() ?? 'No title';
      final form = RouterHttpClient.parseHtmlLoginForm(res.body);
      final wwwAuth = res.headers['www-authenticate'] ?? 'none';

      setState(() {
        _diagOutput = 'URL: $scheme://${profile.gatewayIp}/\n'
            'HTTP: ${res.statusCode}\n'
            'Title: $title\n'
            'Auth Header: $wwwAuth\n'
            'Login Form: ${form != null ? '${form.actionPath} (user=${form.usernameField}, pass=${form.passwordField})' : 'none'}';
      });
    } catch (e) {
      setState(() => _diagOutput = 'Error: $e');
    } finally {
      http.close();
      if (mounted) setState(() => _runningDiag = false);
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
          color: AppColors.surface,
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
                          'NetBig v${AppUpdateService.currentVersion}',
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
