import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../services/device_naming.dart';
import '../services/schedule_alarm.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';
import 'devices_screen.dart';

/// Everything about one device: who it is, its internet, speed and hours.
class DeviceScreen extends StatefulWidget {
  final AppState state;
  final String mac;
  const DeviceScreen({super.key, required this.state, required this.mac});

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  late double _down;
  late double _up;
  bool _blocking = false;
  bool _limiting = false;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    final d = state.deviceByMac(widget.mac);
    _down = (d?.downloadLimitMbps ?? 0).toDouble();
    _up = (d?.uploadLimitMbps ?? 0).toDouble();
  }

  // 0 means no limit, so it sits at the fast end of the slider.
  static const _steps = <double>[1, 2, 3, 5, 8, 10, 15, 20, 30, 40, 50, 75, 100, 150, 200, 0];

  static int _stepOf(double v) {
    if (v == 0) return _steps.length - 1;
    var best = 0;
    for (var i = 0; i < _steps.length - 1; i++) {
      if ((_steps[i] - v).abs() < (_steps[best] - v).abs()) best = i;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final d = state.deviceByMac(widget.mac);
          final t = state.t;
          if (d == null) {
            return Scaffold(
              appBar: AppBar(),
              body: Center(child: Text(t('الجهاز خرج من الشبكة', 'The device left the network'), style: context.text.bodyLarge)),
            );
          }
          final c = context.c;
          final mine = state.isMyPhone(d);
          final caps = state.capabilities;
          final limitsChanged = _down.round() != d.downloadLimitMbps || _up.round() != d.uploadLimitMbps;
          return Scaffold(
            appBar: AppBar(
              title: Text(t('الجهاز', 'Device')),
              actions: [
                TextButton(onPressed: () => _edit(context, d), child: Text(t('تعديل الاسم', 'Edit name'))),
                const SizedBox(width: 8),
              ],
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                Row(children: [
                  DeviceGlyph(d, size: 60),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(state.nameOf(d), style: context.text.titleLarge),
                      Text(
                        d.isBlocked
                            ? t('النت موقوف عنه', 'Internet is off')
                            : d.isOnline
                                ? t('شغال دلوقتي', 'Online now')
                                : t('مش على الشبكة', 'Not on the network'),
                        style: context.text.bodyMedium?.copyWith(
                            color: d.isBlocked ? c.danger : (d.isOnline ? c.ok : c.ink3), fontWeight: FontWeight.w600),
                      ),
                    ]),
                  ),
                ]),
                const SizedBox(height: 16),
                if (state.isUnknown(d)) ...[
                  Notice(
                    icon: Icons.person_add_alt_1_rounded,
                    color: c.accent,
                    title: t('متصل دلوقتي، تعرفه؟', 'Connected now. Do you know it?'),
                    action: t('أعرفه، وأسمّيه', 'Yes, and name it'),
                    onAction: () async {
                      await state.trustDevice(d);
                      if (context.mounted) await _edit(context, d);
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                Panel(
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(t('الإنترنت', 'Internet'), style: context.text.titleMedium),
                        if (mine)
                          Text(t('ده موبايلك، ومينفعش توقف النت عنه من هنا.', 'This is your phone, so it cannot be cut off here.'),
                              style: context.text.bodySmall)
                        else if (!d.hasRealMac)
                          Text(t('محتاجين دخول الراوتر عشان نوقفه.', 'Router login is needed to block it.'), style: context.text.bodySmall)
                        else if (!caps.supportsBlockDevice)
                          Text(t('الراوتر ده مش بيدعم الحظر من التطبيق.', 'This router does not support blocking from the app.'),
                              style: context.text.bodySmall),
                      ]),
                    ),
                    if (_blocking)
                      const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
                    else
                      Switch(
                        value: !d.isBlocked,
                        onChanged: mine || !d.hasRealMac || !caps.supportsBlockDevice
                            ? null
                            : (_) async {
                                setState(() => _blocking = true);
                                await toggleInternet(context, state, d);
                                if (mounted) setState(() => _blocking = false);
                              },
                      ),
                  ]),
                ),
                const SizedBox(height: 12),
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t('أقصى سرعة', 'Speed limit'), style: context.text.titleMedium),
                    if (!caps.supportsPerDeviceSpeedLimit)
                      Text(
                          t('الراوتر ده مفيهوش تحديد سرعة لكل جهاز من التطبيق.',
                              'This router has no per-device speed limit from the app.'),
                          style: context.text.bodySmall),
                    if (caps.supportsPerDeviceSpeedLimit) ...[
                      const SizedBox(height: 8),
                      _limitSlider(t('التحميل', 'Download'), _down, true, (v) => setState(() => _down = v)),
                      _limitSlider(t('الرفع', 'Upload'), _up, true, (v) => setState(() => _up = v)),
                    ],
                    if (limitsChanged && caps.supportsPerDeviceSpeedLimit) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _limiting
                              ? null
                              : () async {
                                  setState(() => _limiting = true);
                                  final r = await state.setSpeedLimit(d, _down.round(), _up.round());
                                  if (!context.mounted) return;
                                  setState(() => _limiting = false);
                                  toast(context, commandMessage(state, r, done: t('السرعة الجديدة اتطبقت', 'The new limit is active')));
                                },
                          child: Text(_limiting ? t('بيتطبق…', 'Applying…') : t('طبّق السرعة', 'Apply limit')),
                        ),
                      ),
                    ],
                  ]),
                ),
                const SizedBox(height: 12),
                if (!mine && d.hasRealMac && caps.supportsBlockDevice) ...[
                  _SchedulePanel(key: ValueKey('schedule-${d.mac}'), state: state, device: d),
                  const SizedBox(height: 12),
                ],
                Panel(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Column(children: [
                    FactRow(label: t('النوع', 'Type'), value: DeviceNaming.kindLabel(d.category, arabic: state.isArabic)),
                    FactRow(
                      label: t('الشركة', 'Maker'),
                      value: d.vendor.isNotEmpty ? d.vendor : t('مش معروفة', 'Unknown'),
                      hint: d.vendor.isEmpty && d.hasPrivateMac
                          ? t('الجهاز بيستخدم MAC عشوائي للخصوصية، فالشركة مش بتظهر.',
                              'The device uses a random private MAC, so its maker is hidden.')
                          : null,
                    ),
                    if (DeviceNaming.isUsableName(d.hostname, d.ip) && d.hostname != state.nameOf(d))
                      FactRow(label: t('اسمه على الشبكة', 'Network name'), value: d.hostname),
                    FactRow(label: 'IP', value: d.ip.isEmpty ? '—' : d.ip),
                    FactRow(
                      label: 'MAC',
                      value: d.hasRealMac ? d.mac : t('محتاج دخول الراوتر', 'Needs router login'),
                      trailing: d.hasRealMac
                          ? IconButton(
                              tooltip: t('انسخ الـMAC', 'Copy MAC'),
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: d.mac));
                                toast(context, t('الـMAC اتنسخ', 'MAC copied'));
                              })
                          : null,
                    ),
                    if (d.connectionType.isNotEmpty) FactRow(label: t('الاتصال', 'Connection'), value: d.connectionType),
                  ]),
                ),
              ],
            ),
          );
        },
      );

  Widget _limitSlider(String label, double value, bool enabled, ValueChanged<double> onChanged) {
    final text = value == 0 ? state.t('مفتوحة', 'No limit') : '\u2068${value.round()} Mbps\u2069';
    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: context.text.bodyMedium),
        Text(text, style: context.text.titleMedium?.copyWith(color: value == 0 ? context.c.ink2 : context.c.accent)),
      ]),
      Slider(
        value: _stepOf(value).toDouble(),
        max: _steps.length - 1,
        divisions: _steps.length - 1,
        semanticFormatterCallback: (_) => '$label $text',
        onChanged: enabled ? (i) => onChanged(_steps[i.round()]) : null,
      ),
    ]);
  }

  Future<void> _edit(BuildContext context, ConnectedDevice d) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: context.c.card,
        builder: (_) => _IdentitySheet(state: state, device: d),
      );
}

