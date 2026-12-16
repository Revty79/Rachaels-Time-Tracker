import 'package:flutter/material.dart';

import 'activities.dart';
import 'calendar.dart';
import 'guidance.dart';
import 'main.dart' show PageList;
import 'mileage.dart';
import 'payroll.dart';
import 'payroll_ui.dart';
import 'mileage_ui.dart';
import 'report_data.dart';
import 'report_ui.dart';
import 'review_day.dart';
import 'schedule.dart';
import 'schedule_ui.dart';
import 'store.dart';
import 'work.dart';
import 'work_ui.dart';

class DashboardData extends PeriodIndex {
  DashboardData(this.schedule, this.lastReview, PeriodIndex index)
    : super(index.reports, index.trips, index.changed);
  final ScheduleData schedule;
  final String? lastReview;
  static Future<DashboardData> load(Store store, DateTime day) async {
    final index = await PeriodIndex.load(store, await store.preferences(day));
    return DashboardData(
      await store.scheduleData(),
      await store.learningValue('daily-${dayKey(day)}'),
      index,
    );
  }

  String reviewStatus(DateTime day, List<RowData> work, {int? now}) {
    if (lastReview == null) return 'Review not completed';
    final instant = now ?? DateTime.now().millisecondsSinceEpoch;
    if (pendingTimeForDay(day, work, instant).isNotEmpty) {
      return 'Entries still need review';
    }
    return lastReview == reviewFingerprint(day, work, trips, now: instant)
        ? 'Reviewed today'
        : 'Records changed since your review';
  }
}

