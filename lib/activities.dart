import 'package:sqflite/sqflite.dart';

import 'calendar.dart';
import 'store.dart';
import 'work.dart';

bool communication(String kind) =>
    communicationLabels.containsKey(kind) || kind.startsWith('call_');

extension Activities on Store {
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

  Future<void> undoTextBatch(String id) async {
    final row = await recordById('work', id);
    if (!(row['kind'] as String).startsWith('text_') ||
        row['updated_at'] != row['created_at'] ||
        row['deleted'] != 0) {
      throw const FormatException('This entry changed. Review it in History.');
    }
    await removeRecord('work', row);
  }

  Future<bool> reviewedDay(
    DateTime day,
    List<RowData> work,
    List<RowData> mileage,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final key = dayKey(day);
    return pendingTimeForDay(day, work, now).isEmpty &&
        await learningValue('daily-$key') ==
            reviewFingerprint(day, work, mileage, now: now);
  }

  Future<({int accepted, int remaining})> markReviewed(
    DateTime day,
    List<RowData> work,
    List<RowData> mileage, {
    int? now,
  }) async {
    final instant = now ?? DateTime.now().millisecondsSinceEpoch;
    final expected = reviewFingerprint(day, work, mileage, now: instant);
    return db.transaction((txn) async {
      var current = await txn.query('work', where: 'deleted = 0');
      final trips = await txn.query('mileage', where: 'deleted = 0');
      if (expected != reviewFingerprint(day, current, trips, now: instant)) {
        throw const FormatException(
          'These records changed. Check the updated totals and try again.',
        );
      }
      final pending = pendingTimeForDay(day, current, instant).toList();
      final accepted = timeReadyToAccept(pending, instant);
      if (accepted.isNotEmpty) {
        final changedAt = DateTime.now().millisecondsSinceEpoch;
        for (final row in pending) {
          if (accepted[row['id']] case final updated?) {
            await changeRecord(txn, 'work', row, {
              ...updated,
              'updated_at': changedAt,
            });
          }
        }
        current = await txn.query('work', where: 'deleted = 0');
      }
      await txn.insert('learning', {
        'name': 'daily-${dayKey(day)}',
        'value': reviewFingerprint(day, current, trips, now: instant),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return (
        accepted: accepted.length,
        remaining: pending.length - accepted.length,
      );
    });
  }
}

Iterable<RowData> pendingTimeForDay(
  DateTime day,
  List<RowData> work,
  int now,
) => work.where(
  (row) =>
      row['deleted'] != 1 &&
      needsTimeReview(row) &&
      appliesToDay(row, day, now),
);

Map<String, RowData> timeReadyToAccept(Iterable<RowData> pending, int now) => {
  for (final row in pending)
    if (_acceptedClassification(row, now) case final classification?)
      row['id'] as String: {
        ...row,
        'classification': classification,
        'issue': null,
      },
};

String? _acceptedClassification(RowData row, int now) {
  final start = row['start_at'] as int?;
  final end = row['end_at'] as int?;
  if (start != null) {
    return end != null && end >= start && end <= now ? 'interval' : null;
  }
  final seconds = row['seconds'] as int?;
  if (end != null || seconds == null || seconds <= 0) return null;
  final extra = row['extra_seconds'] as int?;
  // The overlap check preserves the recorded extra time when it flags a partial entry.
  final validExtra = extra != null && extra > 0 && extra < seconds;
  return switch (row['classification']) {
    'included' => 'included',
    'outside' => 'outside',
    'partial' || 'review' when validExtra => 'partial',
    'review' when extra == null => 'outside',
    _ => null,
  };
}

String reviewFingerprint(
  DateTime day,
  List<RowData> work,
  List<RowData> mileage, {
  int? now,
}) {
  final instant = now ?? DateTime.now().millisecondsSinceEpoch;
  final parts = [
    for (final row in work)
      if (appliesToDay(row, day, instant))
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
