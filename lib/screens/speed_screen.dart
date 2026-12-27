import 'package:flutter/material.dart';

import '../services/app_state.dart';
import '../services/speed_test.dart';
import '../theme/app_theme.dart';
import '../widgets/speed_gauge.dart';
import '../widgets/ui.dart';

class SpeedScreen extends StatelessWidget {
  final AppState state;
  const SpeedScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final t = state.t;
          final p = state.speed;
          final last = state.lastSpeedTest;
          final showLast = !p.running && p.phase != SpeedPhase.failed && last != null;
          final down = showLast ? last.downloadMbps : p.downloadMbps ?? (p.phase == SpeedPhase.download ? p.liveMbps : null);
          final up = showLast ? last.uploadMbps : p.uploadMbps ?? (p.phase == SpeedPhase.upload ? p.liveMbps : null);
          final caption = switch (p.phase) {
            SpeedPhase.ping => t('بنقيس الاستجابة', 'Measuring ping'),
            SpeedPhase.download => t('Mbps تحميل', 'Mbps download'),
            SpeedPhase.upload => t('Mbps رفع', 'Mbps upload'),
            _ => 'Mbps',
          };
          final overall = switch (p.phase) {
            SpeedPhase.ping => 0.03,
            SpeedPhase.download => 0.05 + p.fraction * 0.52,
            SpeedPhase.upload => 0.57 + p.fraction * 0.43,
            _ => 0.0,
          };
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              HeroPanel(
                child: Column(children: [
                  Row(children: [
                    _Result(label: t('التحميل', 'Download'), icon: Icons.south_rounded, value: down, on: p.phase == SpeedPhase.download),
                    const SizedBox(width: 12),
                    _Result(label: t('الرفع', 'Upload'), icon: Icons.north_rounded, value: up, on: p.phase == SpeedPhase.upload),
                  ]),
                  const SizedBox(height: 16),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    _Small(t('البنج', 'Ping'), showLast ? last.pingMs : p.pingMs),
                    _Small(t('التذبذب', 'Jitter'), showLast ? last.jitterMs : p.jitterMs),
                  ]),
                  const SizedBox(height: 20),
                  SpeedGauge(mbps: p.running ? p.liveMbps : (showLast ? last.downloadMbps ?? 0 : 0), caption: caption, active: p.running),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 4,
                    child: p.running ? LinearProgressIndicator(value: overall, borderRadius: BorderRadius.circular(2)) : null,
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: p.running
                        ? OutlinedButton(
                            style: OutlinedButton.styleFrom(side: BorderSide(color: Palette.dark.ink3)),
                            onPressed: state.stopSpeedTest, child: Text(t('إيقاف', 'Stop')))
                        : FilledButton(
                            onPressed: state.startSpeedTest,
                            child: Text(last == null ? t('ابدأ القياس', 'Start test') : t('قيس تاني', 'Test again')),
                          ),
                  ),
                ]),
              ),
              if (p.phase == SpeedPhase.failed) ...[
                const SizedBox(height: 12),
                Notice(
                  icon: Icons.wifi_off_rounded,
                  color: context.c.danger,
                  title: t('القياس مكملش', 'The test did not finish'),
                  body: t('اتأكد إن فيه إنترنت، وجرّب تاني.', 'Check that you have internet, then try again.'),
                ),
              ],
              const SizedBox(height: 16),
              Text(
                t('القياس بيستهلك بيانات، وبيبان فيه سرعة الموبايل على الواي فاي. لأدق رقم اقف جنب الراوتر واقفل التحميلات.',
                    'The test uses data and shows what this phone gets over Wi-Fi. For the best reading stand near the router and pause downloads.'),
                style: context.text.bodySmall,
              ),
            ],
          );
        },
      );
}

class _Result extends StatelessWidget {
  final String label;
  final IconData icon;
  final double? value;
  final bool on;
  const _Result({required this.label, required this.icon, required this.value, required this.on});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Expanded(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? c.accent : c.accent.withValues(alpha: 0), width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 16, color: on ? c.accent : c.ink3),
            const SizedBox(width: 6),
            Text(label, style: context.text.bodyMedium),
          ]),
          const SizedBox(height: 4),
          Text(value == null ? '—' : value!.toStringAsFixed(value! >= 100 ? 0 : 1),
              style: context.text.headlineSmall?.copyWith(fontSize: 28)),
          Text('Mbps', style: context.text.bodySmall),
        ]),
      ),
    );
  }
}

class _Small extends StatelessWidget {
  final String label;
  final int? ms;
  const _Small(this.label, this.ms);

  @override
  Widget build(BuildContext context) => Text.rich(TextSpan(children: [
        TextSpan(text: '$label  ', style: context.text.bodyMedium),
        TextSpan(text: ms == null ? '—' : '\u2068$ms ms\u2069', style: context.text.titleMedium),
      ]));
}
