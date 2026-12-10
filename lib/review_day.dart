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
  const DayReview({super.key, required this.store, required this.day});
  final Store store;
  final DateTime day;
  @override
  State<DayReview> createState() => _DayReviewState();
}

class _DayReviewState extends State<DayReview> {
  int step = 0;
  late Future<(List<RowData>, List<RowData>)> data = load();

  Future<(List<RowData>, List<RowData>)> load() async => (
    await widget.store.workRecords(),
    await widget.store.db.query('mileage', where: 'deleted = 0'),
  );

  Future<void> change(Future<bool> result) async {
    await result;
    if (mounted) setState(() => data = load());
  }

  Widget action(String title, Future<bool> Function() tap) =>
      OutlinedButton(onPressed: () => change(tap()), child: Text(title));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(practiceTitle(widget.store, 'Review My Day'))),
    body: FutureBuilder(
      future: data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Your records could not be opened.'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final (work, mileage) = snapshot.data!;
        final now = DateTime.now().millisecondsSinceEpoch;
        final day = widget.day;
        final store = widget.store;
        final rows = work.where((row) => appliesToDay(row, day, now)).toList();
        final totals = calculate(work, day, 1, now).single;
        final notes = rows.where(
          (row) =>
              row['kind'] == 'clock' &&
              !ongoing(row) &&
              (row['note'] as String).isEmpty,
        );
        final counts = ActivityTotals(rows);
        return PageList(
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
                  () => editCommunication(context, store, day, entry.key),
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
              const Text(
                'Check your totals. You can still change any records after completing this review.',
              ),
              ListTile(
                title: const Text('Actual working time'),
                trailing: Text(hours(totals.actual)),
              ),
              ListTile(
                title: const Text('Additional estimated time'),
                trailing: Text(hours(totals.estimated)),
              ),
              ListTile(
                title: const Text('Combined working time'),
                trailing: Text(hours(totals.combined)),
              ),
              ListTile(
                title: const Text('Business mileage'),
                trailing: Text(
                  '${miles(mileageUnits(tripsBetween(mileage, day, day)))} miles',
                ),
              ),
              action(
                'Add a missed trip',
                () => editMileage(context, store, day),
              ),
              for (final trip in tripsBetween(mileage, day, day))
                action(
                  '${miles(trip['units'] as int)} miles • Review trip',
                  () => showTrip(context, store, trip),
                ),
              if (totals.review > 0 || totals.active > 0)
                Text(
                  '${totals.review} entries need review. ${totals.active} timers are still running.',
                ),
            ],
            FilledButton(
              onPressed: () async {
                if (step < 2) {
                  setState(() => step++);
                } else {
                  await store.markReviewed(day, work, mileage);
                  if (context.mounted) {
                    Navigator.pop(context);
                    feedback(context, 'Daily review completed.');
                  }
                }
              },
              child: Text(step < 2 ? 'Continue' : 'Complete review'),
            ),
            if (step > 0)
              OutlinedButton(
                onPressed: () => setState(() => step--),
                child: const Text('Back'),
              ),
          ],
        );
      },
    ),
  );
}
