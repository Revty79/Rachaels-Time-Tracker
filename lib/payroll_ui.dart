import 'dart:async';

import 'package:flutter/material.dart';

import 'calendar.dart';
import 'main.dart' show PageList;
import 'payroll.dart';
import 'report_data.dart';
import 'store.dart';
import 'work_ui.dart';

String coverageMessage(Preferences prefs, DateTime day) {
  final schedule = prefs.payroll;
  if (!schedule.configured) {
    return 'Confirm your pay schedule. Your saved dates are still available.';
  }
  if (day.isBefore(schedule.rules.first.effective)) {
    return 'No period covers this date. The schedule starts ${fullDate(schedule.rules.first.effective)}.';
  }
  return 'Your payroll dates have run out. Add the next period in Settings.';
}

class PayrollSetup extends StatefulWidget {
  const PayrollSetup({
    super.key,
    required this.store,
    required this.settings,
    required this.save,
  });
  final Store store;
  final Preferences settings;
  final Future<void> Function(Preferences) save;
  @override
  State<PayrollSetup> createState() => _PayrollSetupState();
}

class _PayrollSetupState extends State<PayrollSetup> {
  final today = civil(DateTime.now());
  late final old = widget.settings.payroll;
  late final current = widget.settings.payPeriodFor(today);
  late final last = old.rules.lastOrNull;
  late DateTime date =
      last?.expires ??
      (old.configured
          ? current?.after ?? old.rules.first.effective
          : old.legacy?.first ?? current?.first ?? today);
  late final reports = widget.store.reportIndex();
  Frequency? frequency;
  String length = '10';
  String days = '';
  bool skip = false;
  bool busy = false;
  String? error;
  List<PayPeriod> entries = [];

  void update(VoidCallback change) => setState(() {
    change();
    error = null;
  });

  void startOn(DateTime value) {
    date = civil(value);
    if (entries.isNotEmpty) {
      entries[0] = (first: date, last: entries.first.last);
    }
  }

