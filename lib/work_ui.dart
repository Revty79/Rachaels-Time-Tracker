import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'calendar.dart';
import 'payroll_ui.dart';
import 'dashboard.dart';
import 'activities.dart';
import 'activity_ui.dart';
import 'guidance.dart';
import 'main.dart' show PageList;
import 'mileage.dart';
import 'mileage_ui.dart';
import 'review_day.dart';
import 'store.dart';
import 'work.dart';

String practiceTitle(Store store, String title) =>
    store.practice ? 'Practice • $title' : title;

Future<int?> pickRecordedTime(
  BuildContext context,
  DateTime day,
  int instant,
  String zone,
) async {
  final date = await pickDay(context, day);
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(localAt(instant, zone)),
  );
  if (time == null || !context.mounted) return null;
  final matches = wallInstants(date, time.hour, time.minute, zone);
  if (matches.isEmpty) {
    feedback(
      context,
      'That time was skipped when the clocks changed. Choose another time.',
    );
    return null;
  }
  if (matches.length == 1) return matches.single;
  return showDialog<int>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('This time happened twice'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, matches.first),
          child: const Text('First occurrence'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, matches.last),
          child: const Text('Second occurrence'),
        ),
      ],
    ),
  );
}

Future<DateTime?> pickDay(BuildContext context, DateTime day) => showDatePicker(
  context: context,
  initialDate: day,
  firstDate: DateTime(2000),
  lastDate: DateTime(2100),
);

String? payPeriodError(PayPeriod period) {
  if (period.dayCount < 1) {
    return 'The end date must be on or after the begin date.';
  }
  if (period.dayCount > maxPayPeriodDays) {
    return 'Choose a pay period of up to $maxPayPeriodDays days.';
  }
  return null;
}

class PayPeriodDateFields extends StatelessWidget {
  const PayPeriodDateFields({
    super.key,
    required this.period,
    required this.onChanged,
  });
  final PayPeriod period;
  final ValueChanged<PayPeriod> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OutlinedButton.icon(
        icon: const Icon(Icons.calendar_today_outlined),
        label: Text('Pay period begins ${fullDate(period.first)}'),
        onPressed: () async {
          final date = await pickDay(context, period.first);
          if (date != null && context.mounted) {
            onChanged((first: civil(date), last: period.last));
          }
        },
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        icon: const Icon(Icons.calendar_today_outlined),
        label: Text('Pay period ends ${fullDate(period.last)}'),
        onPressed: () async {
          final date = await pickDay(context, period.last);
          if (date != null && context.mounted) {
            onChanged((first: period.first, last: civil(date)));
          }
        },
      ),
    ],
  );
}

void feedback(BuildContext context, String message, {SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), action: action));
}

String errorText(Object error) => error is FormatException
    ? error.message
    : 'That change could not be saved. Try again.';

Widget noteField({
  required String label,
  required String initial,
  required ValueChanged<String> onChanged,
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    TextFormField(
      key: ValueKey(label),
      initialValue: initial,
      onChanged: onChanged,
      keyboardType: TextInputType.multiline,
      textCapitalization: TextCapitalization.sentences,
      minLines: 2,
      maxLines: 5,
      maxLength: 1200,
      decoration: InputDecoration(labelText: label, alignLabelWithHint: true),
    ),
    // Keep the privacy reminder clear of the character counter at large text sizes.
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Builder(
        builder: (context) =>
            Text(noteReminder, style: Theme.of(context).textTheme.bodySmall),
      ),
    ),
  ],
);

