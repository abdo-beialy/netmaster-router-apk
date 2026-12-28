import 'dart:math';

/// Bytes that went through the internet line since the router started.
/// [line] is the router's own name for it.
typedef Traffic = ({int down, int up, String line});

/// A router that counts what goes through its line.
abstract interface class TrafficCounter {
  Future<Traffic> fetchTraffic();
}

/// Finds the internet line in a router's table of counters. Each row is an
/// interface name, then the received columns, then as many sent ones, and
/// bytes come first on both sides.
Traffic? parseTraffic(List<List<String>> rows) {
  int? number(String s) => int.tryParse(s.replaceAll(RegExp(r'[,\s]'), ''));
  // The connection itself is better than the fiber under it, which also
  // carries TV and calls.
  for (final kind in [RegExp('ppp', caseSensitive: false), RegExp(r'gpon|epon|veip|wan|rg\d', caseSensitive: false)]) {
    Traffic? best;
    for (final row in rows) {
      final first = row.indexWhere((c) => number(c) != null);
      if (first < 1 || !kind.hasMatch(row.take(first).join(' '))) continue;
      final values = row.skip(first).map(number).toList();
      if (values.length < 4 || values.length.isOdd || values.contains(null)) continue;
      final t = (down: values.first!, up: values[values.length ~/ 2]!, line: row.take(first).join(' ').trim());
      if (best == null || t.down + t.up > best.down + best.up) best = t;
    }
    if (best != null) return best;
  }
  return null;
}

/// The monthly allowance and how much of it is gone.
class UsagePlan {
  /// Zero when only counting, without an allowance.
  final double limitGb;

  /// The day the allowance starts again.
  final DateTime renews;
  final int used;
  final Traffic? last;

  /// What the router itself counted since [since], without the figure typed in.
  final int down, up;
  final DateTime? since;

  const UsagePlan(
      {this.limitGb = 0, required this.renews, this.used = 0, this.last, this.down = 0, this.up = 0, this.since});

  static const gb = 1000 * 1000 * 1000;
  double get usedGb => used / gb;
  double get leftGb => max(0, limitGb - usedGb);
  double get share => limitGb <= 0 ? 0 : (usedGb / limitGb).clamp(0, 1);

  /// The same day next month, or its last day when it is shorter.
  static DateTime nextMonth(DateTime d) => DateTime(d.year, d.month + 1, min(d.day, DateTime(d.year, d.month + 2, 0).day));

  UsagePlan add(Traffic now, DateTime at) {
    // A lower count means the router restarted and began from zero.
    int grown(int before, int count) => count >= before ? count - before : count;
    // Another line has its own total, so the difference would mean nothing.
    final before = last != null && (last!.line.isEmpty || last!.line == now.line) ? last : null;
    final gotDown = before == null ? 0 : grown(before.down, now.down);
    final gotUp = before == null ? 0 : grown(before.up, now.up);
    final more = gotDown + gotUp;
    var next = renews, renewed = false;
    while (!at.isBefore(next)) {
      next = nextMonth(next);
      renewed = true;
    }
    return UsagePlan(limitGb: limitGb, renews: next, used: renewed ? more : used + more,
        last: now,
        down: renewed ? gotDown : down + gotDown,
        up: renewed ? gotUp : up + gotUp,
        since: renewed ? at : since ?? at);
  }

  UsagePlan edited({required double limitGb, required double usedGb, required DateTime renews}) =>
      UsagePlan(limitGb: limitGb, renews: renews, used: (usedGb * gb).round(), last: last);

  Map<String, dynamic> toJson() => {
        'limit': limitGb,
        'renews': renews.toIso8601String(),
        'used': used,
        if (last case final l?) 'last': [l.down, l.up, l.line],
        'down': down,
        'up': up,
        if (since case final s?) 'since': s.toIso8601String(),
      };

  static UsagePlan? fromJson(Map<String, dynamic> j) {
    final renews = DateTime.tryParse('${j['renews']}');
    if (renews == null) return null;
    final last = j['last'];
    return UsagePlan(
        limitGb: (j['limit'] as num).toDouble(),
        renews: renews,
        used: j['used'] as int,
        last: last is List ? (down: last[0] as int, up: last[1] as int, line: last.length > 2 ? '${last[2]}' : '') : null,
        down: j['down'] as int? ?? 0,
        up: j['up'] as int? ?? 0,
        since: DateTime.tryParse('${j['since']}'));
  }
}
