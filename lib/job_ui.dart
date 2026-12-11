import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'jobs.dart';
import 'main.dart' show PageList;
import 'store.dart';
import 'work.dart';
import 'work_ui.dart';

String usd(int cents) => NumberFormat.currency(
  locale: 'en_US',
  name: 'USD',
  symbol: '\$',
).format(cents / 100);

class JobPicker extends StatelessWidget {
  const JobPicker({
    super.key,
    required this.jobs,
    required this.selected,
    required this.label,
    required this.none,
    required this.onChanged,
  });
  final List<Job> jobs;
  final String? selected;
  final String label;
  final String none;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(labelText: label),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        isExpanded: true,
        isDense: true,
        value: selected ?? '',
        items: [
          DropdownMenuItem(value: '', child: Text(none)),
          for (final job in jobs)
            DropdownMenuItem(
              value: job.id,
              child: Text(job.label, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: onChanged == null
            ? null
            : (id) => onChanged!(id == '' ? null : id),
      ),
    ),
  );
}

class EntryJobPicker extends StatefulWidget {
  const EntryJobPicker({super.key, required this.store, this.clockJobId});
  final Store store;
  final String? clockJobId;

  @override
  State<EntryJobPicker> createState() => _EntryJobPickerState();
}

class _EntryJobPickerState extends State<EntryJobPicker> {
  late final Future<List<Job>> data = load();
  bool saving = false;
  String? selected;

  Future<List<Job>> load() async {
    final jobs = await widget.store.jobs();
    selected = await entryJobId(widget.store.db);
    return jobs;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: data,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Text('Jobs could not be loaded.');
      final jobs = snapshot.data ?? const <Job>[];
      if (jobs.isEmpty) return const SizedBox.shrink();
      final clockJob = jobs
          .where((job) => job.id == widget.clockJobId)
          .firstOrNull;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          JobPicker(
            jobs: jobs,
            selected: selected,
            label: 'Job for new entries',
            none: 'No job',
            onChanged: saving
                ? null
                : (id) async {
                    setState(() => saving = true);
                    try {
                      await widget.store.selectEntryJob(id);
                      selected = id;
                    } catch (error) {
                      if (context.mounted) feedback(context, errorText(error));
                    } finally {
                      if (mounted) setState(() => saving = false);
                    }
                  },
          ),
          if (clockJob != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Current clock session: ${clockJob.label}'),
            ),
        ],
      );
    },
  );
}

class JobAssignment extends StatefulWidget {
  const JobAssignment({
    super.key,
    required this.store,
    required this.table,
    required this.record,
    required this.onSaved,
  });
  final Store store;
  final String table;
  final RowData record;
  final ValueChanged<RowData> onSaved;

  @override
  State<JobAssignment> createState() => _JobAssignmentState();
}

class _JobAssignmentState extends State<JobAssignment> {
  late final Future<List<Job>> jobs = widget.store.jobs();
  bool saving = false;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: jobs,
    builder: (context, snapshot) {
      final options = snapshot.data ?? const <Job>[];
      if (options.isEmpty) return const SizedBox.shrink();
      return JobPicker(
        jobs: options,
        selected: widget.record['job_id'] as String?,
        label: 'Assigned job',
        none: 'No job',
        onChanged: saving
            ? null
            : (id) async {
                setState(() => saving = true);
                try {
                  await widget.store.assignJob(widget.table, widget.record, id);
                  final current = await widget.store.recordById(
                    widget.table,
                    widget.record['id'] as String,
                  );
                  if (mounted) widget.onSaved(current);
                } catch (error) {
                  if (context.mounted) feedback(context, errorText(error));
                } finally {
                  if (mounted) setState(() => saving = false);
                }
              },
      );
    },
  );
}

class JobsPage extends StatefulWidget {
  const JobsPage({super.key, required this.store});
  final Store store;

  @override
  State<JobsPage> createState() => _JobsPageState();
}

class _JobsPageState extends State<JobsPage> {
  late Future<List<Job>> jobs = widget.store.jobs();

  Future<void> edit([Job? job]) async {
    var name = job?.name ?? '';
    var client = job?.client ?? '';
    var rate = job == null ? '' : (job.rateCents / 100).toStringAsFixed(2);
    String? problem;
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(job == null ? 'Add job' : 'Edit job'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: name,
                maxLength: 100,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Job name'),
                onChanged: (value) => name = value,
              ),
              TextFormField(
                initialValue: client,
                maxLength: 100,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Client name'),
                onChanged: (value) => client = value,
              ),
              TextFormField(
                initialValue: rate,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Hourly rate (USD)',
                ),
                onChanged: (value) => rate = value,
              ),
              if (problem != null) Text(problem!),
            ],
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
                        await widget.store.saveJob(
                          name,
                          client,
                          parseHourlyRate(rate),
                          original: job,
                        );
                        if (context.mounted) Navigator.pop(context);
                      } catch (error) {
                        if (context.mounted) {
                          update(() {
                            problem = errorText(error);
                            saving = false;
                          });
                        }
                      }
                    },
              child: const Text('Save job'),
            ),
          ],
        ),
      ),
    );
    if (mounted) {
      setState(() {
        jobs = widget.store.jobs();
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Jobs and rates')),
    body: FutureBuilder(
      future: jobs,
      builder: (context, snapshot) => PageList(
        children: [
          const Text(
            'Set a client and hourly rate for each job. Choose the job on Home before recording work.',
          ),
          FilledButton.icon(
            onPressed: () => edit(),
            icon: const Icon(Icons.add),
            label: const Text('Add job'),
          ),
          if (snapshot.hasError) const Text('Jobs could not be loaded.'),
          for (final job in snapshot.data ?? const <Job>[])
            ListTile(
              title: Text(job.name),
              subtitle: Text('${job.client}\n${usd(job.rateCents)} per hour'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => edit(job),
            ),
        ],
      ),
    ),
  );
}
