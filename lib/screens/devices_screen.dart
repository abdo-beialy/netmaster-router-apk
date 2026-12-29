import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../services/app_state.dart';
import '../services/device_naming.dart';
import '../services/router_driver.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';
import 'device_screen.dart';
import 'limited_notice.dart';

/// Says what really happened after a command, including "we are not sure".
String commandMessage(AppState state, CommandResult r, {required String done}) => switch (r) {
      CommandResult.confirmed => done,
      CommandResult.sent when state.link == RouterLink.limited => state.t(
          'التطبيق لسه مش داخل على الراوتر، فالأمر متنفذش.', 'The app is not logged in to the router yet, so nothing changed.'),
      CommandResult.sent => state.t('الأمر اتبعت، بس الراوتر مأكدش التنفيذ. جرّب من الجهاز نفسه.',
          'Sent, but the router did not confirm it. Check on the device itself.'),
      CommandResult.failed => state.t('الراوتر منفذش الأمر. راجع بيانات الدخول أو جرّب تاني.',
          'The router did not apply this. Check the login details or try again.') +
          (state.commandProblem.isEmpty ? '' : '\n\u2066${state.commandProblem}\u2069'),
      CommandResult.unsupported =>
        state.t('الراوتر ده مش بيدعم الأمر ده من التطبيق.', 'This router does not support this from the app.'),
    };

Future<void> toggleInternet(BuildContext context, AppState state, ConnectedDevice d) async {
  final block = !d.isBlocked;
  final name = state.nameOf(d);
  var r = await state.setBlocked(d, block);
  if (!context.mounted) return;
  final old = r == CommandResult.failed && block ? state.oldBlocks : const <String>[];
  if (old.isNotEmpty) {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(state.t('نشيل القديم ونكمّل؟', 'Remove the old ones and go on?')),
        content: Text(state.t(
            'قايمة الوقف في الراوتر مقفولة، وعليها من قبل كده: ${old.join('، ')}. لو شغّلناها كده هيتوقفوا هم كمان. نشيلهم ونوقف $name بس؟',
            'The block list in the router is off and still has: ${old.join(', ')}. Switching it on would block them too. Remove them and block only $name?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(state.t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(state.t('شيلهم وكمّل', 'Remove and go on'))),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    r = await state.setBlocked(d, block, dropOld: true);
    if (!context.mounted) return;
  }
  toast(
      context,
      commandMessage(state, r,
          done: (block ? state.t('النت اتوقف عن $name', 'Internet is off for $name') : state.t('النت رجع لـ $name', 'Internet is back for $name')) +
              state.t(' (${state.blockSeconds} ث)', ' (${state.blockSeconds}s)') +
              // Slow enough to want to know why.
              ((state.blockSeconds ?? 0) > 40 && state.blockTimes.isNotEmpty ? '\n\u2066${state.blockTimes}\u2069' : '')));
}

class DevicesScreen extends StatefulWidget {
  final AppState state;
  const DevicesScreen({super.key, required this.state});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  int _filter = 0;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final t = state.t;
    final all = state.devices;
    final filters = <(String, bool Function(ConnectedDevice))>[
      (t('الكل', 'All'), (_) => true),
      (t('المتصل', 'Connected'), (d) => d.isOnline && !d.isBlocked),
      (t('جديد', 'New'), state.isUnknown),
      (t('موقوف', 'Blocked'), (d) => d.isBlocked),
    ];
    final q = _query.trim().toLowerCase();
    int rank(ConnectedDevice d) => state.isUnknown(d) ? 0 : (d.isBlocked ? 1 : (d.isOnline ? 2 : 3));
    final shown = all
        .where(filters[_filter].$2)
        .where((d) => q.isEmpty || '${state.nameOf(d)} ${d.vendor} ${d.ip} ${d.mac}'.toLowerCase().contains(q))
        .toList()
      ..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : state.nameOf(a).compareTo(state.nameOf(b)));
    final noMacs = all.isNotEmpty && all.every((d) => !d.hasRealMac);

    return RefreshIndicator(
      onRefresh: state.reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              fillColor: context.c.card,
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: t('دوّر بالاسم أو IP أو MAC', 'Search name, IP or MAC'),
              hintStyle: context.text.bodyMedium,
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var i = 0; i < filters.length; i++)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: Text('${filters[i].$1} ${all.where(filters[i].$2).length}'),
                    selected: _filter == i,
                    labelStyle: context.text.titleSmall?.copyWith(color: _filter == i ? context.c.bg : context.c.ink2),
                    onSelected: (_) => setState(() => _filter = i),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 12),
          if (state.link == RouterLink.limited) ...[
            LimitedNotice(state: state),
            const SizedBox(height: 12),
          ] else if (noMacs) ...[
            Notice(
              icon: Icons.info_outline_rounded,
              color: context.c.warn,
              title: t('الـMAC والحظر محتاجين دخول الراوتر', 'MAC addresses and blocking need router login'),
              body: t('أندرويد بيخفي الـMAC عن التطبيقات، فلازم نجيبه من الراوتر نفسه.',
                  'Android hides MAC addresses from apps, so they must come from the router itself.'),
            ),
            const SizedBox(height: 12),
          ],
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
              child: Text(
                state.isRefreshing || state.isBusy || state.isUpdatingQuietly
                    ? t('بندوّر على الأجهزة…', 'Looking for devices…')
                    : all.isEmpty
                        ? t('ملقيناش أجهزة. اسحب لتحت عشان ندوّر تاني.', 'No devices found. Pull down to look again.')
                        : _filter == 1
                            ? t('مفيش أجهزة متصلة دلوقتي.', 'Nothing is connected now.')
                            : t('مفيش أجهزة هنا.', 'No devices here.'),
                textAlign: TextAlign.center,
                style: context.text.bodyLarge?.copyWith(color: context.c.ink2),
              ),
            )
          else
            for (final (title, group) in [
              (t('متصل دلوقتي', 'Connected now'), shown.where((d) => d.isOnline && !d.isBlocked).toList()),
              (t('موقوف', 'Blocked'), shown.where((d) => d.isBlocked).toList()),
              (t('مش متصل', 'Not connected'), shown.where((d) => !d.isOnline && !d.isBlocked).toList()),
            ])
              if (group.isNotEmpty) ...[
                GroupTitle('$title (${group.length})'),
                Panel(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    for (final (i, d) in group.indexed) ...[
                      if (i > 0) const Divider(indent: 74),
                      _DeviceRow(key: ValueKey(d.mac), state: state, device: d),
                    ],
                  ]),
                ),
              ],
        ],
      ),
    );
  }
}

