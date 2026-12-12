import 'dart:async';

import 'package:flutter/material.dart';

import 'activities.dart';
import 'activity_ui.dart';
import 'calendar.dart';
import 'main.dart' show PageList;
import 'mileage.dart';
import 'mileage_ui.dart';
import 'store.dart';
import 'work.dart';
import 'work_ui.dart';

Future<void> reviewDay(BuildContext context, Store store, DateTime day) =>
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => DayReview(store: store, day: day),
      ),
    );

class DayReview extends StatefulWidget {
  const DayReview({
    super.key,
    required this.store,
    required this.day,
    this.now = DateTime.now,
  });
  final Store store;
  final DateTime day;
  final DateTime Function() now;
  @override
  State<DayReview> createState() => _DayReviewState();
}

class _DayReviewState extends State<DayReview> {
  int step = 0;
  late Future<(List<RowData>, List<RowData>)> data = load();
  Timer? totalsTick;
  bool finishing = false;

  Future<(List<RowData>, List<RowData>)> load() async =>
      (await widget.store.workRecords(), await widget.store.mileageRecords());

  void refresh() {
    if (!mounted) return;
    setState(() {
      data = load();
    });
  }

  Future<void> change(Future<bool> result) async {
    try {
      if (await result) refresh();
    } catch (error) {
      if (mounted) feedback(context, errorText(error));
    }
  }

  void reviewStep(int next) {
    totalsTick?.cancel();
    if (next == 2) {
      totalsTick = Timer.periodic(const Duration(seconds: 1), (_) {
        setState(() {});
      });
    }
    setState(() => step = next);
  }

