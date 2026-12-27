import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';

class WifiScreen extends StatefulWidget {
  final AppState state;

  const WifiScreen({super.key, required this.state});

  @override
  State<WifiScreen> createState() => _WifiScreenState();
}

class _WifiScreenState extends State<WifiScreen> {
  late TextEditingController _ssid24;
  late TextEditingController _pass24;
  late TextEditingController _ssid5;
  late TextEditingController _pass5;
  late TextEditingController _guestSsid;
  late TextEditingController _guestPass;

  bool _enabled24 = true;
  bool _hidden24 = false;
  bool _enabled5 = true;
  bool _guestEnabled = false;
  double _guestSpeedCap = 10;
  bool _showPasswords = false;

  @override
  void initState() {
    super.initState();
    _syncFromState();
  }

  void _syncFromState() {
    final w = widget.state.wifiConfig;
    _ssid24 = TextEditingController(text: w.ssid24);
    _pass24 = TextEditingController(text: w.password24);
    _ssid5 = TextEditingController(text: w.ssid5);
    _pass5 = TextEditingController(text: w.password5);
    _guestSsid = TextEditingController(text: w.guestSsid);
    _guestPass = TextEditingController(text: w.guestPassword);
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

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
      children: [
        // 2.4 GHz Card
        GlassCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.wifi_rounded, color: AppColors.primaryCyan),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(s.mainWifi24, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                  ),
                  Switch(value: _enabled24, onChanged: (v) => setState(() => _enabled24 = v)),
                ],
              ),
              const SizedBox(height: 10),
              TextField(controller: _ssid24, decoration: InputDecoration(labelText: s.ssidLabel)),
              const SizedBox(height: 10),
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
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Checkbox(value: _hidden24, onChanged: (v) => setState(() => _hidden24 = v ?? false)),
                      Text(s.hideSsid, style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                    label: Text(s.showQrCode),
                    onPressed: () => _showQr(context, _ssid24.text, _pass24.text),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 5 GHz Card
        GlassCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.network_wifi_rounded, color: AppColors.accentPurple),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(s.mainWifi5, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                  ),
                  Switch(value: _enabled5, onChanged: (v) => setState(() => _enabled5 = v)),
                ],
              ),
              const SizedBox(height: 10),
              TextField(controller: _ssid5, decoration: InputDecoration(labelText: s.ssidLabel)),
              const SizedBox(height: 10),
              TextField(
                controller: _pass5,
                obscureText: !_showPasswords,
                decoration: InputDecoration(labelText: s.passwordLabel),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                  label: Text(s.showQrCode),
                  onPressed: () => _showQr(context, _ssid5.text, _pass5.text),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Guest Wi-Fi Card
        GlassCard(
          borderColor: AppColors.success.withValues(alpha: 0.45),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.people_alt_rounded, color: AppColors.success),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(s.guestWifi, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                  ),
                  Switch(value: _guestEnabled, onChanged: (v) => setState(() => _guestEnabled = v)),
                ],
              ),
              const SizedBox(height: 10),
              TextField(controller: _guestSsid, decoration: InputDecoration(labelText: s.ssidLabel)),
              const SizedBox(height: 10),
              TextField(
                controller: _guestPass,
                obscureText: !_showPasswords,
                decoration: InputDecoration(labelText: s.passwordLabel),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(s.guestSpeedCap),
                  Text('${_guestSpeedCap.round()} Mbps',
                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.success)),
                ],
              ),
              Slider(
                value: _guestSpeedCap,
                min: 2,
                max: 50,
                divisions: 24,
                onChanged: (v) => setState(() => _guestSpeedCap = v),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                  label: Text(s.showQrCode),
                  onPressed: () => _showQr(context, _guestSsid.text, _guestPass.text),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),
        SizedBox(
          height: 50,
          child: FilledButton.icon(
            icon: const Icon(Icons.save_rounded),
            label: Text(s.applyWifi, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            onPressed: () async {
              final next = WifiConfig(
                ssid24: _ssid24.text.trim(),
                password24: _pass24.text,
                enabled24: _enabled24,
                hidden24: _hidden24,
                ssid5: _ssid5.text.trim(),
                password5: _pass5.text,
                enabled5: _enabled5,
                guestSsid: _guestSsid.text.trim(),
                guestPassword: _guestPass.text,
                guestEnabled: _guestEnabled,
                guestSpeedLimitMbps: _guestSpeedCap.round(),
              );
              await widget.state.saveWifiConfig(next);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.wifiUpdated)));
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
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
              child: QrImageView(data: 'WIFI:T:WPA;S:$ssid;P:$pass;;', size: 210),
            ),
            const SizedBox(height: 12),
            Text(s.scanToConnect, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 6),
            SelectableText('${s.passwordLabel}: $pass', style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
        ],
      ),
    );
  }
}
