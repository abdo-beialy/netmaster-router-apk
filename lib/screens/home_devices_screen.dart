import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';

/// Main Home + Devices screen (Tab 1).
/// Clean TP-Link Tether style: router name + green status dot on top,
/// large connected devices count with simple explanation, then the device list directly.
class HomeDevicesScreen extends StatelessWidget {
  final AppState state;
  final AppUpdateInfo? availableUpdate;
  final double? updateProgress;
  final VoidCallback onInstallUpdate;

  const HomeDevicesScreen({
    super.key,
    required this.state,
    required this.availableUpdate,
    required this.updateProgress,
    required this.onInstallUpdate,
  });

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final profile = state.activeProfile;
    if (profile == null) return const SizedBox.shrink();

    final isAr = state.isArabic;
    final statusColor = profile.isDemo
        ? AppColors.warning
        : (state.isConnected ? AppColors.success : AppColors.danger);
    final statusText = profile.isDemo
        ? s.demoMode
        : (state.isConnected ? (isAr ? 'متصل' : 'Connected') : (isAr ? 'غير متصل' : 'Disconnected'));

    return RefreshIndicator(
      onRefresh: state.refreshAll,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          // In-app update bar (only visible when a newer release exists on GitHub)
          if (availableUpdate != null)
            Container(
              color: AppColors.primary.withValues(alpha: 0.08),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isAr
                              ? 'يتوفر تحديث جديد (v${availableUpdate!.latestVersion})'
                              : 'New update available (v${availableUpdate!.latestVersion})',
                          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                        ),
                        if (updateProgress != null) ...[
                          const SizedBox(height: 6),
                          LinearProgressIndicator(value: updateProgress, minHeight: 4),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                    onPressed: updateProgress != null ? null : onInstallUpdate,
                    child: Text(
                      updateProgress != null
                          ? '${(updateProgress! * 100).round()}%'
                          : (isAr ? 'تحديث الآن' : 'Update'),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),

          if (profile.isDemo)
            Container(
              color: AppColors.warningBg,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Text(
                s.demoBannerNote,
                style: const TextStyle(fontSize: 13.5, color: AppColors.warning, fontWeight: FontWeight.w600),
              ),
            ),

          // Top clean summary header (White surface, zero heavy cards or gradients)
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Router name + green dot + Connected
                Row(
                  children: [
                    if (profile.type.imageBytes != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(profile.type.imageBytes!,
                            width: 64, height: 52, fit: BoxFit.cover),
                      ),
                      const SizedBox(width: 14),
                    ],
                    Expanded(
                      child: Text(
                        profile.name,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statusText,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: statusColor),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                // Big connected device count + plain-language explanation
                Text(
                  state.isConnected || profile.isDemo ? '${state.onlineCount}' : s.unavailable,
                  style: const TextStyle(
                    fontSize: 44,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  s.connectedDevices,
                  style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  s.connectedDevicesHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),

          const Divider(height: 1, color: AppColors.border),

          // Device list immediately visible (single clean row per device)
          if (state.devices.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  isAr ? 'لا توجد أجهزة ظاهرة حالياً — اسحب للأسفل للتحديث' : 'No devices found — pull down to refresh',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            )
          else
            Container(
              color: AppColors.surface,
              child: Column(
                children: [
                  for (var i = 0; i < state.devices.length; i++) ...[
                    _SingleLineDeviceRow(
                      device: state.devices[i],
                      state: state,
                      onOpenControl: () => _openDeviceSheet(context, state.devices[i]),
                    ),
                    if (i < state.devices.length - 1)
                      const Divider(height: 1, indent: 24, endIndent: 24, color: AppColors.border),
                  ],
                ],
              ),
            ),

          const SizedBox(height: 32),
        ],
      ),
    );
  }

  void _openDeviceSheet(BuildContext context, ConnectedDevice device) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _DeviceSpeedAndBlockSheet(device: device, state: state),
    );
  }
}

class _SingleLineDeviceRow extends StatelessWidget {
  final ConnectedDevice device;
  final AppState state;
  final VoidCallback onOpenControl;