  Future<void> complete(
    List<RowData> work,
    List<RowData> mileage,
    int now,
  ) async {
    if (finishing) return;
    setState(() => finishing = true);
    try {
      final result = await widget.store.markReviewed(
        widget.day,
        work,
        mileage,
        now: now,
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.pop(context);
      feedback(
        context,
        result.remaining == 0
            ? 'Daily review completed. Your total is updated.'
            : 'Review saved. Some entries still need time corrections.',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => finishing = false);
      refresh();
      feedback(context, errorText(error));
    }
  }

  @override
  void dispose() {
    totalsTick?.cancel();
    super.dispose();
  }

  Widget action(String title, Future<bool> Function() tap) => OutlinedButton(
    onPressed: finishing ? null : () => change(tap()),
    child: Text(title),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(practiceTitle(widget.store, 'Review My Day'))),
    body: FutureBuilder(
      future: data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Your records could not be opened.'));
        }
        if (!snapshot.hasData ||
            snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final (work, mileage) = snapshot.data!;
        final now = widget.now().millisecondsSinceEpoch;
        final day = widget.day;
        final store = widget.store;
        final rows = work.where((row) => appliesToDay(row, day, now)).toList();
        final pending = rows.where(needsTimeReview);
        final accepted = step == 2
            ? timeReadyToAccept(pending, now)
            : const <String, RowData>{};
        final totals = calculate(
          [for (final row in work) accepted[row['id']] ?? row],
          day,
          1,
          now,
        ).single;
        final includesOvernight = accepted.values.any((row) {
          final start = row['start_at'] as int?;
          final end = row['end_at'] as int?;
          final zone = row['zone'] as String;
          return start != null &&
              end != null &&
              (start < midnight(day, zone) ||
                  end > midnight(daysAfter(day, 1), zone));
        });
        final notes = rows.where(
          (row) =>
              row['kind'] == 'clock' &&
              !ongoing(row) &&
              (row['note'] as String).isEmpty,
        );
        final counts = ActivityTotals(rows);
        final trips = tripsBetween(mileage, day, day);
        return PageList(
          key: ValueKey(step),
          children: [
            Text(
              dayLabel(day),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            LinearProgressIndicator(value: (step + 1) / 3),
            if (step == 0) ...[
              const Text(
                'Check your working sessions and other work. Add anything you missed or open a session to add notes.',
              ),
              action('Add forgotten work', () => editWork(context, store, day)),
              action(
                'Add other work',
                () => editWork(context, store, day, kind: 'task'),
              ),
              for (final row in rows.where(
                (row) => !communication(row['kind'] as String),
              ))
                Card(
                  child: ListTile(
                    title: Text(workLabel(row)),
                    subtitle: Text(recordSummary(context, row)),
                    onTap: () => change(showRecord(context, store, row)),
                  ),
                ),
              if (notes.isNotEmpty)
                const Text(
                  'A session summary can help you explain your work later. Notes are optional.',
                ),
            ],
            if (step == 1) ...[
              const Text(
                'Check your texts, emails and calls. Tap an activity to add it or open a saved entry to check whether its time was already included.',
              ),
              for (final entry in communicationLabels.entries)
                action(
                  '${entry.value} • ${counts.counts[entry.key] ?? 0}',
                  () => editCommunication(
                    context,
                    store,
                    day,
                    entry.key,
                    onUndo: refresh,
                  ),
                ),
              action(
                'Phone calls • ${hours(counts.calls)}',
                () => editCommunication(context, store, day, 'call_in'),
              ),
              for (final row in rows.where(
                (row) => communication(row['kind'] as String),
              ))
                Card(
                  child: ListTile(
                    title: Text(workLabel(row)),
                    subtitle: Text(recordSummary(context, row)),
                    onTap: () => change(showRecord(context, store, row)),
                  ),
                ),
            ],
            if (step == 2) ...[
              Text(
                accepted.isEmpty
                    ? 'Check your totals. You can still change any records after completing this review.'
                    : 'Complete review accepts ${accepted.length == 1 ? '1 pending entry' : '${accepted.length} pending entries'}. The totals below show what will count.',
              ),
              if (accepted.values.any(
                (row) =>
                    row['start_at'] == null &&
                    row['classification'] == 'outside',
              ))
                const Text(
                  'Pending durations without an overlap adjustment count in full. Edit any that were already covered before accepting them.',
                ),
              if (includesOvernight)
                const Text(
                  'Accepting an overnight session credits its time to each date it covers.',
                ),
              ListTile(
                title: const Text('Actual working time'),
                trailing: Text(liveLabel(totals.actual)),
              ),
              ListTile(
                title: const Text('Additional estimated time'),
                trailing: Text(liveLabel(totals.estimated)),
              ),
              ListTile(
                title: const Text('Combined working time'),
                trailing: Text(liveLabel(totals.combined)),
              ),
              ListTile(
                title: const Text('Business mileage'),
                trailing: Text('${miles(mileageUnits(trips))} miles'),
              ),
              action(
                'Add a missed trip',
                () => editMileage(context, store, day),
              ),
              for (final trip in trips)
                action(
                  '${miles(trip['units'] as int)} miles • Review trip',
                  () => showTrip(context, store, trip),
                ),
              if (totals.review > 0)
                for (final row in pending.where(
                  (row) => !accepted.containsKey(row['id']),
                ))
                  Card(
                    child: ListTile(
                      title: Text(
                        'Correct times for ${workLabel(row).toLowerCase()}',
                      ),
                      subtitle: Text(recordSummary(context, row)),
                      onTap: finishing
                          ? null
                          : () => change(showRecord(context, store, row)),
                    ),
                  ),
              if (totals.active > 0)
                Text(
                  totals.active == 1
                      ? '1 timer is still running.'
                      : '${totals.active} timers are still running.',
                ),
            ],
            FilledButton(
              onPressed: finishing
                  ? null
                  : step < 2
                  ? () => reviewStep(step + 1)
                  : () => complete(work, mileage, now),
              child: Text(step < 2 ? 'Continue' : 'Complete review'),
            ),
            if (step > 0)
              OutlinedButton(
                onPressed: finishing ? null : () => reviewStep(step - 1),
                child: const Text('Back'),
              ),
          ],
        );
      },
    ),
  );
}
