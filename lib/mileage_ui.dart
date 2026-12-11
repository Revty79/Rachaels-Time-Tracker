import 'package:flutter/material.dart';

import 'calendar.dart';
import 'job_ui.dart';
import 'main.dart' show PageList;
import 'mileage.dart';
import 'store.dart';
import 'work.dart';
import 'work_ui.dart';

Future<bool> editMileage(
  BuildContext context,
  Store store,
  DateTime day, {
  RowData? original,
}) async =>
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            MileageEditor(store: store, day: day, original: original),
      ),
    ) ??
    false;

class MileageEditor extends StatefulWidget {
  const MileageEditor({
    super.key,
    required this.store,
    required this.day,
    this.original,
  });
  final Store store;
  final DateTime day;
  final RowData? original;
  @override
  State<MileageEditor> createState() => _MileageEditorState();
}

class _MileageEditorState extends State<MileageEditor> {
  late DateTime day = widget.day;
  late bool odometer = widget.original?['start_units'] != null;
  late String distance = widget.original == null
      ? ''
      : miles(widget.original!['units'] as int);
  late String start = widget.original?['start_units'] == null
      ? ''
      : miles(widget.original!['start_units'] as int);
  late String end = widget.original?['end_units'] == null
      ? ''
      : miles(widget.original!['end_units'] as int);
  late String note = widget.original?['note'] as String? ?? '';
  String? error;
  bool busy = false;
  bool saved = false;

  String get preview {
    try {
      final difference =
          parseMiles(end, allowZero: true) - parseMiles(start, allowZero: true);
      return difference > 0 ? '${miles(difference)} miles' : '';
    } on FormatException {
      return '';
    }
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.store.saveMileage(
        day,
        units: odometer ? null : parseMiles(distance),
        from: odometer ? parseMiles(start, allowZero: true) : null,
        to: odometer ? parseMiles(end, allowZero: true) : null,
        note: note,
        original: widget.original,
      );
      if (!mounted) return;
      if (widget.original == null) {
        setState(() => saved = true);
      } else {
        Navigator.pop(context, true);
        feedback(context, 'Trip updated.');
      }
    } catch (exception) {
      if (mounted) setState(() => error = errorText(exception));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(String name, String value, ValueChanged<String> update) =>
      TextFormField(
        key: ValueKey(name),
        initialValue: value,
        onChanged: (text) => setState(() => update(text)),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: name),
      );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saved,
    onPopInvokedWithResult: (popped, _) {
      if (saved && !popped) Navigator.pop(context, true);
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          practiceTitle(
            widget.store,
            widget.original == null ? 'Business mileage' : 'Correct mileage',
          ),
        ),
      ),
      body: PageList(
        children: [
          if (saved) ...[
            Text(
              'Trip saved',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const Text(
              'Your mileage is saved. If you also worked while traveling, you can record that time separately.',
            ),
            FilledButton.tonal(
              onPressed: () async {
                await editWork(
                  context,
                  widget.store,
                  day,
                  initialCategory: 'Work-related travel',
                );
              },
              child: const Text('Add travel time'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Done'),
            ),
          ] else ...[
            const Text(
              'Enter miles you drove for work, or enter the two odometer readings. Your employer calculates reimbursement.',
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(dayLabel(day)),
              onPressed: () async {
                final selected = await pickDay(context, day);
                if (selected != null && mounted) {
                  setState(() => day = civil(selected));
                }
              },
            ),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Quick entry')),
                ButtonSegment(value: true, label: Text('Odometer')),
              ],
              selected: {odometer},
              onSelectionChanged: (value) =>
                  setState(() => odometer = value.single),
            ),
            if (odometer) ...[
              field('Starting odometer', start, (text) => start = text),
              field('Ending odometer', end, (text) => end = text),
              if (preview.isNotEmpty) Text('Trip distance • $preview'),
            ] else
              field(
                'Miles driven for work',
                distance,
                (text) => distance = text,
              ),
            noteField(
              label: 'Business purpose or work note (optional)',
              initial: note,
              onChanged: (value) => note = value,
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            FilledButton(
              onPressed: busy ? null : save,
              child: const Text('Save mileage'),
            ),
          ],
        ],
      ),
    ),
  );
}

