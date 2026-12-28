import 'package:flutter/material.dart';

import '../services/app_state.dart';
import '../services/usage.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';

String _gb(double v) => v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
String _mb(int bytes) => bytes >= UsagePlan.gb ? '${_gb(bytes / UsagePlan.gb)} GB' : '${(bytes / 1000000).round()} MB';
String _time(DateTime d) => '\u2066${d.day}/${d.month} ${d.hour}:${'${d.minute}'.padLeft(2, '0')}\u2069';
String _date(DateTime d) => '\u2066${d.day}/${d.month}/${d.year}\u2069';

/// How much of the internet package is gone, counted by the router.
class UsagePanel extends StatelessWidget {
  final AppState state;
  const UsagePanel({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final c = context.c;
    final plan = state.usage;
    void edit() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: c.card,
        builder: (_) => _PlanSheet(state: state));

    final title = Row(children: [
      Icon(Icons.data_usage_rounded, color: c.accent, size: 24),
      const SizedBox(width: 10),
      Expanded(child: Text(t('استهلاك الباقة', 'Package usage'), style: context.text.titleMedium)),
      if (plan != null) TextButton(onPressed: edit, child: Text(t('تعديل', 'Edit'))),
    ]);
    if (plan == null) {
      return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          title,
          const SizedBox(height: 8),
          Text(t('اكتب حجم الباقة وميعاد التجديد، والتطبيق يعدّ من الراوتر.',
              'Enter your package and renewal day, and the app counts from the router.'), style: context.text.bodyMedium),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: edit, child: Text(t('ظبط الباقة', 'Set up'))),
        ]),
      );
    }
    final tone = plan.share >= 0.9 ? c.danger : (plan.share >= 0.75 ? c.warn : c.accent);
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        title,
        const SizedBox(height: 8),
        if (plan.limitGb <= 0)
          FactRow(label: t('المستهلك', 'Used'), value: '${_gb(plan.usedGb)} GB')
        else
          Row(children: [
            SizedBox.square(
              dimension: 116,
              child: Stack(fit: StackFit.expand, children: [
                CircularProgressIndicator(
                    value: plan.share, strokeWidth: 12, strokeCap: StrokeCap.round, color: tone, backgroundColor: c.line),
                Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('${(plan.share * 100).round()}%', style: context.text.headlineSmall),
                    Text(t('مستهلك', 'used'), style: context.text.bodySmall),
                  ]),
                ),
              ]),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(children: [
                FactRow(label: t('المستهلك', 'Used'), value: '${_gb(plan.usedGb)} GB'),
                FactRow(label: t('المتبقي', 'Left'), value: '${_gb(plan.leftGb)} GB'),
                FactRow(label: t('الباقة', 'Package'), value: '${_gb(plan.limitGb)} GB'),
              ]),
            ),
          ]),
        FactRow(label: t('التجديد', 'Renews'), value: _date(plan.renews)),
        if (plan.since case final since?) ...[
          FactRow(
              label: t('العدّاد زاد من ${_time(since)}', 'Counted since ${_time(since)}'),
              value: '↓${_mb(plan.down)}  ↑${_mb(plan.up)}'),
          Text(
              t('بيعدّ البيت كله من \u2066${plan.last?.line ?? ''}\u2069، ومعاه قياس السرعة وتحديثات الأجهزة في الخلفية. قياس السرعة لوحده بياخد مئات الميجات على خط سريع.',
                  'Counts the whole house on ${plan.last?.line ?? ''}, speed tests and background updates included. One speed test takes hundreds of MB on a fast line.'),
              style: context.text.bodySmall),
        ],
        if (state.usageProblem.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(t('مقدرتش أقرا العدّاد من الراوتر، فالرقم واقف.', 'The router counter could not be read, so this number stands still.'),
              style: context.text.bodySmall?.copyWith(color: c.warn)),
          Text('\u2066${state.usageProblem}\u2069', style: context.text.bodySmall, textDirection: TextDirection.ltr),
        ] else if (plan.last == null)
          Text(t('العدّ هيبدأ أول ما الراوتر يرد.', 'Counting starts once the router answers.'), style: context.text.bodySmall),
      ]),
    );
  }
}

class _PlanSheet extends StatefulWidget {
  final AppState state;
  const _PlanSheet({required this.state});

  @override
  State<_PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<_PlanSheet> {
  late final UsagePlan? _plan = widget.state.usage;
  late final _limit = TextEditingController(text: _plan == null || _plan.limitGb <= 0 ? '' : _gb(_plan.limitGb));
  late final _used = TextEditingController(text: _plan == null ? '' : _gb(_plan.usedGb));
  late DateTime _renews = _plan?.renews ?? UsagePlan.nextMonth(DateUtils.dateOnly(DateTime.now()));

  @override
  void dispose() {
    _limit.dispose();
    _used.dispose();
    super.dispose();
  }

  /// Arabic digits are typed as often as Latin ones.
  static double? _number(String s) {
    final latin = s.trim().replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x660}').replaceAll(RegExp('[٫,]'), '.');
    final v = latin.isEmpty ? 0.0 : double.tryParse(latin);
    return v == null || v < 0 ? null : v;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.state.t;
    const digits = TextInputType.numberWithOptions(decimal: true);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 24, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t('باقة النت', 'Internet package'), style: context.text.titleLarge),
        const SizedBox(height: 16),
        TextField(
            controller: _limit,
            keyboardType: digits,
            decoration: InputDecoration(
                labelText: t('حجم الباقة بالجيجا', 'Package size in GB'), hintText: t('سيبها فاضية لو مفتوحة', 'Leave empty if unlimited'))),
        const SizedBox(height: 12),
        TextField(
            controller: _used,
            keyboardType: digits,
            decoration: InputDecoration(
                labelText: t('استهلكت كام لحد دلوقتي؟', 'Used so far, in GB'),
                helperText: t('خد الرقم مرة واحدة من تطبيق شركة النت', 'Take it once from your provider\'s app'))),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.event_rounded),
          label: Text(t('التجديد الجاي: ${_date(_renews)}', 'Next renewal: ${_date(_renews)}')),
          onPressed: () async {
            final today = DateUtils.dateOnly(DateTime.now());
            final d = await showDatePicker(
                context: context,
                initialDate: _renews,
                firstDate: today.add(const Duration(days: 1)),
                lastDate: today.add(const Duration(days: 366)));
            if (d != null && mounted) setState(() => _renews = d);
          },
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () async {
            final limit = _number(_limit.text), used = _number(_used.text);
            if (limit == null || used == null) {
              toast(context, t('اكتب أرقام بس', 'Numbers only'));
              return;
            }
            await widget.state.setUsagePlan(limitGb: limit, usedGb: used, renews: _renews);
            if (context.mounted) Navigator.pop(context);
          },
          child: Text(t('احفظ', 'Save')),
        ),
      ]),
    );
  }
}
