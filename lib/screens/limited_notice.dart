import 'package:flutter/material.dart';

import '../services/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';
import 'admin_webview_screen.dart';
import 'router_login_sheet.dart';

/// Shown when the router answers but the app cannot read or control it.
class LimitedNotice extends StatelessWidget {
  final AppState state;
  const LimitedNotice({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final profile = state.activeProfile!;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.lock_outline_rounded, color: context.c.warn, size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text(t('التطبيق مش قادر يتحكم في الراوتر', 'The app cannot control the router'), style: context.text.titleMedium)),
        ]),
        const SizedBox(height: 6),
        Text(
            t('يا إما الباسورد غلط، يا إما صفحات الراوتر ده مختلفة عن اللي التطبيق يعرفه. عشان كده الـMAC مش ظاهر والأوامر مش بتتنفذ.',
                'Either the password is wrong, or this router has pages the app does not know. That is why MAC addresses are missing and commands do nothing.'),
            style: context.text.bodyMedium),
        if (state.willRetryLogin) ...[
          const SizedBox(height: 8),
          Text(t('التطبيق هيجرب يدخل تاني لوحده كل شوية.', 'The app keeps trying by itself.'),
              style: context.text.bodyMedium?.copyWith(color: context.c.accent, fontWeight: FontWeight.w600)),
        ],
        if (state.connectionMessage.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(state.connectionMessage, textDirection: TextDirection.ltr, style: context.text.bodySmall),
        ],
        const SizedBox(height: 14),
        FilledButton(
          onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AdminWebViewScreen(profile: profile, isArabic: state.isArabic))),
          child: Text(t('افتح صفحة الراوتر', 'Open router page')),
        ),
        TextButton(onPressed: () => showRouterLogin(context, state), child: Text(t('عدّل بيانات الدخول', 'Edit login details'))),
      ]),
    );
  }
}