Future<bool> confirm(
  BuildContext context,
  String title,
  String body,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class WorkHome extends StatefulWidget {
  const WorkHome({
    super.key,
    required this.store,
    required this.settings,
    required this.openReports,
    required this.openSchedule,
    this.configure,
    this.now = DateTime.now,
  });
  final Store store;
  final Preferences settings;
  final VoidCallback openReports;
  final VoidCallback openSchedule;
  final VoidCallback? configure;
  final DateTime Function() now;

  @override
  State<WorkHome> createState() => WorkHomeState();
}

class WorkHomeState extends State<WorkHome> {
  late Future<List<RowData>> records = widget.store.workRecords();
  late DateTime loadedDay = civil(widget.now());
  late Future<DashboardData> dashboard = DashboardData.load(
    widget.store,
    loadedDay,
  );
  bool hasRunningTimer = false;
  late final Timer tick;
  late final AppLifecycleListener lifecycle;
  RowData? lastClockOut;
  String summary = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onResume: refresh);
    tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final day = civil(widget.now());
      if (day != loadedDay) {
        refresh();
      } else if (hasRunningTimer) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    tick.cancel();
    lifecycle.dispose();
    super.dispose();
  }

  void refresh() {
    if (!mounted) return;
    setState(() {
      loadedDay = civil(widget.now());
      records = widget.store.workRecords();
      dashboard = DashboardData.load(widget.store, loadedDay);
    });
  }

  Future<void> toggle(bool active) async {
    setState(() => busy = true);
    try {
      final now = await Moment.now();
      if (active) {
        final id = await widget.store.clockOut(now);
        lastClockOut = await widget.store.recordById('work', id);
        summary = lastClockOut!['note'] as String;
      } else {
        await widget.store.clockIn(now);
        lastClockOut = null;
      }
      if (mounted) {
        refresh();
        feedback(
          context,
          !active
              ? 'Clocked in. Your time is being recorded.'
              : needsTimeReview(lastClockOut!)
              ? 'Clocked out. Review this session before it can count.'
              : 'Clocked out. Your session is saved.',
        );
      }
    } catch (error) {
      if (mounted) feedback(context, errorText(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _reviewTime(DateTime day, List<RowData> rows, int now) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => DashboardRecords(
          store: widget.store,
          title: 'Time entries to review',
          day: day,
          records: rows
              .where(
                (row) => needsTimeReview(row) && appliesToDay(row, day, now),
              )
              .toList(),
          mileage: false,
          reviewOnly: true,
        ),
      ),
    );
    refresh();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<RowData>>(
    future: records,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Center(child: Text('Work records could not be opened.'));
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final rows = snapshot.data!;
      hasRunningTimer = rows.any(ongoing);
      final local = widget.now();
      final day = civil(local);
      final now = local.millisecondsSinceEpoch;
      final active = rows
          .where((row) => row['kind'] == 'clock' && ongoing(row))
          .firstOrNull;
      final elapsed = active == null
          ? 0
          : ((now - (active['start_at'] as int)) ~/ 1000).clamp(0, 864000000);
      final started = active == null
          ? null
          : localAt(active['start_at'] as int, active['zone'] as String);
      final checkOpenSession =
          started != null &&
          (civil(started).isBefore(day) || elapsed >= longSessionMs ~/ 1000);
      final daily = calculate(rows, day, 1, now).single;
      final theme = Theme.of(context);
      return PageList(
        children: [
          Text(
            DateFormat('EEEE, MMMM d').format(local),
            style: theme.textTheme.bodyLarge,
          ),
          Card(
            color: theme.colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Timeclock', style: theme.textTheme.titleLarge),
                  Text(
                    active != null
                        ? 'Clocked in • Current session ${liveLabel(elapsed)}'
                        : 'Clocked out',
                  ),
                  if (started != null)
                    Text(
                      'Started ${dayLabel(started)}, ${TimeOfDay.fromDateTime(started).format(context)}',
                    ),
                  if (checkOpenSession)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Session still open. If you already finished, enter the time you stopped.',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  GuidedTarget(
                    'clock',
                    child: FilledButton.icon(
                      onPressed: busy ? null : () => toggle(active != null),
                      icon: Icon(
                        active == null ? Icons.play_arrow : Icons.stop,
                      ),
                      label: Text(active == null ? 'Clock In' : 'Clock Out'),
                    ),
                  ),
                  if (active != null)
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: () async {
                            final startDay = DateTime.parse(
                              '${active['local_day']}T00:00:00Z',
                            );
                            if (await editWork(
                              context,
                              widget.store,
                              startDay,
                              original: active,
                            )) {
                              refresh();
                            }
                          },
                          icon: const Icon(Icons.schedule),
                          label: const Text('Edit open session'),
                        ),
                        TextButton.icon(
                          onPressed: () async {
                            if (await editNotes(
                              context,
                              widget.store,
                              active,
                            )) {
                              refresh();
                            }
                          },
                          icon: const Icon(Icons.edit_note),
                          label: const Text('Add a clock-in note'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    onTap: () async {
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            appBar: AppBar(
                              title: Text(practiceTitle(widget.store, 'Today')),
                            ),
                            body: WorkHistory(
                              store: widget.store,
                              settings: widget.settings,
                            ),
                          ),
                        ),
                      );
                      refresh();
                    },
                    child: Text(
                      'Today’s hours',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  Text(
                    liveLabel(daily.combined),
                    style: theme.textTheme.displaySmall,
                  ),
                  if (daily.estimated > 0)
                    Text(
                      '${liveLabel(daily.actual)} recorded • ${liveLabel(daily.estimated)} estimated',
                    ),
                  if (daily.review > 0)
                    TextButton.icon(
                      onPressed: () => _reviewTime(day, rows, now),
                      icon: const Icon(Icons.info_outline),
                      label: Text(
                        daily.review == 1
                            ? 'Review 1 entry excluded from today’s total'
                            : 'Review ${daily.review} entries excluded from today’s total',
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (lastClockOut case final record?
              when rows.any(
                (row) =>
                    row['id'] == record['id'] &&
                    row['updated_at'] == record['updated_at'],
              )) ...[
            Text('Work summary (optional)', style: theme.textTheme.titleLarge),
            const Text(
              'Your time is saved. Add a summary now or find this session later in History.',
            ),
            GuidedTarget(
              'summary',
              child: noteField(
                label: 'Session summary',
                initial: summary,
                onChanged: (value) => summary = value,
              ),
            ),
            Wrap(
              spacing: 12,
              children: [
                FilledButton.tonal(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() => busy = true);
                          try {
                            await widget.store.saveNotes(record, {
                              'note': summary.trim(),
                            });
                            if (context.mounted) {
                              setState(() => lastClockOut = null);
                              refresh();
                              feedback(context, 'Summary saved.');
                            }
                          } catch (error) {
                            if (context.mounted) {
                              feedback(context, errorText(error));
                            }
                          } finally {
                            if (mounted) setState(() => busy = false);
                          }
                        },
                  child: const Text('Save summary'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() => lastClockOut = null),
                  child: const Text('Skip'),
                ),
              ],
            ),
          ],
          PeriodSummary(
            store: widget.store,
            settings: widget.settings,
            day: day,
            now: now,
            source: dashboard,
            work: rows,
            refresh: refresh,
            openReports: widget.openReports,
            configure: widget.configure,
          ),
          QuickActivities(
            store: widget.store,
            day: day,
            refresh: () {
              if (mounted) refresh();
            },
            extra: GuidedTarget(
              'mileage',
              child: OutlinedButton.icon(
                onPressed: () async {
                  await editMileage(context, widget.store, day);
                  refresh();
                },
                icon: const Icon(Icons.directions_car_outlined),
                label: const Text('Mileage'),
              ),
            ),
          ),
          GuidedTarget(
            'forgotten',
            child: FilledButton.tonalIcon(
              onPressed: () async {
                if (await editWork(context, widget.store, day) && mounted) {
                  refresh();
                }
              },
              icon: const Icon(Icons.add),
              label: const Text('Add forgotten work'),
            ),
          ),
          DashboardDetails(
            store: widget.store,
            settings: widget.settings,
            day: day,
            work: rows,
            now: now,
            source: dashboard,
            refresh: refresh,
            openSchedule: widget.openSchedule,
            openReports: widget.openReports,
          ),
        ],
      );
    },
  );
}

