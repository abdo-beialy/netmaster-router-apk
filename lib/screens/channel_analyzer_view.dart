import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../services/wifi_channel_analyzer.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';
import 'admin_webview_screen.dart';
import 'devices_screen.dart' show commandMessage;

/// Real Wi-Fi Analyzer Channel Curve Graph (2.4 GHz & 5 GHz) with Switch Channel control.
class ChannelAnalyzerView extends StatefulWidget {
  final AppState state;
  final ChannelAnalysisReport? initialReport;
  final bool initialIs5Ghz;

  const ChannelAnalyzerView({
    super.key,
    required this.state,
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
      _selectedChannel = null;
    });
  }

  Future<void> _applySelectedChannel(int targetChannel) async {
    setState(() => _applyingChannel = true);
    final r = await widget.state.changeWifiChannel(targetChannel, is5Ghz: _is5Ghz);
    if (!mounted) return;
    setState(() => _applyingChannel = false);

    final t = widget.state.t;
    final profile = widget.state.activeProfile;
    toast(
      context,
      commandMessage(widget.state, r, done: t('الراوتر بقى على القناة $targetChannel', 'The router is now on channel $targetChannel')),
      action: r.accepted || profile == null
          ? null
          : SnackBarAction(
              label: t('صفحة الراوتر', 'Router page'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => AdminWebViewScreen(profile: profile, isArabic: widget.state.isArabic))),
            ),
    );
    if (r.accepted) _runScan();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.state.isArabic;
    final t = widget.state.t;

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
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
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
    final scores = {for (final s in _is5Ghz ? [...report.radar5, ...report.channels5] : report.channels24) s.channel: s.interferenceScore};
    final radar = _is5Ghz ? WifiChannelAnalyzer.radar5List : const <int>[];
    final quietRadar = radar.any((ch) => (scores[ch] ?? 0) < (scores[bestChannel] ?? 0));
    final stay = currentChannel != null && currentChannel == bestChannel;
    final networks = report.networks.where((n) => n.is5Ghz == _is5Ghz).toList();
    final choices = _is5Ghz ? WifiChannelAnalyzer.channels5List : WifiChannelAnalyzer.preferred24Channels;
    final choice = choices.contains(_selectedChannel) || radar.contains(_selectedChannel) ? _selectedChannel! : (choices.contains(bestChannel) ? bestChannel : null);
    final c = context.c;
    final canSwitch = widget.state.activeProfile?.type.supportsChannelSwitch ?? false;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Segments(
              labels: const ['\u20662.4 GHz\u2069', '\u20665 GHz\u2069'],
              selected: _is5Ghz ? 1 : 0,
              onChanged: (i) => setState(() {
                _is5Ghz = i == 1;
                _selectedChannel = null;
              }),
            ),
            const SizedBox(height: 18),
            Text(
              stay
                  ? t('خليك على القناة $bestChannel', 'Stay on channel $bestChannel')
                  : t('أحسن قناة ليك: $bestChannel', 'Best channel for you: $bestChannel'),
              style: context.text.headlineSmall,
            ),
            const SizedBox(height: 2),
            Text(
              stay
                  ? quietRadar
                      ? t('زحمتها ${scores[bestChannel] ?? 0}%، وهي أهدى قناة ثابتة. الفراغ اللي في النص مشترك مع الرادار، وتقدر تجربه من تحت.',
                          'It is ${scores[bestChannel] ?? 0}% busy, the quietest steady channel. The gap in the middle is shared with radar; you can try it below.')
                      : t('مفيش قناة أهدى منها حواليك.', 'No quieter channel around you.')
                  : currentChannel != null
                      ? t('إنت على $currentChannel وزحمتها ${scores[currentChannel] ?? 0}%، والمقترحة ${scores[bestChannel] ?? 0}%.',
                          'You are on $currentChannel at ${scores[currentChannel] ?? 0}% busy; this one is ${scores[bestChannel] ?? 0}%.')
                      : t('مش لاقيين شبكتك على التردد ده.', 'Your network was not found on this band.'),
              style: context.text.bodyMedium,
            ),
            const SizedBox(height: 18),
            Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                height: 300,
                width: double.infinity,
                child: CustomPaint(
                  painter: _ChannelCurvePainter(networks: networks, is5Ghz: _is5Ghz, bestChannel: bestChannel, radarLabel: t('مشترك مع الرادار', 'shared with radar'), c: c),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t('غيّر قناة الراوتر', 'Change router channel'), style: context.text.titleMedium),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final ch in choices)
                ChoiceChip(
                  label: Text(t('$ch زحمة ${scores[ch] ?? 0}%', '$ch, ${scores[ch] ?? 0}% busy')),
                  labelStyle: context.text.titleSmall?.copyWith(fontSize: 13.5, color: ch == choice ? c.bg : c.ink2),
                  selected: ch == choice,
                  onSelected: (_) => setState(() => _selectedChannel = ch),
                ),
            ]),
            if (_is5Ghz) ...[
              const SizedBox(height: 16),
              Text(t('مشتركة مع الرادار', 'Shared with radar'), style: context.text.titleSmall),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final ch in radar)
                  ChoiceChip(
                    label: Text(t('$ch زحمة ${scores[ch] ?? 0}%', '$ch, ${scores[ch] ?? 0}% busy')),
                    labelStyle: context.text.titleSmall?.copyWith(fontSize: 13.5, color: ch == choice ? c.bg : c.ink2),
                    selected: ch == choice,
                    onSelected: (_) => setState(() => _selectedChannel = ch),
                  ),
              ]),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: !canSwitch || _applyingChannel || choice == null || choice == currentChannel
                  ? null
                  : () => _applySelectedChannel(choice),
              child: Text(_applyingChannel
                  ? t('بيتغير…', 'Changing…')
                  : choice == null || choice == currentChannel
                      ? t('دي قناتك الحالية', 'This is your channel')
                      : t('انقل للقناة $choice', 'Move to channel $choice')),
            ),
            if (!canSwitch)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(t('راوترك بيغيّر القناة من صفحته بس.', 'Your router changes channel from its own page only.'),
                    style: context.text.bodySmall),
              ),
            if (_is5Ghz)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    t('القنوات المشتركة مع الرادار فاضية غالباً، بس الواي فاي ممكن يغيب دقيقة أو أكتر بعد النقل، والراوتر ممكن يسيبها فجأة، وأجهزة قديمة ممكن متشوفهاش. لو ضايقتك ارجع لـ $bestChannel.',
                        'Channels shared with radar are often empty, but Wi-Fi may be gone for a minute or more after the move, the router may leave them suddenly, and old devices may not see them. If so, go back to $bestChannel.'),
                    style: context.text.bodySmall),
              ),
          ]),
        ),
        GroupTitle(t('الشبكات حواليك (${networks.length})', 'Networks around you (${networks.length})')),
        if (networks.isNotEmpty)
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Column(children: [
              for (final (i, n) in networks.indexed) ...[
                if (i > 0) const Divider(),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(children: [
                    Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: _curveColor(i, n.isCurrentNetwork, c), shape: BoxShape.circle)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(n.isCurrentNetwork ? '${n.ssid} ${t('(شبكتك)', '(yours)')}' : n.ssid,
                            style: context.text.titleMedium?.copyWith(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(t('قناة ${n.primaryChannel} بعرض \u2066${n.channelWidthMhz} MHz\u2069', 'Channel ${n.primaryChannel}, ${n.channelWidthMhz} MHz wide'),
                            style: context.text.bodySmall),
                      ]),
                    ),
                    Text('\u2066${n.levelDbm} dBm\u2069', style: context.text.titleSmall),
                  ]),
                ),
              ],
            ]),
          ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
            icon: const Icon(Icons.refresh_rounded, size: 20), label: Text(t('افحص تاني', 'Scan again')), onPressed: _runScan),
      ],
    );
  }
}

