import 'package:flutter/material.dart';

import '../models/router_models.dart';
import '../theme/app_theme.dart';

/// A group of related content on one surface.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(20), this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: context.c.card,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: SizedBox(width: double.infinity, child: child))),
      );
}

/// The one strong colored surface on a page. Its content uses the dark theme.
class HeroPanel extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  const HeroPanel({super.key, required this.child, this.onTap});

  static final _theme = AppTheme.dark();

  @override
  Widget build(BuildContext context) {
    final color = context.c.hero;
    return Theme(
      data: _theme,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(30),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(20), child: SizedBox(width: double.infinity, child: child)),
        ),
      ),
    );
  }
}

class GroupTitle extends StatelessWidget {
  final String text;
  const GroupTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 24, 4, 10),
        child: Text(text, style: context.text.titleSmall),
      );
}

/// Label on one side, value on the other, optional plain explanation below.
class FactRow extends StatelessWidget {
  final String label;
  final String value;
  final String? hint;
  final Color? valueColor;
  final Widget? trailing;

  const FactRow({super.key, required this.label, required this.value, this.hint, this.valueColor, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text(label, style: context.text.bodyMedium),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  // Keep numbers, units and addresses readable inside Arabic.
                  '\u2068$value\u2069',
                  textAlign: TextAlign.end,
                  style: context.text.titleMedium?.copyWith(fontSize: 15, color: valueColor),
                ),
              ),
              ?trailing,
            ]),
            if (hint != null) Text(hint!, style: context.text.bodySmall),
          ],
        ),
      );
}

/// Row of mutually exclusive choices.
class Segments extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  const Segments({super.key, required this.labels, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.line, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Semantics(
              button: true,
              selected: i == selected,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  constraints: const BoxConstraints(minHeight: 44),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == selected ? c.card : c.card.withValues(alpha: 0),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.labelLarge?.copyWith(fontSize: 14, color: i == selected ? c.ink : c.ink2)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

IconData deviceIcon(DeviceCategory kind) => switch (kind) {
      DeviceCategory.phone => Icons.smartphone_rounded,
      DeviceCategory.tablet => Icons.tablet_mac_rounded,
      DeviceCategory.laptop => Icons.laptop_mac_rounded,
      DeviceCategory.tv => Icons.tv_rounded,
      DeviceCategory.console => Icons.sports_esports_rounded,
      DeviceCategory.iot => Icons.sensors_rounded,
      DeviceCategory.unknown => Icons.device_unknown_rounded,
    };

/// Each kind has its own color, so a TV or a phone is spotted at a glance.
Color kindColor(DeviceCategory kind) => switch (kind) {
      DeviceCategory.phone => const Color(0xFF2B6CE8),
      DeviceCategory.tablet => const Color(0xFFD13F7B),
      DeviceCategory.laptop => const Color(0xFFD2600A),
      DeviceCategory.tv => const Color(0xFFD63636),
      DeviceCategory.console => const Color(0xFFA87400),
      DeviceCategory.iot => const Color(0xFF2A9D48),
      DeviceCategory.unknown => const Color(0xFF5E6F84),
    };

class DeviceGlyph extends StatelessWidget {
  final ConnectedDevice device;
  final double size;
  const DeviceGlyph(this.device, {super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final live = device.isOnline && !device.isBlocked;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: live ? kindColor(device.category) : c.line, borderRadius: BorderRadius.circular(size * 0.3)),
      child: Icon(device.isBlocked ? Icons.block_rounded : deviceIcon(device.category), 
          color: live ? Colors.white : (device.isBlocked ? c.danger : c.ink3), size: size * 0.52),
    );
  }
}

class StatusTag extends StatelessWidget {
  final String text;
  final Color color;
  const StatusTag(this.text, this.color, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: context.text.bodySmall?.copyWith(color: color, fontWeight: FontWeight.w600)),
      );
}

/// Explains a problem and offers the way out of it.
class Notice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? body;
  final String? action;
  final VoidCallback? onAction;

  const Notice(
      {super.key, required this.icon, required this.color, required this.title, this.body, this.action, this.onAction});

  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.text.titleMedium),
              if (body != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(body!, style: context.text.bodyMedium)),
              if (action != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: AlignmentDirectional.centerStart),
                    onPressed: onAction,
                    child: Text(action!),
                  ),
                ),
            ]),
          ),
        ]),
      );
}

void toast(BuildContext context, String message, {SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), action: action, duration: Duration(seconds: message.length > 90 ? 12 : 4)));
}
