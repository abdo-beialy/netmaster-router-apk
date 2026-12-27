import 'dart:io';
import 'dart:ui';

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';

import 'app_state.dart';
import 'dzs_driver.dart';
import 'gateway_detector.dart';
import 'router_browser.dart';

/// Wakes the phone at the next schedule start/end, even with the app closed,
/// so the block or release is sent to the router on time.
class ScheduleAlarm {
  static const _id = 71;
  static const retry = Duration(minutes: 10);

  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    try {
      await AndroidAlarmManager.initialize();
    } catch (_) {}
  }

  /// Sets the alarm for [next], or removes it when nothing is scheduled.
  static Future<void> arm(DateTime? next) async {
    if (!Platform.isAndroid) return;
    try {
      if (next == null) {
        await AndroidAlarmManager.cancel(_id);
      } else {
        await AndroidAlarmManager.oneShotAt(next, _id, scheduleAlarmFired,
            exact: true, wakeup: true, allowWhileIdle: true, rescheduleOnReboot: true);
      }
    } catch (_) {}
  }

  /// Battery saving can swallow alarms on many phones. Returns whether the
  /// app is exempt from it.
  static Future<bool> requestUnrestricted() async {
    if (!Platform.isAndroid) return true;
    try {
      return await Permission.ignoreBatteryOptimizations.request().isGranted;
    } catch (_) {
      return false;
    }
  }
}

@pragma('vm:entry-point')
Future<void> scheduleAlarmFired() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  DzsZnidFtthDriver.openBrowser = RouterWebBrowser.new;
  var done = false;
  // Set the retry first: if the system stops us midway, it still comes back.
  await ScheduleAlarm.arm(DateTime.now().add(ScheduleAlarm.retry));
  try {
    done = await AppState.runSchedulesInBackground(gateway: GatewayDetector.detectGatewayIp)
        .timeout(const Duration(minutes: 2));
  } catch (_) {}
  if (done) await ScheduleAlarm.arm(await AppState.nextAlarm());
}