class _DeviceRow extends StatefulWidget {
  final AppState state;
  final ConnectedDevice device;
  const _DeviceRow({super.key, required this.state, required this.device});

  @override
  State<_DeviceRow> createState() => _DeviceRowState();
}

class _DeviceRowState extends State<_DeviceRow> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final d = widget.device;
    final t = state.t;
    final c = context.c;
    final kind = DeviceNaming.kindLabel(d.category, arabic: state.isArabic);
    final about = [
      if (d.category != DeviceCategory.unknown) kind,
      if (d.vendor.isNotEmpty) d.vendor,
      if (d.downloadLimitMbps > 0 || d.uploadLimitMbps > 0) t('سرعة محدودة', 'Speed limited'),
      if (d.scheduleEnabled) t('ليه مواعيد', 'Scheduled'),
    ].join(' · ');
    final canBlock = d.hasRealMac && state.capabilities.supportsBlockDevice && !state.isMyPhone(d);

    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DeviceScreen(state: state, mac: d.mac))),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 12),
        child: Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            Opacity(opacity: d.isOnline && !d.isBlocked ? 1 : 0.5, child: DeviceGlyph(d)),
            PositionedDirectional(
              end: -4,
              bottom: -4,
              child: Semantics(
                label: d.isBlocked
                    ? t('موقوف', 'Blocked')
                    : d.isOnline
                        ? t('متصل', 'Connected')
                        : t('مش متصل', 'Not connected'),
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: d.isBlocked ? c.danger : (d.isOnline ? const Color(0xFF22B455) : const Color(0xFF9AA5B4)),
                    shape: BoxShape.circle,
                    border: Border.all(color: c.card, width: 3),
                  ),
                ),
              ),
            ),
          ]),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                    child: Text(state.nameOf(d),
                        style: context.text.titleMedium?.copyWith(color: d.isOnline ? c.ink : c.ink2),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis)),
                if (state.isUnknown(d)) ...[const SizedBox(width: 8), StatusTag(t('جديد', 'New'), c.accent)],
                if (d.isBlocked) ...[const SizedBox(width: 8), StatusTag(state.isPartlyBlocked(d) ? t('شبكة واحدة بس', 'One network only') : t('موقوف', 'Blocked'), c.danger)],
                if (state.isMyTwin(d)) ...[const SizedBox(width: 8), StatusTag(t('غالباً موبايلك', 'Likely this phone'), c.ok)],
                if (state.isMyPhone(d)) ...[const SizedBox(width: 8), StatusTag(t('موبايلك', 'This phone'), c.ok)],
              ]),
              if (state.pendingBlocks[d.mac] case final on?)
                Text(state.halfDone.contains(d.mac)
                    ? on ? t('اتقفل على شبكة ✓ بيكمّل على التانية', 'Blocked on one network ✓ doing the other') : t('رجع على شبكة ✓ بيكمّل على التانية', 'Back on one network ✓ doing the other')
                    : on ? t('الراوتر بيوقفه… كمّل عادي', 'The router is blocking it… carry on') : t('الراوتر بيرجّعه… كمّل عادي', 'The router is releasing it… carry on'),
                    style: context.text.bodySmall?.copyWith(color: c.accent, fontWeight: FontWeight.w600))
              else if (about.isNotEmpty) Text(about, style: context.text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('\u2066${[if (d.ip.isNotEmpty) d.ip, if (d.hasRealMac) d.mac].join('  ')}\u2069',
                    style: context.text.bodySmall?.copyWith(fontSize: 12), maxLines: 1),
              ),
            ]),
          ),
          const SizedBox(width: 8),
          if (_busy && !state.pendingBlocks.containsKey(d.mac))
            const SizedBox(width: 52, child: Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))))
          else if (canBlock)
            Semantics(
              label: t('النت لـ ${state.nameOf(d)}', 'Internet for ${state.nameOf(d)}'),
              child: Switch(
                // Moves at once; it goes back if the router refuses.
                value: !(state.pendingBlocks[d.mac] ?? d.isBlocked),
                onChanged: state.pendingBlocks.containsKey(d.mac) ? null : (_) async {
                  setState(() => _busy = true);
                  await toggleInternet(context, state, d);
                  if (mounted) setState(() => _busy = false);
                },
              ),
            )
          else
            Icon(Icons.chevron_right_rounded, color: c.ink3),
        ]),
      ),
    );
  }
}
