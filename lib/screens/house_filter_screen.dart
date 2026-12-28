import 'package:flutter/material.dart';

import '../services/app_state.dart';
import '../services/house_dns.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';

/// Keeps every device in the house away from a kind of site, on the router.
class HouseFilterScreen extends StatefulWidget {
  final AppState state;
  const HouseFilterScreen({super.key, required this.state});

  @override
  State<HouseFilterScreen> createState() => _HouseFilterScreenState();
}

class _HouseFilterScreenState extends State<HouseFilterScreen> {
  HouseFilter? _busy;
  String _said = '';
  bool _good = false;

  @override
  void initState() {
    super.initState();
    widget.state.refreshHouseFilter();
    widget.state.measureDns();
  }

  Future<void> _choose(HouseFilter f) async {
    final state = widget.state;
    final t = state.t;
    if (f == HouseFilter.social) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(t('واتساب هيقف كمان', 'WhatsApp stops too')),
          content: Text(t('الاختيار ده بيقفل تيك توك ومعاه واتساب وفيسبوك وإنستجرام وسناب، على كل البيت وعلى موبايلك إنت كمان.',
              'This blocks TikTok together with WhatsApp, Facebook, Instagram and Snapchat, for the whole house and your own phone.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t('لأ', 'No'))),
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text(t('اقفلهم', 'Block them'))),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    setState(() {
      _busy = f;
      _said = '';
    });
    final r = await state.setHouseFilter(f);
    if (!mounted) return;
    setState(() {
      _busy = null;
      _good = r == HouseFilterResult.done || r == HouseFilterResult.saved;
      _said = switch (r) {
        HouseFilterResult.done when f == HouseFilter.off => t('رجع زي ما كان.', 'Back to how it was.'),
        HouseFilterResult.done when !f.blocks => t('الراوتر اتنقل عليه.', 'The router uses it now.'),
        HouseFilterResult.done => t('اشتغل، والراوتر بقى بيقفلها. التطبيقات المفتوحة ممكن تاخد كام دقيقة.',
            'It works: the router blocks them now. Open apps may take a few minutes.'),
        HouseFilterResult.saved => t('اتحفظ على الراوتر، بس لسه مبانش. استنى كام دقيقة وجرّب من أي موبايل.',
            'Saved on the router, but it does not show yet. Wait a few minutes and try from any phone.'),
        HouseFilterResult.noAnswer => t('الـ DNS ده مش بيرد من شبكتك، فمغيرتش حاجة.',
            'This DNS does not answer from your network, so nothing was changed.'),
        HouseFilterResult.notBlocked => t('الخدمة بترد بس مش بتقفل الموقع من شبكتك، فمغيرتش حاجة.',
            'The service answers but does not block the site from your network, so nothing was changed.'),
        HouseFilterResult.undone => t('المواقع بطلت تفتح بعد التغيير، فرجّعت الراوتر زي ما كان.',
            'Sites stopped opening after the change, so the router was put back.'),
        HouseFilterResult.unknownBefore => t('مش عارف الإعداد القديم عشان أرجّعه. رجّعه من صفحة الراوتر.',
            'The old setting is not known. Put it back from the router page.'),
        HouseFilterResult.failed => t('الراوتر منفذش التغيير.', 'The router did not apply the change.'),
        HouseFilterResult.unsupported => t('الراوتر مش متصل دلوقتي.', 'The router is not connected now.'),
      };
      if (!_good && state.commandProblem.isNotEmpty) _said += '\n\u2066${state.commandProblem}\u2069';
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.state,
        builder: (context, _) {
          final state = widget.state;
          final t = state.t;
          final c = context.c;
          final now = state.houseFilter;
          Widget choice(HouseFilter f, IconData icon, String title, String body) => ListTile(
                contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 10, 16, 10),
                leading: Icon(icon, color: now == f ? c.accent : c.ink3),
                title: Text(title, style: context.text.titleMedium),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(body, style: context.text.bodySmall),
                  if (f != HouseFilter.off)
                    Text(
                        !state.dnsTimes.containsKey(f)
                            ? '\u2066${f.primary}\u2069'
                            : state.dnsTimes[f] == null
                                ? '\u2066${f.primary}\u2069 · ${t('مش بيرد من شبكتك', 'no answer from your network')}'
                                : '\u2066${f.primary}\u2069 · ${t('بيرد في \u2066${state.dnsTimes[f]} ms\u2069', 'answers in ${state.dnsTimes[f]} ms')}',
                        style: context.text.bodySmall?.copyWith(
                            fontSize: 12, color: state.dnsTimes.containsKey(f) && state.dnsTimes[f] == null ? c.warn : c.ink3)),
                ]),
                trailing: _busy == f
                    ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : now == f
                        ? Icon(Icons.check_circle_rounded, color: c.ok)
                        : null,
                onTap: _busy != null || now == null || now == f ? null : () => _choose(f),
              );
          return Scaffold(
            appBar: AppBar(title: Text(t('DNS وقفل المواقع', 'DNS and site blocking'))),
            body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              if (now == null) ...[
                Panel(
                  child: Text(
                      state.houseFilterFailed
                          ? t('مقدرتش أقرا الإعداد ده من الراوتر.', 'This setting could not be read from the router.')
                          : t('بنقرا الإعداد من الراوتر…', 'Reading the setting from the router…'),
                      style: context.text.bodyLarge?.copyWith(color: c.ink2)),
                ),
                if (state.houseFilterFailed)
                  TextButton(onPressed: state.refreshHouseFilter, child: Text(t('جرّب تاني', 'Try again'))),
                const SizedBox(height: 12),
              ],
              Panel(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  choice(HouseFilter.off, Icons.home_rounded, t('زي ما كان', 'As it was'), t('إعداد شركة النت', 'Your provider\'s setting')),
                  for (final (f, icon, title, body) in [
                    (HouseFilter.google, Icons.public_rounded, t('جوجل', 'Google'), t('الأشهر، من غير قفل', 'The best known, blocks nothing')),
                    (HouseFilter.cloudflare, Icons.bolt_rounded, t('كلاودفلير', 'Cloudflare'), t('من غير قفل', 'Blocks nothing')),
                    (HouseFilter.quad9, Icons.shield_rounded, 'Quad9', t('بيقفل المواقع الضارة', 'Blocks harmful sites')),
                    (HouseFilter.adguard, Icons.block_rounded, 'AdGuard', t('بيقلل الإعلانات', 'Fewer adverts')),
                    (HouseFilter.we, Icons.flag_rounded, t('وي مصر', 'WE Egypt'), t('لخطوط وي في مصر بس', 'For WE lines in Egypt only')),
                  ]) ...[const Divider(indent: 20), choice(f, icon, title, body)],
                ]),
              ),
              GroupTitle(t('اقفل مواقع عن البيت كله', 'Block sites for the whole house')),
              Panel(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  choice(HouseFilter.social, Icons.music_off_rounded, t('اقفل تيك توك وكل السوشيال', 'Block TikTok and all social media'),
                      t('ومعاهم واتساب وفيسبوك وإنستجرام وسناب. يوتيوب بيفضل شغال.',
                          'WhatsApp, Facebook, Instagram and Snapchat too. YouTube keeps working.')),
                  const Divider(indent: 20),
                  choice(HouseFilter.family, Icons.family_restroom_rounded, t('اقفل المواقع الإباحية', 'Block adult sites'),
                      t('ومعاها المواقع الضارة', 'And harmful sites')),
                ]),
              ),
              if (_said.isNotEmpty) ...[
                const SizedBox(height: 12),
                Notice(
                    icon: _good ? Icons.check_circle_rounded : Icons.info_outline_rounded,
                    color: _good ? c.ok : c.warn,
                    title: _said),
              ],
              const SizedBox(height: 16),
              Text(
                  t('الاختيار بيمشي على كل اللي على الواي فاي، وموبايلك معاهم، وواحد بس بيشتغل في المرة. الرقم الأقل أسرع في فتح المواقع، ومش بيزود سرعة التحميل. اللي يستخدم VPN أو بيانات الشريحة أو «DNS خاص» في موبايله بيعدّي منه.',
                      'One choice at a time, for everyone on the Wi-Fi, your phone included. A lower figure opens sites sooner; it does not speed up downloads. A VPN, mobile data or a private DNS set on a phone gets around it.'),
                  style: context.text.bodySmall),
            ]),
          );
        },
      );
}
