import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Lets a command to the router finish when the owner leaves the app.
class RouterWork {
  static const _channel = MethodChannel('netbig/keep_alive');
  static bool _asked = false;

  static Future<void> start(String text) => _call('start', text);

  /// A [result] is shown as a notification.
  static Future<void> stop([String result = '']) => _call('stop', result);

  static Future<void> _call(String method, String text) async {
    try {
      await _channel.invokeMethod<bool>(method, {'text': text});
      if (method == 'start' && !_asked) {
        _asked = true;
        // Only for the notification; the work goes on without it.
        if (await Permission.notification.isDenied) Permission.notification.request().ignore();
      }
    } catch (_) {
      // Not Android, or woken by an alarm, which has its own way.
    }
  }
}
