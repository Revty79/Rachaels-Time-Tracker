import 'calendar.dart';

DateTime payrollDate(String key) {
  final date = DateTime.tryParse('${key}T00:00:00Z');
  if (date == null || dayKey(date) != key) {
    throw const FormatException('Enter a valid calendar date.');
  }
  return date;
}

extension PeriodBounds on PayPeriod {
  bool contains(DateTime day) =>
      !civil(day).isBefore(first) && !civil(day).isAfter(last);
  bool intersects(PayPeriod other) =>
      !last.isBefore(other.first) && !first.isAfter(other.last);
  String get label => '${fullDate(first)} – ${fullDate(last)}';
  DateTime get after => daysAfter(last, 1);
}

enum Frequency {
  daily('Daily', 1),
  weekly('Weekly', 7),
  biweekly('Every two weeks', 14),
  twice('Twice monthly'),
  monthly('Monthly'),
  fixed('Every set number of days'),
  calendar('Other monthly start dates'),
  irregular('Enter individual periods');

  const Frequency(this.label, [this.days]);
  final String label;
  final int? days;
  bool get monthlyDates => this == twice || this == monthly || this == calendar;
}

/// The first date is inclusive and must itself be a start. The next start
/// always supplies the exclusive end, even over leap days and year changes.
class PayrollRule {
  PayrollRule(
    this.frequency,
    DateTime start, {
    int? length,
    List<int> starts = const [],
    this.skipShortMonths = false,
    List<PayPeriod> periods = const [],
  }) : effective = civil(start),
       length = frequency.days ?? length,
       starts = List.unmodifiable([...starts]..sort()),
       periods = List.unmodifiable(periods) {
    if (frequency != Frequency.irregular && periods.isNotEmpty) {
      throw const FormatException(
        'Choose either individual dates or a repeating rule.',
      );
    }
    if (frequency.monthlyDates) {
      if (starts.isEmpty ||
          starts.any((n) => n < 1 || n > 31) ||
          starts.toSet().length != starts.length ||
          frequency == Frequency.twice && starts.length != 2 ||
          frequency == Frequency.monthly && starts.length != 1) {
        throw const FormatException(
          'Choose distinct start days from 1 to 31. Use one for monthly or two for twice monthly.',
        );
      }
      for (final days in [28, 29, 30, 31]) {
        final values = _inMonth(days).toList();
        if (values.toSet().length != values.length) {
          throw FormatException(
            'Two starts fall on the same day in a $days-day month. Change the dates or skip missing starts.',
          );
        }
      }
      if (!_boundaries(effective).contains(effective)) {
        throw FormatException(
          'Choose a start date from your rule, such as ${fullDate(_boundaries(effective).firstWhere((d) => d.isAfter(effective)))}.',
        );
      }
    } else if (frequency == Frequency.irregular) {
      if (periods.isEmpty) throw const FormatException('Add the first period.');
      var next = effective;
      for (final p in periods) {
        if (!p.isValid ||
            p.first != civil(p.first) ||
            p.last != civil(p.last)) {
          throw const FormatException(
            'Check the end date. Each period must cover 1 to 366 days.',
          );
        }
        if (next != p.first) {
          throw FormatException(
            'Dates overlap or leave a gap. The next period must start ${fullDate(next)}.',
          );
        }
        next = p.after;
      }
    } else if (this.length == null ||
        this.length! < 1 ||
        this.length! > maxPayPeriodDays) {
      throw const FormatException('Enter a length of 1 to 366 days.');
    }
  }

  final Frequency frequency;
  final DateTime effective;
  final int? length;
  final List<int> starts;
  final bool skipShortMonths;
  final List<PayPeriod> periods;
  DateTime? get expires => periods.lastOrNull?.after;

  Iterable<int> _inMonth(int days) sync* {
    for (final start in starts) {
      if (start <= days) {
        yield start;
      } else if (!skipShortMonths) {
        yield days;
      }
    }
  }

  Iterable<DateTime> _boundaries(DateTime day) sync* {
    // Even the 31st occurs at least once every two months.
    for (var delta = -2; delta <= 2; delta++) {
      final last = DateTime.utc(day.year, day.month + delta + 1, 0);
      for (final n in _inMonth(last.day)) {
        yield DateTime.utc(last.year, last.month, n);
      }
    }
  }

