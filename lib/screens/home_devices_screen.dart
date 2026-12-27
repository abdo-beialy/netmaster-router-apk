import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';

/// Main Home + Devices screen (Tab 1).
/// Clean TP-Link Tether style: router name + green status dot on top,
/// large connected devices count with simple explanation, then the device list directly.
class HomeDevicesScreen extends StatefulWidget {
  final AppState state;
  final AppUpdateInfo? availableUpdate;
  final double? updateProgress;
  final VoidCallback onInstallUpdate;
  final void Function(int tab)? onNavigate;

  const HomeDevicesScreen({
    super.key,
    required this.state,
    required this.availableUpdate,
    required this.updateProgress,
    required this.onInstallUpdate,
    this.onNavigate,
  });

  @override
  State<HomeDevicesScreen> createState() => _HomeDevicesScreenState();
}

class _HomeDevicesScreenState extends State<HomeDevicesScreen> {
  String _filter = 'all'; // all | online | blocked | unknown (restored from v1)

  AppState get state => widget.state;
  AppUpdateInfo? get availableUpdate => widget.availableUpdate;
  double? get updateProgress => widget.updateProgress;
  VoidCallback get onInstallUpdate => widget.onInstallUpdate;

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

          // Modern gradient hero: connected network + live stats
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: AppColors.heroGradient,
                borderRadius: BorderRadius.circular(28),
                boxShadow: [
                  BoxShadow(color: AppColors.gradientMid.withValues(alpha: 0.35),
                      blurRadius: 24, offset: const Offset(0, 10)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 52, height: 52,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: profile.type.imageBytes != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: Image.memory(profile.type.imageBytes!, fit: BoxFit.cover))
                            : const Icon(Icons.wifi_rounded, color: Colors.white, size: 28),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              state.wifiConfig.ssid24 ?? profile.name,
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white),
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                            ),
                            Text(profile.name,
                                style: TextStyle(fontSize: 13, color: Colors.white.withValues(alpha: 0.85)),
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Container(width: 8, height: 8,
                              decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle)),
                          const SizedBox(width: 6),
                          Text(statusText,
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white)),
                        ]),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      _HeroStat(
                        icon: Icons.devices_rounded,
                        value: state.isConnected || profile.isDemo ? '${state.onlineCount}' : '—',
                        label: s.connectedDevices,
                      ),
                      _HeroStat(
                        icon: Icons.speed_rounded,
                        value: state.lastSpeedTest?.downloadMbps != null
                            ? '${state.lastSpeedTest!.downloadMbps!.toStringAsFixed(0)} Mbps' : '—',
                        label: isAr ? 'سرعة التنزيل' : 'Download',
                      ),
                      _HeroStat(
                        icon: Icons.network_ping_rounded,
                        value: state.lastSpeedTest?.pingMs != null
                            ? '${state.lastSpeedTest!.pingMs} ms' : '—',
                        label: isAr ? 'البنج' : 'Ping',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Pastel feature tiles
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Row(
              children: [
                _FeatureTile(icon: Icons.radar_rounded, color: AppColors.pastelBlue,
                    iconColor: AppColors.gradientMid,
                    label: isAr ? 'تحليل القنوات' : 'Analyzer',
                    onTap: () => widget.onNavigate?.call(1)),
                _FeatureTile(icon: Icons.speed_rounded, color: AppColors.pastelViolet,
                    iconColor: AppColors.gradientEnd,
                    label: isAr ? 'قياس السرعة' : 'Speed test',
                    onTap: () => widget.onNavigate?.call(3)),
                _FeatureTile(icon: Icons.qr_code_2_rounded, color: AppColors.pastelPink,
                    iconColor: const Color(0xFFDB2777),
                    label: isAr ? 'مشاركة QR' : 'QR share',
                    onTap: () => widget.onNavigate?.call(1)),
                _FeatureTile(icon: Icons.schedule_rounded, color: AppColors.pastelAmber,
                    iconColor: const Color(0xFFD97706),
                    label: isAr ? 'جدولة القطع' : 'Schedule',
                    onTap: () => setState(() => _filter = 'all')),
              ],
            ),
          ),

          // Dashboard counts (restored from v1): online / blocked / unknown
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Row(
              children: [
                _CountChip(label: s.filterOnline, count: state.onlineCount, color: AppColors.success,
                    selected: _filter == 'online', onTap: () => setState(() => _filter = 'online')),
                const SizedBox(width: 8),
                _CountChip(label: s.filterBlocked, count: state.blockedCount, color: AppColors.danger,
                    selected: _filter == 'blocked', onTap: () => setState(() => _filter = 'blocked')),
                const SizedBox(width: 8),
                _CountChip(label: s.filterUnknown, count: state.unknownDevices.length, color: AppColors.warning,
                    selected: _filter == 'unknown', onTap: () => setState(() => _filter = 'unknown')),
                const SizedBox(width: 8),
                _CountChip(label: s.filterAll, count: state.devices.length, color: AppColors.primary,
                    selected: _filter == 'all', onTap: () => setState(() => _filter = 'all')),
              ],
            ),
          ),

          const Divider(height: 1, color: AppColors.border),

          // Device list immediately visible (single clean row per device)
          if (_filteredDevices.isEmpty)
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
              margin: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < _filteredDevices.length; i++) ...[
                    _SingleLineDeviceRow(
                      device: _filteredDevices[i],
                      state: state,
                      onOpenControl: () => _openDeviceSheet(context, _filteredDevices[i]),
                    ),
                    if (i < _filteredDevices.length - 1)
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

  List<ConnectedDevice> get _filteredDevices => state.devices.where((d) {
        if (_filter == 'online') return d.isOnline && !d.isBlocked;
        if (_filter == 'blocked') return d.isBlocked;
        if (_filter == 'unknown') return !d.isTrusted && !d.isBlocked;
        return true;
      }).toList();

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

class _HeroStat extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  const _HeroStat({required this.icon, required this.value, required this.label});
  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsetsDirectional.only(end: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white)),
          Text(label, style: TextStyle(fontSize: 11.5, color: Colors.white.withValues(alpha: 0.85)),
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      ),
    );
  }
}

