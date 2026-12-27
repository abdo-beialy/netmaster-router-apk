import 'package:flutter/material.dart';

import '../services/app_state.dart';
import '../theme/app_theme.dart';

class DashboardScreen extends StatelessWidget {
  final AppState state;
  final void Function(int tabIndex) onNavigate;
  final VoidCallback onAddRouter;

  const DashboardScreen({
    super.key,
    required this.state,
    required this.onNavigate,
    required this.onAddRouter,
  });

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final profile = state.activeProfile;

    // Empty state on first launch: ask user to add a real router; Demo Mode is an explicit secondary choice
    if (profile == null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: CleanCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.router_outlined, size: 44, color: AppColors.primary),
                ),
                const SizedBox(height: 20),
                Text(
                  s.welcomeTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                Text(
                  s.welcomeDesc,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label: Text(s.addRealRouter),
                    onPressed: onAddRouter,
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: OutlinedButton(
                    onPressed: state.enableDemoMode,
                    child: Text(s.tryDemoMode),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final statusColor = profile.isDemo
        ? AppColors.warning
        : (state.isConnected ? AppColors.success : AppColors.danger);
    final statusBg = profile.isDemo
        ? AppColors.warningBg
        : (state.isConnected ? AppColors.successBg : AppColors.dangerBg);
    final statusText = profile.isDemo
        ? s.demoMode
        : (state.isConnected ? s.connected : s.disconnected);

    return RefreshIndicator(
      onRefresh: state.connectActiveProfile,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (profile.isDemo) ...[
            CleanCard(
              backgroundColor: AppColors.warningBg,
              borderColor: AppColors.warning.withValues(alpha: 0.4),
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 18),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, color: AppColors.warning),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      s.demoBannerNote,
                      style: const TextStyle(fontSize: 13.5, color: AppColors.warning, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 1. Router Connection Status Card
          CleanCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            statusText,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: statusColor),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (!state.isConnected && !profile.isDemo)
                      TextButton.icon(
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(s.retryConnect),
                        onPressed: state.connectActiveProfile,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(profile.name, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 6),
                Text(
                  '${profile.gatewayIp}${profile.ispName.isNotEmpty ? ' • ${profile.ispName}' : ''}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (!state.isConnected && state.connectionMessage.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    state.connectionMessage,
                    style: const TextStyle(fontSize: 13.5, color: AppColors.danger),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 18),

          // 2. Connected Devices Count Card with plain-language explanation
          CleanCard(
            padding: const EdgeInsets.all(22),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.devices_rounded, color: AppColors.primary, size: 30),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        state.isConnected || profile.isDemo ? '${state.onlineCount}' : s.unavailable,
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(s.connectedDevices, style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(s.connectedDevicesHint, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // 3. ONLY TWO big primary action buttons
          SizedBox(
            width: double.infinity,
            height: 58,
            child: FilledButton.icon(
              icon: const Icon(Icons.devices_rounded, size: 22),
              label: Text(s.manageDevicesBtn, style: const TextStyle(fontSize: 16.5)),
              onPressed: () => onNavigate(1),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 58,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.wifi_rounded, size: 22),
              label: Text(s.wifiSettingsBtn, style: const TextStyle(fontSize: 16.5)),
              onPressed: () => onNavigate(2),
            ),
          ),
        ],
      ),
    );
  }
}