class _IdentitySheet extends StatefulWidget {
  final AppState state;
  final ConnectedDevice device;
  const _IdentitySheet({required this.state, required this.device});

  @override
  State<_IdentitySheet> createState() => _IdentitySheetState();
}

class _IdentitySheetState extends State<_IdentitySheet> {
  late final _name = TextEditingController(text: widget.state.nameOf(widget.device));
  late DeviceCategory _kind = widget.device.category;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.state.t;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: _name,
            maxLength: 40,
            decoration: InputDecoration(labelText: t('اسم الجهاز', 'Device name'), hintText: t('مثلاً: موبايل أحمد', "e.g. Ahmed's phone"))),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final k in DeviceCategory.values)
            ChoiceChip(
              avatar: Icon(deviceIcon(k), size: 18, color: _kind == k ? context.c.bg : context.c.ink2),
              label: Text(DeviceNaming.kindLabel(k, arabic: widget.state.isArabic)),
              labelStyle: context.text.titleSmall?.copyWith(color: _kind == k ? context.c.bg : context.c.ink2),
              selected: _kind == k,
              onSelected: (_) => setState(() => _kind = k),
            ),
        ]),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () {
            widget.state.saveIdentity(widget.device, name: _name.text, kind: _kind);
            Navigator.pop(context);
          },
          child: Text(t('حفظ', 'Save')),
        ),
      ]),
    );
  }
}

