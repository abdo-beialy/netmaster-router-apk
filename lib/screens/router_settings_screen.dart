import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';
import 'add_router_wizard.dart';
import 'admin_webview_screen.dart';

/// Dedicated Router tab (Tab 3): Line status, Official Admin Panel, Reboot, and Saved Routers.
class RouterSettingsScreen extends StatelessWidget {
  final AppState state;

  const RouterSettingsScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final isAr = state.isArabic;
    final profile = state.activeProfile;
    final stats = state.lineStats;

    final String signalTitle;
    final String signalValue;
    final String signalHint;

    if (stats.lineType == 'FTTH') {
      signalTitle = isAr ? 'إشارة الفايبر' : 'Fiber Signal';
      signalValue = stats.opticalRxDbm != null ? '${stats.opticalRxDbm!.toStringAsFixed(1)} dBm' : s.unavailable;
      signalHint = s.opticalRxHint;
    } else if (stats.lineType == 'VDSL') {
      signalTitle = isAr ? 'ثبات خط الإنترنت (SNR)' : 'Line Stability (SNR)';
      signalValue = stats.vdslDownSnrDb != null ? '${stats.vdslDownSnrDb!.toStringAsFixed(1)} dB' : s.unavailable;
      signalHint = s.snrHint;
    } else if (stats.lineType == '5G') {
      signalTitle = isAr ? 'إشارة برج الـ 5G' : '5G Tower Signal';
      signalValue = stats.rsrpDbm != null ? '${stats.rsrpDbm} dBm' : s.unavailable;
      signalHint = s.rsrpHint;
    } else {
      signalTitle = isAr ? 'إشارة الخط' : 'Line Signal';
      signalValue = s.unavailable;
      signalHint = isAr ? 'تظهر عند الاتصال المباشر بالراوتر' : 'Available when connected directly to router';
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        _SectionHeader(title: isAr ? 'حالة الخط' : 'Line Status'),
        Container(
          color: AppColors.surface,
          child: Column(
            children: [
              _MetricLineRow(title: signalTitle, value: signalValue, explanation: signalHint),
              const Divider(height: 1, indent: 24, endIndent: 24, color: AppColors.border),
              _MetricLineRow(
                title: isAr ? 'وقت التشغيل' : 'Uptime',
                value: stats.uptime ?? s.unavailable,
                explanation: isAr ? 'المدة منذ آخر إعادة تشغيل للراوتر' : 'Time since the router was last restarted',
              ),
            ],
          ),
        ),

        if (profile != null) ...[
          _SectionHeader(title: isAr ? 'التحكم في الراوتر' : 'Router Controls'),
          Container(
            color: AppColors.surface,
            child: Column(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                  title: Text(s.adminPanel, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  subtitle: Text(profile.gatewayIp, style: Theme.of(context).textTheme.bodySmall),
                  trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AdminWebViewScreen(profile: profile, isArabic: isAr),
                      ),
                    );
                  },
                ),
                const Divider(height: 1, indent: 24, endIndent: 24, color: AppColors.border),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                  title: Text(
                    s.rebootRouter,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.danger),
                  ),
                  onTap: () => _confirmReboot(context),
                ),
              ],
            ),
          ),
        ],

        _SectionHeader(title: s.myRouters),
        Container(
          color: AppColors.surface,
          child: Column(
            children: [
              for (var i = 0; i < state.profiles.length; i++) ...[
                _SavedRouterRow(
                  profile: state.profiles[i],
                  isActive: state.profiles[i].id == profile?.id,
                  onSelect: () => state.selectProfile(state.profiles[i].id),
                  onDelete: () => state.deleteProfile(state.profiles[i].id),
                ),
                const Divider(height: 1, indent: 24, endIndent: 24, color: AppColors.border),
              ],
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                title: Text(
                  isAr ? '+ إضافة راوتر جديد' : '+ Add New Router',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary),
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AddRouterWizard(state: state, canCancel: true),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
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
              final ok = await state.rebootRouter();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(ok ? s.rebootSent : s.actionFailed)),
                );
              }
            },
            child: Text(s.confirm),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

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

class _MetricLineRow extends StatelessWidget {
  final String title;
  final String value;
  final String explanation;

  const _MetricLineRow({
    required this.title,
    required this.value,
    required this.explanation,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
              Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.primary)),
            ],
          ),
          const SizedBox(height: 6),
          Text(explanation, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _SavedRouterRow extends StatelessWidget {
  final RouterProfile profile;
  final bool isActive;
  final VoidCallback onSelect;
  final VoidCallback onDelete;

  const _SavedRouterRow({
    required this.profile,
    required this.isActive,
    required this.onSelect,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
      onTap: isActive ? null : onSelect,
      title: Text(
        profile.name,
        style: TextStyle(
          fontSize: 16,
          fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
          color: isActive ? AppColors.primary : AppColors.textPrimary,
        ),
      ),
      subtitle: Text(profile.gatewayIp, style: Theme.of(context).textTheme.bodySmall),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isActive) const Icon(Icons.check_rounded, color: AppColors.primary),
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, color: AppColors.textMuted),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
