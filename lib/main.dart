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
          darkTheme: AppTheme.darkTheme(),
          themeMode: state.isDarkMode ? ThemeMode.dark : ThemeMode.light,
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
  String _deviceFilter = 'all';

  void _navigate(int index, {String? deviceFilter}) {
    setState(() {
      _tabIndex = index;
      if (deviceFilter != null) _deviceFilter = deviceFilter;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state.s;

    final screens = [
      DashboardScreen(state: widget.state, onNavigate: _navigate),
      DevicesScreen(state: widget.state, initialFilter: _deviceFilter),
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
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.primaryCyan, AppColors.accentPurple],
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.hub_rounded, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 10),
            Text(titles[_tabIndex]),
          ],
        ),
        actions: [
          IconButton(
            tooltip: s.language,
            icon: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.4)),
              ),
              child: Text(
                widget.state.isArabic ? 'EN' : 'عربي',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
            onPressed: widget.state.toggleLanguage,
          ),
          IconButton(
            tooltip: s.theme,
            icon: Icon(widget.state.isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
            onPressed: widget.state.toggleTheme,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: widget.state.isLoading
          ? const Center(child: CircularProgressIndicator())
          : IndexedStack(index: _tabIndex, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => _navigate(i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.dashboard_rounded), label: s.navDashboard),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: widget.state.unknownDevices.isNotEmpty,
              label: Text('${widget.state.unknownDevices.length}'),
              child: const Icon(Icons.devices_rounded),
            ),
            label: s.navDevices,
          ),
          NavigationDestination(icon: const Icon(Icons.wifi_rounded), label: s.navWifi),
          NavigationDestination(icon: const Icon(Icons.monitor_heart_rounded), label: s.navHealth),
          NavigationDestination(icon: const Icon(Icons.router_rounded), label: s.navRouters),
        ],
      ),
    );
  }
}
