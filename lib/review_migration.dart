import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'activities.dart';
import 'backup.dart';
import 'calendar.dart';
import 'store.dart';
import 'work.dart';

const verifiedThrough = '2026-12-13';

// Invoked only inside sqflite's create/upgrade transaction. A portable restore
// deliberately leaves the device's upgrade receipt and PIN alone.
Future<void> upgradeReviewStatus(
  Database db, {
  required bool existing,
  required bool practice,
  required bool replay108Fixture,
}) async {
  final columns = await db.rawQuery('PRAGMA table_info(work)');
  if (columns.any((column) => column['name'] == 'review_status')) return;

  final now = DateTime.now().millisecondsSinceEpoch;
  late final List<RowData> original;
  final backupName =
      '${practice ? "practice" : "timeclock"}-before-review-${Store.id.v4()}.rtbak';
  if (existing) {
    // Prior schema steps, if any, are still uncommitted. Capture a portable
    // v7 view of all work tables before changing any review data.
    final captured = await BackupData.capture(db, practice, schema: 7);
    original = captured.tables['work']!;
    final bytes = captured.encode();
    if (bytes.length > backupLimit) {
      throw const FormatException('Review upgrade backup exceeds 80 MB.');
    }
    final backup = File(path.join(path.dirname(db.path), backupName));
    await backup.writeAsBytes(bytes, flush: true);
    final stored = await backup.readAsBytes();
    if (!listEquals(bytes, stored)) {
      throw const FormatException('Could not verify the review backup.');
    }
    await BackupData.decode(stored, practice: practice).check(db);
  }

  await db.execute(
    """ALTER TABLE work ADD COLUMN review_status TEXT NOT NULL
      DEFAULT 'pending' CHECK(review_status IN ('accepted','pending','denied'))""",
  );
  await db.execute('''CREATE TABLE review_upgrade (
    version INTEGER PRIMARY KEY, completed_at INTEGER NOT NULL, through_day TEXT,
    backup_name TEXT NOT NULL, corrected INTEGER NOT NULL, unresolved INTEGER NOT NULL,
    work_count INTEGER NOT NULL, before_seconds INTEGER NOT NULL, after_seconds INTEGER NOT NULL
  )''');
  if (!existing) return;

  final before = _totalSeconds(original, now);
  // Only the archived 1.0.8 regression suite exercises the old repair.
  final repair = replay108Fixture && !practice;
  final eligible = !repair ? <RowData>[] : original.where(_inScope).toList();
  final accepted = timeReadyToAccept(eligible, now);
  final expected = <RowData>[];
  final batch = db.batch();
  for (final row in original) {
    final prior = {...row, 'review_status': legacyReviewStatus(row)};
    final correction = accepted[row['id']];
    final next = correction ?? prior;
    expected.add(next);
    // Do not change original activity timestamps, even updated_at. The
    // correction history records the actual upgrade time separately.
    if (correction != null || next['review_status'] != 'pending') {
      batch.update(
        'work',
        {
          'review_status': next['review_status'],
          if (correction != null) ...{
            'classification': next['classification'],
            'issue': null,
          },
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
    if (correction != null) {
      batch.insert('corrections', {
        'id': Store.id.v4(),
        'target_id': row['id'],
        'collection': 'work',
        'changed_at': now,
        'prior': jsonEncode(prior),
        'updated': jsonEncode(next),
      });
    }
  }
  // commit() joins sqflite's open upgrade transaction. DatabaseBatch.apply()
  // bypasses that transaction and would wait on our own write lock.
  await batch.commit(noResult: true);
  final actual = await db.query('work', orderBy: 'rowid');
  final after = _totalSeconds(actual, now);
  if (actual.length != expected.length ||
      actual.indexed.any((item) => !mapEquals(item.$2, expected[item.$1]))) {
    throw const FormatException('Review upgrade record verification failed.');
  }
  if (after != _totalSeconds(expected, now) || after < before) {
    throw const FormatException('Review upgrade time verification failed.');
  }
  if ((await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty ||
      (await db.rawQuery('PRAGMA quick_check')).single.values.single != 'ok') {
    throw const FormatException('Review upgrade database verification failed.');
  }
  await db.insert('review_upgrade', {
    'version': 9,
    'completed_at': now,
    'through_day': repair ? verifiedThrough : null,
    'backup_name': backupName,
    'corrected': accepted.length,
    'unresolved': eligible.length - accepted.length,
    'work_count': actual.length,
    'before_seconds': before,
    'after_seconds': after,
  });
}

bool _inScope(RowData row) {
  if (!needsTimeReview(row) ||
      (row['local_day'] as String).compareTo(verifiedThrough) > 0) {
    return false;
  }
  final zone = row['zone'] as String;
  final boundary = midnight(
    daysAfter(DateTime.parse(verifiedThrough), 1),
    zone,
  );
  // Protect later backdated work and intervals extending beyond the cutoff.
  return (row['created_at'] as int) < boundary &&
      (row['updated_at'] as int) < boundary &&
      (row['end_at'] as int? ?? 0) <= boundary;
}

int _totalSeconds(List<RowData> rows, int now) {
  var seconds = 0;
  final intervals = <RowData>[];
  for (final row in rows) {
    if (!activeWork(row) || needsTimeReview(row)) continue;
    if (row['start_at'] == null) {
      seconds += durationCredit(row);
    } else {
      intervals.add(row);
    }
  }
  for (final (_, start, end) in creditedIntervals(intervals, now)) {
    seconds += end ~/ 1000 - start ~/ 1000;
  }
  return seconds;
}
