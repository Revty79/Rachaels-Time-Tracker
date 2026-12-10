import 'package:flutter/material.dart';

import 'activities.dart';
import 'calendar.dart';
import 'guidance.dart';
import 'main.dart' show PageList;
import 'store.dart';
import 'work.dart';
import 'work_ui.dart';

Future<bool> editCommunication(
  BuildContext context,
  Store store,
  DateTime day,
  String kind, {
  RowData? original,
}) async {
  final now = await Moment.now();
  final settings = await store.preferences(now.day);
  if (!context.mounted) return false;
  return await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => CommunicationEditor(
            store: store,
            estimates: settings.estimates,
            day: day,
            kind: kind,
            now: now,
            original: original,
          ),
        ),
      ) ??
      false;
}

class CommunicationEditor extends StatefulWidget {
  const CommunicationEditor({
    super.key,
    required this.store,
    required this.estimates,
    required this.day,
    required this.kind,
    required this.now,
    this.original,
  });
  final Store store;
  final Map<String, int> estimates;
  final DateTime day;
  final String kind;
  final Moment now;
  final RowData? original;
  @override
  State<CommunicationEditor> createState() => _CommunicationEditorState();
}

class _CommunicationEditorState extends State<CommunicationEditor> {
  late String kind = widget.kind;
  late DateTime day = widget.day;
  late final String zone =
      widget.original?['zone'] as String? ?? widget.now.zone;
  late bool estimated = widget.original == null
      ? widget.estimates.containsKey(kind)
      : widget.original!['unit_estimate'] != null;
  late String classification =
      widget.original?['classification'] as String? ?? 'review';
  late int? from = widget.original?['start_at'] as int?;
  late int? to = widget.original?['end_at'] as int?;
  late bool timed = from != null;
  late String quantity = '${widget.original?['quantity'] ?? 1}';
  late String minutes = _minutes(widget.original?['seconds'] as int?);
  late String extra = switch (widget.original?['extra_seconds']) {
    final int seconds when estimated && estimate > 0 =>
      '${seconds ~/ estimate}',
    final int seconds => _minutes(seconds),
    _ => '',
  };
  late String note = widget.original?['note'] as String? ?? '';
  bool busy = false;
  String? error;

  String _minutes(int? seconds) => seconds == null
      ? ''
      : (seconds / 60).toStringAsFixed(seconds % 60 == 0 ? 0 : 6);
  bool get call => kind.startsWith('call_');
  int get estimate =>
      (widget.original?['kind'] == kind
          ? (widget.original?['applied_estimate'] as int?)
          : null) ??
      widget.estimates[kind] ??
      0;

