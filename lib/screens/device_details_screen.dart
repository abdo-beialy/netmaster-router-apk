import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_state.dart';
import '../services/device_details.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';

/// What the router itself knows about each device, as it says it.
class DeviceDetailsScreen extends StatefulWidget {
  final AppState state;
  const DeviceDetailsScreen({super.key, required this.state});

  @override
  State<DeviceDetailsScreen> createState() => _DeviceDetailsScreenState();
}

class _DeviceDetailsScreenState extends State<DeviceDetailsScreen> {
  DeviceDetails? _found;
  String _problem = '';
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    setState(() {
      _reading = true;
      _problem = '';
    });
    DeviceDetails? found;
    var problem = '';
    try {
      found = await widget.state.fetchDeviceDetails();
    } catch (e) {
      problem = '$e'.replaceFirst('Bad state: ', '');
    }
    if (!mounted) return;
    setState(() {
      _reading = false;
      _found = found ?? _found;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.state.t;
    final c = context.c;
    final found = _found;
    final names = {for (final d in widget.state.devices) d.mac.toUpperCase(): d.displayName};
    return Scaffold(
      appBar: AppBar(title: Text(t('تفاصيل كل جهاز', 'Details of each device'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        if (_reading) ...[
          Panel(
            child: Row(children: [
              const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
              const SizedBox(width: 16),
              Expanded(child: Text(t('بنسأل الراوتر… حوالي نص دقيقة', 'Asking the router… about half a minute'), style: context.text.bodyLarge)),
            ]),
          ),
          const SizedBox(height: 12),
        ],
        if (_problem.isNotEmpty) ...[
          Notice(
              icon: Icons.info_outline_rounded,
              color: c.warn,
              title: t('مقدرتش أقرا التفاصيل', 'The details could not be read'),
              body: '\u2066$_problem\u2069'),
          const SizedBox(height: 12),
        ],
        if (found != null) ...[
          if (found.devices.isEmpty)
            Notice(
                icon: Icons.info_outline_rounded,
                color: c.warn,
                title: t('الراوتر مذكرش أي جهاز', 'The router named no device'),
                body: t('انسخ اللي رد بيه وابعته للي بيطوّر التطبيق.', 'Copy what it answered and send it to the developer.')),
          for (final MapEntry(key: mac, value: fields) in found.devices.entries) ...[
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(names[mac] ?? '\u2066$mac\u2069', style: context.text.titleMedium),
                const SizedBox(height: 6),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Column(children: [for (final f in fields.entries.take(24)) FactRow(label: f.key, value: f.value)]),
                ),
              ]),
            ),
            const SizedBox(height: 12),
          ],
          FilledButton.icon(
            icon: const Icon(Icons.copy_rounded),
            label: Text(t('انسخ النتيجة', 'Copy the result')),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: 'NetBig device details\n${found.report}'));
              if (context.mounted) toast(context, t('اتنسخت', 'Copied'));
            },
          ),
          const SizedBox(height: 8),
          Text(
              t('النسخة متغطي فيها أسماء الشبكات والأجهزة وعناوينها والباسوردات.',
                  'The copy covers network and device names, addresses and passwords.'),
              style: context.text.bodySmall),
          const SizedBox(height: 12),
        ],
        if (!_reading) OutlinedButton(onPressed: _read, child: Text(t('اقرا تاني', 'Read again'))),
      ]),
    );
  }
}
