import 'package:flutter/material.dart';

import 'screens/dashboard_screen.dart';
import 'screens/devices_screen.dart';
import 'screens/line_health_screen.dart';
import 'screens/routers_screen.dart';
import 'screens/wifi_screen.dart';
import 'services/app_state.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.init();
  runApp(NetMasterApp(state: state));
}

class NetMasterApp extends StatelessWidget {
  final AppState state;

  const NetMasterApp({super.key, required this.state});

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
          home: MainShell(state: state),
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

  void _navigate(int index) {
    setState(() => _tabIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state.s;
    final hasRouter = widget.state.hasProfiles;

    if (!hasRouter && _tabIndex != 0) {
      _tabIndex = 0;
    }

    final screens = [
      DashboardScreen(
        state: widget.state,
        onNavigate: _navigate,
        onAddRouter: () => showRouterEditorSheet(context, widget.state),
      ),
      DevicesScreen(state: widget.state),
      WifiScreen(state: widget.state),
      LineHealthScreen(state: widget.state),
      RoutersScreen(state: widget.state),
    ];

    final titles = [
      s.appName,
      s.navDevices,
      s.wifiSettings,
      s.lineHealth,
      s.myRouters,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tabIndex]),
        actions: [
          TextButton(
            onPressed: widget.state.toggleLanguage,
            child: Text(
              widget.state.isArabic ? 'EN' : 'عربي',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.primary),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: widget.state.isLoading
          ? const Center(child: CircularProgressIndicator())
          : IndexedStack(index: _tabIndex, children: screens),
      bottomNavigationBar: hasRouter
          ? NavigationBar(
              selectedIndex: _tabIndex,
              onDestinationSelected: _navigate,
              destinations: [
                NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home_rounded), label: s.navDashboard),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: widget.state.unknownDevices.isNotEmpty,
                    label: Text('${widget.state.unknownDevices.length}'),
                    child: const Icon(Icons.devices_outlined),
                  ),
                  selectedIcon: const Icon(Icons.devices_rounded),
                  label: s.navDevices,
                ),
                NavigationDestination(icon: const Icon(Icons.wifi_rounded), label: s.navWifi),
                NavigationDestination(icon: const Icon(Icons.monitor_heart_outlined), selectedIcon: const Icon(Icons.monitor_heart_rounded), label: s.navHealth),
                NavigationDestination(icon: const Icon(Icons.router_outlined), selectedIcon: const Icon(Icons.router_rounded), label: s.navRouters),
              ],
            )
          : null,
    );
  }
}
