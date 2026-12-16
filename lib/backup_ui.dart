import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as path;

import 'backup.dart';
import 'calendar.dart';
import 'files.dart';
import 'main.dart' show PageList;
import 'store.dart';
import 'work.dart';
import 'work_ui.dart';

class BackupPage extends StatefulWidget {
  const BackupPage({super.key, required this.store});
  final Store store;
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  late final backups = Backups(widget.store);
  late final upgrade = widget.store.db.query('review_upgrade');
  bool busy = false;

  Future<void> exportReviewCopy(RowData receipt) async {
    final file = File(
      path.join(
        path.dirname(widget.store.db.path),
        receipt['backup_name'] as String,
      ),
    );
    final bytes = await file.readAsBytes();
    await backups.inspect(bytes);
    final saved = await saveFile(path.basename(file.path), bytes);
    if (saved != null && mounted) {
      feedback(context, 'Backup saved to ${fileSaveLocation(saved)}.');
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) feedback(context, errorText(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> export({bool safety = false}) async {
    final tag = widget.store.practice ? 'PRACTICE_' : '';
    final name =
        '${tag}Timeclock_${safety ? 'Before_Restore' : 'Backup'}_${dayKey(DateTime.now())}.rtbak';
    final bytes = safety
        ? await File(backups.safetyPath).readAsBytes()
        : await backups.create();
    final saved = await saveFile(name, bytes);
    if (saved != null) {
      await backups.log(safety ? 'saved safety backup' : 'exported');
      if (mounted) {
        feedback(context, 'Backup saved to ${fileSaveLocation(saved)}.');
      }
    }
  }

  Future<void> restore() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Choose a Timeclock backup',
    );
    if (result == null || !mounted) return;
    final selected = result.files.single;
    if (selected.path == null || selected.size > backupLimit) {
      throw const FormatException(
        'Choose a local backup file smaller than 80 MB.',
      );
    }
    final file = File(selected.path!);
    if (await file.length() > backupLimit) {
      throw const FormatException('Choose a backup file smaller than 80 MB.');
    }
    final data = await backups.inspect(await file.readAsBytes());
    if (!mounted) return;
    final date = DateFormat.yMMMd().add_jm().format(
      DateTime.fromMillisecondsSinceEpoch(data.createdAt),
    );
    final accepted = await confirm(
      context,
      'Replace records with this backup?',
      'Created $date. It contains ${data.tables['work']!.length} work records, ${data.tables['mileage']!.length} mileage records and ${data.tables['shifts']!.length} shifts. '
          'The app makes a safety copy of your current records first.',
      'Restore backup',
    );
    if (!accepted || !mounted) return;
    await backups.restore(data);
    if (mounted) {
      Navigator.pop(context, true);
      feedback(context, 'Backup restored.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(practiceTitle(widget.store, 'Backup and restore')),
    ),
    body: PageList(
      children: [
        Text(
          'Keep a copy of your records',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const Text(
          'Backups include settings, work, mileage, schedules, corrections and saved reports. Save one somewhere you can reach if you lose or replace this device.',
        ),
        const Text(
          'Backups contain private work information and are unencrypted. Choose a location you trust.',
        ),
        FilledButton.icon(
          onPressed: busy ? null : () => run(export),
          icon: const Icon(Icons.save_alt),
          label: const Text('Create backup'),
        ),
        OutlinedButton.icon(
          onPressed: busy ? null : () => run(restore),
          icon: const Icon(Icons.restore),
          label: const Text('Restore from a file'),
        ),
        FutureBuilder(
          future: File(backups.safetyPath).exists(),
          builder: (context, snapshot) => snapshot.data == true
              ? OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => run(() => export(safety: true)),
                  child: const Text('Save the safety copy'),
                )
              : const SizedBox.shrink(),
        ),
        FutureBuilder(
          future: upgrade,
          builder: (context, snapshot) {
            final receipt = snapshot.data?.singleOrNull;
            if (receipt == null) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Earlier review update • ${receipt['corrected']} activities accepted',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  'Working time at upgrade (all dates)\n'
                  'Before ${liveLabel(receipt['before_seconds'] as int)} • After ${liveLabel(receipt['after_seconds'] as int)}',
                ),
                if (receipt['unresolved'] != 0)
                  Text(
                    '${receipt['unresolved']} entries still need time corrections.',
                  ),
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => run(() => exportReviewCopy(receipt)),
                  child: const Text('Save the pre-update backup'),
                ),
              ],
            );
          },
        ),
        if (busy)
          const LinearProgressIndicator(
            semanticsLabel: 'Opening backup or file picker',
          ),
      ],
    ),
  );
}