String liveLabel(int seconds) => [
  seconds ~/ 3600,
  (seconds ~/ 60) % 60,
  seconds % 60,
].map((number) => number.toString().padLeft(2, '0')).join(':');

class WorkHistory extends StatefulWidget {
  const WorkHistory({
    super.key,
    required this.store,
    required this.settings,
    this.initialMode = 0,
    this.initialFilter,
    this.initialDay,
  });
  final int initialMode;
  final String? initialFilter;
  final DateTime? initialDay;
  final Store store;
  final Preferences settings;
  @override
  State<WorkHistory> createState() => _WorkHistoryState();
}

class _WorkHistoryState extends State<WorkHistory> with PayrollDayWatcher {
  @override
  void dayChanged(DateTime before, DateTime after) {
    if (widget.initialDay == null && day == before) day = after;
    if (selected == widget.settings.payPeriodFor(before)) selected = null;
    refresh();
  }

  late DateTime day = widget.initialDay ?? civil(DateTime.now());
  late int mode = widget.initialMode;
  late String? filter = widget.initialFilter;
  PayPeriod? selected;
  bool matches(RowData r) => switch (filter) {
    'Mileage' => false,
    'Accepted' => reviewState(r) == 'accepted',
    'Needs review' => needsTimeReview(r),
    'Active timers' => ongoing(r),
    'Work sessions' => r['kind'] == 'clock',
    'Communications' =>
      communicationLabels.containsKey(r['kind']) ||
          (r['kind'] as String).startsWith('call'),
    'Other work' => r['kind'] == 'manual' || r['kind'] == 'task',
    _ => true,
  };