  PayPeriod? at(DateTime value) {
    final day = civil(value);
    if (day.isBefore(effective)) return null;
    if (frequency == Frequency.irregular) {
      return periods.where((p) => p.contains(day)).firstOrNull;
    }
    if (frequency.monthlyDates) {
      final dates = _boundaries(day);
      return (
        first: dates.lastWhere((d) => !d.isAfter(day)),
        last: daysAfter(dates.firstWhere((d) => d.isAfter(day)), -1),
      );
    }
    return payPeriodStarting(
      daysAfter(day, -(day.difference(effective).inDays % length!)),
      length!,
    );
  }

  Map<String, dynamic> toJson() => {
    'type': frequency.name,
    'from': dayKey(effective),
    if (frequency == Frequency.fixed) 'length': length,
    if (frequency.monthlyDates) ...{'starts': starts, 'skip': skipShortMonths},
    if (frequency == Frequency.irregular)
      'dates': [
        for (final p in periods) [dayKey(p.first), dayKey(p.last)],
      ],
  };

  factory PayrollRule.fromJson(Map json) => PayrollRule(
    Frequency.values.firstWhere(
      (f) => f.name == json['type'],
      orElse: () => throw const FormatException('Unknown payroll schedule.'),
    ),
    payrollDate(json['from'] as String),
    length: json['length'] as int?,
    starts: List<int>.from(json['starts'] as List? ?? []),
    skipShortMonths: json['skip'] as bool? ?? false,
    periods: [
      for (final pair in json['dates'] as List? ?? [])
        (
          first: payrollDate(pair[0] as String),
          last: payrollDate(pair[1] as String),
        ),
    ],
  );
}

/// Versioned civil calendar. Only confirmed rules participate. A legacy
/// selection is one known interval, never an anchor for inferred recurrence.
class Payroll {
  Payroll(List<PayrollRule> rules, {this.legacy})
    : rules = List.unmodifiable(rules) {
    for (var i = 1; i < rules.length; i++) {
      final prior = rules[i - 1];
      final date = rules[i].effective;
      if (!date.isAfter(prior.effective) ||
          prior.at(daysAfter(date, -1))?.after != date) {
        throw const FormatException(
          'Start on the next pay-period boundary. Check for gaps or overlapping dates.',
        );
      }
    }
  }
  final List<PayrollRule> rules;
  final PayPeriod? legacy;
  bool get configured => rules.isNotEmpty;

  PayPeriod? at(DateTime value) {
    final day = civil(value);
    for (final rule in rules.reversed) {
      if (!day.isBefore(rule.effective)) return rule.at(day);
    }
    final old = legacy;
    if (old != null &&
        old.contains(day) &&
        (!configured || old.last.isBefore(rules.first.effective))) {
      return old;
    }
    return null;
  }

  Payroll change(
    PayrollRule rule,
    DateTime today, {
    Iterable<PayPeriod> submitted = const [],
  }) {
    final date = rule.effective;
    final past = rules.where((r) => r.effective.isBefore(date)).toList();
    if (configured) {
      final expires = rules.last.expires;
      if (date.isBefore(civil(today)) && (expires == null || date != expires)) {
        throw const FormatException(
          'Keep past periods intact. Choose today or a later start.',
        );
      }
      if (past.isEmpty && date != rules.first.effective) {
        throw FormatException(
          'The first start is ${fullDate(rules.first.effective)}.',
        );
      }
      if (past.isNotEmpty && past.last.at(daysAfter(date, -1))?.after != date) {
        final next = past.last.at(date)?.after ?? past.last.expires!;
        throw FormatException(
          'Avoid a gap or overlap. Start the new rule on ${fullDate(next)}.',
        );
      }
    } else if (legacy case final old?
        when date.isAfter(old.first) && date != old.after) {
      throw FormatException(
        'Keep the saved period intact. Start on ${fullDate(old.after)} or choose its first day to replace it explicitly.',
      );
    }
    final result = Payroll([...past, rule], legacy: legacy);
    for (final period in submitted) {
      if (!period.last.isBefore(date) && result.at(period.first) != period) {
        throw FormatException(
          'This conflicts with a submitted report for ${period.label}. Choose a later start or matching dates.',
        );
      }
    }
    return result;
  }

  List<PayPeriod> upcoming(DateTime from, int count) {
    final entries = <PayPeriod>[];
    PayPeriod? p = at(from);
    if (p == null &&
        configured &&
        civil(from).isBefore(rules.first.effective)) {
      p = at(rules.first.effective);
    }
    while (p != null && entries.length < count) {
      entries.add(p);
      p = at(p.after);
    }
    return entries;
  }
}
