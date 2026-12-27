import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_state.dart';
import '../services/wifi_channel_analyzer.dart';
import '../theme/app_theme.dart';
import 'admin_webview_screen.dart';

/// Real Wi-Fi Analyzer Channel Curve Graph (2.4 GHz & 5 GHz) with Switch Channel control.
class ChannelAnalyzerView extends StatefulWidget {
  final bool isArabic;
  final AppState? state;
  final ChannelAnalysisReport? initialReport;
  final bool initialIs5Ghz;

  const ChannelAnalyzerView({
    super.key,
    required this.isArabic,
    this.state,
    this.initialReport,
    this.initialIs5Ghz = false,
  });

  @override
  State<ChannelAnalyzerView> createState() => _ChannelAnalyzerViewState();
}

class _ChannelAnalyzerViewState extends State<ChannelAnalyzerView> {
  late bool _is5Ghz;
  bool _scanning = false;
  bool _applyingChannel = false;
  int? _selectedChannel;
  ChannelAnalysisReport? _report;

  @override
  void initState() {
    super.initState();
    _is5Ghz = widget.initialIs5Ghz;
    if (widget.initialReport != null) {
      _report = widget.initialReport;
    } else {
      _runScan();
    }
  }

  Future<void> _runScan() async {
    setState(() => _scanning = true);
    final res = await WifiChannelAnalyzer.scanAndAnalyze();
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _report = res;
      _selectedChannel = _is5Ghz ? res.bestChannel5 : res.bestChannel24;
    });
  }

  Future<void> _applySelectedChannel(int targetChannel) async {
    final st = widget.state;
    if (st == null) return;
    setState(() => _applyingChannel = true);
    final ok = await st.changeWifiChannel(targetChannel, is5Ghz: _is5Ghz);
    if (!mounted) return;
    setState(() => _applyingChannel = false);

    final isAr = widget.isArabic;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'تم إرسال أمر نقل الراوتر إلى القناة $targetChannel' : 'Sent command to switch to Channel $targetChannel',
          ),
        ),
      );
    } else {
      final profile = st.activeProfile;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'راوترك لا يسمح بتغيير القناة تلقائياً — يمكنك تغييرها من صفحة الراوتر الرسمية'
                : 'Router rejected automatic channel change — you can change it in the Official Admin Panel',
          ),
          action: profile != null
              ? SnackBarAction(
                  label: isAr ? 'فتح الصفحة' : 'Open',
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AdminWebViewScreen(profile: profile, isArabic: isAr),
                      ),
                    );
                  },
                )
              : null,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isArabic;

    if (_scanning) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                isAr ? 'جاري فحص شبكات الواي فاي القريبة...' : 'Scanning nearby Wi-Fi networks...',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ],
          ),
        ),
      );
    }

    final report = _report;
    if (report == null || report.error != null) {
      final isPerm = report?.error == 'permission_denied';
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isPerm
                  ? (isAr ? 'نحتاج إذن الموقع لفحص قنوات الواي فاي' : 'Location permission needed to scan Wi-Fi')
                  : (isAr ? 'تعذر فحص قنوات الواي فاي حالياً' : 'Could not scan Wi-Fi channels'),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Text(
              isPerm
                  ? (isAr
                      ? 'نظام أندرويد يشترط تفعيل إذن الموقع لعرض شبكات الواي فاي القريبة ورسم منحنيات التداخل.'
                      : 'Android requires Location permission to read nearby Wi-Fi networks and plot channel curves.')
                  : (isAr
                      ? 'تأكد من تشغيل الواي فاي والموقع (GPS) على موبايلك ثم حاول مرة أخرى.'
                      : 'Make sure Wi-Fi and Location are turned on, then try again.'),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton(
                onPressed: _runScan,
                child: Text(isAr ? 'إعادة الفحص' : 'Scan Again'),
              ),
            ),
          ],
        ),
      );
    }

    final bestChannel = _is5Ghz ? report.bestChannel5 : report.bestChannel24;
    final currentChannel = _is5Ghz ? report.currentChannel5 : report.currentChannel24;
    final alreadyClean = currentChannel != null && currentChannel == bestChannel;
    final visibleNetworks = report.networks.where((n) => n.is5Ghz == _is5Ghz).toList();
    final selectableChannels = _is5Ghz ? const [36, 40, 44, 48, 149, 153, 157, 161] : const [1, 6, 11];
    final activeChoice = _selectedChannel != null && selectableChannels.contains(_selectedChannel)
        ? _selectedChannel!
        : (selectableChannels.contains(bestChannel) ? bestChannel : selectableChannels.first);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        // Band selector (2.4 GHz / 5 GHz) + Clean status header
        Container(
          color: AppColors.surface,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _BandChip(
                      label: '2.4 GHz',
                      selected: !_is5Ghz,
                      onTap: () => setState(() {
                        _is5Ghz = false;
                        _selectedChannel = report.bestChannel24;
                      }),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _BandChip(
                      label: '5 GHz',
                      selected: _is5Ghz,
                      onTap: () => setState(() {
                        _is5Ghz = true;
                        _selectedChannel = report.bestChannel5;
                      }),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                alreadyClean
                    ? (isAr ? 'قناتك الحالية ممتازة' : 'Your current channel is clean')
                    : (isAr ? 'أفضل قناة مقترحة للنقل عليها' : 'Recommended Best Channel'),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    isAr ? 'القناة $bestChannel' : 'Channel $bestChannel',
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      color: AppColors.success,
                    ),
                  ),
                  if (currentChannel != null && !alreadyClean) ...[
                    const SizedBox(width: 12),
                    Text(
                      isAr ? '(قناتك الحالية: $currentChannel)' : '(Current: $currentChannel)',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Text(
                alreadyClean
                    ? (isAr
                        ? 'لا يوجد تداخل من شبكات الجيران على قناتك الحالية — لا تحتاج لتغييرها.'
                        : 'No neighboring networks overlap your current channel — no need to switch.')
                    : (isAr
                        ? 'كل قوس يمثل شبكة واي فاي حولك بعرض النطاق بتاعها — اختر قناة فاضية لتقليل التداخل.'
                        : 'Each curve shows a nearby Wi-Fi network and its bandwidth — pick an open channel to reduce interference.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),

        const Divider(height: 1, color: AppColors.border),

        // Parabolic Wi-Fi Channel Curve Graph
        Container(
          color: AppColors.surface,
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  isAr ? 'منحنى القنوات والتداخل (dBm)' : 'Channel Graph (dBm)',
                  style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 12),
              Directionality(
                textDirection: TextDirection.ltr,
                child: SizedBox(
                  height: 260,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _ChannelCurvePainter(
                      networks: visibleNetworks,
                      is5Ghz: _is5Ghz,
                      bestChannel: bestChannel,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        const Divider(height: 1, color: AppColors.border),

        // Interactive Switch Channel Control
        if (widget.state != null)
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr ? 'تغيير قناة الراوتر يدوياً' : 'Switch Router Channel',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: selectableChannels.map((ch) {
                    final selected = ch == activeChoice;
                    return ChoiceChip(
                      label: Text(isAr ? 'قناة $ch' : 'Ch $ch'),
                      selected: selected,
                      onSelected: (_) => setState(() => _selectedChannel = ch),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    onPressed: _applyingChannel ? null : () => _applySelectedChannel(activeChoice),
                    child: Text(
                      _applyingChannel
                          ? (isAr ? 'جاري التغيير...' : 'Applying...')
                          : (isAr ? 'نقل الراوتر إلى القناة $activeChoice' : 'Switch to Channel $activeChoice'),
                    ),
                  ),
                ),
              ],
            ),
          ),

        const Divider(height: 1, color: AppColors.border),

        // Nearby networks list
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
          child: Text(
            isAr
                ? 'الشبكات القريبة (${visibleNetworks.length})'
                : 'Nearby Networks (${visibleNetworks.length})',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textMuted),
          ),
        ),
        Container(
          color: AppColors.surface,
          child: Column(
            children: [
              for (var i = 0; i < visibleNetworks.take(12).length; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: _curveColor(i, visibleNetworks[i].isCurrentNetwork),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          visibleNetworks[i].ssid +
                              (visibleNetworks[i].isCurrentNetwork ? (isAr ? ' (شبكتك)' : ' (Yours)') : ''),
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: visibleNetworks[i].isCurrentNetwork ? FontWeight.w700 : FontWeight.w500,
                            color: visibleNetworks[i].isCurrentNetwork ? AppColors.primary : AppColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        'Ch ${visibleNetworks[i].channel} • ${visibleNetworks[i].channelWidthMhz}MHz',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                      ),
                      const SizedBox(width: 10),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          '${visibleNetworks[i].levelDbm} dBm',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                if (i < visibleNetworks.take(12).length - 1)
                  const Divider(height: 1, indent: 24, endIndent: 24, color: AppColors.border),
              ],
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.all(24),
          child: SizedBox(
            width: double.infinity,
            height: 52,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.refresh_rounded),
              label: Text(isAr ? 'إعادة فحص القنوات' : 'Rescan Channels'),
              onPressed: _runScan,
            ),
          ),
        ),
      ],
    );
  }
}