  Future<void> time(bool start) async {
    final value = start ? from : to;
    final chosen = await pickRecordedTime(
      context,
      value == null ? day : civil(localAt(value, zone)),
      value ?? widget.now.at,
      zone,
    );
    if (chosen == null || !mounted) return;
    setState(() {
      if (start) {
        from = chosen;
        day = civil(localAt(chosen, zone));
      } else {
        to = chosen;
      }
    });
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final count = call ? 1 : int.tryParse(quantity.trim());
      if (count == null || count < 1 || count > 999) {
        throw const FormatException('Enter between 1 and 999 messages.');
      }
      if (timed &&
          (from == null ||
              to == null ||
              to! > DateTime.now().millisecondsSinceEpoch + 60000)) {
        throw const FormatException(
          'Choose a start time and an end time that have already passed.',
        );
      }
      final seconds = timed
          ? null
          : estimated
          ? estimate * count
          : parseMinutes(minutes);
      final outsideCount = estimated && classification == 'partial'
          ? int.tryParse(extra)
          : null;
      if (estimated &&
          classification == 'partial' &&
          (outsideCount == null || outsideCount < 1 || outsideCount >= count)) {
        throw const FormatException(
          'Enter how many messages were outside recorded time. Use fewer than the total.',
        );
      }
      final extraSeconds = timed || classification != 'partial'
          ? null
          : estimated
          ? extraOrZero(outsideCount, estimate)
          : parseMinutes(extra);
      await widget.store.saveWork({
        'kind': kind,
        'zone': zone,
        'end_zone': zone,
        'local_day': dayKey(day),
        'start_at': timed ? from : null,
        'end_at': timed ? to : null,
        'start_offset': timed ? offsetAt(from!, zone) : null,
        'end_offset': timed ? offsetAt(to!, zone) : null,
        'quantity': count,
        'seconds': seconds,
        'unit_estimate': estimated ? estimate : null,
        'applied_estimate': estimate > 0 ? estimate : null,
        'classification': timed ? 'interval' : classification,
        'extra_seconds': extraSeconds,
        'category': 'Other work',
        'note': note.trim(),
        'issue': null,
      }, original: widget.original);
      if (mounted) {
        Navigator.pop(context, true);
        feedback(context, 'Activity saved.');
      }
    } catch (exception) {
      if (mounted) setState(() => error = errorText(exception));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  int extraOrZero(int? quantity, int estimate) => (quantity ?? 0) * estimate;

  @override
  Widget build(BuildContext context) {
    final options = call
        ? const {'call_in': 'Incoming', 'call_out': 'Outgoing'}
        : Map.fromEntries(
            communicationLabels.entries.where(
              (entry) => entry.key.split('_').first == kind.split('_').first,
            ),
          );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          practiceTitle(
            widget.store,
            call
                ? 'Record phone call'
                : kind.startsWith('email')
                ? 'Record email'
                : 'Record texts',
          ),
        ),
      ),
      body: PageList(
        children: [
          Text(
            call
                ? 'Enter the call duration or the times the call started and ended.'
                : 'Enter a count for messages you handled for work. You can use an estimate or enter actual time.',
          ),
          DropdownButtonFormField<String>(
            initialValue: kind,
            decoration: const InputDecoration(labelText: 'Activity'),
            items: [
              for (final option in options.entries)
                DropdownMenuItem(value: option.key, child: Text(option.value)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => kind = value);
            },
          ),
          if (!call) ...[
            TextFormField(
              initialValue: quantity,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Number of messages',
              ),
              onChanged: (value) => setState(() => quantity = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use estimated time'),
              subtitle: Text(
                '${estimate ~/ 60} minutes each • ${hours((int.tryParse(quantity) ?? 0) * estimate)} total estimate',
              ),
              value: estimated,
              onChanged: (value) => setState(() {
                estimated = value;
                if (value) timed = false;
              }),
            ),
          ],
          if (!estimated)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Enter a start and end'),
              value: timed,
              onChanged: (value) => setState(() => timed = value),
            ),
          if (timed) ...[
            for (final item in {true: from, false: to}.entries)
              OutlinedButton.icon(
                icon: const Icon(Icons.schedule),
                onPressed: () => time(item.key),
                label: Text(
                  '${item.key ? 'Start' : 'End'} • ${item.value == null ? 'Choose time' : TimeOfDay.fromDateTime(localAt(item.value!, zone)).format(context)}',
                ),
              ),
          ] else ...[
            OutlinedButton.icon(
              icon: const Icon(Icons.event_outlined),
              label: Text(dayLabel(day)),
              onPressed: () async {
                final selected = await pickDay(context, day);
                if (selected != null && mounted) {
                  setState(() => day = civil(selected));
                }
              },
            ),
            if (!estimated)
              TextFormField(
                initialValue: minutes,
                decoration: const InputDecoration(labelText: 'Actual minutes'),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (value) => minutes = value,
              ),
            InclusionFields(
              value: classification,
              extra: extra,
              extraLabel: estimated
                  ? 'Messages outside recorded time'
                  : 'Minutes outside recorded time',
              onChanged: (value) => setState(() {
                classification = value;
              }),
              onExtra: (value) => extra = value,
            ),
          ],
          GuidedTarget(
            'communication_notes',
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
            child: const Text('Save activity'),
          ),
        ],
      ),
    );
  }
}

class QuickActivities extends StatelessWidget {
  const QuickActivities({
    super.key,
    required this.store,
    required this.day,
    required this.refresh,
    this.clocked = false,
    this.extra,
  });
  final Store store;
  final DateTime day;
  final VoidCallback refresh;
  final bool clocked;
  final Widget? extra;

  Future<void> open(BuildContext context, String kind) async {
    if (await editCommunication(context, store, day, kind)) refresh();
  }