  bool get showMiles =>
      filter == null || filter == 'Mileage' || filter == 'Outside schedule';
  Widget get controls => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      GuidedTarget(
        'period_history',
        child: Wrap(
          spacing: 6,
          children: [
            for (final (index, name) in [
              'Today',
              'Pay period',
              'All history',
            ].indexed)
              ChoiceChip(
                label: Text(name),
                selected:
                    mode == index &&
                    (index != 0 || day == civil(DateTime.now())),
                showCheckmark: false,
                onSelected: (_) => setState(() {
                  mode = index;
                  day = civil(DateTime.now());
                  selected = null;
                  filter = null;
                }),
              ),
          ],
        ),
      ),
      DropdownButtonFormField<String>(
        key: ValueKey(filter),
        initialValue: filter ?? 'All entries',
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Filter records',
          isDense: true,
        ),
        items: [
          for (final item in [
            'All entries',
            'Accepted',
            'Needs review',
            'Work sessions',
            'Communications',
            'Other work',
            'Mileage',
            'Active timers',
            if (mode == 2) 'Outside schedule',
          ])
            DropdownMenuItem(value: item, child: Text(item)),
        ],
        onChanged: (value) =>
            setState(() => filter = value == 'All entries' ? null : value),
      ),
    ],
  );

  Widget overview(List<RowData> rows, int now) => FutureBuilder(
    future: trips,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Center(child: Text('Trips could not be loaded.'));
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final allTrips = snapshot.data!;
      final period = selected ?? widget.settings.payPeriodFor(DateTime.now());
      final matching = activityDates(
        rows.where(matches).toList(),
        showMiles ? allTrips : [],
        now,
      );
      final dates = mode == 1
          ? (period == null
                ? <DateTime>[]
                : datesOf(period)
                      .where((d) => filter == null || matching.contains(d))
                      .toList())
          : (matching
                .where(
                  (d) =>
                      filter != 'Outside schedule' ||
                      widget.settings.payPeriodFor(d) == null,
                )
                .toList()
              ..sort((a, b) => b.compareTo(a)));
      return PageList(
        children: [
          controls,
          if (mode == 1)
            PeriodNavigation(
              settings: widget.settings,
              period: period,
              choose: (p) => setState(() => selected = p),
              extra: matching
                  .map(widget.settings.payPeriodFor)
                  .whereType<PayPeriod>()
                  .toSet(),
            ),
          if (filter != null)
            const Text('Matching dates show full daily totals.'),
          if (dates.isEmpty) const Text('No matching dates.'),
          for (final date in dates)
            Builder(
              builder: (context) {
                final totals = calculate(rows, date, 1, now).single;
                final units = mileageUnits(tripsBetween(allTrips, date, date));
                final status = totals.review > 0
                    ? '${totals.review} need review'
                    : totals.active > 0
                    ? 'Active timer'
                    : matching.contains(date)
                    ? 'Accepted'
                    : 'No entries';
                return Card(
                  child: ListTile(
                    title: Text('${dayLabel(date)}, ${date.year}'),
                    subtitle: Text(
                      '${liveLabel(totals.actual)} recorded  +  ${liveLabel(totals.estimated)} additional\n${liveLabel(totals.combined)} total  ·  ${miles(units)} mi\n$status',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            appBar: AppBar(
                              title: Text(
                                practiceTitle(widget.store, fullDate(date)),
                              ),
                            ),
                            body: WorkHistory(
                              store: widget.store,
                              settings: widget.settings,
                              initialDay: date,
                              initialFilter: filter == 'Outside schedule'
                                  ? null
                                  : filter,
                            ),
                          ),
                        ),
                      );
                      if (mounted) refresh();
                    },
                  ),
                );
              },
            ),
        ],
      );
    },
  );
  late Future<List<RowData>> records = widget.store.workRecords();
  late Future<List<RowData>> trips = widget.store.mileageRecords();

  void refresh() => setState(() {
    records = widget.store.workRecords();
    trips = widget.store.mileageRecords();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<List<RowData>>(
    future: records,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Center(child: Text('Work history could not be opened.'));
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final rows = snapshot.data!;
      if (mode != 0) return overview(rows, now);
      final dayRows = rows
          .where((row) => matches(row) && appliesToDay(row, day, now))
          .toList();
      final totals = calculate(rows, day, 1, now).single;
      return PageList(
        children: [
          controls,
          if (day.isBefore(civil(DateTime.now())))
            Text('Historical records · ${fullDate(day)}'),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous day',
                onPressed: () => setState(() => day = daysAfter(day, -1)),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final chosen = await pickDay(context, day);
                    if (chosen != null && mounted) {
                      setState(() => day = civil(chosen));
                    }
                  },
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(dayLabel(day)),
                ),
              ),
              IconButton(
                tooltip: 'Next day',
                onPressed: () => setState(() => day = daysAfter(day, 1)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Card(
            child: ListTile(
              title: const Text('Actual working time'),
              trailing: Text(hours(totals.actual)),
            ),
          ),
          ListTile(
            title: const Text('Additional estimated time'),
            trailing: Text(hours(totals.estimated)),
          ),
          ListTile(
            title: const Text('Combined working time'),
            trailing: Text(hours(totals.combined)),
          ),
          if (totals.review > 0 || totals.active > 0)
            Text(
              '${totals.review} need review • ${totals.active} still running',
            ),
          FilledButton.tonalIcon(
            onPressed: () async {
              await reviewDay(context, widget.store, day);
              if (mounted) refresh();
            },
            icon: const Icon(Icons.checklist),
            label: const Text('Review this day'),
          ),
          FilledButton.tonalIcon(
            onPressed: () async {
              if (await editWork(context, widget.store, day) && mounted) {
                refresh();
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('Add forgotten work'),
          ),
          ExpansionTile(
            title: const Text('Add another activity for this day'),
            children: [
              for (final option in const {
                'text_in': 'Texts',
                'call_in': 'Phone call',
                'email_in': 'Email',
              }.entries)
                ListTile(
                  title: Text(option.value),
                  onTap: () async {
                    if (await editCommunication(
                          context,
                          widget.store,
                          day,
                          option.key,
                          onUndo: () {
                            if (mounted) refresh();
                          },
                        ) &&
                        mounted) {
                      refresh();
                    }
                  },
                ),
              ListTile(
                title: const Text('Completed task'),
                onTap: () async {
                  if (await editWork(
                        context,
                        widget.store,
                        day,
                        kind: 'task',
                      ) &&
                      mounted) {
                    refresh();
                  }
                },
              ),
            ],
          ),
          if (showMiles)
            FutureBuilder(
              future: trips,
              builder: (context, snapshot) {
                final today = tripsBetween(snapshot.data ?? [], day, day);
                return Card(
                  child: Column(
                    children: [
                      ListTile(
                        title: const Text('Business mileage'),
                        trailing: Text('${miles(mileageUnits(today))} miles'),
                        onTap: () async {
                          await Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => MileageHistory(
                                store: widget.store,
                                settings: widget.settings,
                                day: day,
                              ),
                            ),
                          );
                          if (mounted) refresh();
                        },
                      ),
                      for (final trip in today)
                        ListTile(
                          title: Text('${miles(trip['units'] as int)} miles'),
                          subtitle: Text(trip['note'] as String),
                          onTap: () async {
                            if (await showTrip(context, widget.store, trip) &&
                                mounted) {
                              refresh();
                            }
                          },
                        ),
                      TextButton(
                        onPressed: () async {
                          await editMileage(context, widget.store, day);
                          if (mounted) refresh();
                        },
                        child: const Text('Add a trip'),
                      ),
                    ],
                  ),
                );
              },
            ),
          if (dayRows.isEmpty && filter != 'Mileage')
            const Text('No matching work for this day.'),
          for (final (index, row) in dayRows.indexed)
            GuidedTarget(
              index == 0 ? 'history_records' : 'other_record',
              child: Card(
                child: ListTile(
                  title: Text(workLabel(row)),
                  subtitle: Text(recordSummary(context, row)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    if (await showRecord(context, widget.store, row) &&
                        mounted) {
                      refresh();
                    }
                  },
                ),
              ),
            ),
        ],
      );
    },
  );
}

