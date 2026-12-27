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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
        children: [
          // Speed & Ping Test Card
          GlassCard(
            borderColor: AppColors.primaryCyan.withValues(alpha: 0.4),
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.speed_rounded, color: AppColors.primaryCyan),
                    const SizedBox(width: 10),
                    Text(s.speedTest, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ],
                ),
                const SizedBox(height: 14),
                if (speed != null) ...[
                  Row(
                    children: [
                      Expanded(
                        child: _MetricBox(
                          label: s.ping,
                          value: '${speed.pingMs} ms',
                          color: speed.pingMs < 30 ? AppColors.success : AppColors.warning,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _MetricBox(
                          label: s.download,
                          value: '${speed.downloadMbps} M',
                          color: AppColors.primaryCyan,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _MetricBox(
                          label: s.upload,
                          value: '${speed.uploadMbps} M',
                          color: AppColors.accentPurple,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton.icon(
                    icon: state.isRunningSpeedTest
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.play_arrow_rounded),
                    label: Text(
                      state.isRunningSpeedTest ? s.testing : s.runSpeedTest,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    onPressed: state.isRunningSpeedTest ? null : state.runSpeedAndPingTest,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Adaptive Line Diagnostics Card
          if (stats.lineType == 'FTTH') _buildFtthCard(stats),
          if (stats.lineType == 'VDSL') _buildVdslCard(stats),
          if (stats.lineType == '5G') _build5gCard(stats),

          // Router Info Card
          const SizedBox(height: 14),
          GlassCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _InfoRow(label: 'WAN IP', value: stats.wanIp),
                const Divider(height: 18),
                _InfoRow(label: 'Firmware', value: stats.firmwareVersion),
                const Divider(height: 18),
                _InfoRow(label: s.uptime, value: stats.uptime),
              ],
            ),
          ),

          // SMS Inbox (for 5G / 4G SIM Routers)
          if (state.capabilities.supportsSms) ...[
            const SizedBox(height: 18),
            Text(s.smsInbox, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            if (state.smsList.isEmpty)
              GlassCard(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: Text(
                    state.isArabic ? 'لا توجد رسائل SMS حالياً' : 'No SMS messages',
                    style: const TextStyle(color: Colors.grey),
                  ),
                ),
              )
            else
              ...state.smsList.map(
                (sms) => GlassCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  borderColor: sms.unread ? AppColors.primaryCyan.withValues(alpha: 0.45) : null,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(sms.sender, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primaryCyan)),
                          Text(sms.date, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(sms.content, style: const TextStyle(fontSize: 13.5, height: 1.4)),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildFtthCard(LineStats stats) {
    final s = state.s;
    final rx = stats.opticalRxDbm ?? -18.0;
    final rxHealthy = rx >= -25.0 && rx <= -8.0;

    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.fiber_manual_record_rounded, color: AppColors.success, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(s.ftthOptical, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
              _QualityBadge(
                label: rxHealthy ? s.excellent : s.weak,
                color: rxHealthy ? AppColors.success : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MetricBox(
                  label: s.opticalRx,
                  value: '${rx.toStringAsFixed(1)} dBm',
                  color: rxHealthy ? AppColors.success : AppColors.warning,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricBox(
                  label: s.opticalTx,
                  value: '${(stats.opticalTxDbm ?? 2.2).toStringAsFixed(1)} dBm',
                  color: AppColors.primaryCyan,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricBox(
                  label: s.temperature,
                  value: '${(stats.ontTempC ?? 43).toStringAsFixed(0)}°C',
                  color: AppColors.accentPurple,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _InfoRow(label: 'GPON State', value: stats.gponState ?? 'O5 (Operation)'),
        ],
      ),
    );
  }

  Widget _buildVdslCard(LineStats stats) {
    final s = state.s;
    final snr = stats.vdslDownSnrDb ?? 12.0;
    final snrGood = snr >= 10.0;

    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cable_rounded, color: AppColors.primaryCyan, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(s.vdslMetrics, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
              _QualityBadge(
                label: snrGood ? s.excellent : s.weak,
                color: snrGood ? AppColors.success : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MetricBox(
                  label: s.syncRate,
                  value: '${(stats.vdslDownSyncMbps ?? 0).toStringAsFixed(1)}M',
                  color: AppColors.primaryCyan,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricBox(
                  label: s.maxRate,
                  value: '${(stats.vdslMaxDownMbps ?? 0).toStringAsFixed(1)}M',
                  color: AppColors.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _MetricBox(
                  label: s.snrMargin,
                  value: '${snr.toStringAsFixed(1)} dB',
                  color: snrGood ? AppColors.success : AppColors.warning,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricBox(
                  label: s.attenuation,
                  value: '${(stats.vdslDownAttenDb ?? 0).toStringAsFixed(1)} dB',
                  color: AppColors.accentPurple,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _build5gCard(LineStats stats) {
    final s = state.s;
    final rsrp = stats.rsrpDbm ?? -85;
    final good = rsrp >= -90;

    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cell_tower_rounded, color: AppColors.primaryCyan, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(s.cellularMetrics, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
              _QualityBadge(
                label: good ? s.excellent : s.good,
                color: good ? AppColors.success : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MetricBox(label: 'RSRP', value: '$rsrp dBm', color: AppColors.success),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricBox(label: 'SINR', value: '${stats.sinrDb ?? 18} dB', color: AppColors.primaryCyan),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricBox(label: 'RSRQ', value: '${stats.rsrqDb ?? -9} dB', color: AppColors.accentPurple),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _InfoRow(label: 'Band', value: stats.cellBand ?? 'n78 (3500 MHz)'),
          const SizedBox(height: 6),
          _InfoRow(label: 'Mode', value: stats.networkMode ?? '5G SA'),
        ],
      ),
    );
  }
}

class _MetricBox extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MetricBox({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Colors.grey),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _QualityBadge extends StatelessWidget {
  final String label;
  final Color color;

  const _QualityBadge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.grey, fontSize: 13)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
      ],
    );
  }
}