class PeriodSummary extends StatelessWidget {
  const PeriodSummary({
    super.key,
    required this.store,
    required this.settings,
    required this.day,
    required this.now,
    required this.source,
    required this.work,
    required this.refresh,
    required this.openReports,
    this.configure,
  });
  final Store store;
  final Preferences settings;
  final DateTime day;
  final int now;
  final Future<DashboardData> source;
  final List<RowData> work;
  final VoidCallback refresh, openReports;
  final VoidCallback? configure;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: source,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Text('Pay details unavailable. Return to Home to retry.');
      }
      final data = snapshot.data;
      if (data == null) return const LinearProgressIndicator();
      final period = settings.payPeriodFor(day);
      final pending = data.pending(day, settings, work, now);
      final unassigned = data.uncovered(day, settings, work, now);
      final timers = work.where(ongoing).length;
      final n = work.where(needsTimeReview).length;
      final progress = period == null
          ? 0
          : day.difference(period.first).inDays + 1;
      final days = period == null
          ? <DayTotals>[]
          : calculate(work, period.first, period.dayCount, now);
      final actual = days.fold(0, (s, d) => s + d.actual);
      final extra = days.fold(0, (s, d) => s + d.estimated);
      Future<void> history(int mode, [String? filter]) async {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text(practiceTitle(store, 'History'))),
              body: WorkHistory(
                store: store,
                settings: settings,
                initialMode: mode,
                initialFilter: filter,
              ),
            ),
          ),
        );
        refresh();
      }

      return GuidedTarget(
        'pay_period',
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (period != null) ...[
                  InkWell(
                    onTap: () => history(1),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Current pay period',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('${period.label}  ›'),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: progress / period.dayCount,
                          semanticsLabel: 'Day $progress of ${period.dayCount}',
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Day $progress of ${period.dayCount}  ·  Accepted time${timers > 0 ? " (live)" : ""}',
                        ),
                        Text(
                          '${liveLabel(actual + extra)} total  ·  ${miles(mileageUnits(tripsBetween(data.trips, period.first, period.last)))} miles',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${liveLabel(actual)} recorded  +  ${liveLabel(extra)} additional',
                        ),
                      ],
                    ),
                  ),
                ] else
                  Text(coverageMessage(settings, day)),
                if (configure != null &&
                    (!settings.payroll.configured ||
                        period == null ||
                        settings.payroll.rules.last.expires == period.after))
                  TextButton(
                    onPressed: configure,
                    child: Text(
                      settings.payroll.configured
                          ? 'Add payroll dates'
                          : 'Confirm pay schedule',
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => history(2, 'Needs review'),
                      child: Text('$n need review'),
                    ),
                    TextButton(
                      onPressed: () => history(2, 'Active timers'),
                      child: Text('$timers active timers'),
                    ),
                    TextButton(
                      onPressed: openReports,
                      child: Text(
                        pending.isEmpty
                            ? 'View reports'
                            : '${pending.length} awaiting submission',
                      ),
                    ),
                  ],
                ),
                if (unassigned.isNotEmpty)
                  TextButton(
                    onPressed: () => history(2, 'Outside schedule'),
                    child: Text(
                      '${unassigned.length} earlier work dates need payroll dates',
                    ),
                  ),
                for (final dates in data.changed)
                  TextButton(
                    onPressed: () async {
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            appBar: AppBar(
                              title: const Text('Submitted report'),
                            ),
                            body: ReportPage(
                              store: store,
                              settings: settings,
                              initial: dates,
                            ),
                          ),
                        ),
                      );
                      refresh();
                    },
                    child: Text('Submitted records changed · ${dates.label}'),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class DashboardDetails extends StatelessWidget {
  const DashboardDetails({
    super.key,
    required this.store,
    required this.settings,
    required this.day,
    required this.work,
    required this.now,
    required this.source,
    required this.refresh,
    required this.openSchedule,
    required this.openReports,
  });
  final Store store;
  final Preferences settings;
  final DateTime day;
  final List<RowData> work;
  final int now;
  final Future<DashboardData> source;
  final VoidCallback refresh;
  final VoidCallback openSchedule;
  final VoidCallback openReports;

  Future<void> _review(BuildContext context) async {
    await reviewDay(context, store, day);
    refresh();
  }

  Future<void> _records(
    BuildContext context,
    String label,
    List<RowData> records, {
    bool mileage = false,
    bool Function(RowData)? matches,
  }) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => DashboardRecords(
          store: store,
          title: label,
          day: day,
          records: records,
          matches: matches,
          mileage: mileage,
        ),
      ),
    );
    refresh();
  }

  Future<void> _report(BuildContext context, PayPeriod period) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(practiceTitle(store, 'Pay-period report')),
          ),
          body: ReportPage(store: store, settings: settings, initial: period),
        ),
      ),
    );
    refresh();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: source,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Text(
          'Some dashboard information could not be opened. Try returning to Home.',
        );
      }
      if (!snapshot.hasData) {
        return const LinearProgressIndicator(
          semanticsLabel: 'Loading dashboard',
        );
      }
      final data = snapshot.data!;
      final todaysWork = work
          .where((row) => appliesToDay(row, day, now))
          .toList();
      final credited = <String, List<int>>{};
      final totals = calculate(work, day, 1, now, credited: credited).single;
      final activity = ActivityTotals(
        todaysWork.where((row) => row['local_day'] == dayKey(day)).toList(),
      );
      final groups = {
        for (final entry in communicationLabels.entries)
          entry.value: todaysWork
              .where((row) => row['kind'] == entry.key)
              .toList(),
        'Phone call duration': todaysWork
            .where((row) => (row['kind'] as String).startsWith('call'))
            .toList(),
        'Other work activity duration': todaysWork
            .where((row) => ['manual', 'task'].contains(row['kind']))
            .toList(),
      };
      String? included(List<RowData> records) {
        final covered = records.fold<int>(0, (sum, row) {
          if (ongoing(row) || needsTimeReview(row)) {
            return sum;
          }
          return sum +
              (_gross(row, day, now) - (credited[row['id']]?.single ?? 0))
                  .clamp(0, 864000000);
        });
        return covered == 0
            ? null
            : '${hours(covered)} already counted elsewhere';
      }

      final trips = tripsBetween(data.trips, day, day);
      final schedule = data.schedule;
      final shifts = schedule.on(day);
      final unassigned = shifts
          .where((shift) => shift.caregiver == null)
          .toList();
      final conflicts = shifts
          .where((shift) => schedule.conflicts.contains(shift.id))
          .toList();
      final questionable = work
          .where(
            (row) =>
                needsTimeReview(row) ||
                (ongoing(row) &&
                    (now - (row['start_at'] as int) >= longSessionMs ||
                        row['local_day'] != dayKey(day))),
          )
          .toList();
      bool missingNotes(RowData row) =>
          row['kind'] == 'clock' &&
          !ongoing(row) &&
          [
            'note',
            'start_note',
            'end_note',
          ].every((name) => (row[name] as String? ?? '').isEmpty);
      final noNotes = todaysWork.where(missingNotes).toList();
      final review = data.reviewStatus(day, work, now: now);
      final pending = data.pending(day, settings, work, now);
      final attention =
          questionable.length +
          (unassigned.isEmpty ? 0 : 1) +
          (conflicts.isEmpty ? 0 : 1) +
          pending.length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GuidedTarget(
            'review_day',
            child: FilledButton.tonalIcon(
              onPressed: () => _review(context),
              icon: const Icon(Icons.checklist),
              label: const Text('Review My Day'),
            ),
          ),
          ListTile(
            dense: true,
            title: Text(review),
            onTap: () => _review(context),
          ),
          Card(
            child: ExpansionTile(
              title: const Text('Today’s activity'),
              subtitle: Text(
                '${hours(totals.combined)} working time • ${miles(mileageUnits(trips))} miles',
              ),
              children: [
                ListTile(
                  title: const Text('Actual recorded time'),
                  trailing: Text(hours(totals.actual)),
                  onTap: () => _records(
                    context,
                    'Today’s recorded work',
                    todaysWork
                        .where((row) => row['unit_estimate'] == null)
                        .toList(),
                    matches: (row) => row['unit_estimate'] == null,
                  ),
                ),
                ListTile(
                  title: const Text('Additional estimated time'),
                  trailing: Text(hours(totals.estimated)),
                  onTap: () => _records(
                    context,
                    'Today’s estimates',
                    todaysWork
                        .where((row) => row['unit_estimate'] != null)
                        .toList(),
                    matches: (row) => row['unit_estimate'] != null,
                  ),
                ),
                ListTile(
                  title: const Text('Combined working time'),
                  trailing: Text(hours(totals.combined)),
                  onTap: () =>
                      _records(context, 'Today’s working time', todaysWork),
                ),
                for (final entry in groups.entries)
                  ListTile(
                    title: Text(entry.key),
                    subtitle: switch (included(entry.value)) {
                      final String label => Text(label),
                      _ => null,
                    },
                    trailing: Text(
                      communicationLabels.containsValue(entry.key)
                          ? '${activity.counts[communicationLabels.entries.firstWhere((label) => label.value == entry.key).key] ?? 0}'
                          : hours(
                              entry.value.fold(
                                0,
                                (sum, row) => sum + _gross(row, day, now),
                              ),
                            ),
                    ),
                    onTap: () => _records(
                      context,
                      entry.key,
                      entry.value,
                      matches: (row) =>
                          communicationLabels.containsValue(entry.key)
                          ? communicationLabels[row['kind']] == entry.key
                          : true,
                    ),
                  ),
                ListTile(
                  title: const Text('Business mileage'),
                  trailing: Text('${miles(mileageUnits(trips))} miles'),
                  onTap: () => _records(
                    context,
                    'Business mileage',
                    trips,
                    mileage: true,
                  ),
                ),
                if (noNotes.isNotEmpty)
                  ListTile(
                    title: const Text('Optional work notes'),
                    subtitle: Text(
                      '${noNotes.length} sessions today could use a short summary.',
                    ),
                    onTap: () => _records(
                      context,
                      'Sessions without notes',
                      noNotes,
                      matches: missingNotes,
                    ),
                  ),
                const ListTile(
                  title: Text(
                    'Activity durations can include time already counted. Open an entry to see how it was counted.',
                  ),
                ),
              ],
            ),
          ),
          GuidedTarget(
            'attention',
            child: Card(
              child: ExpansionTile(
                key: ValueKey(attention > 0),
                title: const Text('Needs your attention'),
                subtitle: Text(
                  attention == 0
                      ? 'You’re caught up.'
                      : '$attention ${attention == 1 ? 'item' : 'items'} to check',
                ),
                initiallyExpanded: attention > 0 && attention <= 3,
                children: [
                  for (final row in questionable)
                    ListTile(
                      leading: const Icon(Icons.info_outline),
                      title: Text(
                        ongoing(row)
                            ? '${workLabel(row)} still running'
                            : '${workLabel(row)} • ${dayLabel(DateTime.parse(row['local_day'] as String))}',
                      ),
                      subtitle: Text(recordSummary(context, row)),
                      onTap: () async {
                        await showRecord(context, store, row);
                        refresh();
                      },
                    ),
                  if (unassigned.isNotEmpty)
                    ListTile(
                      title: Text(
                        '${unassigned.length} unassigned shifts today',
                      ),
                      onTap: openSchedule,
                    ),
                  if (conflicts.isNotEmpty)
                    ListTile(
                      title: Text(
                        '${conflicts.length} overlapping caregiver shifts today',
                      ),
                      onTap: openSchedule,
                    ),
                  for (final dates in pending)
                    ListTile(
                      title: const Text('Pay period awaiting submission'),
                      subtitle: Text(
                        '${dayLabel(dates.first)} – ${dayLabel(dates.last)}',
                      ),
                      onTap: () => _report(context, dates),
                    ),
                ],
              ),
            ),
          ),
          GuidedTarget(
            'today_schedule',
            child: Card(
              child: ExpansionTile(
                title: const Text('Today’s caregiver schedule'),
                subtitle: Text(
                  shifts.isEmpty
                      ? 'No scheduled shifts'
                      : '${shifts.length} ${shifts.length == 1 ? 'shift' : 'shifts'} today',
                ),
                children: [
                  for (final shift in shifts)
                    shiftTile(context, schedule, shift, day, () async {
                      if (await openShift(
                        context,
                        store,
                        schedule,
                        day,
                        original: shift,
                      )) {
                        refresh();
                      }
                    }),
                  TextButton(
                    onPressed: openSchedule,
                    child: const Text('Open Schedule'),
                  ),
                ],
              ),
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: openReports,
            icon: const Icon(Icons.summarize_outlined),
            label: const Text('Export Timesheet'),
          ),
        ],
      );
    },
  );
}