class _SchedulePanel extends StatelessWidget {
  final AppState state;
  final ConnectedDevice device;
  const _SchedulePanel({super.key, required this.state, required this.device});

  void _save({bool? enabled, String? start, String? end, List<int>? days}) => state.saveSchedule(device,
      enabled: enabled ?? device.scheduleEnabled,
      start: start ?? device.scheduleStart,
      end: end ?? device.scheduleEnd,
      days: days ?? device.scheduleDays);

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final days = device.scheduleDays.isEmpty ? {1, 2, 3, 4, 5, 6, 7} : device.scheduleDays.toSet();
    final names = [
      (6, t('السبت', 'Sat')),
      (7, t('الأحد', 'Sun')),
      (1, t('الاثنين', 'Mon')),
      (2, t('الثلاثاء', 'Tue')),
      (3, t('الأربعاء', 'Wed')),
      (4, t('الخميس', 'Thu')),
      (5, t('الجمعة', 'Fri')),
    ];
    Widget time(String label, String value, void Function(String) onPicked) => Expanded(
          child: OutlinedButton(
            onPressed: () async {
              final p = value.split(':').map(int.parse).toList();
              final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: p[0], minute: p[1]));
              if (picked != null) {
                onPicked('${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
              }
            },
            child: Text('$label $value'),
          ),
        );

    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(t('وقف النت في مواعيد', 'Cut internet on a schedule'), style: context.text.titleMedium)),
          Switch(
              value: device.scheduleEnabled,
              onChanged: (v) async {
                _save(enabled: v);
                if (!v || await ScheduleAlarm.requestUnrestricted() || !context.mounted) return;
                toast(
                    context,
                    t('من غير إذن البطارية، الميعاد ممكن يتأخر والتطبيق مقفول.',
                        'Without the battery permission, the schedule may run late while the app is closed.'));
              }),
        ]),
        if (device.scheduleEnabled) ...[
          const SizedBox(height: 12),
          Row(children: [
            time(t('من', 'From'), device.scheduleStart, (v) => _save(start: v)),
            const SizedBox(width: 12),
            time(t('لحد', 'Until'), device.scheduleEnd, (v) => _save(end: v)),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final (day, label) in names)
              FilterChip(
                label: Text(label),
                labelStyle: context.text.titleSmall?.copyWith(fontSize: 13, color: days.contains(day) ? context.c.bg : context.c.ink2),
                selected: days.contains(day),
                onSelected: (on) {
                  final next = {...days};
                  on ? next.add(day) : next.remove(day);
                  // An empty list means every day, so the last day stays on.
                  if (next.isNotEmpty) _save(days: next.length == 7 ? const [] : (next.toList()..sort()));
                },
              ),
          ]),
          const SizedBox(height: 10),
          Text(
              t('بتشتغل حتى والتطبيق مقفول، بشرط موبايلك يكون شغال وعلى واي فاي البيت وقت الميعاد. لو كنت برة، هتتنفذ لما ترجع.',
                  'Works even with the app closed, as long as this phone is on and on your home Wi-Fi at that time. If you are out, it runs when you are back.'),
              style: context.text.bodySmall),
        ],
      ]),
    );
  }
}
