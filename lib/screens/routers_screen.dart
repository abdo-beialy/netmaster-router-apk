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
    final activeId = state.activeProfile?.id;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.add_rounded),
                label: Text(s.addRouter),
                onPressed: () => showRouterEditorSheet(context, state),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.radar_rounded),
                label: Text(s.autoDetect),
                onPressed: () => _runAutoDetect(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        ...state.profiles.map((p) {
          final isActive = p.id == activeId;
          return CleanCard(
            margin: const EdgeInsets.only(bottom: 16),
            borderColor: isActive ? AppColors.primary : null,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(p.countryCode == 'SA' ? '🇸🇦' : '🇪🇬', style: const TextStyle(fontSize: 24)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name, style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 3),
                          Text('${p.type.displayName} • ${p.gatewayIp}', style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    ),
                    if (isActive)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: AppColors.successBg,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          s.active,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.success),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (!isActive)
                      FilledButton(
                        onPressed: () => state.selectProfile(p.id),
                        child: Text(s.connect),
                      ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(state.isArabic ? 'تعديل' : 'Edit'),
                      onPressed: () => showRouterEditorSheet(context, state, existing: p),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.web_rounded, size: 18),
                      label: Text(s.adminPanel),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AdminWebViewScreen(profile: p, isArabic: state.isArabic),
                          ),
                        );
                      },
                    ),
                    if (isActive && !p.isDemo)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: Text(s.rebootRouter),
                        onPressed: () => _confirmReboot(context),
                      ),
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
        const SizedBox(height: 10),
        TextButton(
          onPressed: state.enableDemoMode,
          child: Text(s.tryDemoMode),
        ),
      ],
    );
  }

  Future<void> _runAutoDetect(BuildContext context) async {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(state.isArabic ? 'جاري البحث عن الراوتر على الشبكة...' : 'Scanning local network for router...'),
      ),
    );
    final res = await RouterDriverFactory.autoDetectRouter();
    if (!context.mounted) return;
    showRouterEditorSheet(
      context,
      state,
      existing: RouterProfile(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: res.banner,
        countryCode: res.gatewayIp.startsWith('192.168.100') || res.gatewayIp.startsWith('192.168.8') ? 'SA' : 'EG',
        ispName: '',
        gatewayIp: res.gatewayIp,
        username: res.detectedType.defaultUsername,
        password: '',
        type: res.detectedType,
        isDemo: false,
      ),
    );
  }

  void _confirmReboot(BuildContext context) {
    final s = state.s;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.confirmRebootTitle),
        content: Text(s.confirmRebootMsg),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () async {
              Navigator.pop(ctx);
              final ok = await state.rebootRouter();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(ok ? s.rebootSent : s.actionFailed)),
                );
              }
            },
            child: Text(s.confirm),
          ),
        ],
      ),
    );
  }
}

void showRouterEditorSheet(BuildContext context, AppState state, {RouterProfile? existing}) {
  final s = state.s;
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final ispCtrl = TextEditingController(text: existing?.ispName ?? '');
  final gwCtrl = TextEditingController(text: existing?.gatewayIp ?? '192.168.100.1');
  final userCtrl = TextEditingController(text: existing?.username ?? 'telecomadmin');
  final passCtrl = TextEditingController(text: existing?.password ?? '');
  var selectedType = existing?.type ?? RouterType.huaweiEg8145v5Ftth;
  var country = existing?.countryCode ?? 'SA';

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => Padding(
        padding: EdgeInsets.fromLTRB(22, 20, 22, MediaQuery.of(ctx).viewInsets.bottom + 28),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.addRealRouter, style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 16),
              TextField(controller: nameCtrl, decoration: InputDecoration(labelText: s.routerName)),
              const SizedBox(height: 14),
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
              const SizedBox(height: 14),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('🇸🇦 السعودية'),
                    selected: country == 'SA',
                    onSelected: (_) => setModalState(() => country = 'SA'),
                  ),
                  const SizedBox(width: 10),
                  ChoiceChip(
                    label: const Text('🇪🇬 مصر'),
                    selected: country == 'EG',
                    onSelected: (_) => setModalState(() => country = 'EG'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(controller: ispCtrl, decoration: InputDecoration(labelText: s.country)),
              const SizedBox(height: 14),
              TextField(controller: gwCtrl, decoration: InputDecoration(labelText: s.gatewayIp)),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: TextField(controller: userCtrl, decoration: InputDecoration(labelText: s.username))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: passCtrl,
                      obscureText: true,
                      decoration: InputDecoration(labelText: s.passwordLabel),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 52,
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
                      isDemo: false,
                    );
                    Navigator.pop(ctx);
                    await state.addOrUpdateProfile(profile);
                  },
                  child: Text(s.saveChanges),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
