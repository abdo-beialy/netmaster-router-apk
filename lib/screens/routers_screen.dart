import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../services/router_driver.dart';
import '../theme/app_theme.dart';
import 'admin_webview_screen.dart';

class RoutersScreen extends StatelessWidget {
  final AppState state;

  const RoutersScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final s = state.s;
    final activeId = state.activeProfile.id;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.add_rounded),
                label: Text(s.addRouter),
                onPressed: () => _openRouterEditor(context),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.radar_rounded),
              label: Text(s.autoDetect),
              onPressed: () => _runAutoDetect(context),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ...state.profiles.map((p) {
          final isActive = p.id == activeId;
          return GlassCard(
            margin: const EdgeInsets.only(bottom: 12),
            borderColor: isActive ? AppColors.primaryCyan.withValues(alpha: 0.7) : null,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(p.countryCode == 'SA' ? '🇸🇦' : '🇪🇬', style: const TextStyle(fontSize: 22)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                          Text(
                            '${p.type.displayName} • ${p.gatewayIp}',
                            style: const TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    if (isActive)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.success.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(s.active,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.success)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!isActive)
                      FilledButton.tonal(
                        onPressed: () => state.selectProfile(p.id),
                        child: Text(s.connect),
                      ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.edit_rounded, size: 16),
                      label: Text(state.isArabic ? 'تعديل' : 'Edit'),
                      onPressed: () => _openRouterEditor(context, existing: p),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.web_rounded, size: 16),
                      label: Text(s.adminPanel),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AdminWebViewScreen(profile: p, isArabic: state.isArabic),
                          ),
                        );
                      },
                    ),
                    if (state.profiles.length > 1)
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                        onPressed: () => state.deleteProfile(p.id),
                      ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Future<void> _runAutoDetect(BuildContext context) async {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(state.isArabic ? 'جاري البحث عن الراوتر على الشبكة...' : 'Scanning local network for router...')),
    );
    final res = await RouterDriverFactory.autoDetectRouter();
    if (!context.mounted) return;
    _openRouterEditor(
      context,
      existing: RouterProfile(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: res.banner,
        countryCode: res.gatewayIp.startsWith('192.168.100') || res.gatewayIp.startsWith('192.168.8') ? 'SA' : 'EG',
        ispName: res.gatewayIp.startsWith('192.168.100') ? 'STC FTTH' : 'Home ISP',
        gatewayIp: res.gatewayIp,
        username: res.detectedType.defaultUsername,
        password: '',
        type: res.detectedType,
        isDemo: false,
      ),
    );
  }

  void _openRouterEditor(BuildContext context, {RouterProfile? existing}) {
    final s = state.s;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final ispCtrl = TextEditingController(text: existing?.ispName ?? 'STC / WE');
    final gwCtrl = TextEditingController(text: existing?.gatewayIp ?? '192.168.1.1');
    final userCtrl = TextEditingController(text: existing?.username ?? 'admin');
    final passCtrl = TextEditingController(text: existing?.password ?? '');
    var selectedType = existing?.type ?? RouterType.huaweiEg8145v5Ftth;
    var country = existing?.countryCode ?? 'SA';
    var isDemo = existing?.isDemo ?? false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.addRouter, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 14),
                TextField(controller: nameCtrl, decoration: InputDecoration(labelText: s.routerName)),
                const SizedBox(height: 10),
                DropdownButtonFormField<RouterType>(
                  initialValue: selectedType,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.routerModel),
                  items: RouterType.values
                      .map((t) => DropdownMenuItem(value: t, child: Text(t.displayName, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setModalState(() {
                        selectedType = v;
                        if (existing == null) {
                          gwCtrl.text = v.defaultGateway;
                          userCtrl.text = v.defaultUsername;
                        }
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    ChoiceChip(
                      label: const Text('🇸🇦 السعودية'),
                      selected: country == 'SA',
                      onSelected: (_) => setModalState(() => country = 'SA'),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('🇪🇬 مصر'),
                      selected: country == 'EG',
                      onSelected: (_) => setModalState(() => country = 'EG'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: ispCtrl, decoration: InputDecoration(labelText: s.country)),
                const SizedBox(height: 10),
                TextField(controller: gwCtrl, decoration: InputDecoration(labelText: s.gatewayIp)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: userCtrl, decoration: InputDecoration(labelText: s.username))),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: passCtrl,
                        obscureText: true,
                        decoration: InputDecoration(labelText: s.passwordLabel),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.demoMode),
                  subtitle: Text(
                    state.isArabic ? 'تفعيل بيانات تجريبية بدون اتصال فعلي بالراوتر' : 'Use simulated data without live router',
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: isDemo,
                  onChanged: (v) => setModalState(() => isDemo = v),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: () async {
                      final profile = RouterProfile(
                        id: existing?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                        name: nameCtrl.text.trim().isEmpty ? selectedType.displayName : nameCtrl.text.trim(),
                        countryCode: country,
                        ispName: ispCtrl.text.trim(),
                        gatewayIp: gwCtrl.text.trim(),
                        username: userCtrl.text.trim(),
                        password: passCtrl.text,
                        type: selectedType,
                        isDemo: isDemo,
                      );
                      Navigator.pop(ctx);
                      await state.addOrUpdateProfile(profile);
                    },
                    child: Text(s.saveChanges, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
