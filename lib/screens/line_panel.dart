import 'package:flutter/material.dart';

import '../services/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';

/// Health of the line coming into the house, in words before numbers.
class LinePanel extends StatelessWidget {
  final AppState state;
  const LinePanel({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = state.t;
    final s = state.s;
    final l = state.lineStats;

    (String, Color)? verdict;
    final rows = <Widget>[];
    void row(String label, String? value, {String? hint}) {
      if (value != null) rows.add(FactRow(label: label, value: value, hint: hint));
    }

    if (l.opticalRxDbm case final rx?) {
      verdict = rx >= -25 && rx <= -8
          ? (t('إشارة الفايبر سليمة', 'Fiber signal is healthy'), c.ok)
          : rx > -8
              ? (t('إشارة الفايبر أعلى من الطبيعي', 'Fiber signal is too strong'), c.warn)
              : (t('إشارة الفايبر ضعيفة، كلّم شركة النت', 'Fiber signal is weak, call your provider'), c.danger);
      row(t('الاستقبال', 'Received'), '${rx.toStringAsFixed(1)} dBm', hint: t('الطبيعي من -25 لـ -8', 'Normal is -25 to -8'));
    } else if (l.vdslDownSnrDb case final snr?) {
      verdict = snr >= 10
          ? (t('خط التليفون ثابت', 'Phone line is stable'), c.ok)
          : snr >= 6
              ? (t('خط التليفون مقبول', 'Phone line is fair'), c.warn)
              : (t('خط التليفون ضعيف وممكن يقطع', 'Phone line is weak and may drop'), c.danger);
      row(t('ثبات الخط (SNR)', 'Stability (SNR)'), '${snr.toStringAsFixed(1)} dB', hint: s.snrHint);
    } else if (l.rsrpDbm case final rsrp?) {
      verdict = rsrp >= -90
          ? (t('إشارة البرج قوية', 'Tower signal is strong'), c.ok)
          : rsrp >= -105
              ? (t('إشارة البرج متوسطة', 'Tower signal is fair'), c.warn)
              : (t('إشارة البرج ضعيفة، جرّب تنقل الراوتر', 'Tower signal is weak, try moving the router'), c.danger);
      row(t('قوة الإشارة', 'Signal strength'), '$rsrp dBm', hint: s.rsrpHint);
    }
    row(t('صفاء الإشارة', 'Signal quality'), l.sinrDb == null ? null : '${l.sinrDb} dB', hint: s.sinrHint);
    row(t('سرعة الخط', 'Line rate'), l.vdslDownSyncMbps == null ? null : '${l.vdslDownSyncMbps!.toStringAsFixed(1)} Mbps');
    row(t('أقصى سرعة للخط', 'Maximum line rate'), l.vdslMaxDownMbps == null ? null : '${l.vdslMaxDownMbps!.toStringAsFixed(1)} Mbps');
    row(t('التردد', 'Band'), l.cellBand);
    row(t('حرارة الراوتر', 'Router temperature'), l.ontTempC == null ? null : '${l.ontTempC!.round()}°C',
        hint: s.temperatureHint);
    row(t('شغال من', 'Running for'), l.uptime);
    row(t('عنوان الإنترنت', 'Internet address'), l.wanIp);

    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(verdict?.$1 ??
                (state.isRefreshing || state.isBusy
                    ? t('بنقرا حالة الخط…', 'Reading the line status…')
                    : t('الراوتر مش بيعرض حالة الخط', 'The router does not show line status')),
            style: context.text.titleMedium?.copyWith(color: verdict?.$2 ?? c.ink2)),
        if (rows.isNotEmpty) const SizedBox(height: 6),
        ...rows,
      ]),
    );
  }
}
