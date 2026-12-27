import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../services/gateway_detector.dart';
import '../services/router_driver.dart';
import '../services/router_identifier.dart';
import '../services/router_qr_parser.dart';
import '../theme/app_theme.dart';
import '../widgets/router_illustrations.dart';
import 'qr_scan_screen.dart';

class _RouterVisualOption {
  final RouterType type;
  final String titleAr;
  final String subtitleAr;
  final String titleEn;
  final String subtitleEn;
  final String countryCode;
  final String ispName;

  const _RouterVisualOption({
    required this.type,
    required this.titleAr,
    required this.subtitleAr,
    required this.titleEn,
    required this.subtitleEn,
    required this.countryCode,
    required this.ispName,
  });
}

const _routerOptions = <_RouterVisualOption>[
  _RouterVisualOption(
    type: RouterType.huaweiEg8145v5Ftth,
    titleAr: 'Huawei EG8145V5',
    subtitleAr: 'FTTH Fiber • STC / WE',
    titleEn: 'Huawei EG8145V5',
    subtitleEn: 'FTTH Fiber • STC / WE',
    countryCode: 'SA',
    ispName: 'STC / WE Fiber',
  ),
  _RouterVisualOption(
    type: RouterType.dzsZnidFtth,
    titleAr: 'DZS ZNID GPON',
    subtitleAr: 'FTTH Fiber • STC',
    titleEn: 'DZS ZNID GPON',
    subtitleEn: 'FTTH Fiber • STC',
    countryCode: 'SA',
    ispName: 'STC Fiber',
  ),
  _RouterVisualOption(
    type: RouterType.zteVdsl,
    titleAr: 'ZTE ZXHN H168N / H188A',
    subtitleAr: 'VDSL • WE Egypt',
    titleEn: 'ZTE ZXHN H168N / H188A',
    subtitleEn: 'VDSL • WE Egypt',
    countryCode: 'EG',
    ispName: 'WE Egypt',
  ),
  _RouterVisualOption(
    type: RouterType.huaweiVdsl,
    titleAr: 'Huawei HG630 / DG8045',
    subtitleAr: 'VDSL • WE Egypt',
    titleEn: 'Huawei HG630 / DG8045',
    subtitleEn: 'VDSL • WE Egypt',
    countryCode: 'EG',
    ispName: 'WE Egypt',
  ),
  _RouterVisualOption(
    type: RouterType.huawei5gHilink,
    titleAr: 'Huawei 5G CPE (H122 / H155)',
    subtitleAr: '5G • STC / Zain / Mobily',
    titleEn: 'Huawei 5G CPE (H122 / H155)',
    subtitleEn: '5G • STC / Zain / Mobily',
    countryCode: 'SA',
    ispName: 'STC / Zain 5G',
  ),
  _RouterVisualOption(
    type: RouterType.zte5gCpe,
    titleAr: 'ZTE 5G CPE (MC801A / MC888)',
    subtitleAr: '5G • STC / Mobily',
    titleEn: 'ZTE 5G CPE (MC801A / MC888)',
    subtitleEn: '5G • STC / Mobily',
    countryCode: 'SA',
    ispName: 'STC / Mobily 5G',
  ),
  _RouterVisualOption(
    type: RouterType.tpLink,
    titleAr: 'TP-Link Archer / VN020-F3',
    subtitleAr: 'Wi-Fi / VDSL Router',
    titleEn: 'TP-Link Archer / VN020-F3',
    subtitleEn: 'Wi-Fi / VDSL Router',
    countryCode: 'SA',
    ispName: 'TP-Link',
  ),
  _RouterVisualOption(
    type: RouterType.genericLan,
    titleAr: 'راوتر آخر (عام)',
    subtitleAr: 'فحص الشبكة المحلية وفتح صفحة الراوتر',
    titleEn: 'Other Router',
    subtitleEn: 'Local network scan & admin page',
    countryCode: 'SA',
    ispName: '',
  ),
];

