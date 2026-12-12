import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'activities.dart';
import 'activity_ui.dart';
import 'calendar.dart';
import 'guidance.dart';
import 'main.dart' show PageList, weekdayNames;
import 'report_ui.dart' show ExportButtons;
import 'schedule.dart';
import 'schedule_export.dart';
import 'store.dart';
import 'work.dart';
import 'work_ui.dart';

String shiftTime(BuildContext context, int minute) =>
    TimeOfDay(hour: minute ~/ 60, minute: minute % 60).format(context);

String shiftLabel(BuildContext context, ScheduledShift shift, DateTime day) {
  final draft = ShiftDraft.fromRow(shift.row);
  final start = shiftTime(context, draft.start);
  final end = shiftTime(context, draft.end);
  if (dayKey(day) != shift.day) return '$start previous day to $end';
  return '$start to $end${draft.end < draft.start ? ' next day' : ''}';
}

Widget shiftTile(
  BuildContext context,
  ScheduleData data,
  ScheduledShift shift,
  DateTime day,
  VoidCallback? open,
) {
  final conflict = data.conflicts.contains(shift.id);
  return ListTile(
    leading: CircleAvatar(
      radius: 9,
      backgroundColor: data.color(shift.caregiver) == null
          ? Theme.of(context).colorScheme.outline
          : Color(data.color(shift.caregiver)!),
    ),
    title: Text(data.name(shift.caregiver)),
    subtitle: Text(
      [
        shiftLabel(context, shift, day),
        if ((shift.row['label'] as String).isNotEmpty) shift.row['label'],
        if (shift.canceled)
          'Canceled'
        else if (conflict)
          'Overlapping shifts'
        else if (shift.caregiver == null)
          'Needs coverage',
      ].join(' • '),
    ),
    trailing: conflict
        ? const Icon(Icons.warning_amber)
        : open == null
        ? null
        : const Icon(Icons.chevron_right),
    onTap: open,
  );
}

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key, required this.store, required this.settings});
  final Store store;
  final Preferences settings;
  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  DateTime day = civil(DateTime.now());
  bool month = true;
  late Future<(ScheduleData, RowData?)> data = load();
  late final Timer tick;
  bool busy = false;

  Future<(ScheduleData, RowData?)> load() async =>
      (await widget.store.scheduleData(), await widget.store.activeTask());

  @override
  void initState() {
    super.initState();
    tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    tick.cancel();
    super.dispose();
  }

  void refresh() {
    if (mounted) {
      setState(() {
        data = load();
      });
    }
  }

  Future<void> toggleTimer(bool running) async {
    setState(() => busy = true);
    try {
      final now = await Moment.now();
      if (running) {
        final row = await widget.store.stopTask(now);
        if (mounted) {
          feedback(context, 'Scheduling work saved.');
          refresh();
          await editNotes(context, widget.store, row);
        }
      } else {
        await widget.store.startTask(now, 'Scheduling');
        if (mounted) feedback(context, 'Scheduling timer started.');
      }
    } catch (error) {
      if (mounted) feedback(context, errorText(error));
    } finally {
      if (mounted) {
        setState(() => busy = false);
        refresh();
      }
    }
  }

  Future<void> copy(ScheduleData schedule, DateTime source) async {
    final date = await pickDay(context, daysAfter(source, 7));
    if (date == null || !mounted) return;
    final target = scheduleWeek(date, widget.settings);
    final drafts = copyWeek(schedule, source, target);
    if (drafts.isEmpty) {
      feedback(context, 'There are no shifts to copy from this week.');
      return;
    }
    if (await previewShifts(
          context,
          widget.store,
          schedule,
          drafts,
          title: 'Preview week copy',
          showInactiveNotice: true,
        ) &&
        mounted) {
      setState(() {
        day = target;
        month = false;
      });
      refresh();
    }
  }

  void move(int amount) => setState(() {
    day = month
        ? DateTime.utc(day.year, day.month + amount)
        : daysAfter(day, amount * 7);
  });

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: data,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Center(child: Text('The schedule could not be opened.'));
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final (schedule, task) = snapshot.data!;
      final running = task?['category'] == 'Scheduling';
      final week = scheduleWeek(day, widget.settings);
      final first = DateTime.utc(day.year, day.month);
      final beginning = scheduleWeek(first, widget.settings);
      final today = dayKey(DateTime.now());
      return PageList(
        children: [
          GuidedTarget(
            'export_schedule',
            child: OutlinedButton.icon(
              onPressed: () =>
                  openScheduleExport(context, widget.store, schedule, week),
              icon: const Icon(Icons.ios_share),
              label: const Text('Export Weekly Schedule'),
            ),
          ),
          GuidedTarget(
            'scheduling_timer',
            child: FilledButton.icon(
              onPressed: busy || (task != null && !running)
                  ? null
                  : () => toggleTimer(running),
              icon: Icon(running ? Icons.stop : Icons.play_arrow),
              label: Text(
                running ? 'Stop Scheduling Work' : 'Start Scheduling Work',
              ),
            ),
          ),
          if (running)
            Text(
              'Scheduling time • ${liveLabel(((DateTime.now().millisecondsSinceEpoch - (task!['start_at'] as int)) ~/ 1000).clamp(0, 864000000))}',
            )
          else if (task != null)
            TextButton(
              onPressed: () async {
                await openTasks(context, widget.store, civil(DateTime.now()));
                refresh();
              },
              child: const Text('Finish the other running task'),
            ),
          const Text(
            'Use the timer for the time you spend scheduling. Shifts below show planned caregiver hours.',
          ),
          GuidedTarget(
            'roster',
            child: OutlinedButton.icon(
              onPressed: () async {
                await Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CaregiverRoster(store: widget.store),
                  ),
                );
                refresh();
              },
              icon: const Icon(Icons.groups_outlined),
              label: const Text('Caregivers'),
            ),
          ),
          Wrap(
            spacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Month'),
                selected: month,
                onSelected: (_) => setState(() => month = true),
              ),
              ChoiceChip(
                label: const Text('Week'),
                selected: !month,
                onSelected: (_) => setState(() => month = false),
              ),
              TextButton(
                onPressed: () => setState(() => day = civil(DateTime.now())),
                child: const Text('Today'),
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                onPressed: () => move(-1),
                icon: const Icon(Icons.chevron_left),
                tooltip: 'Previous ${month ? 'month' : 'week'}',
              ),
              Expanded(
                child: Text(
                  month
                      ? DateFormat('MMMM yyyy').format(day)
                      : '${dayLabel(week)} – ${dayLabel(daysAfter(week, 6))}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                onPressed: () => move(1),
                icon: const Icon(Icons.chevron_right),
                tooltip: 'Next ${month ? 'month' : 'week'}',
              ),
            ],
          ),
          if (month) ...[
            Row(
              children: [
                for (var index = 0; index < 7; index++)
                  Expanded(
                    child: Center(
                      child: Text(
                        weekdayNames[(widget.settings.workweek + index - 1) % 7]
                            .substring(0, 2),
                      ),
                    ),
                  ),
              ],
            ),
            for (var row = 0; row < 6; row++)
              if (daysAfter(beginning, row * 7).month == day.month || row == 0)
                Row(
                  children: [
                    for (var column = 0; column < 7; column++)
                      Expanded(
                        child: _monthDay(
                          context,
                          schedule,
                          daysAfter(beginning, row * 7 + column),
                          today,
                        ),
                      ),
                  ],
                ),
          ] else ...[
            for (var index = 0; index < 7; index++)
              Builder(
                builder: (context) {
                  final date = daysAfter(week, index);
                  final count = schedule.on(date).length;
                  return ListTile(
                    title: Text(dayLabel(date)),
                    subtitle: Text('$count ${count == 1 ? 'shift' : 'shifts'}'),
                    selected: dayKey(date) == dayKey(day),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => setState(() => day = date),
                  );
                },
              ),
          ],
          Text(
            'Shifts for ${dayLabel(day)}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          GuidedTarget(
            'shift',
            child: FilledButton.tonalIcon(
              onPressed: () async {
                if (await openShift(context, widget.store, schedule, day)) {
                  refresh();
                }
              },
              icon: const Icon(Icons.add),
              label: const Text('Add shift'),
            ),
          ),
          if (schedule.on(day).isEmpty)
            const Text('No active shifts for this date.'),
          for (final shift in schedule.on(day, showCanceled: true))
            GuidedTarget(
              'reassign',
              child: Card(
                child: shiftTile(context, schedule, shift, day, () async {
                  if (await openShift(
                    context,
                    widget.store,
                    schedule,
                    day,
                    original: shift,
                  )) {
                    refresh();
                  }
                }),
              ),
            ),
          ExpansionTile(
            title: const Text('Scheduled hours by caregiver'),
            children: [
              for (final entry in schedule.hoursFor(week, 7).entries)
                ListTile(
                  title: Text(schedule.name(entry.key)),
                  subtitle: Text(
                    'Selected day ${hours(schedule.hoursFor(day, 1)[entry.key] ?? 0)}',
                  ),
                  trailing: Text('Week ${hours(entry.value)}'),
                ),
              if (schedule.hoursFor(week, 7).isEmpty)
                const ListTile(
                  title: Text('No scheduled hours for this week.'),
                ),
            ],
          ),
          GuidedTarget(
            'copy_week',
            child: OutlinedButton.icon(
              onPressed: () => copy(schedule, week),
              icon: const Icon(Icons.copy),
              label: const Text('Copy this week'),
            ),
          ),
        ],
      );
    },
  );

  Widget _monthDay(
    BuildContext context,
    ScheduleData schedule,
    DateTime date,
    String today,
  ) {
    final items = schedule.on(date);
    final selected = dayKey(date) == dayKey(day);
    final total = items.length;
    final conflict = items.any(
      (shift) => schedule.conflicts.contains(shift.id),
    );
    return Semantics(
      button: true,
      selected: selected,
      label:
          '${dayLabel(date)}, $total ${total == 1 ? 'shift' : 'shifts'}${conflict ? ', overlapping assignments' : ''}',
      child: InkWell(
        onTap: () => setState(() => day = date),
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          color: selected
              ? Theme.of(context).colorScheme.primaryContainer
              : null,
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${date.day}',
                style: TextStyle(
                  fontWeight: dayKey(date) == today || selected
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
              Wrap(
                spacing: 3,
                children: [
                  for (final shift in items.take(3))
                    Icon(
                      Icons.circle,
                      size: 6,
                      color: schedule.color(shift.caregiver) == null
                          ? Theme.of(context).colorScheme.outline
                          : Color(schedule.color(shift.caregiver)!),
                    ),
                  if (conflict) const Icon(Icons.warning_amber, size: 10),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CaregiverRoster extends StatefulWidget {
  const CaregiverRoster({super.key, required this.store});
  final Store store;
  @override
  State<CaregiverRoster> createState() => _CaregiverRosterState();
}

class _CaregiverRosterState extends State<CaregiverRoster> {
  late Future<ScheduleData> data = widget.store.scheduleData();

  Future<void> edit(RowData? original) async {
    var label = original?['label'] as String? ?? '';
    var color = original?['color'] as int? ?? caregiverColors.values.first;
    var active = original?['deleted'] != 1;
    String? error;
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(original == null ? 'Add caregiver' : 'Edit caregiver'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Use the name you need for scheduling.'),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: label,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (value) => label = value,
                  decoration: const InputDecoration(labelText: 'Display name'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: color,
                  decoration: const InputDecoration(labelText: 'Color'),
                  items: [
                    for (final entry in caregiverColors.entries)
                      DropdownMenuItem(
                        value: entry.value,
                        child: Row(
                          children: [
                            Icon(
                              Icons.circle,
                              color: Color(entry.value),
                              size: 14,
                            ),
                            const SizedBox(width: 8),
                            Text(entry.key),
                          ],
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) update(() => color = value);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active caregiver'),
                  value: active,
                  subtitle: const Text(
                    'Inactive caregivers keep their past shifts.',
                  ),
                  onChanged: (value) => update(() => active = value),
                ),
                if (error != null) Text(error!),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      update(() => saving = true);
                      try {
                        await widget.store.saveCaregiver(
                          label,
                          color,
                          active,
                          original: original,
                        );
                        if (context.mounted) {
                          Navigator.pop(context);
                          feedback(context, 'Caregiver saved.');
                        }
                      } catch (exception) {
                        if (context.mounted) {
                          update(() {
                            saving = false;
                            error = errorText(exception);
                          });
                        }
                      }
                    },
              child: const Text('Save caregiver'),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() => data = widget.store.scheduleData());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(practiceTitle(widget.store, 'Caregivers'))),
    body: FutureBuilder(
      future: data,
      builder: (context, snapshot) => PageList(
        children: [
          const Text(
            'Add the caregivers you schedule. Tap a name to update it or make the caregiver inactive.',
          ),
          FilledButton.icon(
            onPressed: () => edit(null),
            icon: const Icon(Icons.person_add_alt),
            label: const Text('Add caregiver'),
          ),
          for (final person in snapshot.data?.caregivers.values ?? <RowData>[])
            Card(
              child: ListTile(
                leading: Icon(
                  Icons.circle,
                  color: Color(person['color'] as int),
                ),
                title: Text(person['label'] as String),
                subtitle: Text(person['deleted'] == 1 ? 'Inactive' : 'Active'),
                onTap: () => edit(person),
              ),
            ),
        ],
      ),
    ),
  );
}

Future<bool> openShift(
  BuildContext context,
  Store store,
  ScheduleData schedule,
  DateTime day, {
  ScheduledShift? original,
}) async {
  final now = await Moment.now();
  if (!context.mounted) return false;
  return await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => ShiftEditor(
            store: store,
            schedule: schedule,
            day: day,
            zone: now.zone,
            original: original,
          ),
        ),
      ) ??
      false;
}

class ShiftEditor extends StatefulWidget {
  const ShiftEditor({
    super.key,
    required this.store,
    required this.schedule,
    required this.day,
    required this.zone,
    this.original,
  });
  final Store store;
  final ScheduleData schedule;
  final DateTime day;
  final String zone;
  final ScheduledShift? original;
  @override
  State<ShiftEditor> createState() => _ShiftEditorState();
}

class _ShiftEditorState extends State<ShiftEditor> {
  late final ShiftDraft? source = widget.original == null
      ? null
      : ShiftDraft.fromRow(widget.original!.row);
  late DateTime day = source?.day ?? widget.day;
  late int start = source?.start ?? 9 * 60;
  late int end = source?.end ?? 17 * 60;
  late String? caregiver = source?.caregiver;
  late String label = source?.label ?? '';
  late String note = source?.note ?? '';
  late DateTime through = daysAfter(day, 28);
  late Set<int> weekdays = {day.weekday};
  bool repeat = false;
  bool future = false;
  bool busy = false;
  String? error;

  Future<void> time(bool pickStart) async {
    final minute = pickStart ? start : end;
    final clock = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
    );
    if (clock == null || !mounted) return;
    setState(() {
      if (pickStart) {
        start = clock.hour * 60 + clock.minute;
      } else {
        end = clock.hour * 60 + clock.minute;
      }
    });
  }

  Future<void> save({bool copy = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final original = widget.original;
      var date = day;
      if (copy) {
        if (!mounted) return;
        final picked = await pickDay(context, day);
        if (picked == null || !mounted) return;
        date = civil(picked);
      }
      final draft = ShiftDraft(
        day: date,
        start: start,
        end: end,
        zone: source?.zone ?? widget.zone,
        caregiver:
            copy && widget.schedule.caregivers[caregiver]?['deleted'] == 1
            ? null
            : caregiver,
        label: label,
        note: note,
      );
      final replacing = <ScheduledShift>[
        if (!copy && original != null) original,
        if (!copy && original?.series != null && future)
          ...widget.schedule.shifts.where(
            (shift) =>
                shift.series == original!.series &&
                !shift.canceled &&
                shift.start > original.start,
          ),
      ];
      final drafts = repeat && !copy
          ? repeatShifts(draft, weekdays, through)
          : [
              draft,
              for (final occurrence in replacing.skip(1))
                draft.onDate(
                  daysAfter(
                    date,
                    DateTime.parse(
                      '${occurrence.day}T00:00:00Z',
                    ).difference(source!.day).inDays,
                  ),
                ),
            ];
      for (final item in drafts) {
        item.row();
      }
      if (!mounted) return;
      final pending = repeat || future || drafts.length > 1 || copy
          ? previewShifts(
              context,
              widget.store,
              widget.schedule,
              drafts,
              title: repeat
                  ? 'Preview repeating shifts'
                  : copy
                  ? 'Preview shift copy'
                  : 'Preview future changes',
              replacing: replacing,
              series: repeat,
              showInactiveNotice: copy,
            )
          : saveWithConflict(
              context,
              widget.store,
              drafts,
              replacing: replacing,
            );
      if (await pending && mounted) {
        Navigator.pop(context, true);
        feedback(context, 'Schedule saved.');
      }
    } catch (exception) {
      if (mounted) {
        setState(
          () => error = exception is ScheduleConflict
              ? exception.message
              : errorText(exception),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canceled = widget.original?.canceled == true;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          practiceTitle(
            widget.store,
            widget.original == null ? 'New caregiver shift' : 'Caregiver shift',
          ),
        ),
      ),
      body: PageList(
        children: [
          Text(
            canceled
                ? 'This historical shift was canceled.'
                : 'Choose the shift date, times and caregiver. Leave it unassigned if you still need coverage.',
          ),
          OutlinedButton(
            onPressed: canceled || busy
                ? null
                : () async {
                    final date = await pickDay(context, day);
                    if (date != null && mounted) {
                      setState(() {
                        day = civil(date);
                        if (through.isBefore(day)) through = daysAfter(day, 28);
                      });
                    }
                  },
            child: Text(dayLabel(day)),
          ),
          OutlinedButton(
            onPressed: canceled || busy ? null : () => time(true),
            child: Text('Starts ${shiftTime(context, start)}'),
          ),
          OutlinedButton(
            onPressed: canceled || busy ? null : () => time(false),
            child: Text(
              'Ends ${shiftTime(context, end)}${end < start ? ' next day' : ''}',
            ),
          ),
          DropdownButtonFormField<String>(
            initialValue: caregiver ?? '',
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Assigned caregiver'),
            items: [
              const DropdownMenuItem(value: '', child: Text('Unassigned')),
              for (final person in widget.schedule.caregivers.entries)
                if (person.value['deleted'] == 0 ||
                    person.key == source?.caregiver)
                  DropdownMenuItem(
                    value: person.key,
                    child: Text(
                      '${person.value['label']}${person.value['deleted'] == 1 ? ' (inactive)' : ''}',
                    ),
                  ),
            ],
            onChanged: canceled || busy
                ? null
                : (value) =>
                      setState(() => caregiver = value == '' ? null : value),
          ),
          if (caregiver == null)
            const Text(
              'Unassigned shifts stay visible so you can find coverage.',
            ),
          TextFormField(
            initialValue: label,
            enabled: !canceled,
            maxLength: 100,
            decoration: const InputDecoration(
              labelText: 'Assignment label (optional)',
              helperText:
                  'Leave out client names, addresses and medical details.',
              helperMaxLines: 2,
            ),
            onChanged: (value) => label = value,
          ),
          if (!canceled)
            noteField(
              label: 'Shift note (optional)',
              initial: note,
              onChanged: (value) => note = value,
            )
          else if (note.isNotEmpty)
            Text(note),
          if (widget.original == null) ...[
            SwitchListTile(
              title: const Text('Repeat weekly on selected days'),
              value: repeat,
              onChanged: (value) => setState(() => repeat = value),
            ),
            if (repeat) ...[
              Wrap(
                spacing: 6,
                children: [
                  for (final (index, name) in weekdayNames.indexed)
                    FilterChip(
                      label: Text(name.substring(0, 3)),
                      selected: weekdays.contains(index + 1),
                      onSelected: (checked) => setState(() {
                        if (checked) {
                          weekdays.add(index + 1);
                        } else {
                          weekdays.remove(index + 1);
                        }
                      }),
                    ),
                ],
              ),
              OutlinedButton(
                onPressed: () async {
                  final chosen = await pickDay(context, through);
                  if (chosen != null && mounted) {
                    setState(() => through = civil(chosen));
                  }
                },
                child: Text('Repeat through ${dayLabel(through)}'),
              ),
            ],
          ],
          if (widget.original?.series != null && !canceled)
            SwitchListTile(
              title: const Text('Also edit future occurrences'),
              value: future,
              onChanged: (value) => setState(() => future = value),
            ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (!canceled)
            FilledButton(
              onPressed: busy ? null : save,
              child: Text(repeat || future ? 'Preview changes' : 'Save shift'),
            ),
          if (widget.original case final original?) ...[
            OutlinedButton(
              onPressed: busy ? null : () => save(copy: true),
              child: const Text('Copy to another date'),
            ),
            if (!canceled)
              TextButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (!await confirm(
                          context,
                          'Cancel this shift?',
                          'The canceled shift stays in schedule history.',
                          'Cancel shift',
                        )) {
                          return;
                        }
                        try {
                          await widget.store.removeRecord(
                            'shifts',
                            original.row,
                          );
                          if (context.mounted) {
                            Navigator.pop(context, true);
                            feedback(context, 'Shift canceled.');
                          }
                        } catch (exception) {
                          if (context.mounted) {
                            feedback(context, errorText(exception));
                          }
                        }
                      },
                child: const Text('Cancel this shift'),
              ),
          ],
        ],
      ),
    );
  }
}

Future<bool> saveWithConflict(
  BuildContext context,
  Store store,
  List<ShiftDraft> drafts, {
  List<ScheduledShift> replacing = const [],
  bool series = false,
}) async {
  try {
    await store.saveShifts(drafts, replacing: replacing, series: series);
  } on ScheduleConflict catch (error) {
    if (!error.canOverride) rethrow;
    if (!context.mounted ||
        !await confirm(
          context,
          'Overlapping assignments',
          error.message,
          'Save with overlap',
        )) {
      return false;
    }
    await store.saveShifts(
      drafts,
      replacing: replacing,
      series: series,
      allowConflicts: true,
    );
  }
  return true;
}

Future<bool> previewShifts(
  BuildContext context,
  Store store,
  ScheduleData schedule,
  List<ShiftDraft> drafts, {
  required String title,
  List<ScheduledShift> replacing = const [],
  bool series = false,
  bool showInactiveNotice = false,
}) async {
  return await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(practiceTitle(store, title))),
            body: Builder(
              builder: (context) => PageList(
                children: [
                  Text(
                    '${drafts.length} ${drafts.length == 1 ? 'shift' : 'shifts'} to save. Matching shifts are blocked. Overlapping assignments require your confirmation.',
                  ),
                  if (showInactiveNotice &&
                      drafts.any((draft) => draft.caregiver == null) &&
                      schedule.caregivers.values.any(
                        (person) => person['deleted'] == 1,
                      ))
                    const Text(
                      'Copies of shifts assigned to inactive caregivers appear as unassigned.',
                    ),
                  for (final draft in drafts)
                    ListTile(
                      title: Text(
                        '${dayLabel(draft.day)} • ${schedule.name(draft.caregiver)}',
                      ),
                      subtitle: Text(
                        '${shiftTime(context, draft.start)} to ${shiftTime(context, draft.end)}${draft.end < draft.start ? ' next day' : ''}',
                      ),
                    ),
                  FilledButton(
                    onPressed: () async {
                      try {
                        if (await saveWithConflict(
                              context,
                              store,
                              drafts,
                              replacing: replacing,
                              series: series,
                            ) &&
                            context.mounted) {
                          Navigator.pop(context, true);
                        }
                      } catch (error) {
                        if (context.mounted) {
                          feedback(
                            context,
                            error is ScheduleConflict
                                ? error.message
                                : errorText(error),
                          );
                        }
                      }
                    },
                    child: const Text('Save these shifts'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ) ??
      false;
}

Future<void> openScheduleExport(
  BuildContext context,
  Store store,
  ScheduleData schedule,
  DateTime day,
) async {
  final bytes = makeScheduleWorkbook(schedule, day, practice: store.practice);
  final last = daysAfter(day, 6);
  final filename =
      '${store.practice ? 'PRACTICE_' : ''}Caregiver_Schedule_${dayKey(day)}_to_${dayKey(last)}.xlsx';
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (context) => Scaffold(
        appBar: AppBar(
          title: Text(practiceTitle(store, 'Weekly schedule preview')),
        ),
        body: PageList(
          children: [
            Text(
              '${dayLabel(day)} – ${dayLabel(last)}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const Text(
              'Review the selected week, including unassigned shifts, before saving or sharing.',
            ),
            ExportButtons(store: store, filename: filename, bytes: bytes),
            for (var index = 0; index < 7; index++)
              ExpansionTile(
                title: Text(dayLabel(daysAfter(day, index))),
                children: [
                  for (final shift in schedule.on(daysAfter(day, index)))
                    shiftTile(
                      context,
                      schedule,
                      shift,
                      daysAfter(day, index),
                      null,
                    ),
                  if (schedule.on(daysAfter(day, index)).isEmpty)
                    const ListTile(title: Text('No shifts')),
                ],
              ),
            for (final entry in schedule.hoursFor(day, 7).entries)
              ListTile(
                title: Text(schedule.name(entry.key)),
                trailing: Text(hours(entry.value)),
              ),
          ],
        ),
      ),
    ),
  );
}