int _gross(RowData row, DateTime day, int now) {
  final from = row['start_at'] as int?;
  if (from == null) return row['seconds'] as int? ?? 0;
  final zone = row['zone'] as String;
  final low = from.clamp(
    midnight(day, zone),
    midnight(daysAfter(day, 1), zone),
  );
  final high = (row['end_at'] as int? ?? now).clamp(
    low,
    midnight(daysAfter(day, 1), zone),
  );
  return high ~/ 1000 - low ~/ 1000;
}

class DashboardRecords extends StatefulWidget {
  const DashboardRecords({
    super.key,
    required this.store,
    required this.title,
    required this.day,
    required this.records,
    required this.mileage,
    this.reviewOnly = false,
    this.matches,
  });
  final Store store;
  final String title;
  final DateTime day;
  final List<RowData> records;
  final bool mileage;
  final bool reviewOnly;
  final bool Function(RowData)? matches;
  @override
  State<DashboardRecords> createState() => _DashboardRecordsState();
}

class _DashboardRecordsState extends State<DashboardRecords> {
  late List<RowData> records = widget.records;
  Future<void> update(RowData record) async {
    if (widget.mileage) {
      await showTrip(context, widget.store, record);
    } else {
      await showRecord(context, widget.store, record);
    }
    final latest = await widget.store.recordById(
      widget.mileage ? 'mileage' : 'work',
      record['id'] as String,
    );
    if (!mounted) return;
    final inList = widget.mileage
        ? latest['deleted'] == 0 && latest['local_day'] == dayKey(widget.day)
        : activeWork(latest) &&
              appliesToDay(
                latest,
                widget.day,
                DateTime.now().millisecondsSinceEpoch,
              ) &&
              (!widget.reviewOnly || needsTimeReview(latest)) &&
              (widget.matches?.call(latest) ?? true);
    setState(
      () => records = [
        for (final row in records)
          if (row['id'] != latest['id']) row else if (inList) latest,
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(practiceTitle(widget.store, widget.title))),
    body: PageList(
      children: [
        Text(dayLabel(widget.day)),
        if (records.isEmpty) const Text('No entries to show for this day.'),
        for (final row in records)
          Card(
            child: ListTile(
              title: Text(
                widget.mileage
                    ? '${miles(row['units'] as int)} miles'
                    : workLabel(row),
              ),
              subtitle: Text(
                widget.mileage
                    ? row['note'] as String
                    : recordSummary(context, row),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => update(row),
            ),
          ),
      ],
    ),
  );
}