class _FeatureTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;
  const _FeatureTile({required this.icon, required this.color, required this.iconColor,
      required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
            child: Column(children: [
              Icon(icon, color: iconColor, size: 26),
              const SizedBox(height: 8),
              Text(label, textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          ),
        ),
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _CountChip({required this.label, required this.count, required this.color,
      required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.12) : AppColors.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? color : AppColors.border),
          ),
          child: Column(children: [
            Text('$count', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color)),
            Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
          ]),
        ),
      ),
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
      device.ip,
      if (device.mac.contains(':')) device.mac,
      if (device.isBlocked) s.blocked,
      if (!device.isBlocked && device.currentDownMbps != null)
        '↓ ${device.currentDownMbps!.toStringAsFixed(1)} Mbps',
      if (!device.isBlocked && device.downloadLimitMbps > 0)
        '${isAr ? 'حد' : 'Cap'} ↓${device.downloadLimitMbps}/↑${device.uploadLimitMbps} Mbps',
      if (device.scheduleEnabled) '⏰ ${device.scheduleStart}-${device.scheduleEnd}',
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
  late bool _scheduleEnabled;
  late TimeOfDay _scheduleStart;
  late TimeOfDay _scheduleEnd;
  late Set<int> _scheduleDays;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.device.customName ?? widget.device.hostname);
    _downLimit = widget.device.downloadLimitMbps.toDouble();
    _upLimit = widget.device.uploadLimitMbps.toDouble();
    _scheduleEnabled = widget.device.scheduleEnabled;
    _scheduleStart = _parseTime(widget.device.scheduleStart);
    _scheduleEnd = _parseTime(widget.device.scheduleEnd);
    _scheduleDays = widget.device.scheduleDays.toSet();
  }

  static TimeOfDay _parseTime(String t) {
    final parts = t.split(':');
    return TimeOfDay(
      hour: int.tryParse(parts.first) ?? 23,
      minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
    );
  }

  String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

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
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.parentalSchedule,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      Text(s.scheduleDesc, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                Switch(
                  value: _scheduleEnabled,
                  onChanged: (v) => setState(() => _scheduleEnabled = v),
                ),
              ],
            ),
            if (_scheduleEnabled) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final t = await showTimePicker(context: context, initialTime: _scheduleStart);
                        if (t != null) setState(() => _scheduleStart = t);
                      },
                      child: Text('${widget.state.isArabic ? 'من' : 'From'} ${_fmt(_scheduleStart)}'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final t = await showTimePicker(context: context, initialTime: _scheduleEnd);
                        if (t != null) setState(() => _scheduleEnd = t);
                      },
                      child: Text('${widget.state.isArabic ? 'إلى' : 'To'} ${_fmt(_scheduleEnd)}'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [
                  for (final (day, label) in [
                    (6, widget.state.isArabic ? 'السبت' : 'Sat'),
                    (7, widget.state.isArabic ? 'الأحد' : 'Sun'),
                    (1, widget.state.isArabic ? 'الاثنين' : 'Mon'),
                    (2, widget.state.isArabic ? 'الثلاثاء' : 'Tue'),
                    (3, widget.state.isArabic ? 'الأربعاء' : 'Wed'),
                    (4, widget.state.isArabic ? 'الخميس' : 'Thu'),
                    (5, widget.state.isArabic ? 'الجمعة' : 'Fri'),
                  ])
                    FilterChip(
                      label: Text(label, style: const TextStyle(fontSize: 12.5)),
                      selected: _scheduleDays.isEmpty || _scheduleDays.contains(day),
                      onSelected: (sel) => setState(() {
                        if (_scheduleDays.isEmpty) {
                          _scheduleDays = {1, 2, 3, 4, 5, 6, 7};
                        }
                        sel ? _scheduleDays.add(day) : _scheduleDays.remove(day);
                        if (_scheduleDays.length == 7) _scheduleDays = {};
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.state.isArabic
                    ? 'يُطبق القطع من التطبيق عبر حظر الجهاز في الراوتر أثناء تشغيل التطبيق، ويُرفع تلقائياً بعد انتهاء الوقت.'
                    : 'Applied by the app via router MAC block while the app runs; lifted automatically after the window.',
                style: const TextStyle(fontSize: 12.5, color: AppColors.warning),
              ),
            ],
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
                    scheduleEnabled: _scheduleEnabled,
                    scheduleStart: _fmt(_scheduleStart),
                    scheduleEnd: _fmt(_scheduleEnd),
                    scheduleDays: _scheduleDays.toList()..sort(),
                  );
                  await widget.state.enforceSchedules();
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