/// TP-Link Tether-inspired 4-step router setup wizard.
/// Each step is its own focused screen: one large title, one instruction, one primary bottom button.
class AddRouterWizard extends StatefulWidget {
  final AppState state;
  final bool canCancel;

  const AddRouterWizard({
    super.key,
    required this.state,
    this.canCancel = true,
  });

  @override
  State<AddRouterWizard> createState() => _AddRouterWizardState();
}

class _AddRouterWizardState extends State<AddRouterWizard> {
  int _step = 0; // 0: Pick Router, 1: Wi-Fi Check, 2: Credentials, 3: Connecting & Verify
  _RouterVisualOption _selected = _routerOptions.first;

  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _gatewayCtrl = TextEditingController();
  bool _obscurePass = true;
  bool _showGatewayField = false;

  bool _isConnecting = false;
  String? _detectedGateway;
  bool _identifying = true;
  RouterType? _identified;
  bool _pickedByHand = false;
  String? _friendlyError;
  String? _friendlyActionHint;
  String? _technicalDiagnostic;
  bool _showDiagnostic = false;

  @override
  void initState() {
    super.initState();
    _applySelectedDefaults(_selected);
    _detectGateway();
  }

  Future<void> _detectGateway() async {
    final gw = await GatewayDetector.detectGatewayIp();
    if (!mounted) return;
    if (gw == null) return setState(() => _identifying = false);
    setState(() {
      _detectedGateway = gw;
      _gatewayCtrl.text = gw;
    });
    final type = await RouterIdentifier.identify(gw);
    if (!mounted) return;
    setState(() {
      _identifying = false;
      _identified = type;
      // Never override a choice the person already made.
      if (type != null && !_pickedByHand && _step == 0) {
        _selected = _routerOptions.firstWhere((o) => o.type == type);
        _applySelectedDefaults(_selected);
      }
    });
  }

  void _applySelectedDefaults(_RouterVisualOption opt) {
    _userCtrl.text = opt.type.defaultUsername;
    // Prefer the real auto-detected Wi-Fi gateway over hardcoded model defaults
    _gatewayCtrl.text = _detectedGateway ?? opt.type.defaultGateway;
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    _gatewayCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanRouterQr() async {
    final parsed = await Navigator.of(context).push<ParsedRouterQr>(
      MaterialPageRoute(builder: (_) => QrScanScreen(isArabic: widget.state.isArabic)),
    );
    if (parsed == null || !mounted) return;

    setState(() {
      _pickedByHand = true;
      if (parsed.detectedType != null) {
        final found = _routerOptions.where((o) => o.type == parsed.detectedType).toList();
        if (found.isNotEmpty) {
          _selected = found.first;
        }
      }
      if (parsed.gatewayIp != null && parsed.gatewayIp!.isNotEmpty) {
        _gatewayCtrl.text = parsed.gatewayIp!;
      } else {
        _gatewayCtrl.text = _detectedGateway ?? _selected.type.defaultGateway;
      }
      if (parsed.username != null && parsed.username!.isNotEmpty) {
        _userCtrl.text = parsed.username!;
      } else {
        _userCtrl.text = _selected.type.defaultUsername;
      }
      if (parsed.password != null && parsed.password!.isNotEmpty) {
        _passCtrl.text = parsed.password!;
      }
      // Jump straight to credentials step so user can review & connect
      _step = 2;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          widget.state.isArabic
              ? 'تمت قراءة بيانات الملصق — راجعها ثم اضغط اتصال'
              : 'Router QR read — review details and tap Connect',
        ),
      ),
    );
  }

  RouterProfile _buildProfile() {
    final isAr = widget.state.isArabic;
    return RouterProfile(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: isAr ? _selected.titleAr : _selected.titleEn,
      countryCode: _selected.countryCode,
      ispName: _selected.ispName,
      gatewayIp: _gatewayCtrl.text.trim().isEmpty ? _selected.type.defaultGateway : _gatewayCtrl.text.trim(),
      username: _userCtrl.text.trim(),
      password: _passCtrl.text,
      type: _selected.type,
      isDemo: false,
    );
  }