String recordSummary(BuildContext context, RowData row) {
  final from = row['start_at'] as int?;
  final end = row['end_at'] as int?;
  final zone = row['zone'] as String;
  String label(int instant, String zone) {
    final time = localAt(instant, zone);
    return '${dayLabel(time)}, ${TimeOfDay.fromDateTime(time).format(context)}';
  }

  final summary = from == null
      ? hours(row['seconds'] as int? ?? 0)
      : '${label(from, zone)} – ${end == null ? 'In progress' : label(end, row['end_zone'] as String? ?? zone)}';
  return [
    summary,
    if (!ongoing(row)) reviewLabel(row),
    if (needsTimeReview(row) && row['issue'] != null) row['issue'] as String,
    if (row['classification'] != 'review' &&
        classifications.containsKey(row['classification']))
      classifications[row['classification']]!,
    if ((row['note'] as String).isNotEmpty) row['note'] as String,
  ].join('\n');
}

Future<bool> showRecord(BuildContext context, Store store, RowData row) async {
  if (!activeWork(row)) return false;
  var changed = false;
  var record = row;
  var saving = false;
  Future<void> resolve(BuildContext sheet, bool pending) async {
    if (saving) return;
    saving = true;
    try {
      await store.setNeedsReview(record, pending);
      changed = true;
      if (sheet.mounted) Navigator.pop(sheet);
    } catch (error) {
      if (sheet.mounted && context.mounted) {
        Navigator.pop(sheet);
        feedback(context, errorText(error));
      }
    } finally {
      saving = false;
    }
  }

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .76,
        child: PageList(
          children: [
            Text(
              workLabel(record),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(recordSummary(context, record)),
            for (final entry in {
              'start_note': 'Clock-in note',
              'end_note': 'Clock-out note',
            }.entries)
              if ((record[entry.key] as String? ?? '').isNotEmpty)
                Text('${entry.value}\n${record[entry.key]}'),
            if (!ongoing(record) && needsTimeReview(record)) ...[
              if (record['classification'] == 'review' &&
                  record['start_at'] == null &&
                  record['extra_seconds'] == null)
                const Text(
                  'Accept counts the full duration. Use Edit if some time was already included.',
                ),
              FilledButton(
                onPressed: () => resolve(context, false),
                child: const Text('Accept'),
              ),
            ],
            if (ongoing(record))
              FilledButton.tonal(
                onPressed: () async {
                  try {
                    final moment = await Moment.now();
                    if (record['kind'] == 'clock') {
                      if ((await store.activeClock())?['id'] != record['id']) {
                        throw const FormatException(
                          'This timer has already stopped.',
                        );
                      }
                      await store.clockOut(moment);
                    } else {
                      if ((await store.activeTask())?['id'] != record['id']) {
                        throw const FormatException(
                          'This timer has already stopped.',
                        );
                      }
                      await store.stopTask(moment);
                    }
                    changed = true;
                    if (context.mounted) {
                      Navigator.pop(context);
                      feedback(context, 'Work timer stopped.');
                    }
                  } catch (error) {
                    if (context.mounted) feedback(context, errorText(error));
                  }
                },
                child: Text(
                  record['kind'] == 'clock' ? 'Clock Out' : 'Stop task timer',
                ),
              ),
            FilledButton.tonal(
              onPressed: () async {
                final day = DateTime.parse('${record['local_day']}T00:00:00Z');
                final kind = record['kind'] as String;
                final pending = communication(kind)
                    ? editCommunication(
                        context,
                        store,
                        day,
                        kind,
                        original: record,
                      )
                    : editWork(context, store, day, original: record);
                if (await pending && context.mounted) {
                  changed = true;
                  Navigator.pop(context);
                }
              },
              child: const Text('Edit'),
            ),
            if (!ongoing(record) && !needsTimeReview(record))
              FilledButton.tonal(
                onPressed: () => resolve(context, true),
                child: const Text('Needs review'),
              ),
            if (!ongoing(record))
              TextButton(
                onPressed: () async {
                  if (!await confirm(
                    context,
                    'Delete this entry?',
                    'It will leave your totals. The original stays in the correction history.',
                    'Delete',
                  )) {
                    return;
                  }
                  try {
                    await store.removeRecord('work', record);
                    changed = true;
                    if (context.mounted) {
                      Navigator.pop(context);
                      feedback(context, 'Entry removed.');
                    }
                  } catch (error) {
                    if (context.mounted) feedback(context, errorText(error));
                  }
                },
                child: const Text('Delete'),
              ),
            FilledButton.tonal(
              onPressed: () async {
                final saved = await editNotes(context, store, record);
                if (saved && context.mounted) {
                  final current = await store.recordById(
                    'work',
                    record['id'] as String,
                  );
                  changed = true;
                  if (context.mounted) update(() => record = current);
                }
              },
              child: const Text('Edit notes'),
            ),

            FutureBuilder(
              future: store.correctionHistory(record['id'] as String),
              builder: (context, result) =>
                  Text('${result.data?.length ?? 0} saved corrections'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    ),
  );
  return changed;
}

Future<bool> editNotes(BuildContext context, Store store, RowData row) async =>
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _NoteEditor(store: store, row: row),
      ),
    ) ??
    false;

class _NoteEditor extends StatefulWidget {
  const _NoteEditor({required this.store, required this.row});
  final Store store;
  final RowData row;
  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final fields = {
    if (widget.row['kind'] == 'clock') 'start_note': 'Clock-in note',
    if (widget.row['kind'] == 'clock' && !ongoing(widget.row))
      'end_note': 'Clock-out note',
    if (!ongoing(widget.row) || widget.row['kind'] != 'clock')
      'note': widget.row['kind'] == 'clock' ? 'Session summary' : 'Work note',
  };
  late final draft = {
    for (final name in fields.keys) name: widget.row[name] as String? ?? '',
  };
  late final Future<List<String>> descriptions = widget.store.descriptions();
  bool busy = false;
  int textRevision = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(practiceTitle(widget.store, 'Work notes'))),
    body: PageList(
      children: [
        const Text(
          'Add details you may need to explain your work later. You can use the microphone on your phone keyboard if available.',
        ),
        if (draft.containsKey('note'))
          FutureBuilder(
            future: descriptions,
            builder: (context, snapshot) {
              final samples = snapshot.data ?? [];
              if (samples.isEmpty) return const SizedBox.shrink();
              return DropdownMenu<String>(
                label: const Text('Insert a saved description'),
                expandedInsets: EdgeInsets.zero,
                dropdownMenuEntries: [
                  for (final sample in samples)
                    DropdownMenuEntry(value: sample, label: sample),
                ],
                onSelected: (value) {
                  if (value != null) {
                    setState(() {
                      draft['note'] = [
                        if (draft['note']!.isNotEmpty) draft['note'],
                        value,
                      ].join('\n');
                      textRevision++;
                    });
                  }
                },
              );
            },
          ),
        for (final entry in fields.entries)
          KeyedSubtree(
            key: ValueKey('${entry.key}-$textRevision'),
            child: noteField(
              label: entry.value,
              initial: draft[entry.key]!,
              onChanged: (value) => draft[entry.key] = value,
            ),
          ),
        FilledButton(
          onPressed: busy
              ? null
              : () async {
                  setState(() => busy = true);
                  try {
                    if (draft.values.any((note) => note.length > 1200)) {
                      throw const FormatException(
                        'Keep each note under 1,200 characters.',
                      );
                    }
                    await widget.store.saveNotes(
                      widget.row,
                      draft.map((name, value) => MapEntry(name, value.trim())),
                    );
                    if (context.mounted) {
                      Navigator.pop(context, true);
                      feedback(context, 'Notes saved.');
                    }
                  } catch (error) {
                    if (context.mounted) feedback(context, errorText(error));
                  } finally {
                    if (mounted) setState(() => busy = false);
                  }
                },
          child: const Text('Save notes'),
        ),
      ],
    ),
  );
}

