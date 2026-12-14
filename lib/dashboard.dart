import 'package:flutter/material.dart';

import 'activities.dart';
import 'calendar.dart';
import 'guidance.dart';
import 'main.dart' show PageList;
import 'mileage.dart';
import 'mileage_ui.dart';
import 'report_data.dart';
import 'report_ui.dart';
import 'review_day.dart';
import 'schedule.dart';
import 'schedule_ui.dart';
import 'store.dart';
import 'work.dart';
import 'work_ui.dart';

class DashboardData {
  DashboardData(this.schedule, this.reports, this.trips, this.lastReview);
  final ScheduleData schedule;
  final List<RowData> reports;
  final List<RowData> trips;
  final String? lastReview;

  static Future<DashboardData> load(Store store, DateTime day) async {
    final values = await Future.wait<Object?>([
      store.scheduleData(),
      store.reportIndex(),
      store.mileageRecords(),
      store.learningValue('daily-${dayKey(day)}'),
    ]);
    return DashboardData(
      values[0] as ScheduleData,
      values[1] as List<RowData>,
      values[2] as List<RowData>,
      values[3] as String?,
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

  String periodStatus(PayPeriod period) => switch (reports
      .where((row) => reportPeriod(row) == period)
      .firstOrNull?['status']) {
    'submitted' => 'Submitted',
    'reopened' => 'Reopened for corrections',
    'draft' => 'Draft saved',
    _ => 'No report generated',
  };

  List<PayPeriod> pending(
    DateTime today,
    Preferences settings,
    List<RowData> work,
    int now,
  ) {
    final current = settings.payPeriodFor(today);
    final candidates = {
      for (final row in reports)
        if (row['status'] != 'submitted' &&
            reportPeriod(row) != current &&
            reportPeriod(row).last.isBefore(today))
          reportPeriod(row),
    };
    if (settings.selectedPayPeriod != null) {
      return candidates.toList()..sort((a, b) => b.first.compareTo(a.first));
    }
    final anchor = settings.anchor;
    void add(String value) {
      final start = periodStart(DateTime.parse('${value}T00:00:00Z'), anchor);
      final period = payPeriodStarting(start);
      if (start.isBefore(current.first) &&
          periodStatus(period) != 'Submitted') {
        candidates.add(period);
      }
    }

    for (final row in work) {
      add(row['local_day'] as String);
      if (row['start_at'] != null) {
        final last = localAt(
          (row['end_at'] as int? ?? now) - 1,
          row['zone'] as String,
        );
        final end = periodStart(last, anchor);
        for (
          var from = daysAfter(
            periodStart(DateTime.parse(row['local_day'] as String), anchor),
            defaultPayPeriodDays,
          );
          !from.isAfter(end) && from.isBefore(current.first);
          from = daysAfter(from, defaultPayPeriodDays)
        ) {
          add(dayKey(from));
        }
      }
    }
    for (final trip in trips) {
      add(trip['local_day'] as String);
    }
    return candidates.toList()..sort((a, b) => b.first.compareTo(a.first));
  }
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
      final selectedPeriod = settings.payPeriodFor(day);
      final first = selectedPeriod.first;
      final last = selectedPeriod.last;
      final count = selectedPeriod.dayCount;
      final progress = day.difference(first).inDays + 1;
      final period = calculate(work, first, count, now);
      final actual = period.fold(0, (total, item) => total + item.actual);
      final estimated = period.fold(0, (total, item) => total + item.estimated);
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
                initiallyExpanded: attention > 0,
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
          GuidedTarget(
            'pay_period',
            child: Card(
              child: ExpansionTile(
                title: const Text('Selected pay period'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${dayLabel(first)} – ${dayLabel(last)}\n${data.periodStatus(selectedPeriod)}',
                    ),
                    Text(
                      '${hours(actual + estimated)} • ${miles(mileageUnits(tripsBetween(data.trips, first, last)))} miles',
                    ),
                    if (progress >= 1 && progress <= count) ...[
                      const SizedBox(height: 5),
                      LinearProgressIndicator(
                        value: progress / count,
                        semanticsLabel: 'Day $progress of $count',
                      ),
                    ],
                  ],
                ),
                children: [
                  ListTile(
                    title: const Text('Actual working time'),
                    trailing: Text(hours(actual)),
                  ),
                  ListTile(
                    title: const Text('Additional estimated time'),
                    trailing: Text(hours(estimated)),
                  ),
                  ListTile(
                    title: const Text('Combined working time'),
                    trailing: Text(hours(actual + estimated)),
                  ),
                  ListTile(
                    title: const Text('Business mileage'),
                    trailing: Text(
                      '${miles(mileageUnits(tripsBetween(data.trips, first, last)))} miles',
                    ),
                  ),
                  TextButton(
                    onPressed: openReports,
                    child: const Text('View pay period'),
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
