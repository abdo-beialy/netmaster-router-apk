import 'package:flutter/material.dart';

import '../main.dart' show AppUpdate;
import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';
import 'limited_notice.dart';
import 'house_filter_screen.dart';
import 'line_panel.dart';
import 'usage_panel.dart';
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
        : state.isUpdatingQuietly
        ? (t('آخر حالة معروفة، بنحدّثها', 'Last known state, updating'), c.ink3)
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
            LimitedNotice(state: state),
            gap,
          ],
          if (fresh.isNotEmpty) ...[
            Notice(
              icon: Icons.person_add_alt_1_rounded,
              color: c.accent,
              title: fresh.length == 1
                  ? t('متصل دلوقتي: ${state.nameOf(fresh.first)}', 'Connected now: ${state.nameOf(fresh.first)}')
                  : t('${fresh.length} أجهزة متصلة دلوقتي ولسه متعرّفتش', '${fresh.length} connected devices you have not named'),
              body: t('سمّي اللي تعرفه، ووقّف النت عن اللي متعرفوش.', 'Name the ones you know, and cut off the ones you do not.'),
              action: t('راجع الأجهزة', 'Review devices'),
              onAction: () => onOpenTab(1),
            ),
            gap,
          ],
          HeroPanel(
            onTap: () => onOpenTab(1),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _NetworkMap(state: state, online: online.length),
              if (online.isNotEmpty) ...[
                const SizedBox(height: 18),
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
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: c.pop, borderRadius: BorderRadius.circular(16)),
                child: Icon(Icons.speed_rounded, color: c.onPop, size: 26),
              ),
            ]),
          ),
          gap,
          if (state.supportsUsage) ...[UsagePanel(state: state), gap],
          if (state.supportsHouseFilter) ...[
            Panel(
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => HouseFilterScreen(state: state))),
              child: Row(children: [
                Icon(Icons.shield_moon_rounded, color: c.accent, size: 28),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t('مواقع البيت كله', 'Sites for the whole house'), style: context.text.titleMedium),
                    Text(t('اقفل تيك توك والسوشيال أو المواقع الإباحية', 'Block TikTok and social media, or adult sites'),
                        style: context.text.bodySmall),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: c.ink3),
              ]),
            ),
            gap,
          ],
          LinePanel(state: state),
        ],
      ),
    );
  }
}

/// Internet, router, devices: shows at a glance which part is broken.
class _NetworkMap extends StatelessWidget {
  final AppState state;
  final int online;
  const _NetworkMap({required this.state, required this.online});

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final c = context.c;
    final internet = state.hasInternet;
    final router = switch (state.link) {
      RouterLink.connecting => null,
      RouterLink.offline => false,
      _ => true,
    };
    Color tone(bool? ok) => ok == null ? c.ink3 : (ok ? c.pop : c.danger);

    Widget node(Widget child, String label, bool? ok) => Column(children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: 66,
            height: 66,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.22),
              shape: BoxShape.circle,
              border: Border.all(color: tone(ok), width: 2.5),
            ),
            child: child,
          ),
          const SizedBox(height: 8),
          Text(label, style: context.text.bodySmall?.copyWith(color: c.ink, fontWeight: FontWeight.w600)),
        ]);
    Widget link(bool? ok) => Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 32),
            child: AnimatedContainer(duration: const Duration(milliseconds: 300), height: 2.5, color: tone(ok)),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        node(Icon(internet == false ? Icons.public_off_rounded : Icons.public_rounded, color: c.ink, size: 30),
            t('الإنترنت', 'Internet'), internet),
        link(internet),
        node(Icon(Icons.router_rounded, color: c.ink, size: 30), t('الراوتر', 'Router'), router),
        link(router),
        node(Text(online == 0 && (state.isBusy || state.isUpdatingQuietly) ? '…' : '$online', style: context.text.headlineSmall?.copyWith(fontSize: 28, height: 1, color: c.pop)),
            t('الأجهزة', 'Devices'), router),
      ]),
      if (internet == false)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text(
              router == true
                  ? t('الراوتر شغال، بس النت مقطوع من الخط.', 'The router works, but the line has no internet.')
                  : t('مفيش إنترنت دلوقتي.', 'There is no internet right now.'),
              style: context.text.bodyMedium?.copyWith(color: c.danger, fontWeight: FontWeight.w600)),
        ),
    ]);
  }
}
