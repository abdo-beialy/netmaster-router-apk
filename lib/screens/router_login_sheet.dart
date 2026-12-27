import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../theme/app_theme.dart';

/// Fix the saved login without deleting and re-adding the router.
Future<void> showRouterLogin(BuildContext context, AppState state) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.c.card,
      showDragHandle: true,
      builder: (_) => _LoginSheet(state: state, profile: state.activeProfile!),
    );

class _LoginSheet extends StatefulWidget {
  final AppState state;
  final RouterProfile profile;
  const _LoginSheet({required this.state, required this.profile});

  @override
  State<_LoginSheet> createState() => _LoginSheetState();
}

class _LoginSheetState extends State<_LoginSheet> {
  late final _ip = TextEditingController(text: widget.profile.gatewayIp);
  late final _user = TextEditingController(text: widget.profile.username);
  late final _pass = TextEditingController(text: widget.profile.password);
  bool _show = false;

  @override
  void dispose() {
    _ip.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.state.t;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(t('بيانات دخول الراوتر', 'Router login'), style: context.text.titleLarge),
          const SizedBox(height: 4),
          Text(
              t('دي بيانات صفحة الراوتر المكتوبة على الملصق اللي وراه، مش باسورد الواي فاي.',
                  'These are the router page details on the sticker behind it, not the Wi-Fi password.'),
              style: context.text.bodyMedium),
          const SizedBox(height: 20),
          TextField(controller: _user, autocorrect: false, decoration: InputDecoration(labelText: t('اسم المستخدم', 'Username'))),
          const SizedBox(height: 12),
          TextField(
            controller: _pass,
            obscureText: !_show,
            decoration: InputDecoration(
              labelText: t('الباسورد', 'Password'),
              suffixIcon: IconButton(
                tooltip: t('إظهار الباسورد', 'Show password'),
                icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                onPressed: () => setState(() => _show = !_show),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(controller: _ip, autocorrect: false, decoration: InputDecoration(labelText: t('عنوان الراوتر', 'Router address'))),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              widget.state.addOrUpdateProfile(widget.profile
                  .copyWith(gatewayIp: _ip.text.trim(), username: _user.text.trim(), password: _pass.text));
            },
            child: Text(t('احفظ واتصل', 'Save and connect')),
          ),
        ]),
      ),
    );
  }
}
