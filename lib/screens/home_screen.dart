import 'package:flutter/material.dart';

import '../main.dart' show AppUpdate;
import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';
import 'line_panel.dart';
import 'router_login_sheet.dart';

class HomeScreen extends StatelessWidget {
  final AppState state;
  final AppUpdate update;
  final ValueChanged<int> onOpenTab;

  const HomeScreen({super.key, required this.state, required this.update, required this.onOpenTab});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = state.t;
    final profile = state.activeProfile;
    if (profile == null) return const SizedBox.shrink();
    final (statusText, statusColor) = profile.isDemo
        ? (t('بيانات تجريبية', 'Demo data'), c.warn)
        : switch (state.link) {
            RouterLink.connecting => (t('بنتصل بالراوتر', 'Connecting to router'), c.ink3),
            RouterLink.full => (t('متصل بالراوتر', 'Connected to router'), c.ok),
            RouterLink.limited => (t('وصول محدود', 'Limited access'), c.warn),
            RouterLink.offline => (t('مش متصل بالراوتر', 'Not connected to router'), c.danger),
          };
    final fresh = state.unknownDevices;
    final speed = state.lastSpeedTest;
    final online = state.devices.where((d) => d.isOnline && !d.isBlocked).toList();
    const gap = SizedBox(height: 12);

    return RefreshIndicator(
      onRefresh: state.reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(state.wifiConfig.ssid24 ?? profile.name,
                      style: context.text.headlineSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(statusText, style: context.text.bodyMedium?.copyWith(color: statusColor, fontWeight: FontWeight.w600)),
                ]),
              ),
              if (profile.type.imageBytes != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(profile.type.imageBytes!, width: 64, height: 52, fit: BoxFit.cover),
                ),
            ]),
          ),
          if (update.info != null) ...[
            Notice(
              icon: Icons.system_update_rounded,
              color: c.accent,
              title: t('نسخة ${update.info!.latestVersion} جاهزة', 'Version ${update.info!.latestVersion} is ready'),
              action: update.progress == null
                  ? t('حدّث دلوقتي', 'Update now')
                  : t('بينزل ${(update.progress! * 100).round()}%', 'Downloading ${(update.progress! * 100).round()}%'),
              onAction: update.progress == null ? update.install : null,
            ),
            gap,
          ],
          if (!profile.isDemo && state.link == RouterLink.offline) ...[
            Notice(
              icon: Icons.router_rounded,
              color: c.danger,
              title: t('مقدرناش ندخل على الراوتر', 'Could not log in to the router'),
              body: t('اتأكد إنك على واي فاي البيت وإن باسورد الراوتر صح.',
                  'Check that you are on your home Wi-Fi and the router password is right.'),
              action: t('عدّل بيانات الدخول', 'Edit login details'),
              onAction: () => showRouterLogin(context, state),
            ),
            gap,
          ],
          if (state.link == RouterLink.limited) ...[
            Notice(
              icon: Icons.lock_outline_rounded,
              color: c.warn,
              title: t('الراوتر بيرد بس الدخول مش مؤكد', 'The router answers but login is not confirmed'),
              body: t('هتشوف الأجهزة، لكن الحظر وتحديد السرعة ممكن ميشتغلوش.',
                  'You can see devices, but blocking and speed limits may not work.'),
              action: t('عدّل بيانات الدخول', 'Edit login details'),
              onAction: () => showRouterLogin(context, state),
            ),
            gap,
          ],
          if (fresh.isNotEmpty) ...[
            Notice(
              icon: Icons.person_add_alt_1_rounded,
              color: c.accent,
              title: fresh.length == 1
                  ? t('جهاز جديد: ${state.nameOf(fresh.first)}', 'New device: ${state.nameOf(fresh.first)}')
                  : t('${fresh.length} أجهزة جديدة على شبكتك', '${fresh.length} new devices on your network'),
              body: t('لو مش عارفه، تقدر توقف عنه النت.', 'If you do not recognise it, you can cut its internet.'),
              action: t('راجع الأجهزة', 'Review devices'),
              onAction: () => onOpenTab(1),
            ),
            gap,
          ],
          Panel(
            onTap: () => onOpenTab(1),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${online.length}', style: context.text.displaySmall?.copyWith(fontSize: 48, height: 1)),
                const SizedBox(width: 10),
                Expanded(child: Text(t(online.length >= 3 && online.length <= 10 ? 'أجهزة شغالة دلوقتي' : 'جهاز شغال دلوقتي',
                        online.length == 1 ? 'device online now' : 'devices online now'), style: context.text.bodyLarge)),
                Icon(Icons.chevron_right_rounded, color: c.ink3),
              ]),
              if (online.isNotEmpty) ...[
                const SizedBox(height: 16),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final d in online.take(6)) DeviceGlyph(d, size: 42),
                  if (online.length > 6)
                    SizedBox(
                        width: 42, height: 42, child: Center(child: Text('+${online.length - 6}', style: context.text.titleSmall))),
                ]),
              ],
            ]),
          ),
          gap,
          Panel(
            onTap: () => onOpenTab(2),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t('سرعة الإنترنت', 'Internet speed'), style: context.text.bodyMedium),
                  const SizedBox(height: 4),
                  if (speed == null)
                    Text(t('لسه متقاستش', 'Not measured yet'), style: context.text.titleLarge)
                  else
                    Text.rich(TextSpan(children: [
                      TextSpan(text: '${speed.downloadMbps?.round() ?? '—'}', style: context.text.headlineSmall),
                      TextSpan(text: t(' تحميل   ', ' down   '), style: context.text.bodyMedium),
                      TextSpan(text: '${speed.uploadMbps?.round() ?? '—'}', style: context.text.headlineSmall),
                      TextSpan(text: t(' رفع', ' up'), style: context.text.bodyMedium),
                    ])),
                ]),
              ),
              Icon(Icons.speed_rounded, color: c.accent, size: 30),
            ]),
          ),
          gap,
          LinePanel(state: state),
        ],
      ),
    );
  }
}