  Future<void> _attemptConnect() async {
    setState(() {
      _step = 3;
      _isConnecting = true;
      _friendlyError = null;
      _friendlyActionHint = null;
    });

    final profile = _buildProfile();
    final driver = RouterDriverFactory.create(profile);
    DriverAuthResult result;
    try {
      result = await driver.connect();
    } catch (_) {
      result = const DriverAuthResult(success: false, message: 'Cannot reach');
    } finally {
      driver.dispose();
    }

    if (!mounted) return;

    if (result.success) {
      await widget.state.addOrUpdateProfile(profile, selectImmediately: true);
      if (mounted && widget.canCancel) {
        Navigator.of(context).pop(true);
      }
      return;
    }

    // Translate technical driver error into plain, helpful user language
    final isAr = widget.state.isArabic;
    final lower = result.message.toLowerCase();
    final isAuthError = lower.contains('reject') || lower.contains('login') || lower.contains('auth') || lower.contains('401');

    setState(() {
      _isConnecting = false;
      _technicalDiagnostic = result.message;
      _showDiagnostic = false;
      if (isAuthError) {
        _friendlyError = isAr
            ? 'اسم المستخدم أو كلمة السر غير صحيحة'
            : 'Username or password is incorrect';
        _friendlyActionHint = isAr
            ? 'انظر للملصق الموجود خلف الراوتر وتأكد من كتابة الحروف الكبيرة والصغيرة بدقة، ثم حاول مرة أخرى.'
            : 'Check the sticker on the back of your router for the exact uppercase/lowercase letters, then try again.';
      } else {
        _friendlyError = isAr
            ? 'الراوتر لا يستجيب حالياً'
            : 'Router is not responding';
        _friendlyActionHint = isAr
            ? 'تأكد أن موبايلك متصل بشبكة الواي فاي الخاصة بالراوتر وليس ببيانات الشريحة (4G/5G)، ثم اضغط إعادة المحاولة.'
            : 'Make sure your phone is connected to the router Wi-Fi (not mobile data 4G/5G), then tap Try Again.';
      }
    });
  }