Color _curveColor(int index, bool isCurrent) {
  if (isCurrent) return const Color(0xFF2563EB); // Brand blue for user's own router
  const palette = <Color>[
    Color(0xFFEA580C), // warm orange
    Color(0xFFDC2626), // red
    Color(0xFF7C3AED), // violet
    Color(0xFF2563EB), // blue
    Color(0xFFD97706), // amber
    Color(0xFFDB2777), // pink
  ];
  return palette[index % palette.length];
}

/// CustomPainter that draws real overlapping parabolic Wi-Fi channel curves
/// with dBm Y-axis (-20 to -100), channel X-axis, bandwidth span, and SSID labels.
class _ChannelCurvePainter extends CustomPainter {
  final List<ScannedWifiAp> networks;
  final bool is5Ghz;
  final int bestChannel;

  _ChannelCurvePainter({
    required this.networks,
    required this.is5Ghz,
    required this.bestChannel,
  });

  static const double _minDbm = -100.0;
  static const double _maxDbm = -20.0;

  // Displayed channel ticks on X-axis
  List<int> get _xChannels => is5Ghz
      ? const [36, 40, 44, 48, 52, 56, 60, 64, 100, 116, 132, 149, 165]
      : const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13];

  double _channelToX(double ch, double left, double chartWidth) {
    if (!is5Ghz) {
      // Linear mapping from channel 0 to 14
      return left + ((ch - 0.0) / 14.0).clamp(0.0, 1.0) * chartWidth;
    }
    // Piecewise even spacing across standard 5 GHz ticks so all bands fit cleanly
    final ticks = _xChannels;
    if (ch <= ticks.first) return left + chartWidth * 0.05;
    if (ch >= ticks.last) return left + chartWidth * 0.95;
    for (var i = 0; i < ticks.length - 1; i++) {
      if (ch >= ticks[i] && ch <= ticks[i + 1]) {
        final t = (ch - ticks[i]) / (ticks[i + 1] - ticks[i]);
        final pos = (i + t) / (ticks.length - 1);
        return left + chartWidth * (0.05 + pos * 0.90);
      }
    }
    return left + chartWidth * 0.5;
  }

  double _dbmToY(double dbm, double top, double chartHeight) {
    final norm = ((dbm - _minDbm) / (_maxDbm - _minDbm)).clamp(0.0, 1.0);
    return top + (1.0 - norm) * chartHeight;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 36.0;
    const rightPad = 12.0;
    const topPad = 14.0;
    const bottomPad = 28.0;

    final chartWidth = size.width - leftPad - rightPad;
    final chartHeight = size.height - topPad - bottomPad;
    final bottomY = topPad + chartHeight;

    final gridPaint = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..strokeWidth = 1.0;

    final axisPaint = Paint()
      ..color = const Color(0xFF94A3B8)
      ..strokeWidth = 1.2;

    // 1. Horizontal dBm gridlines (-20 to -100 step 10)
    for (var dbm = -20; dbm >= -100; dbm -= 10) {
      final y = _dbmToY(dbm.toDouble(), topPad, chartHeight);
      canvas.drawLine(Offset(leftPad, y), Offset(size.width - rightPad, y), gridPaint);
      if (dbm > -100) {
        _drawText(
          canvas,
          '$dbm',
          Offset(2, y - 6),
          const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
        );
      }
    }

    // 2. Vertical channel gridlines & X-axis labels
    final ticks = _xChannels;
    for (var i = 0; i < ticks.length; i++) {
      final ch = ticks[i];
      final x = _channelToX(ch.toDouble(), leftPad, chartWidth);
      final isBest = ch == bestChannel;
      canvas.drawLine(
        Offset(x, topPad),
        Offset(x, bottomY),
        isBest
            ? (Paint()
              ..color = AppColors.success.withValues(alpha: 0.45)
              ..strokeWidth = 1.6)
            : gridPaint,
      );

      // Show every label on 2.4 GHz; skip alternate crowded labels on narrow 5 GHz if needed
      final showLabel = !is5Ghz || i.isEven || isBest || i == ticks.length - 1;
      if (showLabel) {
        _drawText(
          canvas,
          '$ch',
          Offset(x - (ch >= 100 ? 9 : 5), bottomY + 6),
          TextStyle(
            fontSize: 10,
            fontWeight: isBest ? FontWeight.w800 : FontWeight.w500,
            color: isBest ? AppColors.success : const Color(0xFF64748B),
          ),
        );
      }
    }

    // Draw Y & X axes
    canvas.drawLine(Offset(leftPad, topPad), Offset(leftPad, bottomY), axisPaint);
    canvas.drawLine(Offset(leftPad, bottomY), Offset(size.width - rightPad, bottomY), axisPaint);

    // 3. Draw each nearby Wi-Fi network as a smooth parabolic arch spanning its bandwidth
    for (var i = 0; i < networks.length; i++) {
      final ap = networks[i];
      final color = _curveColor(i, ap.isCurrentNetwork);
      final peakY = _dbmToY(ap.levelDbm.toDouble(), topPad, chartHeight);
      final centerX = _channelToX(ap.channel.toDouble(), leftPad, chartWidth);

      // Compute half-span in channel units based on bandwidth (20/40/80/160 MHz)
      final double halfSpanCh = !is5Ghz
          ? (ap.channelWidthMhz >= 40 ? 4.0 : 2.0)
          : (ap.channelWidthMhz >= 160
              ? 14.0
              : (ap.channelWidthMhz >= 80 ? 6.5 : (ap.channelWidthMhz >= 40 ? 3.5 : 2.0)));

      final leftX = _channelToX(ap.channel - halfSpanCh, leftPad, chartWidth);
      final rightX = _channelToX(ap.channel + halfSpanCh, leftPad, chartWidth);
      final spanW = math.max(rightX - leftX, 18.0);
      final x0 = (centerX - spanW / 2).clamp(leftPad, size.width - rightPad);
      final x1 = (centerX + spanW / 2).clamp(leftPad, size.width - rightPad);

      // Smooth parabolic arch: quadratic Bezier whose peak touches peakY
      final controlY = bottomY - 2.0 * (bottomY - peakY);
      final path = Path()
        ..moveTo(x0, bottomY)
        ..quadraticBezierTo((x0 + x1) / 2, controlY, x1, bottomY)
        ..close();

      final fillPaint = Paint()
        ..color = color.withValues(alpha: ap.isCurrentNetwork ? 0.24 : 0.14)
        ..style = PaintingStyle.fill;

      final strokePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = ap.isCurrentNetwork ? 2.4 : 1.7;

      canvas.drawPath(path, fillPaint);

      final outlinePath = Path()
        ..moveTo(x0, bottomY)
        ..quadraticBezierTo((x0 + x1) / 2, controlY, x1, bottomY);
      canvas.drawPath(outlinePath, strokePaint);

      // SSID label right above the peak of the curve
      final label = ap.isCurrentNetwork ? '${ap.ssid}*' : ap.ssid;
      final labelX = (((x0 + x1) / 2) - label.length * 3.0).clamp(leftPad + 4, size.width - rightPad - 76);
      final labelY = (peakY - 15).clamp(topPad, bottomY - 18);
      _drawText(
        canvas,
        label,
        Offset(labelX, labelY),
        TextStyle(
          fontSize: 10.5,
          fontWeight: ap.isCurrentNetwork ? FontWeight.w800 : FontWeight.w600,
          color: color,
        ),
      );
    }
  }

  void _drawText(Canvas canvas, String text, Offset offset, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style.copyWith(fontFamily: 'IBMPlexSansArabic')),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _ChannelCurvePainter oldDelegate) => true;
}

class _BandChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _BandChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? AppColors.primary : AppColors.border),
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