/// Neighbors get neutral, distinguishable tones; the accent is only yours.
Color _curveColor(int index, bool isCurrent, Palette c) {
  if (isCurrent) return c.accent;
  // The strongest neighbors matter most; the rest share one quiet gray.
  const tones = [Color(0xFFD2600A), Color(0xFF2A9D48), Color(0xFFD13F7B), Color(0xFFA87400), Color(0xFFD63636)];
  return index < tones.length ? tones[index] : c.ink3;
}

/// CustomPainter that draws real overlapping parabolic Wi-Fi channel curves
/// with dBm Y-axis fitted to the networks found, channel X-axis, bandwidth span, and SSID labels.
class _ChannelCurvePainter extends CustomPainter {
  final List<ScannedWifiAp> networks;
  final bool is5Ghz;
  final int bestChannel;
  final String radarLabel;
  final Palette c;

  _ChannelCurvePainter({
    required this.networks,
    required this.is5Ghz,
    required this.bestChannel,
    required this.radarLabel,
    required this.c,
  });

  static const double _minDbm = -95.0;

  /// The scale ends just above the strongest network, so weak ones do not end
  /// up squeezed along the bottom.
  late final double _maxDbm = networks.isEmpty
      ? -30.0
      : (((networks.map((n) => n.levelDbm).reduce(math.max) + 14) / 10).ceil() * 10.0).clamp(-60.0, -20.0);

