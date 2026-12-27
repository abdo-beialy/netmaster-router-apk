import 'package:flutter/material.dart';

import 'screens/add_router_wizard.dart';
import 'screens/devices_screen.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/speed_screen.dart';
import 'screens/wifi_screen.dart';
import 'services/app_state.dart';
import 'services/update_service.dart';
import 'theme/app_theme.dart';
import 'widgets/ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Draw first; saved settings and the router load behind the first frame.
  final state = AppState();
  runApp(NetBigApp(state: state));
  state.init();
}

class NetBigApp extends StatelessWidget {
  final AppState state;
  const NetBigApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) => MaterialApp(
          debugShowCheckedModeBanner: false,
          title: state.s.appName,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: state.themeMode,
          builder: (context, child) => Directionality(
            textDirection: state.isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: child ?? const SizedBox.shrink(),
          ),
          home: !state.isReady
              ? const Scaffold()
              : state.hasProfiles
                  ? MainShell(state: state)
                  : AddRouterWizard(state: state, canCancel: false),
        ),
      );
}

/// App update status shared by the home and settings tabs.
class AppUpdate {
  final AppUpdateInfo? info;
  final bool checking;
  final double? progress;
  final String installed;
  final VoidCallback check;
  final VoidCallback install;

  const AppUpdate(
      {this.info, this.checking = false, this.progress, required this.installed, required this.check, required this.install});
}

class MainShell extends StatefulWidget {
  final AppState state;
  const MainShell({super.key, required this.state});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  late final _lifecycle = AppLifecycleListener(onResume: state.onResumed);

  int _tab = 0;
  AppUpdateInfo? _info;
  bool _checking = false;
  double? _progress;
  String _installed = AppUpdateService.currentVersion;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _lifecycle;
    AppUpdateService.installedVersion().then((v) {
      if (mounted) setState(() => _installed = v);
    });
    _check(silent: true);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _check({bool silent = false}) async {
    if (_checking) return;
    setState(() => _checking = true);
    final info = await AppUpdateService.checkForUpdate();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _info = info;
    });
    if (!silent && info == null) {
      toast(context, state.t('مفيش نسخة أحدث من $_installed', 'No version newer than $_installed'));
    }
  }

  Future<void> _install() async {
    final info = _info;
    if (info == null || _progress != null) return;
    setState(() => _progress = 0);
    final ok = await AppUpdateService.downloadAndInstall(info.downloadUrl, onProgress: (p) {
      if (mounted) setState(() => _progress = p);
    });
    if (!mounted) return;
    setState(() => _progress = null);
    if (!ok) {
      toast(
          context,
          state.t('التحديث متثبتش. اسمح بتثبيت التطبيقات من NetBig وجرّب تاني.',
              'The update was not installed. Allow NetBig to install apps, then try again.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final update = AppUpdate(
        info: _info, checking: _checking, progress: _progress, installed: _installed, check: _check, install: _install);
    final titles = [
      t('الرئيسية', 'Home'),
      t('الأجهزة', 'Devices'),
      t('السرعة', 'Speed'),
      t('الواي فاي', 'Wi-Fi'),
      t('الإعدادات', 'Settings'),
    ];
    const icons = [Icons.home_rounded, Icons.devices_rounded, Icons.speed_rounded, Icons.wifi_rounded, Icons.tune_rounded];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tab]),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: state.isBusy
              ? const LinearProgressIndicator(minHeight: 3)
              : const SizedBox(height: 3),
        ),
      ),
      body: IndexedStack(index: _tab, children: [
        HomeScreen(state: state, update: update, onOpenTab: (i) => setState(() => _tab = i)),
        DevicesScreen(state: state),
        SpeedScreen(state: state),
        WifiScreen(state: state),
        SettingsScreen(state: state, update: update),
      ]),
      // Floats above the page edge instead of a full-width bar.
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
              color: context.c.card, borderRadius: BorderRadius.circular(28), border: Border.all(color: context.c.line)),
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (i) => setState(() => _tab = i),
                destinations: [
                  for (var i = 0; i < titles.length; i++)
                    NavigationDestination(
                      label: titles[i],
                      icon: Badge(
                        isLabelVisible: (i == 4 && _info != null) || (i == 1 && state.unknownDevices.isNotEmpty),
                        backgroundColor: context.c.accent,
                        child: Icon(icons[i]),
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
