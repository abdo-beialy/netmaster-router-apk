import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';

class LineHealthScreen extends StatelessWidget {
  final AppState state;

  const LineHealthScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final stats = state.lineStats;
    final speed = state.lastSpeedTest;

    return RefreshIndicator(
      onRefresh: state.refreshAll,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // Speed & Ping Test Card
          CleanCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.speedTest, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                if (speed != null) ...[
                  if (speed.failed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Text(
                        s.speedTestFailed,
                        style: const TextStyle(fontSize: 14, color: AppColors.danger, fontWeight: FontWeight.w600),
                      ),
                    ),
                  _ExplainedMetricRow(
                    label: s.ping,
                    value: speed.pingMs != null ? '${speed.pingMs} ms' : s.unavailable,
                    explanation: s.pingHint,
                  ),
                  const Divider(height: 24),
                  _ExplainedMetricRow(
                    label: s.download,
                    value: speed.downloadMbps != null ? '${speed.downloadMbps} Mbps' : s.unavailable,
                    explanation: s.downloadHint,
                  ),
                  const Divider(height: 24),
                  _ExplainedMetricRow(
                    label: s.upload,
                    value: speed.uploadMbps != null ? '${speed.uploadMbps} Mbps' : s.unavailable,
                    explanation: s.uploadHint,
                  ),
                  const SizedBox(height: 18),
                ],
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton.icon(
                    icon: state.isRunningSpeedTest
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.speed_rounded),
                    label: Text(state.isRunningSpeedTest ? s.testing : s.runSpeedTest),
                    onPressed: state.isRunningSpeedTest ? null : state.runSpeedAndPingTest,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // Adaptive Line Diagnostics Card (strictly honest: null => "غير متاح")
          if (stats.lineType == 'FTTH') _buildFtthCard(context, stats),
          if (stats.lineType == 'VDSL') _buildVdslCard(context, stats),
          if (stats.lineType == '5G') _build5gCard(context, stats),

          // Router Basic Info (only shown if any field is available or clearly marked unavailable)
          const SizedBox(height: 18),
          CleanCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                _SimpleInfoRow(label: 'WAN IP', value: stats.wanIp ?? s.unavailable),
                const Divider(height: 22),
                _SimpleInfoRow(label: 'Firmware', value: stats.firmwareVersion ?? s.unavailable),
                const Divider(height: 22),
                _SimpleInfoRow(label: s.uptime, value: stats.uptime ?? s.unavailable),
              ],
            ),
          ),

          // SMS Inbox (for 5G / 4G SIM Routers)
          if (state.capabilities.supportsSms) ...[
            const SizedBox(height: 22),
            Text(s.smsInbox, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            if (state.smsList.isEmpty)
              CleanCard(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: Text(
                    state.isArabic ? 'لا توجد رسائل SMS حالياً' : 'No SMS messages',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              )
            else
              ...state.smsList.map(
                (sms) => CleanCard(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(sms.sender,
                              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary, fontSize: 15)),
                          Text(sms.date, style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(sms.content, style: Theme.of(context).textTheme.bodyLarge),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildFtthCard(BuildContext context, LineStats stats) {
    final s = state.s;
    return CleanCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.ftthOptical, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          _ExplainedMetricRow(
            label: s.opticalRx,
            value: stats.opticalRxDbm != null ? '${stats.opticalRxDbm!.toStringAsFixed(1)} dBm' : s.unavailable,
            explanation: s.opticalRxHint,
          ),
          const Divider(height: 24),
          _ExplainedMetricRow(
            label: s.opticalTx,
            value: stats.opticalTxDbm != null ? '${stats.opticalTxDbm!.toStringAsFixed(1)} dBm' : s.unavailable,
            explanation: s.opticalTxHint,
          ),
          const Divider(height: 24),
          _ExplainedMetricRow(
            label: s.temperature,
            value: stats.ontTempC != null ? '${stats.ontTempC!.toStringAsFixed(0)}°C' : s.unavailable,
            explanation: s.temperatureHint,
          ),
          const Divider(height: 24),
          _SimpleInfoRow(label: 'GPON State', value: stats.gponState ?? s.unavailable),
        ],
      ),
    );
  }

  Widget _buildVdslCard(BuildContext context, LineStats stats) {
    final s = state.s;
    return CleanCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.vdslMetrics, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          _ExplainedMetricRow(
            label: s.syncRate,
            value: stats.vdslDownSyncMbps != null ? '${stats.vdslDownSyncMbps!.toStringAsFixed(1)} Mbps' : s.unavailable,
            explanation: s.syncRateHint,
          ),
          const Divider(height: 24),
          _ExplainedMetricRow(
            label: s.maxRate,
            value: stats.vdslMaxDownMbps != null ? '${stats.vdslMaxDownMbps!.toStringAsFixed(1)} Mbps' : s.unavailable,
            explanation: s.maxRateHint,
          ),
          const Divider(height: 24),
          _ExplainedMetricRow(
            label: s.snrMargin,
            value: stats.vdslDownSnrDb != null ? '${stats.vdslDownSnrDb!.toStringAsFixed(1)} dB' : s.unavailable,
            explanation: s.snrHint,
          ),
          const Divider(height: 24),
          _ExplainedMetricRow(
            label: s.attenuation,
            value: stats.vdslDownAttenDb != null ? '${stats.vdslDownAttenDb!.toStringAsFixed(1)} dB' : s.unavailable,
            explanation: s.attenuationHint,
          ),
        ],
      ),
    );
  }

  Widget _build5gCard(BuildContext context, LineStats stats) {
    final s = state.s;
    return CleanCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.cellularMetrics, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          _ExplainedMetricRow(
            label: 'RSRP',
            value: stats.rsrpDbm != null ? '${stats.rsrpDbm} dBm' : s.unavailable,
            explanation: s.rsrpHint,
          ),
          const Divider(height: 24),
          _ExplainedMetricRow(
            label: 'SINR',
            value: stats.sinrDb != null ? '${stats.sinrDb} dB' : s.unavailable,
            explanation: s.sinrHint,
          ),
          const Divider(height: 24),
          _ExplainedMetricRow(
            label: 'RSRQ',
            value: stats.rsrqDb != null ? '${stats.rsrqDb} dB' : s.unavailable,
            explanation: s.rsrqHint,
          ),
          const Divider(height: 24),
          _SimpleInfoRow(label: 'Band', value: stats.cellBand ?? s.unavailable),
          const Divider(height: 20),
          _SimpleInfoRow(label: 'Mode', value: stats.networkMode ?? s.unavailable),
        ],
      ),
    );
  }
}

class _ExplainedMetricRow extends StatelessWidget {
  final String label;
  final String value;
  final String explanation;

  const _ExplainedMetricRow({
    required this.label,
    required this.value,
    required this.explanation,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: Theme.of(context).textTheme.titleMedium),
            Text(
              value,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(explanation, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _SimpleInfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _SimpleInfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodyMedium),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.textPrimary)),
      ],
    );
  }
}