  /// Yours and the few strongest neighbors get a line and a name; the rest
  /// are only a faint background.
  late final Set<int> _main = {
    for (var i = 0; i < networks.length; i++)
      if (networks[i].isCurrentNetwork) i,
    ...([for (var i = 0; i < networks.length; i++) if (!networks[i].isCurrentNetwork) i]
          ..sort((a, b) => networks[b].levelDbm.compareTo(networks[a].levelDbm)))
        .take(4),
  };

  // Displayed channel ticks on X-axis
  List<int> get _xChannels => is5Ghz
      ? const [36, 40, 44, 48, 52, 64, 100, 116, 132, 149, 157, 165]
      : const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13];

  double _channelToX(double ch, double left, double chartWidth) {
    if (!is5Ghz) {
      // Room for a full arch around channel 1 and channel 13.
      return left + ((ch + 1) / 16.0).clamp(0.0, 1.0) * chartWidth;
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
      ..color = c.line
      ..strokeWidth = 1.0;

    for (var dbm = _maxDbm.round(); dbm >= -90; dbm -= 10) {
      final y = _dbmToY(dbm.toDouble(), topPad, chartHeight);
      canvas.drawLine(Offset(leftPad, y), Offset(size.width - rightPad, y), gridPaint);
      _drawText(canvas, '$dbm', Offset(14, y), TextStyle(fontSize: 11, color: c.ink3));
    }

    // The suggested channel is a soft column behind everything.
    final own = networks.where((n) => n.isCurrentNetwork).firstOrNull?.primaryChannel;
    final bestX = _channelToX(bestChannel.toDouble(), leftPad, chartWidth);
    var column = Rect.fromLTRB(bestX - 11, topPad, bestX + 11, size.height);
    if (is5Ghz) {
      // A 5 GHz network fills a whole block, so mark the block.
      final mine = networks.where((n) => n.isCurrentNetwork).firstOrNull;
      final width = mine?.channelWidthMhz ?? 80;
      final center = bestChannel == own ? mine!.channel.toDouble() : WifiChannelAnalyzer.blockCenter(bestChannel, width);
      final half = math.max(2.0, width / 10 - 1);
      column = Rect.fromLTRB(math.min(bestX - 11, _channelToX(center - half, leftPad, chartWidth)), topPad,
          math.max(bestX + 11, _channelToX(center + half, leftPad, chartWidth)), size.height);
    }
    canvas.drawRRect(RRect.fromRectAndRadius(column, const Radius.circular(11)), Paint()..color = c.ok.withValues(alpha: 0.13));
    // Why the empty middle is not simply suggested.
    final placed = <Rect>[];
    if (is5Ghz) {
      final area = Rect.fromLTRB(_channelToX(50, leftPad, chartWidth), topPad, _channelToX(145, leftPad, chartWidth), bottomY);
      canvas.drawRect(area, Paint()..color = c.ink3.withValues(alpha: 0.07));
      final at = Offset(area.center.dx, topPad + 11);
      _drawText(canvas, radarLabel, at, TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: c.ink3));
      placed.add(Rect.fromCenter(center: at, width: 110, height: 18));
    }

    final ticks = _xChannels;
    final taken = <double>[];
    for (final ch in {bestChannel, ?own, ...ticks}) {
      final strong = ch == bestChannel || ch == own;
      final x = _channelToX(ch.toDouble(), leftPad, chartWidth);
      if (is5Ghz && taken.any((o) => (o - x).abs() < 30)) continue;
      taken.add(x);
      _drawText(
        canvas,
        '$ch',
        Offset(x, bottomY + 15),
        TextStyle(
          fontSize: strong ? 13 : 11,
          fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
          color: ch == bestChannel ? c.ok : (ch == own ? c.accent : c.ink3),
        ),
      );
    }

    // Weak ones first, so the strong ones and yours stay on top.
    final order = [for (var i = 0; i < networks.length; i++) i]
      ..sort((a, b) => networks[a].isCurrentNetwork != networks[b].isCurrentNetwork
          ? (networks[a].isCurrentNetwork ? 1 : -1)
          : networks[a].levelDbm.compareTo(networks[b].levelDbm));
    for (final i in order) {
      final ap = networks[i];
      final main = _main.contains(i);
      final color = main ? _curveColor(i, ap.isCurrentNetwork, c) : c.ink3;
      final peakY = math.min(_dbmToY(ap.levelDbm.toDouble(), topPad, chartHeight), bottomY - 6);
      final centerX = _channelToX(ap.channel.toDouble(), leftPad, chartWidth);

      // Half the width in channel numbers, from the bandwidth.
      final double halfSpanCh = !is5Ghz
          ? (ap.channelWidthMhz >= 40 ? 4.0 : 2.0)
          : (ap.channelWidthMhz >= 160
              ? 14.0
              : (ap.channelWidthMhz >= 80 ? 6.5 : (ap.channelWidthMhz >= 40 ? 3.5 : 2.0)));

      final leftX = _channelToX(ap.channel - halfSpanCh, leftPad, chartWidth);
      final rightX = _channelToX(ap.channel + halfSpanCh, leftPad, chartWidth);
      final spanW = math.max(rightX - leftX, 18.0);
      final x0 = (centerX - spanW / 2).clamp(leftPad, size.width - rightPad).toDouble();
      final x1 = (centerX + spanW / 2).clamp(leftPad, size.width - rightPad).toDouble();

      // A rounded hill; a cubic with level handles peaks at 3/4 of their height.
      final handleY = bottomY - (bottomY - peakY) * 4 / 3;
      final inset = (x1 - x0) * 0.18;
      final outline = Path()
        ..moveTo(x0, bottomY)
        ..cubicTo(x0 + inset, handleY, x1 - inset, handleY, x1, bottomY);
      final top = !main ? 0.10 : (ap.isCurrentNetwork ? 0.45 : 0.22);
      canvas.drawPath(
          Path.from(outline)..close(),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color.withValues(alpha: top), color.withValues(alpha: main ? 0.04 : 0.06)],
            ).createShader(Rect.fromLTRB(x0, peakY, x1, bottomY)));
      if (main) {
        canvas.drawPath(
            outline,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = ap.isCurrentNetwork ? 3 : 2);
      }
    }
    canvas.drawLine(Offset(leftPad, bottomY), Offset(size.width - rightPad, bottomY), gridPaint..strokeWidth = 1.5);

    // Names, yours first. One that would cover another moves up.
    for (final i in order.reversed.where(_main.contains)) {
      final ap = networks[i];
      final tp = TextPainter(
        text: TextSpan(
            text: ap.ssid,
            style: TextStyle(
                fontFamily: AppTheme.font,
                fontSize: ap.isCurrentNetwork ? 13 : 11,
                height: 1.2,
                fontWeight: ap.isCurrentNetwork ? FontWeight.w700 : FontWeight.w600,
                color: _curveColor(i, ap.isCurrentNetwork, c))),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 110);
      final x = (_channelToX(ap.channel.toDouble(), leftPad, chartWidth) - tp.width / 2)
          .clamp(leftPad + 6, math.max(leftPad + 6, size.width - rightPad - tp.width - 6));
      final peak = _dbmToY(ap.levelDbm.toDouble(), topPad, chartHeight);
      for (var y = peak - 7 - tp.height; y >= 0; y -= 4) {
        final at = Offset(x.toDouble(), y);
        final box = Rect.fromLTWH(at.dx - 6, at.dy - 2, tp.width + 12, tp.height + 4);
        if (placed.any(box.inflate(1).overlaps)) continue;
        placed.add(box);
        canvas.drawRRect(
            RRect.fromRectAndRadius(box, const Radius.circular(8)), Paint()..color = c.card.withValues(alpha: 0.88));
        tp.paint(canvas, at);
        break;
      }
    }
  }

  /// Centered on [center].
  void _drawText(Canvas canvas, String text, Offset center, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style.copyWith(fontFamily: 'IBMPlexSansArabic')),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _ChannelCurvePainter oldDelegate) => true;
}