  Future<void> quick(BuildContext context, String kind) async {
    try {
      final now = await Moment.now();
      final settings = await store.preferences(now.day);
      final id = await store.quickText(kind, now, settings.estimates[kind]!);
      refresh();
      if (context.mounted) {
        feedback(
          context,
          clocked
              ? 'Text recorded as already included.'
              : 'Text saved for review.',
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              try {
                await store.undoQuick(id);
                refresh();
                if (context.mounted) feedback(context, 'Entry undone.');
              } catch (error) {
                if (context.mounted) feedback(context, errorText(error));
              }
            },
          ),
        );
      }
    } catch (error) {
      if (context.mounted) feedback(context, errorText(error));
    }
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      GuidedTarget(
        'received',
        child: FilledButton.tonal(
          onPressed: () => quick(context, 'text_in'),
          child: const Text('Received Text'),
        ),
      ),
      GuidedTarget(
        'sent',
        child: FilledButton.tonal(
          onPressed: () => quick(context, 'text_out'),
          child: const Text('Sent Text'),
        ),
      ),
      GuidedTarget(
        'batch',
        child: OutlinedButton(
          onPressed: () => open(context, 'text_in'),
          child: const Text('Batch texts'),
        ),
      ),
      GuidedTarget(
        'phone',
        child: OutlinedButton(
          onPressed: () => open(context, 'call_in'),
          child: const Text('Phone Call'),
        ),
      ),
      GuidedTarget(
        'email',
        child: OutlinedButton(
          onPressed: () => open(context, 'email_in'),
          child: const Text('Email'),
        ),
      ),
      GuidedTarget(
        'task',
        child: OutlinedButton(
          onPressed: () async {
            await openTasks(context, store, day);
            refresh();
          },
          child: const Text('Other Work'),
        ),
      ),
      if (extra != null) extra!,
    ],
  );
}

Future<bool> openTasks(BuildContext context, Store store, DateTime day) async =>
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskPage(store: store, day: day),
      ),
    ) ??
    false;

class TaskPage extends StatefulWidget {
  const TaskPage({super.key, required this.store, required this.day});
  final Store store;
  final DateTime day;
  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  late Future<RowData?> task = widget.store.activeTask();
  String category = 'Other work';
  bool busy = false;
  bool changed = false;

  Future<void> toggle(bool running) async {
    setState(() => busy = true);
    try {
      final now = await Moment.now();
      if (running) {
        final record = await widget.store.stopTask(now);
        changed = true;
        if (mounted) {
          feedback(context, 'Task saved.');
          if (await confirm(
                context,
                'Add a work note?',
                'The task and its time are already saved.',
                'Add note',
              ) &&
              mounted) {
            await editNotes(context, widget.store, record);
          }
        }
      } else {
        await widget.store.startTask(now, category);
        changed = true;
        if (mounted) feedback(context, 'Task timer started.');
      }
    } catch (error) {
      if (mounted) feedback(context, errorText(error));
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          task = widget.store.activeTask();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(practiceTitle(widget.store, 'Other work'))),
    body: FutureBuilder(
      future: task,
      builder: (context, snapshot) => PageList(
        children: [
          const Text(
            'Time one task or add work you already finished. Time that overlaps clocked work counts once.',
          ),
          if (snapshot.data case final record?)
            Text(
              '${record['category']} timer is running',
              style: Theme.of(context).textTheme.titleMedium,
            )
          else
            FutureBuilder(
              future: widget.store.categoryLabels(),
              builder: (context, values) => DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(labelText: 'Work category'),
                isExpanded: true,
                items: [
                  for (final option in values.data ?? workCategories)
                    DropdownMenuItem(value: option, child: Text(option)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => category = value);
                },
              ),
            ),
          FilledButton(
            onPressed: busy || snapshot.connectionState != ConnectionState.done
                ? null
                : () => toggle(snapshot.data != null),
            child: Text(
              snapshot.data == null ? 'Start task timer' : 'Stop task timer',
            ),
          ),
          OutlinedButton(
            onPressed: () async {
              if (await editWork(
                context,
                widget.store,
                widget.day,
                kind: 'task',
                initialCategory: category,
              )) {
                changed = true;
              }
            },
            child: const Text('Add completed work'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, changed),
            child: const Text('Done'),
          ),
        ],
      ),
    ),
  );
}