Future<bool> showTrip(BuildContext context, Store store, RowData trip) async {
  var changed = false;
  var record = trip;
  final day = DateTime.parse('${trip['local_day']}T00:00:00Z');
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => PageList(
        children: [
          Text(
            '${miles(trip['units'] as int)} miles',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(dayLabel(day)),
          if ((trip['note'] as String).isNotEmpty) Text(trip['note'] as String),
          JobAssignment(
            store: store,
            table: 'mileage',
            record: record,
            onSaved: (current) {
              changed = true;
              update(() => record = current);
            },
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, 'edit'),
            child: const Text('Correct mileage'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'remove'),
            child: const Text('Remove trip'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted) return changed;
  if (action == 'edit') {
    final edited = await editMileage(context, store, day, original: record);
    return edited || changed;
  }
  if (action != 'remove' ||
      !await confirm(
        context,
        'Remove this trip?',
        'The trip will leave your totals. Its correction history stays saved.',
        'Remove',
      )) {
    return changed;
  }
  await store.removeRecord('mileage', record);
  if (context.mounted) feedback(context, 'Trip removed.');
  return true;
}

class MileageHistory extends StatefulWidget {
  const MileageHistory({
    super.key,
    required this.store,
    required this.settings,
    required this.day,
  });
  final Store store;
  final Preferences settings;
  final DateTime day;
  @override
  State<MileageHistory> createState() => _MileageHistoryState();
}

class _MileageHistoryState extends State<MileageHistory> {
  late DateTime day = widget.day;
  late Future<List<RowData>> rows = widget.store.mileageRecords();
  int window = 0;
  void reload() => setState(() => rows = widget.store.mileageRecords());

  @override
  Widget build(BuildContext context) {
    final week = weekStart(day, widget.settings.workweek);
    final period = widget.settings.payPeriodFor(day);
    final (from, to) = switch (window) {
      1 => (week, daysAfter(week, 6)),
      2 => (period.first, period.last),
      3 => (
        DateTime.utc(day.year, day.month),
        DateTime.utc(day.year, day.month + 1, 0),
      ),
      _ => (day, day),
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(practiceTitle(widget.store, 'Mileage history')),
      ),
      body: FutureBuilder(
        future: rows,
        builder: (context, snapshot) {
          final trips = tripsBetween(snapshot.data ?? [], from, to);
          return PageList(
            children: [
              const Text(
                'Choose a date and a range to review your business trips.',
              ),
              OutlinedButton(
                onPressed: () async {
                  final selected = await pickDay(context, day);
                  if (selected != null && mounted) {
                    setState(() => day = civil(selected));
                  }
                },
                child: Text(dayLabel(day)),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final entry in [
                    'Day',
                    'Week',
                    'Pay period',
                    'Month',
                  ].asMap().entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: window == entry.key,
                      onSelected: (_) => setState(() => window = entry.key),
                    ),
                ],
              ),
              Text(
                '${dayLabel(from)} – ${dayLabel(to)} • ${miles(mileageUnits(trips))} miles',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              FilledButton.tonal(
                onPressed: () async {
                  await editMileage(context, widget.store, day);
                  if (mounted) reload();
                },
                child: const Text('Add a trip'),
              ),
              if (snapshot.hasError)
                const Text('Trips could not be opened.')
              else if (trips.isEmpty)
                const Text('No trips in this date range.'),
              for (final trip in trips)
                Card(
                  child: ListTile(
                    title: Text('${miles(trip['units'] as int)} miles'),
                    subtitle: Text('${trip['local_day']} ${trip['note']}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      if (await showTrip(context, widget.store, trip) &&
                          mounted) {
                        reload();
                      }
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