  Future<void> _saveAnyway() async {
    final profile = _buildProfile();
    await widget.state.addOrUpdateProfile(profile, selectImmediately: true);
    if (mounted && widget.canCancel) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.state.isArabic;

    return Scaffold(
      backgroundColor: context.c.card,
      appBar: AppBar(
        leading: _step > 0
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => setState(() => _step -= 1),
              )
            : (widget.canCancel
                ? IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  )
                : null),
        title: Text(
          isAr ? 'الخطوة ${_step + 1} من 4' : 'Step ${_step + 1} of 4',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: context.c.ink3),
        ),
        actions: [
          if (!widget.canCancel)
            TextButton(
              onPressed: widget.state.toggleLanguage,
              child: Text(isAr ? 'EN' : 'عربي', style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Thin step progress bar
            LinearProgressIndicator(
              value: (_step + 1) / 4,
              minHeight: 3,
              backgroundColor: context.c.line,
              color: context.c.accent,
            ),
            Expanded(
              child: switch (_step) {
                0 => _buildStep1PickRouter(isAr),
                1 => _buildStep2WifiCheck(isAr),
                2 => _buildStep3Credentials(isAr),
                _ => _buildStep4Connecting(isAr),
              },
            ),
          ],
        ),
      ),
    );
  }

  // STEP 1: Pick router visually by picture + Scan QR option
  Widget _buildStep1PickRouter(bool isAr) {
    final options = [
      ..._routerOptions.where((o) => o.type == _identified),
      ..._routerOptions.where((o) => o.type != _identified),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
          child: Text(
            isAr ? 'اختر شكل راوترك' : 'Choose your router',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: context.c.ink),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            _identifying
                ? (isAr ? 'بنتعرف على الراوتر من الشبكة… وتقدر تختاره بنفسك.' : 'Recognising your router… you can also pick it yourself.')
                : _identified != null
                    ? (isAr ? 'لقينا راوترك واخترناه. لو مش هو، غيّره من القايمة.' : 'We found your router and selected it. If it is wrong, pick another.')
                    : (isAr ? 'معرفناش نوعه لوحدنا. اختار اللي شبه راوترك، أو امسح الـQR اللي وراه.' : 'We could not recognise it. Pick the one like yours, or scan the QR on its back.'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: OutlinedButton.icon(
            onPressed: _scanRouterQr,
            icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
            label: Text(isAr ? 'مسح QR الملصق خلف الراوتر' : 'Scan QR on back of router'),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            itemCount: options.length,
            separatorBuilder: (_, _) => Divider(height: 1, color: context.c.line),
            itemBuilder: (context, index) {
              final opt = options[index];
              final isSelected = opt.type == _selected.type;
              return InkWell(
                onTap: () {
                  setState(() {
                    _pickedByHand = true;
                    _selected = opt;
                    _applySelectedDefaults(opt);
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
                  decoration: BoxDecoration(
                    color: isSelected ? context.c.accent.withValues(alpha: 0.06) : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      opt.type.imageBytes != null
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.memory(opt.type.imageBytes!,
                                  width: 72, height: 56, fit: BoxFit.cover),
                            )
                          : RouterHardwareIllustration(type: opt.type, width: 72, height: 52),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAr ? opt.titleAr : opt.titleEn,
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: context.c.ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              opt.type == _identified
                                  ? (isAr ? 'ده اللي لقيناه على شبكتك' : 'Found on your network')
                                  : (isAr ? opt.subtitleAr : opt.subtitleEn),
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: opt.type == _identified ? context.c.ok : null,
                                  fontWeight: opt.type == _identified ? FontWeight.w600 : null),
                            ),
                          ],
                        ),
                      ),
                      if (isSelected)
                        Icon(Icons.check_circle_rounded, color: context.c.accent, size: 24),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
          child: Column(
            children: [
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  onPressed: () => setState(() => _step = 1),
                  child: Text(isAr ? 'التالي' : 'Next', style: const TextStyle(fontSize: 17)),
                ),
              ),
              if (!widget.canCancel) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: widget.state.enableDemoMode,
                  child: Text(
                    isAr ? 'أو جرّب التطبيق بوضع تجريبي' : 'Or try Demo Mode',
                    style: TextStyle(color: context.c.ink3),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // STEP 2: Confirm Wi-Fi connection with minimalist illustration
  Widget _buildStep2WifiCheck(bool isAr) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAr ? 'اتصل بشبكة الواي فاي' : 'Connect to router Wi-Fi',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: context.c.ink),
          ),
          const SizedBox(height: 12),
          Text(
            isAr
                ? 'تأكد أن موبايلك متصل الآن بشبكة الواي فاي الخاصة بهذا الراوتر، وليس ببيانات الجوال (4G / 5G).'
                : 'Make sure your phone is connected to this router’s Wi-Fi network, not mobile data (4G / 5G).',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const Spacer(),
          WifiConnectIllustration(type: _selected.type),
          if (_detectedGateway != null) ...[
            const SizedBox(height: 20),
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: context.c.ok.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  isAr
                      ? 'تم اكتشاف عنوان الراوتر تلقائياً: $_detectedGateway'
                      : 'Auto-detected router gateway: $_detectedGateway',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: context.c.ok),
                ),
              ),
            ),
          ],
          const Spacer(),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: FilledButton(
              onPressed: () async {
                await _detectGateway();
                if (mounted) setState(() => _step = 2);
              },
              child: Text(isAr ? 'متصل بالواي فاي — التالي' : 'Connected — Next', style: const TextStyle(fontSize: 17)),
            ),
          ),
        ],
      ),
    );
  }

  // STEP 3: Router admin credentials
  Widget _buildStep3Credentials(bool isAr) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAr ? 'أدخل بيانات الدخول' : 'Enter login details',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: context.c.ink),
          ),
          const SizedBox(height: 10),
          Text(
            isAr
                ? 'اسم المستخدم وكلمة السر مكتوبين على الملصق الموجود خلف الراوتر. تُحفظ كلمة السر مشفرة على جهازك فقط.'
                : 'Username and password are printed on the sticker on the back of your router. Stored encrypted on your phone.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 24),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _userCtrl,
                    decoration: InputDecoration(
                      labelText: isAr ? 'اسم المستخدم' : 'Username',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _passCtrl,
                    obscureText: _obscurePass,
                    decoration: InputDecoration(
                      labelText: isAr ? 'كلمة السر' : 'Password',
                      suffixIcon: IconButton(
                        icon: Icon(_obscurePass ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                        onPressed: () => setState(() => _obscurePass = !_obscurePass),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        onPressed: _scanRouterQr,
                        icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                        label: Text(isAr ? 'مسح QR الملصق' : 'Scan QR sticker'),
                      ),
                      TextButton(
                        onPressed: () => setState(() => _showGatewayField = !_showGatewayField),
                        child: Text(
                          isAr ? 'عنوان الراوتر (${_gatewayCtrl.text})' : 'Gateway (${_gatewayCtrl.text})',
                          style: TextStyle(color: context.c.ink3),
                        ),
                      ),
                    ],
                  ),
                  if (_showGatewayField) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _gatewayCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: isAr ? 'عنوان الراوتر (Gateway IP)' : 'Router Gateway IP',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: FilledButton(
              onPressed: _attemptConnect,
              child: Text(isAr ? 'اتصال بالراوتر' : 'Connect to Router', style: const TextStyle(fontSize: 17)),
            ),
          ),
        ],
      ),
    );
  }

  // STEP 4: Connecting & plain-language verification
  Widget _buildStep4Connecting(bool isAr) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isConnecting
                ? (isAr ? 'جاري الاتصال بالراوتر...' : 'Connecting to router...')
                : (_friendlyError ?? ''),
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: context.c.ink),
          ),
          const SizedBox(height: 14),
          if (_isConnecting) ...[
            Text(
              isAr
                  ? 'نحاول الآن الدخول على ${_gatewayCtrl.text} والتأكد من بياناتك.'
                  : 'Trying to reach ${_gatewayCtrl.text} and verify your login.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const Spacer(),
            const Center(child: CircularProgressIndicator()),
            const Spacer(),
          ] else ...[
            Text(
              _friendlyActionHint ?? '',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            if (_technicalDiagnostic != null) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => setState(() => _showDiagnostic = !_showDiagnostic),
                child: Text(
                  _showDiagnostic
                      ? (isAr ? 'إخفاء التفاصيل التقنية' : 'Hide technical details')
                      : (isAr ? 'عرض التفاصيل التقنية' : 'Show technical details'),
                  style: TextStyle(color: context.c.ink3, fontSize: 13),
                ),
              ),
              if (_showDiagnostic)
                SelectableText(
                  _technicalDiagnostic!,
                  style: TextStyle(fontSize: 12.5, color: context.c.ink3, fontFamily: 'monospace'),
                ),
            ],
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: FilledButton(
                onPressed: _attemptConnect,
                child: Text(isAr ? 'إعادة المحاولة' : 'Try Again', style: const TextStyle(fontSize: 17)),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: OutlinedButton(
                onPressed: () => setState(() => _step = 2),
                child: Text(isAr ? 'تعديل اسم المستخدم وكلمة السر' : 'Edit Username & Password'),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: _saveAnyway,
                child: Text(
                  isAr ? 'حفظ الراوتر والدخول لفحص الشبكة على أي حال' : 'Save & continue anyway',
                  style: TextStyle(color: context.c.ink3),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