Future<bool> editWork(
  BuildContext context,
  Store store,
  DateTime day, {
  RowData? original,
  String kind = 'manual',
  String initialCategory = 'Other work',
}) async {
  final now = await Moment.now();
  if (!context.mounted) return false;
  return await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => WorkEditor(
            store: store,
            day: day,
            now: now,
            original: original,
            kind: kind,
            initialCategory: initialCategory,
          ),
        ),
      ) ??
      false;
}

class WorkEditor extends StatefulWidget {
  const WorkEditor({
    super.key,
    required this.store,
    required this.day,
    required this.now,
    this.original,
    this.kind = 'manual',
    this.initialCategory = 'Other work',
  });
  final Store store;
  final DateTime day;
  final Moment now;
  final RowData? original;
  final String kind;
  final String initialCategory;
  @override
  State<WorkEditor> createState() => _WorkEditorState();
}

class _WorkEditorState extends State<WorkEditor> {
  late final String kind = widget.original?['kind'] as String? ?? widget.kind;
  late final bool editingOpen =
      widget.original != null && ongoing(widget.original!);
  late final String zone =
      widget.original?['zone'] as String? ?? widget.now.zone;
  late final String endZone = widget.original?['end_zone'] as String? ?? zone;
  late DateTime day = widget.day;
  late DateTime endDay = switch (widget.original?['end_at']) {
    final int end => civil(localAt(end, endZone)),
    _ => editingOpen ? civil(localAt(widget.now.at, endZone)) : day,
  };
  late int? from = widget.original?['start_at'] as int?;
  late int? to = widget.original?['end_at'] as int?;
  late bool interval = from != null;
  late String category =
      widget.original?['category'] as String? ?? widget.initialCategory;
  late String classification = durationChoice(widget.original);
  late bool timedPending =
      widget.original != null && needsTimeReview(widget.original!);
  late String minutes = _minutes(widget.original?['seconds'] as int?);
  late String extra = _minutes(widget.original?['extra_seconds'] as int?);
  late String note = widget.original?['note'] as String? ?? '';
  late Future<List<String>> categories = widget.store.categoryLabels();
  late Future<List<String>> descriptions = widget.store.descriptions();
  int noteRevision = 0;
  bool busy = false;
  String? error;

  String _minutes(int? seconds) => seconds == null
      ? ''
      : (seconds % 60 == 0
            ? '${seconds ~/ 60}'
            : (seconds / 60).toStringAsFixed(6));

