import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';
import 'admin_webview_screen.dart';

class WifiScreen extends StatefulWidget {
  final AppState state;

  const WifiScreen({super.key, required this.state});

  @override
  State<WifiScreen> createState() => _WifiScreenState();
}

class _WifiScreenState extends State<WifiScreen> {
  final _ssid24 = TextEditingController();
  final _pass24 = TextEditingController();
  final _ssid5 = TextEditingController();
  final _pass5 = TextEditingController();
  final _guestSsid = TextEditingController();
  final _guestPass = TextEditingController();

  bool _enabled24 = true;
  bool _hidden24 = false;
  bool _enabled5 = false;
  bool _guestEnabled = false;
  double _guestSpeedCap = 10;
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
    _guestSsid.text = w.guestSsid ?? '';
    _guestPass.text = w.guestPassword ?? '';
    _enabled24 = w.enabled24;
    _hidden24 = w.hidden24;
    _enabled5 = w.enabled5;
    _guestEnabled = w.guestEnabled;
    _guestSpeedCap = w.guestSpeedLimitMbps.toDouble();
  }

  @override
  void dispose() {
    _ssid24.dispose();
    _pass24.dispose();
    _ssid5.dispose();
    _pass5.dispose();
    _guestSsid.dispose();
    _guestPass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state.s;
    final profile = widget.state.activeProfile;
    final wifi = widget.state.wifiConfig;

    if (widget.state.isLoadingWifi) {
      return const Center(child: CircularProgressIndicator());
    }

    // Never show empty or fake placeholder Wi-Fi fields if we could not read them from the router
    if (!wifi.loadedFromRouter) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: CleanCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.wifi_off_rounded, size: 46, color: AppColors.textMuted),
                const SizedBox(height: 16),
                Text(
                  s.wifiLoadFailedTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                Text(
                  s.wifiLoadFailedDesc,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(s.retryRead),
                    onPressed: widget.state.refreshWifiConfig,
                  ),
                ),
                if (profile != null) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.web_rounded),
                      label: Text(s.adminPanel),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AdminWebViewScreen(profile: profile, isArabic: widget.state.isArabic),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // 2.4 GHz Card
        CleanCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.wifi_rounded, color: AppColors.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(s.mainWifi24, style: Theme.of(context).textTheme.titleMedium)),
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
                    icon: Icon(_showPasswords ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _showPasswords = !_showPasswords),
                  ),
                ),
              ),
              const SizedBox(height: 10),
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
                    TextButton.icon(
                      icon: const Icon(Icons.qr_code_2_rounded, size: 20),
                      label: Text(s.showQrCode),
                      onPressed: () => _showQr(context, _ssid24.text, _pass24.text),
                    ),
                ],
              ),
            ],
          ),
        ),

        if (wifi.ssid5 != null) ...[
          const SizedBox(height: 18),
          CleanCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.network_wifi_rounded, color: AppColors.primary),
                    const SizedBox(width: 10),
                    Expanded(child: Text(s.mainWifi5, style: Theme.of(context).textTheme.titleMedium)),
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
                if (_ssid5.text.isNotEmpty)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      icon: const Icon(Icons.qr_code_2_rounded, size: 20),
                      label: Text(s.showQrCode),
                      onPressed: () => _showQr(context, _ssid5.text, _pass5.text),
                    ),
                  ),
              ],
            ),
          ),
        ],

        if (wifi.guestSsid != null) ...[
          const SizedBox(height: 18),
          CleanCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.people_outline_rounded, color: AppColors.primary),
                    const SizedBox(width: 10),
                    Expanded(child: Text(s.guestWifi, style: Theme.of(context).textTheme.titleMedium)),
                    Switch(value: _guestEnabled, onChanged: (v) => setState(() => _guestEnabled = v)),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(controller: _guestSsid, decoration: InputDecoration(labelText: s.ssidLabel)),
                const SizedBox(height: 14),
                TextField(
                  controller: _guestPass,
                  obscureText: !_showPasswords,
                  decoration: InputDecoration(labelText: s.passwordLabel),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(s.guestSpeedCap, style: Theme.of(context).textTheme.bodyMedium),
                    Text('${_guestSpeedCap.round()} Mbps',
                        style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
                  ],
                ),
                Slider(
                  value: _guestSpeedCap,
                  min: 2,
                  max: 50,
                  divisions: 24,
                  onChanged: (v) => setState(() => _guestSpeedCap = v),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 22),
        SizedBox(
          height: 54,
          child: FilledButton.icon(
            icon: const Icon(Icons.save_rounded),
            label: Text(s.applyWifi),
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
                guestSsid: wifi.guestSsid != null ? _guestSsid.text.trim() : null,
                guestPassword: wifi.guestSsid != null ? _guestPass.text : null,
                guestEnabled: _guestEnabled,
                guestSpeedLimitMbps: _guestSpeedCap.round(),
              );
              final ok = await widget.state.saveWifiConfig(next);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(ok ? s.wifiUpdated : s.actionFailed)),
                );
              }
            },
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
            if (pass.isNotEmpty) ...[
              const SizedBox(height: 8),
              SelectableText('${s.passwordLabel}: $pass', style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
        ],
      ),
    );
  }
}
