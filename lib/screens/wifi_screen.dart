import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';
import 'admin_webview_screen.dart';
import 'channel_analyzer_view.dart';

/// Payload phones understand when scanned; reserved characters are escaped.
String wifiQrPayload(String ssid, String? password, {bool hidden = false}) {
  String esc(String v) => v.replaceAllMapped(RegExp(r'([\\;,:"])'), (m) => '\\${m[1]}');
  final open = password == null || password.isEmpty;
  return 'WIFI:T:${open ? 'nopass' : 'WPA'};S:${esc(ssid)};${open ? '' : 'P:${esc(password)};'}${hidden ? 'H:true;' : ''};';
}

class WifiScreen extends StatefulWidget {
  final AppState state;
  const WifiScreen({super.key, required this.state});

  @override
  State<WifiScreen> createState() => _WifiScreenState();
}

class _WifiScreenState extends State<WifiScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final t = widget.state.t;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Segments(
          labels: [t('شبكتي', 'My network'), t('الضيوف', 'Guests'), t('القنوات', 'Channels')],
          selected: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
      ),
      Expanded(
        child: _tab == 2
            ? ChannelAnalyzerView(state: widget.state)
            : _WifiForm(key: ValueKey('$_tab-${widget.state.activeProfile?.id}'), state: widget.state, guest: _tab == 1),
      ),
    ]);
  }
}

class _WifiForm extends StatefulWidget {
  final AppState state;
  final bool guest;
  const _WifiForm({super.key, required this.state, required this.guest});

  @override
  State<_WifiForm> createState() => _WifiFormState();
}

