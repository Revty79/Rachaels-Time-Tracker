import 'package:sqflite/sqflite.dart';

import 'calendar.dart';
import 'store.dart';
import 'work.dart';

bool communication(String kind) =>
    communicationLabels.containsKey(kind) || kind.startsWith('call_');

extension Activities on Store {
  Future<String> quickText(String kind, Moment now, int estimate) async {
    if (kind != 'text_in' && kind != 'text_out') {
      throw ArgumentError.value(kind);
    }
    final active = await activeClock();
    return saveWork({
      'kind': kind,
      'zone': now.zone,
      'local_day': dayKey(now.day),
      'seconds': estimate,
      'unit_estimate': estimate,
      'applied_estimate': estimate,
      'classification': active != null && (active['start_at'] as int) <= now.at
          ? 'included'
          : 'review',
      'category': 'Other work',
    });
  }

  Future<String> startTask(Moment now, String category) async {
    try {
      return await saveWork({
        'kind': 'task',
        'local_day': dayKey(now.day),
        'zone': now.zone,
        'start_at': now.at,
        'start_offset': offsetAt(now.at, now.zone),
        'category': category,
        'classification': 'interval',
        'boot_count': now.boot,
        'boot_elapsed': now.uptime,
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw const FormatException(
          'Finish the running task before starting another.',
        );
      }
      rethrow;
    }
  }

  Future<RowData?> activeTask() async => (await db.query(
    'work',
    where: "kind = 'task' AND end_at IS NULL AND deleted = 0",
  )).firstOrNull;

  Future<RowData> stopTask(Moment now) async {
    final active = await activeTask();
    if (active == null) {
      throw const FormatException('There is no running task.');
    }
    final start = active['start_at'] as int;
    final clockDrift = timeIssue(active, now);
    if (now.at < start) {
      await db.transaction(
        (txn) => changeRecord(txn, 'work', active, {
          ...active,
          'end_at': now.at,
          'end_zone': now.zone,
          'end_offset': offsetAt(now.at, now.zone),
          'seconds': 0,
          'issue': clockDrift,
          'updated_at': now.at,
        }),
      );
    } else {
      await saveWork({
        ...active,
        'end_at': now.at,
        'end_zone': now.zone,
        'end_offset': offsetAt(now.at, now.zone),
        'issue': clockDrift,
      }, original: active);
    }
    return recordById('work', active['id'] as String);
  }

  Future<void> undoQuick(String id) async {
    final row = await recordById('work', id);
    if (row['updated_at'] != row['created_at'] || row['deleted'] != 0) {
      throw const FormatException('This entry changed. Review it in History.');
    }
    await removeRecord('work', row);
  }

  Future<bool> reviewedDay(
    DateTime day,
    List<RowData> work,
    List<RowData> mileage,
  ) async {
    final key = dayKey(day);
    return await learningValue('daily-$key') ==
        reviewFingerprint(day, work, mileage);
  }

  Future<void> markReviewed(
    DateTime day,
    List<RowData> work,
    List<RowData> mileage,
  ) => saveLearning(
    'daily-${dayKey(day)}',
    reviewFingerprint(day, work, mileage),
  );
}

String reviewFingerprint(
  DateTime day,
  List<RowData> work,
  List<RowData> mileage,
) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final parts = [
    for (final row in work)
      if (appliesToDay(row, day, now))
        '${row['id']}:${row['updated_at']}:${row['end_at']}',
    for (final row in mileage)
      if (row['local_day'] == dayKey(day)) '${row['id']}:${row['updated_at']}',
  ]..sort();
  return parts.join(',');
}

class ActivityTotals {
  ActivityTotals(List<RowData> rows) {
    for (final row in rows) {
      final kind = row['kind'] as String;
      final seconds = row['seconds'] as int? ?? 0;
      counts[kind] = (counts[kind] ?? 0) + (row['quantity'] as int? ?? 1);
      if (kind.startsWith('call_')) calls += seconds;
      if (kind == 'task' || kind == 'manual') other += seconds;
      if (kind != 'clock') {
        included += switch (row['classification']) {
          'included' => seconds,
          'partial' => seconds - (row['extra_seconds'] as int? ?? 0),
          _ => 0,
        };
      }
    }
  }
  final Map<String, int> counts = {};
  int calls = 0;
  int other = 0;
  int included = 0;
}
