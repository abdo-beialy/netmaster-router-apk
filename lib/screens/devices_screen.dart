import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';

class DevicesScreen extends StatefulWidget {
  final AppState state;

  const DevicesScreen({super.key, required this.state});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  String _query = '';
  String _filter = 'all';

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
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: s.searchDevices,
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              _FilterPill(
                label: '${s.filterAll} (${widget.state.devices.length})',
                selected: _filter == 'all',
                onTap: () => setState(() => _filter = 'all'),
              ),
              const SizedBox(width: 10),
              _FilterPill(
                label: '${s.filterOnline} (${widget.state.onlineCount})',
                selected: _filter == 'online',
                onTap: () => setState(() => _filter = 'online'),
              ),
              const SizedBox(width: 10),
              _FilterPill(
                label: '${s.filterBlocked} (${widget.state.blockedCount})',
                selected: _filter == 'blocked',
                onTap: () => setState(() => _filter = 'blocked'),
              ),
              const SizedBox(width: 10),
              _FilterPill(
                label: '${s.filterUnknown} (${widget.state.unknownDevices.length})',
                selected: _filter == 'unknown',
                onTap: () => setState(() => _filter = 'unknown'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.state.refreshAll,
            child: filtered.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 80),
                      const Icon(Icons.devices_other_rounded, size: 52, color: AppColors.textMuted),
                      const SizedBox(height: 12),
                      Center(child: Text(s.noDevicesFound, style: Theme.of(context).textTheme.bodyMedium)),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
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
      backgroundColor: AppColors.surface,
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
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: CleanCard(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(18),
        borderColor: device.isBlocked ? AppColors.danger.withValues(alpha: 0.4) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 23,
                  backgroundColor: AppColors.primary.withValues(alpha: 0.1),
                  child: Icon(_iconForCategory(device.category), color: AppColors.primary, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device.displayName,
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Text('${device.vendor} • ${device.ip}', style: Theme.of(context).textTheme.bodySmall),
                      Text(
                        device.mac,
                        style: const TextStyle(fontSize: 12, color: AppColors.textMuted, fontFamily: 'monospace'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: device.isBlocked ? AppColors.success : AppColors.danger,
                    side: BorderSide(
                      color: (device.isBlocked ? AppColors.success : AppColors.danger).withValues(alpha: 0.4),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  ),
                  onPressed: () async {
                    final ok = await state.toggleBlockDevice(device);
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.actionFailed)));
                    }
                  },
                  child: Text(device.isBlocked ? s.unblock : s.block),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                _TagChip(text: device.connectionType),
                _TagChip(
                  text: device.downloadLimitMbps > 0 ? '${device.downloadLimitMbps} Mbps' : s.unlimited,
                ),
                if (!device.isTrusted && !device.isBlocked)
                  _TagChip(text: s.untrusted, color: AppColors.warning, bg: AppColors.warningBg),
                if (device.scheduleEnabled)
                  _TagChip(text: '${device.scheduleStart} - ${device.scheduleEnd}'),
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
      padding: EdgeInsets.fromLTRB(22, 18, 22, MediaQuery.of(context).viewInsets.bottom + 26),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.device.displayName, style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 2),
                      Text('${widget.device.ip} • ${widget.device.mac}', style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                ChoiceChip(
                  label: Text(_isTrusted ? s.trusted : s.markTrusted),
                  selected: _isTrusted,
                  onSelected: (v) => setState(() => _isTrusted = v),
                ),
              ],
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(labelText: s.deviceName),
            ),
            const SizedBox(height: 20),
            Text(s.speedLimit, style: Theme.of(context).textTheme.titleMedium),
            if (!supportsQos) ...[
              const SizedBox(height: 6),
              Text(s.qosNotSupportedNote, style: const TextStyle(fontSize: 13, color: AppColors.warning)),
            ],
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(s.downloadLimit, style: Theme.of(context).textTheme.bodyMedium),
                Text(
                  _downLimit == 0 ? s.unlimited : '${_downLimit.round()} Mbps',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary, fontSize: 15),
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
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary, fontSize: 15),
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
            const Divider(height: 28),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.parentalSchedule, style: Theme.of(context).textTheme.titleMedium),
              subtitle: Text(s.scheduleDesc, style: Theme.of(context).textTheme.bodySmall),
              value: _scheduleEnabled,
              onChanged: (v) => setState(() => _scheduleEnabled = v),
            ),
            if (_scheduleEnabled) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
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
                      child: Text('${s.fromTime}: $_schedStart'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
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
                      child: Text('${s.toTime}: $_schedEnd'),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: () async {
                  final ok = await widget.state.updateDeviceControl(
                    device: widget.device,
                    customName: _nameCtrl.text,
                    isTrusted: _isTrusted,
                    downloadLimitMbps: _downLimit.round(),
                    uploadLimitMbps: _upLimit.round(),
                    scheduleEnabled: _scheduleEnabled,
                    scheduleStart: _schedStart,
                    scheduleEnd: _schedEnd,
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

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterPill({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: selected ? AppColors.primary : AppColors.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  final String text;
  final Color? color;
  final Color? bg;

  const _TagChip({required this.text, this.color, this.bg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg ?? AppColors.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color ?? AppColors.textSecondary),
      ),
    );
  }
}