  const _SingleLineDeviceRow({
    required this.device,
    required this.state,
    required this.onOpenControl,
  });

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final isAr = state.isArabic;

    final subtitleParts = <String>[
      if (device.isBlocked) s.blocked,
      if (!device.isBlocked && device.downloadLimitMbps > 0) '${device.downloadLimitMbps} Mbps',
      if (!device.isBlocked && device.downloadLimitMbps == 0) device.ip,
    ];

    return InkWell(
      onTap: onOpenControl,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    device.displayName,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: device.isBlocked ? AppColors.textMuted : AppColors.textPrimary,
                      decoration: device.isBlocked ? TextDecoration.lineThrough : null,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitleParts.join(' • '),
                    style: TextStyle(
                      fontSize: 13,
                      color: device.isBlocked ? AppColors.danger : AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: onOpenControl,
              child: Text(
                isAr ? 'السرعة' : 'Speed',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary),
              ),
            ),
            const SizedBox(width: 4),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: device.isBlocked ? AppColors.success : AppColors.danger,
                side: BorderSide(
                  color: (device.isBlocked ? AppColors.success : AppColors.danger).withValues(alpha: 0.35),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: Size.zero,
              ),
              onPressed: () async {
                final ok = await state.toggleBlockDevice(device);
                if (!ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.actionFailed)));
                }
              },
              child: Text(
                device.isBlocked ? s.unblock : s.block,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceSpeedAndBlockSheet extends StatefulWidget {
  final ConnectedDevice device;
  final AppState state;

  const _DeviceSpeedAndBlockSheet({required this.device, required this.state});

  @override
  State<_DeviceSpeedAndBlockSheet> createState() => _DeviceSpeedAndBlockSheetState();
}

class _DeviceSpeedAndBlockSheetState extends State<_DeviceSpeedAndBlockSheet> {
  late TextEditingController _nameCtrl;
  late double _downLimit;
  late double _upLimit;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.device.customName ?? widget.device.hostname);
    _downLimit = widget.device.downloadLimitMbps.toDouble();
    _upLimit = widget.device.uploadLimitMbps.toDouble();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state.s;
    final supportsQos = widget.state.capabilities.supportsPerDeviceSpeedLimit;

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 20, 24, MediaQuery.of(context).viewInsets.bottom + 28),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.device.displayName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text('${widget.device.ip} • ${widget.device.mac}', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 20),
            TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(labelText: s.deviceName),
            ),
            const SizedBox(height: 22),
            Text(s.speedLimit, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            if (!supportsQos) ...[
              const SizedBox(height: 6),
              Text(s.qosNotSupportedNote, style: const TextStyle(fontSize: 13.5, color: AppColors.warning)),
            ],
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(s.downloadLimit, style: Theme.of(context).textTheme.bodyMedium),
                Text(
                  _downLimit == 0 ? s.unlimited : '${_downLimit.round()} Mbps',
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.primary),
                ),
              ],
            ),
            Slider(
              value: _downLimit,
              min: 0,
              max: 100,
              divisions: 20,
              onChanged: (v) => setState(() => _downLimit = v),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(s.uploadLimit, style: Theme.of(context).textTheme.bodyMedium),
                Text(
                  _upLimit == 0 ? s.unlimited : '${_upLimit.round()} Mbps',
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.primary),
                ),
              ],
            ),
            Slider(
              value: _upLimit,
              min: 0,
              max: 50,
              divisions: 10,
              onChanged: (v) => setState(() => _upLimit = v),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton(
                onPressed: () async {
                  final ok = await widget.state.updateDeviceControl(
                    device: widget.device,
                    customName: _nameCtrl.text,
                    isTrusted: true,
                    downloadLimitMbps: _downLimit.round(),
                    uploadLimitMbps: _upLimit.round(),
                    scheduleEnabled: widget.device.scheduleEnabled,
                    scheduleStart: widget.device.scheduleStart,
                    scheduleEnd: widget.device.scheduleEnd,
                  );
                  if (context.mounted) {
                    Navigator.pop(context);
                    if (!ok) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.actionFailed)));
                    }
                  }
                },
                child: Text(s.saveChanges),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