  Future<void> chooseTime(bool start) async {
    final existing = start ? from : to;
    final selectedZone = start ? zone : endZone;
    final date = await pickDay(context, start ? day : endDay);
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        localAt(existing ?? widget.now.at, selectedZone),
      ),
    );
    if (time == null || !mounted) return;
    final matches = wallInstants(date, time.hour, time.minute, selectedZone);
    if (matches.isEmpty) {
      setState(
        () => error =
            'That time was skipped by the clock change. Choose a different time.',
      );
      return;
    }
    int? chosen = matches.first;
    if (matches.length > 1) {
      chosen = await showDialog<int>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('This time happened twice'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, matches.first),
              child: const Text('First occurrence'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, matches.last),
              child: const Text('Second occurrence'),
            ),
          ],
        ),
      );
    }
    if (chosen == null || !mounted) return;
    setState(() {
      error = null;
      if (start) {
        from = chosen;
        day = civil(date);
        if (!editingOpen && to == null) endDay = day;
      } else {
        to = chosen;
        endDay = civil(date);
      }
    });
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (note.length > 1200) {
        throw const FormatException('Keep the note under 1,200 characters.');
      }
      if (interval && (from == null || (to == null && !editingOpen))) {
        throw const FormatException('Choose both a start and an end.');
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      if (editingOpen && from! > now) {
        throw const FormatException(
          'Choose a start time that has already passed.',
        );
      }
      if (interval && to != null && to! > now + (editingOpen ? 0 : 60000)) {
        throw const FormatException(
          'Choose an end time that has already passed.',
        );
      }
      final total = interval ? null : parseMinutes(minutes);
      final additional = !interval && classification == 'partial'
          ? parseMinutes(extra)
          : null;
      final end = interval ? to : null;
      await widget.store.saveWork(
        {
          'kind': kind,
          'local_day': dayKey(day),
          'zone': zone,
          'end_zone': endZone,
          'start_at': interval ? from : null,
          'end_at': end,
          'start_offset': interval ? offsetAt(from!, zone) : null,
          'end_offset': end == null ? null : offsetAt(end, endZone),
          'seconds': total,
          'classification': interval ? 'interval' : classification,
          'extra_seconds': additional,
          'category': category,
          'note': note.trim(),
          'issue': null,
        },
        original: widget.original,
        pending: interval ? timedPending : classification == 'review',
      );
      if (mounted) {
        Navigator.pop(context, true);
        feedback(
          context,
          !editingOpen
              ? 'Work entry saved.'
              : end == null
              ? 'Session saved. The timer is still running.'
              : 'Session ended at the time you entered.',
        );
      }
    } catch (exception) {
      if (mounted) setState(() => error = errorText(exception));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        practiceTitle(
          widget.store,
          widget.original == null
              ? 'Add forgotten work'
              : editingOpen
              ? 'Edit open session'
              : 'Correct work entry',
        ),
      ),
    ),
    body: PageList(
      children: [
        Text(
          editingOpen
              ? 'Enter the time you stopped, or leave the end blank to keep the timer running. You can also correct the start time.'
              : 'Add the date and time you worked. A start and end let the app count any overlap only once.',
        ),
        if (kind != 'clock' && !editingOpen)
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Duration')),
              ButtonSegment(value: true, label: Text('Start and end')),
            ],
            selected: {interval},
            onSelectionChanged: (value) =>
                setState(() => interval = value.single),
          ),
        if (interval) ...[
          for (final entry in {true: from, false: to}.entries)
            OutlinedButton.icon(
              onPressed: () => chooseTime(entry.key),
              icon: const Icon(Icons.schedule),
              label: Text(
                '${entry.key ? 'Start' : 'End'}${entry.value == null ? ' date and time' : ' • ${dayLabel(localAt(entry.value!, entry.key ? zone : endZone))}, ${TimeOfDay.fromDateTime(localAt(entry.value!, entry.key ? zone : endZone)).format(context)}'}',
              ),
            ),
          if (editingOpen && to != null)
            TextButton(
              onPressed: () => setState(() {
                to = null;
                error = null;
              }),
              child: const Text('Leave session open'),
            ),
          if (!editingOpen)
            TimedReviewField(
              pending: timedPending,
              onChanged: (value) => setState(() => timedPending = value),
            ),
          if (widget.original != null)
            Text('Time zone ${zone == endZone ? zone : '$zone to $endZone'}'),
        ] else ...[
          OutlinedButton.icon(
            onPressed: () async {
              final selected = await pickDay(context, day);
              if (selected != null && mounted) {
                setState(() => day = civil(selected));
              }
            },
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(dayLabel(day)),
          ),
          TextFormField(
            initialValue: minutes,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Duration in minutes'),
            onChanged: (value) => minutes = value,
          ),
          InclusionFields(
            value: classification,
            extra: extra,
            onChanged: (value) => setState(() => classification = value),
            onExtra: (value) => extra = value,
          ),
        ],
        FutureBuilder(
          future: categories,
          builder: (context, snapshot) {
            final items = {...(snapshot.data ?? workCategories), category};
            return DropdownButtonFormField<String>(
              initialValue: category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Work category'),
              items: [
                for (final item in items)
                  DropdownMenuItem(value: item, child: Text(item)),
              ],
              onChanged: (value) {
                if (value != null) setState(() => category = value);
              },
            );
          },
        ),
        TextButton.icon(
          onPressed: () async {
            final name = await askText(
              context,
              'New work category',
              'Category name',
            );
            if (name == null || !mounted) return;
            try {
              await widget.store.addCategory(name);
              if (mounted) {
                setState(() {
                  category = name.trim();
                  categories = widget.store.categoryLabels();
                });
              }
            } catch (exception) {
              if (mounted) setState(() => error = errorText(exception));
            }
          },
          icon: const Icon(Icons.add),
          label: const Text('Add custom category'),
        ),
        FutureBuilder(
          future: descriptions,
          builder: (context, snapshot) {
            final items = snapshot.data ?? [];
            if (items.isEmpty) return const SizedBox.shrink();
            return DropdownMenu<String>(
              label: const Text('Insert a saved description'),
              expandedInsets: EdgeInsets.zero,
              dropdownMenuEntries: [
                for (final item in items)
                  DropdownMenuEntry(value: item, label: item),
              ],
              onSelected: (value) {
                if (value != null) {
                  setState(() {
                    note = [if (note.isNotEmpty) note, value].join('\n');
                    noteRevision++;
                  });
                }
              },
            );
          },
        ),
        KeyedSubtree(
          key: ValueKey(noteRevision),
          child: noteField(
            label: 'Work note (optional)',
            initial: note,
            onChanged: (value) => note = value,
          ),
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        FilledButton(
          onPressed: busy ? null : save,
          child: Text(editingOpen ? 'Save session' : 'Save work'),
        ),
      ],
    ),
  );
}