  Future<void> save(Payroll plan) async {
    final changesLegacy =
        !old.configured &&
        old.legacy != null &&
        plan.at(old.legacy!.first) != old.legacy;
    final replacing = old.rules.any((rule) => !rule.effective.isBefore(date));
    if (!await confirm(
          context,
          'Confirm payroll dates?',
          [
            'Use ${frequency!.label.toLowerCase()} starting ${fullDate(date)}.',
            if (changesLegacy)
              'This replaces your manual selection (${old.legacy!.label}). Those dates remain available in the period list.',
            if (replacing)
              'This replaces scheduled rules from this date forward.',
            'Work, reviews and saved reports stay unchanged.',
          ].join('\n\n'),
          'Confirm schedule',
        ) ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      await widget.save(widget.settings.withPayroll(plan));
      if (mounted) {
        Navigator.pop(context);
        feedback(context, 'Pay schedule saved.');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(practiceTitle(widget.store, 'Pay periods'))),
    body: FutureBuilder(
      future: reports,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text(
              'Could not check saved reports. Reopen settings to try again.',
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        Payroll? preview;
        String? issue;
        final type = frequency;
        if (type != null) {
          try {
            final rule = PayrollRule(
              type,
              date,
              length: type == Frequency.fixed ? int.tryParse(length) : null,
              starts: type.monthlyDates
                  ? days
                        .split(',')
                        .map((s) => int.tryParse(s.trim()) ?? 0)
                        .toList()
                  : [],
              skipShortMonths: skip,
              periods: type == Frequency.irregular ? entries : [],
            );
            preview = old.change(
              rule,
              today,
              submitted: snapshot.data!
                  .where((r) => r['submitted_at'] != null)
                  .map(reportPeriod),
            );
          } on FormatException catch (e) {
            issue = e.message;
          }
        }
        final plan = preview;
        final dates = plan?.upcoming(today, 7) ?? [];
        final proposed = plan?.upcoming(date, 7) ?? [];
        return PageList(
          children: [
            if (old.configured) ...[
              for (final rule in old.rules)
                Text(
                  '${fullDate(rule.effective)} · ${rule.frequency.label}'
                  '${rule.frequency.monthlyDates ? " · days ${rule.starts.join(", ")} · ${rule.skipShortMonths ? "skip missing starts" : "use month-end"}" : ""}'
                  '${rule.frequency == Frequency.fixed ? " · ${rule.length} days" : ""}'
                  '${rule.expires == null ? "" : " through ${fullDate(rule.periods.last.last)}"}',
                ),
            ] else if (old.legacy case final saved?)
              Text('Saved selection · ${saved.label}'),
            Text(
              '1. How often does your employer begin a new pay period?',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            DropdownButtonFormField<Frequency>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Choose a schedule'),
              items: [
                for (final f in Frequency.values)
                  DropdownMenuItem(value: f, child: Text(f.label)),
              ],
              onChanged: (f) => update(() {
                frequency = f;
                days = f == Frequency.twice
                    ? '1, 16'
                    : f == Frequency.monthly
                    ? '${date.day}'
                    : '6, 12';
                entries = [
                  if (!old.configured && old.legacy?.first == date)
                    old.legacy!
                  else
                    (first: date, last: date),
                ];
              }),
            ),
            if (type != null) ...[
              Text(
                '2. When do periods start?',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (type.days != null)
                Text(
                  'Every ${type.days} ${type.days == 1 ? "day" : "days"} from the first date below.',
                ),
              if (type == Frequency.fixed)
                TextFormField(
                  initialValue: length,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Number of days per period',
                  ),
                  onChanged: (v) => update(() => length = v),
                ),
              if (type.monthlyDates) ...[
                TextFormField(
                  key: ValueKey(type),
                  initialValue: days,
                  decoration: InputDecoration(
                    labelText: type == Frequency.monthly
                        ? 'Day of the month'
                        : 'Start days, separated by commas',
                  ),
                  onChanged: (v) => update(() => days = v),
                ),
                if (type != Frequency.monthly)
                  const Text(
                    'For example, 6, 12 gives the 6th through the 11th, then the 12th through the 5th.',
                  ),
                DropdownButtonFormField<bool>(
                  isExpanded: true,
                  initialValue: skip,
                  decoration: const InputDecoration(
                    labelText: 'If a day does not exist',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: false,
                      child: Text('Use the last day of the month'),
                    ),
                    DropdownMenuItem(
                      value: true,
                      child: Text('Skip that start'),
                    ),
                  ],
                  onChanged: (v) => update(() => skip = v!),
                ),
                if (skip)
                  const Text(
                    'The previous period continues until the next available start.',
                  ),
              ],
              if (type == Frequency.irregular) ...[
                const Text(
                  'Enter each period once. The schedule stops after the last date you enter.',
                ),
                for (final (i, p) in entries.indexed)
                  Card(
                    child: Column(
                      children: [
                        PayPeriodDateFields(
                          period: p,
                          onChanged: (value) => update(() {
                            entries[i] = value;
                            if (i == 0) date = value.first;
                          }),
                        ),
                        if (i > 0)
                          TextButton(
                            onPressed: () => update(() => entries.removeAt(i)),
                            child: const Text('Remove period'),
                          ),
                      ],
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: () => update(() {
                    final next = entries.last.after;
                    entries.add((first: next, last: next));
                  }),
                  icon: const Icon(Icons.add),
                  label: const Text('Add another period'),
                ),
              ],
              Text(
                '3. When should this schedule take effect?',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await pickDay(context, date);
                  if (mounted && d != null) update(() => startOn(d));
                },
                icon: const Icon(Icons.calendar_today),
                label: Text('First start · ${fullDate(date)}'),
              ),
              if (!old.configured && old.legacy != null)
                TextButton(
                  onPressed: () => update(() => startOn(old.legacy!.after)),
                  child: Text(
                    'Keep saved dates and start ${fullDate(old.legacy!.after)}',
                  ),
                ),
              if (issue != null)
                Text(
                  issue,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (plan != null) ...[
                Text(
                  'Check your dates',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(
                  'Current · ${plan.at(today)?.label ?? "No dates entered for today"}',
                ),
                for (final p in dates.where((p) => p.first.isAfter(today)))
                  Text(p.label),
                if (date.isAfter(today) &&
                    !dates.any((p) => p.first == date)) ...[
                  const Text('New schedule'),
                  for (final p in proposed) Text(p.label),
                ],
                if (type == Frequency.irregular)
                  Text(
                    'Ends ${fullDate(entries.last.last)}. Add more dates before then.',
                  ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                FilledButton(
                  onPressed: busy ? null : () => save(plan),
                  child: const Text('Save pay schedule'),
                ),
              ],
            ],
          ],
        );
      },
    ),
  );
}

class PeriodNavigation extends StatelessWidget {
  const PeriodNavigation({
    super.key,
    required this.settings,
    required this.period,
    required this.choose,
    this.extra = const [],
  });
  final Preferences settings;
  final PayPeriod? period;
  final ValueChanged<PayPeriod> choose;
  final Iterable<PayPeriod> extra;

  @override
  Widget build(BuildContext context) {
    final today = civil(DateTime.now());
    final current = settings.payPeriodFor(today);
    final shown = period;
    final before = shown == null
        ? null
        : settings.payPeriodFor(daysAfter(shown.first, -1));
    final after = shown == null ? null : settings.payPeriodFor(shown.after);
    final label = shown == current && current != null
        ? 'Current pay period'
        : shown == null
        ? 'No current period'
        : shown.last.isBefore(today)
        ? 'Historical dates'
        : shown.first.isAfter(today)
        ? 'Upcoming dates'
        : 'Custom dates';
    Future<void> pick() async {
      final choices = <PayPeriod>{
        ...extra,
        ?current,
        ?shown,
        ?settings.selectedPayPeriod,
        for (final rule in settings.payroll.rules) ...rule.periods,
        ...settings.payroll.upcoming(today, 8),
      };
      for (final anchor in {current, shown}) {
        if (anchor == null) continue;
        var p = anchor;
        for (var i = 0; i < 12; i++) {
          final prev = settings.payPeriodFor(daysAfter(p.first, -1));
          if (prev == null) break;
          choices.add(prev);
          p = prev;
        }
        choices.addAll(settings.payroll.upcoming(anchor.first, 8));
      }
      final sorted = choices.toList()
        ..sort((a, b) => b.first.compareTo(a.first));
      final value = await showModalBottomSheet<PayPeriod>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(
            children: [
              ListTile(
                leading: const Icon(Icons.calendar_month),
                title: const Text('Find by work date'),
                onTap: () async {
                  final d = await pickDay(sheet, shown?.first ?? today);
                  if (d == null || !sheet.mounted) return;
                  final p = settings.payPeriodFor(d);
                  if (p != null) {
                    Navigator.pop(sheet, p);
                  } else {
                    await showDialog<void>(
                      context: sheet,
                      builder: (ctx) => AlertDialog(
                        content: Text(coverageMessage(settings, civil(d))),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('OK'),
                          ),
                        ],
                      ),
                    );
                  }
                },
              ),
              for (final p in sorted)
                ListTile(
                  selected: p == shown,
                  title: Text(p.label),
                  subtitle: Text(
                    p == current
                        ? 'Current pay period'
                        : settings.payPeriodFor(p.first) == p
                        ? 'Pay period'
                        : 'Saved dates',
                  ),
                  onTap: () => Navigator.pop(sheet, p),
                ),
            ],
          ),
        ),
      );
      if (value != null && context.mounted) choose(value);
    }

    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous period',
              onPressed: before == null ? null : () => choose(before),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: TextButton(
                onPressed: pick,
                child: Text(
                  '$label ▾\n${shown?.label ?? "Choose a period"}',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next period',
              onPressed: after == null ? null : () => choose(after),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        if (current != null && shown != current)
          TextButton(
            onPressed: () => choose(current),
            child: const Text('Return to current period'),
          ),
        if (current == null) Text(coverageMessage(settings, today)),
      ],
    );
  }
}

/// Follow today's date without moving an explicitly browsed historical period.
mixin PayrollDayWatcher<T extends StatefulWidget> on State<T> {
  late final Timer _tick;
  late final AppLifecycleListener _lifecycle;
  DateTime _last = civil(DateTime.now());
  void dayChanged(DateTime before, DateTime after);
  void _check() {
    final now = civil(DateTime.now());
    if (_last == now || !mounted) return;
    final previous = _last;
    _last = now;
    dayChanged(previous, now);
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _check);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _check());
  }

  @override
  void dispose() {
    _tick.cancel();
    _lifecycle.dispose();
    super.dispose();
  }
}
