import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../main.dart' show AppUpdate;
import '../services/app_state.dart';
import '../services/router_http.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';
import 'add_router_wizard.dart';
import 'admin_webview_screen.dart';
import 'router_login_sheet.dart';

class SettingsScreen extends StatefulWidget {
  final AppState state;
  final AppUpdate update;
  const SettingsScreen({super.key, required this.state, required this.update});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _readingHelp = false;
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

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.state.t('إلغاء', 'Cancel'))),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: ctx.c.danger, foregroundColor: ctx.c.card),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final update = widget.update;
    final t = state.t;
    final c = context.c;
    final active = state.activeProfile;

    Widget item(String title, {String? subtitle, Widget? trailing, VoidCallback? onTap, Color? color}) => ListTile(
          contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 4, 16, 4),
          title: Text(title, style: context.text.titleMedium?.copyWith(color: color)),
          subtitle: subtitle == null ? null : Text(subtitle, style: context.text.bodySmall),
          trailing: trailing ?? (onTap == null ? null : Icon(Icons.chevron_right_rounded, color: c.ink3)),
          onTap: onTap,
        );
    Widget group(List<Widget> children) => Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final (i, w) in children.indexed) ...[if (i > 0) const Divider(indent: 20), w],
          ]),
        );

    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: [
      GroupTitle(t('الراوتر', 'Router')),
      group([
        for (final p in state.profiles)
          item(
            p.name,
            subtitle: p.gatewayIp,
            onTap: p.id == active?.id ? null : () => state.selectProfile(p.id),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (p.id == active?.id) Icon(Icons.check_rounded, color: c.ok),
              IconButton(
                tooltip: t('امسح الراوتر', 'Remove router'),
                icon: Icon(Icons.delete_outline_rounded, color: c.ink3),
                onPressed: () async {
                  if (await _confirm(
                      t('تمسح ${p.name}؟', 'Remove ${p.name}?'),
                      t('هيتمسح من التطبيق بس. الأجهزة الموقوفة هتفضل موقوفة على الراوتر.',
                          'It is removed from the app only. Blocked devices stay blocked on the router.'),
                      t('امسح', 'Remove'))) {
                    state.deleteProfile(p.id);
                  }
                },
              ),
            ]),
          ),
        item(t('ضيف راوتر', 'Add a router'),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => AddRouterWizard(state: state, canCancel: true)))),
      ]),
      if (state.connectionTimes case final times?)
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 0),
          child: Text(times, style: context.text.bodySmall),
        ),
      if (state.blockTimes.isNotEmpty)
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 0),
          child: SelectableText(state.blockTimes, textDirection: TextDirection.ltr, style: context.text.bodySmall),
        ),
      if (active != null && !active.isDemo) ...[
        const SizedBox(height: 12),
        group([
          item(t('بيانات الدخول', 'Login details'), onTap: () => showRouterLogin(context, state)),
          if (state.readFirewallHelp case final read?)
            item(_readingHelp ? t('بيقرا…', 'Reading…') : t('جهّز الوقف السريع', 'Prepare the quick block'), onTap: () async {
              if (_readingHelp) return;
              setState(() => _readingHelp = true);
              String? found;
              try {
                found = await read();
              } catch (_) {}
              if (found != null) await Clipboard.setData(ClipboardData(text: found));
              if (!context.mounted) return;
              setState(() => _readingHelp = false);
              toast(
                  context,
                  found == null
                      ? t('الراوتر مردش. جرّب تاني.', 'The router did not answer. Try again.')
                      : t('اتنسخ. الصقه في الشات. مفيش حاجة اتغيرت في الراوتر.', 'Copied. Paste it in the chat. Nothing was changed.'));
            }),
          item(t('صفحة الراوتر', 'Router page'),
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => AdminWebViewScreen(profile: active, isArabic: state.isArabic)))),
          if (state.capabilities.supportsReboot)
            item(t('إعادة تشغيل الراوتر', 'Restart router'), color: c.danger, onTap: () async {
              if (!await _confirm(
                  t('تعيد تشغيل الراوتر؟', 'Restart the router?'),
                  t('النت هيقطع عن كل الأجهزة دقيقة أو اتنين.', 'Everyone loses internet for a minute or two.'),
                  t('أعد التشغيل', 'Restart'))) {
                return;
              }
              final ok = await state.rebootRouter();
              if (context.mounted) {
                toast(
                    context,
                    ok
                        ? t('أمر إعادة التشغيل اتبعت', 'Restart command sent')
                        : t('الراوتر منفذش إعادة التشغيل', 'The router did not restart'));
              }
            }),
        ]),
      ],
      GroupTitle(t('التطبيق', 'App')),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('المظهر', 'Appearance'), style: context.text.titleMedium),
          const SizedBox(height: 10),
          Segments(
            labels: [t('زي الموبايل', 'System'), t('فاتح', 'Light'), t('غامق', 'Dark')],
            selected: state.themeMode.index,
            onChanged: (i) => state.setThemeMode(ThemeMode.values[i]),
          ),
          const SizedBox(height: 18),
          Text(t('اللغة', 'Language'), style: context.text.titleMedium),
          const SizedBox(height: 10),
          Segments(
            labels: const ['العربية', 'English'],
            selected: state.isArabic ? 0 : 1,
            onChanged: (i) {
              if ((i == 0) != state.isArabic) state.toggleLanguage();
            },
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Panel(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('NetBig ${update.installed}', style: context.text.titleMedium),
              if (update.info != null)
                Text(t('نسخة ${update.info!.latestVersion} جاهزة', 'Version ${update.info!.latestVersion} is ready'),
                    style: context.text.bodySmall),
            ]),
          ),
          if (update.info != null)
            FilledButton(
              onPressed: update.install,
              child: Text(t('حدّث', 'Update')),
            )
          else
            OutlinedButton(
              onPressed: update.checking ? null : update.check,
              child: Text(update.checking ? t('بنشوف…', 'Checking…') : t('فيه تحديث؟', 'Check for update')),
            ),
        ]),
      ),
      if (state.smsList.isNotEmpty) ...[
        GroupTitle(t('رسايل شريحة الراوتر', 'Router SIM messages')),
        group([
          for (final sms in state.smsList) item(sms.content, subtitle: '${sms.sender} · ${sms.date}'),
        ]),
      ],
      if (active != null && !active.isDemo) ...[
        GroupTitle(t('لو راوترك مش شغال كويس', 'If your router is not working well')),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
                t('الفحص بيشوف الصفحات اللي راوترك بيرد عليها. ابعت النتيجة عشان نضيف دعم موديلك. مفيهاش الباسورد.',
                    'The check lists which pages your router answers. Send the result so your model can be supported. It does not include your password.'),
                style: context.text.bodyMedium),
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: _runningDiag ? null : _runRouterDiagnostic,
              child: Text(_runningDiag ? t('بنفحص…', 'Checking…') : t('افحص الراوتر', 'Check router')),
            ),
            if (_diagOutput != null) ...[
              const SizedBox(height: 10),
              OutlinedButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: _diagOutput!));
                    if (context.mounted) toast(context, t('اتنسخ', 'Copied'));
                  },
                  child: Text(t('انسخ النتيجة', 'Copy result'))),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12)),
                child: SelectableText(_diagOutput!,
                    textDirection: TextDirection.ltr,
                    style: context.text.bodySmall?.copyWith(fontFamily: 'monospace', color: c.ink)),
              ),
            ],
          ]),
        ),
      ],
    ]);
  }
}
