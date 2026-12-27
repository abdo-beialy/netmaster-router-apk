import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';
import 'admin_webview_screen.dart';
import 'channel_analyzer_view.dart';

/// Minimalist Wi-Fi tab (Tab 2) with two clean sub-views:
/// 1. Wi-Fi Settings (strictly reads current SSID & password from router first)
/// 2. Channel Analyzer (real 2.4 GHz & 5 GHz congestion scan & best channel recommendation)
class WifiScreen extends StatefulWidget {
  final AppState state;

  const WifiScreen({super.key, required this.state});

  @override
  State<WifiScreen> createState() => _WifiScreenState();
}

class _WifiScreenState extends State<WifiScreen> {
  int _subTab = 0; // 0 = Settings, 1 = Channel Analyzer

  final _ssid24 = TextEditingController();
  final _pass24 = TextEditingController();
  final _ssid5 = TextEditingController();
  final _pass5 = TextEditingController();

  bool _enabled24 = true;
  bool _hidden24 = false;
  bool _enabled5 = false;
  bool _showPasswords = false;
  String? _syncedProfileId;
  bool _syncedLoaded = false;

  @override
  void initState() {
    super.initState();
    _syncFromState();
  }

  @override
  void didUpdateWidget(covariant WifiScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_syncedProfileId != widget.state.activeProfile?.id ||
        _syncedLoaded != widget.state.wifiConfig.loadedFromRouter) {
      _syncFromState();
    }
  }

  void _syncFromState() {
    final w = widget.state.wifiConfig;
    _syncedProfileId = widget.state.activeProfile?.id;
    _syncedLoaded = w.loadedFromRouter;
    _ssid24.text = w.ssid24 ?? '';
    _pass24.text = w.password24 ?? '';
    _ssid5.text = w.ssid5 ?? '';
    _pass5.text = w.password5 ?? '';
    _enabled24 = w.enabled24;
    _hidden24 = w.hidden24;
    _enabled5 = w.enabled5;
  }

  @override
  void dispose() {
    _ssid24.dispose();
    _pass24.dispose();
    _ssid5.dispose();
    _pass5.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.state.isArabic;

    return Column(
      children: [
        // Clean segmented switcher: Wi-Fi Settings | Channel Analyzer
        Container(
          color: AppColors.surface,
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Row(
            children: [
              Expanded(
                child: _TopTabBtn(
                  label: isAr ? 'إعدادات الشبكة' : 'Network Settings',
                  selected: _subTab == 0,
                  onTap: () => setState(() => _subTab = 0),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _TopTabBtn(
                  label: isAr ? 'تحليل القنوات' : 'Channel Analyzer',
                  selected: _subTab == 1,
                  onTap: () => setState(() => _subTab = 1),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.border),
        Expanded(
          child: _subTab == 1
              ? ChannelAnalyzerView(isArabic: isAr, state: widget.state)
              : _buildSettingsBody(context),
        ),
      ],
    );
  }

  Widget _buildSettingsBody(BuildContext context) {
    final s = widget.state.s;
    final profile = widget.state.activeProfile;
    final wifi = widget.state.wifiConfig;

    if (widget.state.isLoadingWifi) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!wifi.loadedFromRouter) {
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.wifiLoadFailedTitle, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Text(s.wifiLoadFailedDesc, style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton(
                onPressed: widget.state.refreshWifiConfig,
                child: Text(s.retryRead),
              ),
            ),
            if (profile != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AdminWebViewScreen(profile: profile, isArabic: widget.state.isArabic),
                      ),
                    );
                  },
                  child: Text(s.adminPanel),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          color: AppColors.surface,
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(s.mainWifi24, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  Switch(value: _enabled24, onChanged: (v) => setState(() => _enabled24 = v)),
                ],
              ),
              const SizedBox(height: 14),
              TextField(controller: _ssid24, decoration: InputDecoration(labelText: s.ssidLabel)),
              const SizedBox(height: 14),
              TextField(
                controller: _pass24,
                obscureText: !_showPasswords,
                decoration: InputDecoration(
                  labelText: s.passwordLabel,
                  suffixIcon: IconButton(
                    icon: Icon(_showPasswords ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                    onPressed: () => setState(() => _showPasswords = !_showPasswords),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Checkbox(value: _hidden24, onChanged: (v) => setState(() => _hidden24 = v ?? false)),
                      Text(s.hideSsid, style: Theme.of(context).textTheme.bodyMedium),
                    ],
                  ),
                  if (_ssid24.text.isNotEmpty)
                    TextButton(
                      onPressed: () => _showQr(context, _ssid24.text, _pass24.text),
                      child: Text(s.showQrCode),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (wifi.ssid5 != null) ...[
          const Divider(height: 1, color: AppColors.border),
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(s.mainWifi5, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    Switch(value: _enabled5, onChanged: (v) => setState(() => _enabled5 = v)),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(controller: _ssid5, decoration: InputDecoration(labelText: s.ssidLabel)),
                const SizedBox(height: 14),
                TextField(
                  controller: _pass5,
                  obscureText: !_showPasswords,
                  decoration: InputDecoration(labelText: s.passwordLabel),
                ),
              ],
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.all(24),
          child: SizedBox(
            width: double.infinity,
            height: 54,
            child: FilledButton(
              onPressed: () async {
                final next = WifiConfig(
                  loadedFromRouter: true,
                  ssid24: _ssid24.text.trim(),
                  password24: _pass24.text,
                  enabled24: _enabled24,
                  hidden24: _hidden24,
                  ssid5: wifi.ssid5 != null ? _ssid5.text.trim() : null,
                  password5: wifi.ssid5 != null ? _pass5.text : null,
                  enabled5: _enabled5,
                );
                final ok = await widget.state.saveWifiConfig(next);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(ok ? s.wifiUpdated : s.actionFailed)),
                  );
                }
              },
              child: Text(s.applyWifi),
            ),
          ),
        ),
      ],
    );
  }

  void _showQr(BuildContext context, String ssid, String pass) {
    final s = widget.state.s;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ssid, textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(data: 'WIFI:T:WPA;S:$ssid;P:$pass;;', size: 210),
            const SizedBox(height: 12),
            Text(s.scanToConnect, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
        ],
      ),
    );
  }
}

class _TopTabBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TopTabBtn({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: selected ? AppColors.heroGradient : null,
          color: selected ? null : AppColors.pastelBlue,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