class _WifiFormState extends State<_WifiForm> {
  final _ssid = TextEditingController();
  final _pass = TextEditingController();
  final _ssid5 = TextEditingController();
  final _pass5 = TextEditingController();
  bool _on = true, _on5 = true, _hidden = false, _show = false, _saving = false;
  WifiConfig? _loaded;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_WifiForm old) {
    super.didUpdateWidget(old);
    // Refresh the fields, but never throw away what the person is typing.
    if (!identical(_loaded, state.wifiConfig) && !_saving && !_dirty) _sync();
  }

  bool get _dirty {
    final was = _loaded;
    if (was == null || !was.loadedFromRouter) return false;
    final now = _edited(was);
    return !(WifiBandChange.band24(was, now).isEmpty &&
        WifiBandChange.band5(was, now).isEmpty &&
        WifiBandChange.guest(was, now).isEmpty);
  }

  void _sync() {
    final w = _loaded = state.wifiConfig;
    _ssid.text = (widget.guest ? w.guestSsid : w.ssid24) ?? '';
    _pass.text = (widget.guest ? w.guestPassword : w.password24) ?? '';
    _ssid5.text = w.ssid5 ?? '';
    _pass5.text = w.password5 ?? '';
    _on = widget.guest ? w.guestEnabled : w.enabled24;
    _on5 = w.enabled5;
    _hidden = w.hidden24;
  }

  /// An empty password field means "leave it", never "remove the password".
  WifiConfig _edited(WifiConfig w) {
    String? pw(TextEditingController c) => c.text.isEmpty ? null : c.text;
    return widget.guest
        ? w.copyWith(guestSsid: _ssid.text.trim(), guestPassword: pw(_pass), guestEnabled: _on)
        : w.copyWith(
            ssid24: _ssid.text.trim(),
            password24: pw(_pass),
            enabled24: _on,
            hidden24: _hidden,
            ssid5: w.ssid5 == null ? null : _ssid5.text.trim(),
            password5: w.ssid5 == null ? null : pw(_pass5),
            enabled5: w.ssid5 == null ? null : _on5,
          );
  }

  @override
  void dispose() {
    for (final c in [_ssid, _pass, _ssid5, _pass5]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _problem() {
    final t = state.t;
    final names = [_ssid.text.trim(), if (!widget.guest && _loaded?.ssid5 != null) _ssid5.text.trim()];
    if (names.any((n) => n.isEmpty || utf8.encode(n).length > 32)) {
      return t('اسم الشبكة لازم يكون من حرف لـ 32 حرف.', 'The network name must be 1 to 32 characters.');
    }
    if (widget.guest && _on && _pass.text.isEmpty && (_loaded?.guestPassword ?? '').isEmpty) {
      return t('اكتب باسورد لشبكة الضيوف عشان متبقاش مفتوحة لأي حد.', 'Set a guest password so the network is not open to anyone.');
    }
    final keys = [_pass.text, if (!widget.guest && _loaded?.ssid5 != null) _pass5.text];
    if (keys.any((k) => k.isNotEmpty && (k.length < 8 || k.length > 63))) {
      return t('الباسورد لازم يكون من 8 لـ 63 حرف.', 'The password must be 8 to 63 characters.');
    }
    return null;
  }

  Future<void> _save() async {
    final t = state.t;
    final problem = _problem();
    if (problem != null) return toast(context, problem);
    if (!widget.guest) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(t('تحفظ على الراوتر؟', 'Save to the router?')),
          content: Text(t('لو غيّرت الاسم أو الباسورد، كل الأجهزة هتفصل ولازم تتصل من جديد بالبيانات الجديدة.',
              'If you changed the name or password, every device will disconnect and must join again with the new details.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('حفظ', 'Save'))),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _saving = true);
    final r = await state.saveWifiConfig(_edited(state.wifiConfig));
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (r == WifiSaveOutcome.confirmed) _sync();
    });
    toast(
        context,
        switch (r) {
          WifiSaveOutcome.confirmed => t('اتحفظ، والراوتر أكد التغيير', 'Saved, and the router confirmed it'),
          WifiSaveOutcome.unconfirmed => t('اتبعت للراوتر، بس مقدرناش نتأكد. لو الواي فاي فصل، اتصل بالبيانات الجديدة.',
              'Sent, but we could not confirm it. If Wi-Fi dropped, join with the new details.'),
          WifiSaveOutcome.failed => t('الراوتر محفظش التغيير', 'The router did not save the change') +
              (state.commandProblem.isEmpty ? '' : '\n\u2066${state.commandProblem}\u2069'),
        });
  }

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final w = state.wifiConfig;
    final profile = state.activeProfile;
    Widget message(String title, String body) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(title, style: context.text.titleLarge),
                const SizedBox(height: 6),
                Text(body, style: context.text.bodyMedium),
                const SizedBox(height: 20),
                if (profile != null)
                  FilledButton(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => AdminWebViewScreen(profile: profile, isArabic: state.isArabic))),
                    child: Text(t('افتح صفحة الراوتر', 'Open router page')),
                  ),
                const SizedBox(height: 10),
                OutlinedButton(onPressed: state.refreshWifiConfig, child: Text(t('اقرا من الراوتر تاني', 'Read from router again'))),
              ]),
            ),
          ],
        );

    if (!w.loadedFromRouter) {
      if (state.isLoadingWifi || state.isBusy || state.isUpdatingQuietly) {
        return Center(child: Text(t('بنقرا إعدادات الواي فاي…', 'Reading Wi-Fi settings…'), style: context.text.bodyLarge));
      }
      return message(t('الراوتر مدّاناش إعدادات الواي فاي', 'The router did not share its Wi-Fi settings'),
          t('تقدر تعدّلها من صفحة الراوتر نفسها.', 'You can change them on the router page itself.'));
    }
    if (widget.guest && w.guestSsid == null) {
      return message(t('مفيش شبكة ضيوف نقدر نتحكم فيها', 'No guest network we can control'),
          t('الراوتر مش عارض شبكة ضيوف للتطبيق. لو موديلك بيدعمها، فعّلها مرة من صفحته وبعدها هتظهر هنا.',
              'The router is not showing a guest network to the app. If your model has one, turn it on once from its page and it will appear here.'));
    }

    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
      _band(widget.guest ? t('شبكة الضيوف', 'Guest network') : '\u20662.4 GHz\u2069', _ssid, _pass, _on, (v) => setState(() => _on = v),
          hidden: widget.guest ? null : _hidden),
      if (!widget.guest && w.ssid5 != null) ...[
        const SizedBox(height: 12),
        _band('\u20665 GHz\u2069', _ssid5, _pass5, _on5, (v) => setState(() => _on5 = v)),
      ],
      const SizedBox(height: 16),
      if (!state.capabilities.supportsWifiControl) ...[
        Text(t('راوترك بيغيّر الاسم والباسورد من صفحته بس.', 'Your router changes the name and password from its own page only.'),
            style: context.text.bodySmall),
        const SizedBox(height: 10),
        if (profile != null)
          FilledButton(
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => AdminWebViewScreen(profile: profile, isArabic: state.isArabic))),
            child: Text(t('افتح صفحة الراوتر', 'Open router page')),
          ),
      ] else FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? t('بيتحفظ وبنتأكد…', 'Saving and checking…') : t('احفظ على الراوتر', 'Save to router')),
      ),
      if (widget.guest) ...[
        const SizedBox(height: 14),
        Text(
            t('عشان تحدد سرعة ضيف معين، افتحه من تبويب الأجهزة بعد ما يتصل.',
                'To limit one guest, open their device in the Devices tab after they join.'),
            style: context.text.bodySmall),
      ],
    ]);
  }

  Widget _band(String title, TextEditingController ssid, TextEditingController pass, bool on, ValueChanged<bool> onToggle,
      {bool? hidden}) {
    final t = state.t;
    final editable = state.capabilities.supportsWifiControl;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(title, style: context.text.titleMedium)),
          Switch(value: on, onChanged: editable ? onToggle : null),
        ]),
        const SizedBox(height: 10),
        TextField(controller: ssid, readOnly: !editable, decoration: InputDecoration(labelText: t('اسم الشبكة', 'Network name'))),
        const SizedBox(height: 12),
        TextField(
          controller: pass,
          readOnly: !editable,
          obscureText: !_show,
          decoration: InputDecoration(
            labelText: t('الباسورد', 'Password'),
            helperText: editable && pass.text.isEmpty ? t('سيبه فاضي عشان ميتغيرش', 'Leave empty to keep the current one') : null,
            suffixIcon: IconButton(
              tooltip: t('إظهار الباسورد', 'Show password'),
              icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              onPressed: () => setState(() => _show = !_show),
            ),
          ),
        ),
        if (hidden != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(child: Text(t('إخفاء اسم الشبكة', 'Hide network name'), style: context.text.bodyMedium)),
              Switch(value: _hidden, onChanged: editable ? (v) => setState(() => _hidden = v) : null),
            ]),
          ),
        if (ssid.text.isNotEmpty && pass.text.isNotEmpty) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.qr_code_2_rounded, size: 20),
            label: Text(t('شارك بالـQR', 'Share as QR')),
            onPressed: () => _qr(ssid.text, pass.text, hidden: hidden ?? false),
          ),
        ],
      ]),
    );
  }

  void _qr(String ssid, String pass, {required bool hidden}) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ssid),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 236,
              height: 236,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
              child: QrImageView(data: wifiQrPayload(ssid, pass, hidden: hidden), padding: EdgeInsets.zero),
            ),
            const SizedBox(height: 12),
            Text(state.t('افتح كاميرا الموبايل ووجهها على الكود', 'Point a phone camera at the code'),
                style: context.text.bodyMedium),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(state.t('إغلاق', 'Close')))],
        ),
      );
}
