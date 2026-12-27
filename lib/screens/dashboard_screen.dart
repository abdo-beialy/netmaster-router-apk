import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';
import 'admin_webview_screen.dart';

class DashboardScreen extends StatelessWidget {
  final AppState state;
  final void Function(int tabIndex, {String? deviceFilter}) onNavigate;

  const DashboardScreen({
    super.key,
    required this.state,
    required this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final profile = state.activeProfile;
    final stats = state.lineStats;
    final unknown = state.unknownDevices;
    final topDevices = [...state.devices]
      ..sort((a, b) => b.currentDownMbps.compareTo(a.currentDownMbps));

    return RefreshIndicator(
      onRefresh: state.refreshAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          // Hero Router Status Card
          GlassCard(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: Theme.of(context).brightness == Brightness.dark
                  ? [
                      const Color(0xFF14284B),
                      const Color(0xFF121C34),
                      const Color(0xFF1B1536),
                    ]
                  : [
                      const Color(0xFF1D4ED8),
                      const Color(0xFF2563EB),
                      const Color(0xFF4F46E5),
                    ],
            ),
            borderColor: AppColors.primaryCyan.withValues(alpha: 0.35),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.router_rounded, color: AppColors.primaryCyan, size: 26),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.name,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${profile.countryCode == 'SA' ? '🇸🇦' : '🇪🇬'} ${profile.ispName} • ${profile.type.lineType}',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.78),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _StatusPill(
                      label: profile.isDemo
                          ? s.demoMode
                          : (state.isConnected ? s.connected : s.disconnected),
                      color: profile.isDemo
                          ? AppColors.warning
                          : (state.isConnected ? AppColors.success : AppColors.danger),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _HeroMetric(
                        icon: Icons.south_rounded,
                        label: s.download,
                        value: '${stats.totalDownMbps.toStringAsFixed(1)} Mbps',
                        accent: AppColors.primaryCyan,
                      ),
                    ),
                    Container(width: 1, height: 36, color: Colors.white.withValues(alpha: 0.16)),
                    Expanded(
                      child: _HeroMetric(
                        icon: Icons.north_rounded,
                        label: s.upload,
                        value: '${stats.totalUpMbps.toStringAsFixed(1)} Mbps',
                        accent: AppColors.accentPurple,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${s.gateway}: ${profile.gatewayIp}',
                        style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.85)),
                      ),
                      Text(
                        '${s.uptime}: ${stats.uptime}',
                        style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.85)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Intruder Alert Banner
          if (unknown.isNotEmpty) ...[
            GlassCard(
              borderColor: AppColors.danger.withValues(alpha: 0.65),
              gradient: LinearGradient(
                colors: [
                  AppColors.danger.withValues(alpha: 0.22),
                  AppColors.warning.withValues(alpha: 0.12),
                ],
              ),
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.shield_outlined, color: AppColors.danger, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${s.intruderAlertTitle} (${unknown.length})',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.intruderAlertBody,
                          style: TextStyle(fontSize: 12, color: Theme.of(context).textTheme.bodySmall?.color),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.danger,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                    onPressed: () => onNavigate(1, deviceFilter: 'unknown'),
                    child: Text(s.reviewNow, style: const TextStyle(fontSize: 12, color: Colors.white)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // Summary Stat Tiles
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => onNavigate(1, deviceFilter: 'online'),
                  child: GlassCard(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.success.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.devices_rounded, color: AppColors.success),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${state.onlineCount}',
                                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                              Text(s.connectedDevices,
                                  style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => onNavigate(1, deviceFilter: 'blocked'),
                  child: GlassCard(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.danger.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.block_rounded, color: AppColors.danger),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${state.blockedCount}',
                                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                              Text(s.blockedDevices,
                                  style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),
          Text(s.quickActions, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),

          // Quick Actions Grid
          Row(
            children: [
              Expanded(
                child: _QuickActionBtn(
                  icon: Icons.radar_rounded,
                  label: s.scanNetwork,
                  color: AppColors.primaryCyan,
                  onTap: () async {
                    await state.refreshAll();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('${s.connectedDevices}: ${state.devices.length}')),
                      );
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QuickActionBtn(
                  icon: Icons.qr_code_2_rounded,
                  label: s.guestQr,
                  color: AppColors.success,
                  onTap: () => _showGuestQrDialog(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QuickActionBtn(
                  icon: Icons.web_rounded,
                  label: s.adminPanel,
                  color: AppColors.accentPurple,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AdminWebViewScreen(profile: profile, isArabic: state.isArabic),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QuickActionBtn(
                  icon: Icons.restart_alt_rounded,
                  label: s.rebootRouter,
                  color: AppColors.warning,
                  onTap: () => _confirmReboot(context),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(s.recentDevices, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
              TextButton(
                onPressed: () => onNavigate(1),
                child: Text(s.viewAll),
              ),
            ],
          ),
          const SizedBox(height: 6),

          ...topDevices.take(4).map(
                (d) => GlassCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: (d.isBlocked
                                ? AppColors.danger
                                : (!d.isTrusted ? AppColors.warning : AppColors.primaryCyan))
                            .withValues(alpha: 0.16),
                        child: Icon(
                          _iconForCategory(d.category),
                          size: 20,
                          color: d.isBlocked
                              ? AppColors.danger
                              : (!d.isTrusted ? AppColors.warning : AppColors.primaryCyan),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(d.displayName,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                            Text('${d.ip} • ${d.connectionType}',
                                style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            d.isBlocked ? s.blocked : '${d.currentDownMbps.toStringAsFixed(1)} Mbps',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: d.isBlocked ? AppColors.danger : AppColors.primaryCyan,
                            ),
                          ),
                          if (d.downloadLimitMbps > 0)
                            Text(
                              'Cap ${d.downloadLimitMbps}M',
                              style: const TextStyle(fontSize: 10.5, color: AppColors.warning),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  void _showGuestQrDialog(BuildContext context) {
    final s = state.s;
    final wifi = state.wifiConfig;
    final ssid = wifi.guestEnabled ? wifi.guestSsid : wifi.ssid24;
    final pass = wifi.guestEnabled ? wifi.guestPassword : wifi.password24;
    final qrPayload = 'WIFI:T:WPA;S:$ssid;P:$pass;;';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ssid, textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: QrImageView(data: qrPayload, size: 200),
            ),
            const SizedBox(height: 12),
            Text(s.scanToConnect, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 6),
            SelectableText('${s.passwordLabel}: $pass',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
        ],
      ),
    );
  }

  void _confirmReboot(BuildContext context) {
    final s = state.s;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.confirmRebootTitle),
        content: Text(s.confirmRebootMsg),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () async {
              Navigator.pop(ctx);
              await state.rebootRouter();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.rebootSent)));
              }
            },
            child: Text(s.confirm, style: const TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  IconData _iconForCategory(DeviceCategory cat) {
    switch (cat) {
      case DeviceCategory.phone:
        return Icons.smartphone_rounded;
      case DeviceCategory.laptop:
        return Icons.laptop_mac_rounded;
      case DeviceCategory.tv:
        return Icons.tv_rounded;
      case DeviceCategory.console:
        return Icons.sports_esports_rounded;
      case DeviceCategory.tablet:
        return Icons.tablet_mac_rounded;
      case DeviceCategory.iot:
        return Icons.sensors_rounded;
      case DeviceCategory.unknown:
        return Icons.devices_other_rounded;
    }
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  final Color color;

  const _StatusPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.65)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color accent;

  const _HeroMetric({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, color: accent, size: 22),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.72))),
            Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white)),
          ],
        ),
      ],
    );
  }
}

class _QuickActionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickActionBtn({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: GlassCard(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