int parseMinutes(String text) {
  final minutes = double.tryParse(text.trim());
  if (minutes == null ||
      !minutes.isFinite ||
      minutes < 1 / 60 ||
      minutes > 10080) {
    throw const FormatException(
      'Enter a duration between one second and seven days in minutes.',
    );
  }
  return (minutes * 60).round();
}

String durationChoice(RowData? row) {
  if (row == null || needsTimeReview(row) || row['start_at'] != null) {
    return 'review';
  }
  return row['classification'] as String;
}

class TimedReviewField extends StatelessWidget {
  const TimedReviewField({
    super.key,
    required this.pending,
    required this.onChanged,
  });
  final bool pending;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<bool>(
    initialValue: pending,
    decoration: const InputDecoration(labelText: 'Status'),
    items: const [
      DropdownMenuItem(value: false, child: Text('Accepted')),
      DropdownMenuItem(value: true, child: Text('Needs review')),
    ],
    onChanged: (value) {
      if (value != null) onChanged(value);
    },
  );
}

class InclusionFields extends StatelessWidget {
  const InclusionFields({
    super.key,
    required this.value,
    required this.extra,
    required this.onChanged,
    required this.onExtra,
    this.extraLabel = 'Minutes outside recorded time',
  });
  final String value;
  final String extra;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onExtra;
  final String extraLabel;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DropdownButtonFormField<String>(
        initialValue: value,
        decoration: const InputDecoration(labelText: 'Was it already counted?'),
        isExpanded: true,
        items: [
          for (final entry in classifications.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      ),
      const SizedBox(height: 6),
      if (value != 'review') const Text('Accepted'),
      Text(switch (value) {
        'included' => 'The activity is saved without adding time.',
        'outside' => 'The full duration adds to your total.',
        'partial' => 'Only the part you enter below adds to your total.',
        _ => 'Saved for review. It adds no time until you decide.',
      }),
      if (value == 'partial') ...[
        const SizedBox(height: 8),
        TextFormField(
          initialValue: extra,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: extraLabel),
          onChanged: onExtra,
        ),
      ],
    ],
  );
}

Future<String?> askText(
  BuildContext context,
  String title,
  String field, {
  String? helper,
}) {
  var value = '';
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        autofocus: true,
        onChanged: (text) => value = text,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: field,
          helperText: helper,
          helperMaxLines: 3,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, value),
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

class SavedDescriptions extends StatefulWidget {
  const SavedDescriptions({super.key, required this.store});
  final Store store;
  @override
  State<SavedDescriptions> createState() => _SavedDescriptionsState();
}

class _SavedDescriptionsState extends State<SavedDescriptions> {
  late Future<List<String>> entries = widget.store.descriptions();
  void refresh() => setState(() => entries = widget.store.descriptions());

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Saved work descriptions')),
    body: FutureBuilder(
      future: entries,
      builder: (context, snapshot) => PageList(
        children: [
          const Text(
            'Save phrases you use often, such as “Updated the weekend schedule.” Insert them later when writing a note.',
          ),
          FilledButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add a description'),
            onPressed: () async {
              final text = await askText(
                context,
                'Save a description',
                'Description',
                helper: noteReminder,
              );
              if (text == null || !mounted) return;
              try {
                await widget.store.saveDescription(text);
                if (context.mounted) {
                  refresh();
                  feedback(context, 'Description saved.');
                }
              } catch (error) {
                if (context.mounted) feedback(context, errorText(error));
              }
            },
          ),
          for (final item in snapshot.data ?? <String>[])
            Card(
              child: ListTile(
                title: Text(item),
                trailing: IconButton(
                  tooltip: 'Remove description',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (await confirm(
                      context,
                      'Remove this description?',
                      'Notes that already use it will keep their text.',
                      'Remove',
                    )) {
                      await widget.store.removeDescription(item);
                      if (mounted) refresh();
                    }
                  },
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
