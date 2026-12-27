import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';

class DevicesScreen extends StatefulWidget {
  final AppState state;
  final String initialFilter;

  const DevicesScreen({
    super.key,
    required this.state,
    this.initialFilter = 'all',
  });

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  String _query = '';
  late String _filter;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
  }

  @override
  void didUpdateWidget(covariant DevicesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialFilter != widget.initialFilter) {
      _filter = widget.initialFilter;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state.s;
    final filtered = widget.state.devices.where((d) {
      if (_filter == 'online' && (!d.isOnline || d.isBlocked)) return false;
      if (_filter == 'blocked' && !d.isBlocked) return false;
      if (_filter == 'unknown' && (d.isTrusted || d.isBlocked)) return false;

      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        return d.displayName.toLowerCase().contains(q) ||
            d.ip.toLowerCase().contains(q) ||
            d.mac.toLowerCase().contains(q) ||
            d.vendor.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: s.searchDevices,
              prefixIcon: const Icon(Icons.search_rounded),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _FilterChip(
                label: '${s.filterAll} (${widget.state.devices.length})',
                selected: _filter == 'all',
                onTap: () => setState(() => _filter = 'all'),
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: '${s.filterOnline} (${widget.state.onlineCount})',
                selected: _filter == 'online',
                onTap: () => setState(() => _filter = 'online'),
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: '${s.filterBlocked} (${widget.state.blockedCount})',
                selected: _filter == 'blocked',
                color: AppColors.danger,
                onTap: () => setState(() => _filter = 'blocked'),
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: '${s.filterUnknown} (${widget.state.unknownDevices.length})',
                selected: _filter == 'unknown',
                color: AppColors.warning,
                onTap: () => setState(() => _filter = 'unknown'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.state.refreshAll,
            child: filtered.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 80),
                      const Icon(Icons.devices_other_rounded, size: 52, color: Colors.grey),
                      const SizedBox(height: 10),
                      Center(child: Text(s.noDevicesFound, style: const TextStyle(color: Colors.grey))),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final d = filtered[index];
                      return _DeviceTile(
                        device: d,
                        state: widget.state,
                        onTap: () => _openDeviceSheet(context, d),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  void _openDeviceSheet(BuildContext context, ConnectedDevice device) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _DeviceControlSheet(device: device, state: widget.state),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  final ConnectedDevice device;
  final AppState state;
  final VoidCallback onTap;

  const _DeviceTile({
    required this.device,
    required this.state,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final accent = device.isBlocked
        ? AppColors.danger
        : (!device.isTrusted ? AppColors.warning : AppColors.primaryCyan);

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: GlassCard(
        margin: const EdgeInsets.only(bottom: 12),
        borderColor: device.isBlocked
            ? AppColors.danger.withValues(alpha: 0.5)
            : (!device.isTrusted ? AppColors.warning.withValues(alpha: 0.5) : null),
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: accent.withValues(alpha: 0.16),
                  child: Icon(_iconForCategory(device.category), color: accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              device.displayName,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (!device.isTrusted && !device.isBlocked) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.warning.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                s.untrusted,
                                style: const TextStyle(fontSize: 10, color: AppColors.warning, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${device.vendor} • ${device.ip}',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      Text(
                        device.mac,
                        style: const TextStyle(fontSize: 11, color: Colors.grey, fontFamily: 'monospace'),
                      ),
                    ],
                  ),
                ),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    backgroundColor: device.isBlocked
                        ? AppColors.success.withValues(alpha: 0.18)
                        : AppColors.danger.withValues(alpha: 0.16),
                    foregroundColor: device.isBlocked ? AppColors.success : AppColors.danger,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onPressed: () => state.toggleBlockDevice(device),
                  child: Text(
                    device.isBlocked ? s.unblock : s.block,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _MiniTag(icon: Icons.wifi_rounded, text: device.connectionType),
                const SizedBox(width: 8),
                _MiniTag(
                  icon: Icons.speed_rounded,
                  text: device.downloadLimitMbps > 0 ? '${device.downloadLimitMbps} Mbps' : s.unlimited,
                  color: device.downloadLimitMbps > 0 ? AppColors.warning : null,
                ),
                if (device.scheduleEnabled) ...[
                  const SizedBox(width: 8),
                  _MiniTag(
                    icon: Icons.schedule_rounded,
                    text: '${device.scheduleStart}-${device.scheduleEnd}',
                    color: AppColors.accentPurple,
                  ),
                ],
                const Spacer(),
                Text(
                  device.isBlocked ? s.blocked : '↓ ${device.currentDownMbps}M',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: device.isBlocked ? AppColors.danger : AppColors.primaryCyan,
                  ),
                ),
              ],
            ),
          ],
        ),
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

class _DeviceControlSheet extends StatefulWidget {
  final ConnectedDevice device;
  final AppState state;

  const _DeviceControlSheet({required this.device, required this.state});

  @override
  State<_DeviceControlSheet> createState() => _DeviceControlSheetState();
}

class _DeviceControlSheetState extends State<_DeviceControlSheet> {
  late TextEditingController _nameCtrl;
  late bool _isTrusted;
  late double _downLimit;
  late double _upLimit;
  late bool _scheduleEnabled;
  late String _schedStart;
  late String _schedEnd;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.device.customName ?? widget.device.hostname);
    _isTrusted = widget.device.isTrusted;
    _downLimit = widget.device.downloadLimitMbps.toDouble();
    _upLimit = widget.device.uploadLimitMbps.toDouble();
    _scheduleEnabled = widget.device.scheduleEnabled;
    _schedStart = widget.device.scheduleStart;
    _schedEnd = widget.device.scheduleEnd;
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
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.device.displayName,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      Text('${widget.device.ip} • ${widget.device.mac}',
                          style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    ],
                  ),
                ),
                ChoiceChip(
                  label: Text(_isTrusted ? s.trusted : s.markTrusted),
                  selected: _isTrusted,
                  selectedColor: AppColors.success.withValues(alpha: 0.25),
                  onSelected: (v) => setState(() => _isTrusted = v),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: s.deviceName,
                prefixIcon: const Icon(Icons.edit_rounded),
              ),
            ),
            const SizedBox(height: 18),
            Text(s.speedLimit, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            if (!supportsQos) ...[
              const SizedBox(height: 6),
              Text(s.qosNotSupportedNote, style: const TextStyle(fontSize: 12, color: AppColors.warning)),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(s.downloadLimit),
                Text(
                  _downLimit == 0 ? s.unlimited : '${_downLimit.round()} Mbps',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primaryCyan),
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
                Text(s.uploadLimit),
                Text(
                  _upLimit == 0 ? s.unlimited : '${_upLimit.round()} Mbps',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.accentPurple),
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
            const Divider(height: 24),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.parentalSchedule, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(s.scheduleDesc, style: const TextStyle(fontSize: 12)),
              value: _scheduleEnabled,
              onChanged: (v) => setState(() => _scheduleEnabled = v),
            ),
            if (_scheduleEnabled) ...[
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.bedtime_rounded, size: 18),
                      label: Text('${s.fromTime}: $_schedStart'),
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: const TimeOfDay(hour: 22, minute: 30),
                        );
                        if (picked != null) {
                          setState(() => _schedStart =
                              '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.wb_sunny_rounded, size: 18),
                      label: Text('${s.toTime}: $_schedEnd'),
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: const TimeOfDay(hour: 6, minute: 30),
                        );
                        if (picked != null) {
                          setState(() => _schedEnd =
                              '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                icon: const Icon(Icons.check_rounded),
                label: Text(s.saveChanges, style: const TextStyle(fontWeight: FontWeight.w700)),
                onPressed: () async {
                  await widget.state.updateDeviceControl(
                    device: widget.device,
                    customName: _nameCtrl.text,
                    isTrusted: _isTrusted,
                    downloadLimitMbps: _downLimit.round(),
                    uploadLimitMbps: _upLimit.round(),
                    scheduleEnabled: _scheduleEnabled,
                    scheduleStart: _schedStart,
                    scheduleEnd: _schedEnd,
                  );
                  if (context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color? color;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.primaryCyan;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? c.withValues(alpha: 0.2) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? c : Colors.grey.withValues(alpha: 0.35),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? c : null,
          ),
        ),
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color? color;

  const _MiniTag({required this.icon, required this.text, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? Colors.grey;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: c),
          const SizedBox(width: 4),
          Text(text, style: TextStyle(fontSize: 10.5, color: c, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
