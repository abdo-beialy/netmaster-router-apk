import 'package:flutter/material.dart';

import 'screens/add_router_wizard.dart';
import 'screens/home_devices_screen.dart';
import 'screens/router_settings_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/wifi_screen.dart';
import 'services/app_state.dart';
import 'services/update_service.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.init();
  runApp(NetBigApp(state: state));
}

class NetBigApp extends StatelessWidget {
  final AppState state;

  const NetBigApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: state.s.appName,
          theme: AppTheme.lightTheme(),
          builder: (context, child) {
            return Directionality(
              textDirection: state.isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: state.hasProfiles
              ? MainShell(state: state)
              : AddRouterWizard(state: state, canCancel: false),
        );
      },
    );
  }
}

class MainShell extends StatefulWidget {
  final AppState state;

  const MainShell({super.key, required this.state});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tabIndex = 0;
  AppUpdateInfo? _availableUpdate;
  bool _checkingUpdate = false;
  String _installedVersion = AppUpdateService.currentVersion;
  double? _updateProgress;

  @override
  void initState() {
    super.initState();
    AppUpdateService.installedVersion().then((v) { if (mounted) setState(() => _installedVersion = v); });
    _checkForUpdate(silent: true);
  }

  Future<void> _checkForUpdate({bool silent = false}) async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final info = await AppUpdateService.checkForUpdate();
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      _availableUpdate = info;
    });
    if (!silent && info == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.state.isArabic
                ? 'أنت تستخدم أحدث نسخة (v${_installedVersion})'
                : 'You are on the latest version (v${_installedVersion})',
          ),
        ),
      );
    }
  }

  Future<void> _installUpdate() async {
    final info = _availableUpdate;
    if (info == null || _updateProgress != null) return;
    setState(() => _updateProgress = 0.02);

    final ok = await AppUpdateService.downloadAndInstall(
      info.downloadUrl,
      onProgress: (p) {
        if (mounted) setState(() => _updateProgress = p);
      },
    );

    if (!mounted) return;
    setState(() => _updateProgress = null);

    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.state.isArabic
                ? 'تعذر تثبيت التحديث — تأكد من السماح بتثبيت التطبيقات من هذا المصدر'
                : 'Could not launch installer — allow installing unknown apps if prompted',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.state.isArabic;

    final screens = [
      HomeDevicesScreen(
        state: widget.state,
        availableUpdate: _availableUpdate,
        updateProgress: _updateProgress,
        onInstallUpdate: _installUpdate,
        onNavigate: (i) => setState(() => _tabIndex = i),
      ),
      WifiScreen(state: widget.state),
      RouterSettingsScreen(state: widget.state),
      SettingsScreen(
        state: widget.state,
        availableUpdate: _availableUpdate,
        isCheckingUpdate: _checkingUpdate,
        updateProgress: _updateProgress,
        onCheckUpdate: () => _checkForUpdate(silent: false),
        onInstallUpdate: _installUpdate,
        installedVersion: _installedVersion,
      ),
    ];

    final titles = [
      isAr ? 'الأجهزة' : 'Devices',
      isAr ? 'الواي فاي' : 'Wi-Fi',
      isAr ? 'الراوتر' : 'Router',
      isAr ? 'الإعدادات' : 'Settings',
    ];

    return Scaffold(
      appBar: AppBar(title: Text(titles[_tabIndex])),
      body: widget.state.isLoading
          ? const Center(child: CircularProgressIndicator())
          : IndexedStack(index: _tabIndex, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.devices_outlined),
            selectedIcon: const Icon(Icons.devices_rounded),
            label: isAr ? 'الأجهزة' : 'Devices',
          ),
          NavigationDestination(
            icon: const Icon(Icons.wifi_rounded),
            label: isAr ? 'الواي فاي' : 'Wi-Fi',
          ),
          NavigationDestination(
            icon: const Icon(Icons.router_outlined),
            selectedIcon: const Icon(Icons.router_rounded),
            label: isAr ? 'الراوتر' : 'Router',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _availableUpdate != null,
              child: const Icon(Icons.settings_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: _availableUpdate != null,
              child: const Icon(Icons.settings_rounded),
            ),
            label: isAr ? 'الإعدادات' : 'Settings',
          ),
        ],
      ),
    );
  }
}
