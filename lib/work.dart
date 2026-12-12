import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:sqflite/sqflite.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'calendar.dart';
import 'store.dart';

typedef RowData = Map<String, Object?>;

const workCategories = [
  'Regular work',
  'Caregiver supervision',
  'Scheduling',
  'Documentation',
  'Meetings',
  'Training',
  'Administrative work',
  'Work-related travel',
  'Other work',
];

const classifications = {
  'included': 'Already included',
  'outside': 'Outside recorded time',
  'partial': 'Partially included',
  'review': 'Needs review',
};

const noteReminder =
    'Leave out client names, medical details and message contents.';
const longSessionMs = 16 * 3600 * 1000;
String? timeIssue(RowData active, Moment now) {
  final elapsed = now.at - (active['start_at'] as int);
  final storedUptime = active['boot_elapsed'] as int?;
  final comparable =
      storedUptime != null &&
      now.uptime != null &&
      now.boot != null &&
      now.boot == active['boot_count'];
  if (elapsed < 0 ||
      (comparable && (elapsed - (now.uptime! - storedUptime)).abs() > 90000)) {
    return 'Check these times. The phone clock may have changed.';
  }
  return elapsed >= longSessionMs ? 'Check this unusually long session.' : null;
}

final _timezoneReady = (() {
  tz_data.initializeTimeZones();
  return true;
})();

tz.Location location(String name) {
  assert(_timezoneReady);
  // Force initialization even when asserts are disabled.
  if (!_timezoneReady) throw StateError('Time zones are unavailable.');
  return tz.getLocation(name);
}

DateTime localAt(int instant, String zone) {
  final utc = DateTime.fromMillisecondsSinceEpoch(instant, isUtc: true);
  if (zone.startsWith('offset:')) {
    return utc.add(Duration(minutes: int.parse(zone.substring(7))));
  }
  return tz.TZDateTime.from(utc, location(zone));
}

int offsetAt(int instant, String zone) => zone.startsWith('offset:')
    ? int.parse(zone.substring(7))
    : localAt(instant, zone).timeZoneOffset.inMinutes;

int midnight(DateTime date, String zone) {
  if (zone.startsWith('offset:')) {
    return civil(date).millisecondsSinceEpoch -
        int.parse(zone.substring(7)) * 60000;
  }
  return tz.TZDateTime(
    location(zone),
    date.year,
    date.month,
    date.day,
  ).millisecondsSinceEpoch;
}

/// A skipped wall time has no candidate. A repeated wall time has two.
List<int> wallInstants(
  DateTime day,
  int hour,
  int minute,
  String zone, [
  int second = 0,
]) {
  final wall = DateTime.utc(
    day.year,
    day.month,
    day.day,
    hour,
    minute,
    second,
  ).millisecondsSinceEpoch;
  final offsets = {
    for (final delta in [-86400000, 0, 86400000]) offsetAt(wall + delta, zone),
  };
  return [
    for (final offset in offsets)
      if (offsetAt(wall - offset * 60000, zone) == offset)
        wall - offset * 60000,
  ]..sort();
}

class Moment {
  const Moment(this.at, this.zone, {this.boot, this.uptime});
  final int at;
  final String zone;
  final int? boot;
  final int? uptime;
  DateTime get day => civil(localAt(at, zone));

  static Future<Moment> now() async {
    final time = DateTime.now();
    var zone = 'offset:${time.timeZoneOffset.inMinutes}';
    try {
      final candidate = (await FlutterTimezone.getLocalTimezone()).identifier;
      location(candidate);
      zone = candidate;
    } on Exception {
      // Preserve the observed offset when the operating system has no IANA name.
    }
    Map<String, int>? markers;
    try {
      markers = await const MethodChannel(
        'rachaels_timeclock/clock',
      ).invokeMapMethod<String, int>('boot');
    } on MissingPluginException {
      // iOS uses stored wall timestamps.
    }
    return Moment(
      time.toUtc().millisecondsSinceEpoch,
      zone,
      boot: markers?['count'],
      uptime: markers?['elapsed'],
    );
  }
}

extension WorkRecords on Store {
  Future<List<RowData>> workRecords() => db.query(
    'work',
    where: 'deleted = 0',
    orderBy: 'local_day DESC, created_at DESC',
  );

  Future<RowData?> activeClock() async => (await db.query(
    'work',
    where: "kind = 'clock' AND end_at IS NULL AND deleted = 0",
  )).firstOrNull;

  Future<void> clockIn(Moment now, {String note = ''}) async {
    await db.transaction((txn) async {
      final active = await txn.query(
        'work',
        where: "kind = 'clock' AND end_at IS NULL AND deleted = 0",
      );
      if (active.isNotEmpty) {
        throw const FormatException('You are already clocked in.');
      }
      await txn.insert('work', {
        'id': Store.id.v4(),
        'kind': 'clock',
        'local_day': dayKey(now.day),
        'zone': now.zone,
        'start_at': now.at,
        'start_offset': offsetAt(now.at, now.zone),
        'end_zone': now.zone,
        'classification': 'interval',
        'category': workCategories.first,
        'start_note': note,
        'boot_count': now.boot,
        'boot_elapsed': now.uptime,
        'created_at': now.at,
        'updated_at': now.at,
      });
    });
  }

  Future<String> clockOut(Moment now) async => db.transaction((txn) async {
    final active = (await txn.query(
      'work',
      where: "kind = 'clock' AND end_at IS NULL AND deleted = 0",
    )).firstOrNull;
    if (active == null) {
      throw const FormatException('You are already clocked out.');
    }
    final start = active['start_at'] as int;
    final elapsed = now.at - start;
    final issue = timeIssue(active, now);
    final updated = {
      ...active,
      'end_at': now.at,
      'end_offset': offsetAt(now.at, now.zone),
      'end_zone': now.zone,
      'seconds': math.max(0, elapsed ~/ 1000),
      'issue': issue,
      'updated_at': now.at,
    };
    await txn.update(
      'work',
      updated,
      where: 'id = ?',
      whereArgs: [active['id']],
    );
    if (elapsed > 0) await _flagOverlaps(txn, updated, active);
    return active['id'] as String;
  });

  Future<List<String>> categoryLabels() async => [
    ...workCategories,
    for (final row in await db.query('categories', orderBy: 'label'))
      row['label'] as String,
  ];

  Future<void> addCategory(String label) async {
    if (label.trim().isEmpty ||
        label.length > 60 ||
        workCategories.any(
          (name) => name.toLowerCase() == label.trim().toLowerCase(),
        )) {
      throw const FormatException('Choose a different category name.');
    }
    await db.insert('categories', {
      'id': Store.id.v4(),
      'label': label.trim(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<List<String>> descriptions() async => [
    for (final row in await db.query('descriptions', orderBy: 'description'))
      row['description'] as String,
  ];

  Future<void> saveDescription(String description) async {
    if (description.trim().isEmpty || description.length > 300) {
      throw const FormatException(
        'Enter a reusable description of up to 300 characters.',
      );
    }
    await db.insert('descriptions', {
      'id': Store.id.v4(),
      'description': description.trim(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> removeDescription(String description) async => db.delete(
    'descriptions',
    where: 'description = ?',
    whereArgs: [description],
  );

  Future<String> saveWork(RowData changes, {RowData? original}) async {
    final start = changes['start_at'] as int?;
    final end = changes['end_at'] as int?;
    final seconds = changes['seconds'] as int?;
    final kind = changes['kind'] as String;
    final editingOpenClock =
        kind == 'clock' &&
        original != null &&
        original['kind'] == 'clock' &&
        ongoing(original);
    final activeTimer =
        start != null && end == null && (kind == 'task' || editingOpenClock);
    if (!activeTimer &&
        ((start == null) != (end == null) ||
            (start != null && end! < start) ||
            (start == null && (seconds == null || seconds <= 0)))) {
      throw const FormatException(
        'Enter a positive duration or an end time after the start.',
      );
    }
    final classification = changes['classification'];
    final extra = changes['extra_seconds'] as int?;
    if (classification == 'partial' &&
        (seconds == null || extra == null || extra <= 0 || extra >= seconds)) {
      throw const FormatException(
        'Enter the part outside recorded time. It must be less than the full duration.',
      );
    }
    return db.transaction((txn) async {
      final id = original?['id'] as String? ?? Store.id.v4();
      final now = DateTime.now().millisecondsSinceEpoch;
      final updated = {
        ...?original,
        ...changes,
        'id': id,
        'updated_at': now,
        if (original == null) 'created_at': now,
        if (activeTimer &&
            original != null &&
            start != original['start_at']) ...{
          'boot_count': null,
          'boot_elapsed': null,
        },
        if (start != null && end != null) 'seconds': (end - start) ~/ 1000,
      };
      if (original == null) {
        await txn.insert('work', updated);
      } else {
        await changeRecord(txn, 'work', original, updated);
      }
      if (start != null &&
          end != null &&
          (original == null ||
              start != original['start_at'] ||
              end != original['end_at'])) {
        await _flagOverlaps(txn, updated, original);
      }
      return id;
    });
  }

  Future<void> _flagOverlaps(
    Transaction txn,
    RowData interval,
    RowData? prior,
  ) async {
    if (interval['issue'] != null) return;
    final date = DateTime.parse('${interval['local_day']}T00:00:00Z');
    final last = civil(
      localAt((interval['end_at'] as int) - 1, interval['zone'] as String),
    );
    final rows = await txn.query(
      'work',
      where: '''
      id != ? AND deleted = 0 AND start_at IS NULL AND classification IN ('outside', 'partial')
      AND local_day BETWEEN ? AND ?
    ''',
      whereArgs: [interval['id'], dayKey(date), dayKey(last)],
    );
    final oldStart = prior?['start_at'] as int?;
    final oldEnd = prior?['end_at'] as int?;
    final existing = await txn.query(
      'work',
      where:
          'id != ? AND deleted = 0 AND issue IS NULL AND start_at < ? AND end_at > ?',
      whereArgs: [interval['id'], interval['end_at'], interval['start_at']],
    );
    final covered = [
      for (final row in existing)
        (row['start_at'] as int, row['end_at'] as int),
      if (oldStart != null && oldEnd != null && prior?['issue'] == null)
        (oldStart, oldEnd),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final row in rows) {
      final day = DateTime.parse('${row['local_day']}T00:00:00Z');
      final a = midnight(day, interval['zone'] as String);
      final b = midnight(daysAfter(day, 1), interval['zone'] as String);
      final newStart = math.max(a, interval['start_at'] as int);
      final newEnd = math.min(b, interval['end_at'] as int);
      var cursor = newStart;
      for (final (from, to) in covered) {
        if (from > cursor || cursor >= newEnd) break;
        cursor = math.max(cursor, to);
      }
      if (cursor >= newEnd) continue;
      await changeRecord(txn, 'work', row, {
        ...row,
        'issue':
            'Recorded time changed on this day. Check how much of this entry was already included.',
        'classification': 'review',
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  Future<RowData> recordById(String table, String id) async =>
      (await db.query(table, where: 'id = ?', whereArgs: [id])).single;

  Future<void> saveNotes(RowData original, RowData notes) async {
    const allowed = {'note', 'start_note', 'end_note'};
    if (notes.keys.any((key) => !allowed.contains(key))) {
      throw ArgumentError('Only notes may be updated.');
    }
    await db.transaction(
      (txn) => changeRecord(txn, 'work', original, {
        ...original,
        ...notes,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      }),
    );
  }

  Future<void> removeRecord(String table, RowData row) => db.transaction(
    (txn) => changeRecord(txn, table, row, {
      ...row,
      'deleted': 1,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }),
  );

  Future<List<RowData>> correctionHistory(String id) => db.query(
    'corrections',
    where: 'target_id = ?',
    whereArgs: [id],
    orderBy: 'changed_at DESC, rowid DESC',
  );
}

Future<void> changeRecord(
  Transaction txn,
  String table,
  RowData original,
  RowData updated,
) async {
  final key = original['id'];
  final current = (await txn.query(
    table,
    where: 'id = ?',
    whereArgs: [key],
  )).single;
  if (current['updated_at'] != original['updated_at'] ||
      current['deleted'] != original['deleted']) {
    throw const FormatException(
      'This entry changed. Reopen it before editing.',
    );
  }
  final marker = math.max(
    (current['updated_at'] as int) + 1,
    updated['updated_at'] as int,
  );
  await txn.update(
    table,
    {...updated, 'updated_at': marker},
    where: 'id = ?',
    whereArgs: [key],
  );
  final next = (await txn.query(
    table,
    where: 'id = ?',
    whereArgs: [key],
  )).single;
  await txn.insert('corrections', {
    'id': Store.id.v4(),
    'target_id': key,
    'collection': table,
    'changed_at': DateTime.now().millisecondsSinceEpoch,
    'prior': jsonEncode(current),
    'updated': jsonEncode(next),
  });
}

bool ongoing(RowData row) => row['start_at'] != null && row['end_at'] == null;
bool needsTimeReview(RowData row) =>
    row['issue'] != null || row['classification'] == 'review';

bool appliesToDay(RowData row, DateTime day, int now) {
  final from = row['start_at'] as int?;
  if (from == null) return row['local_day'] == dayKey(day);
  final to = row['end_at'] as int? ?? now;
  final zone = row['zone'] as String;
  return row['local_day'] == dayKey(day) ||
      (from < midnight(daysAfter(day, 1), zone) && to > midnight(day, zone));
}

class DayTotals {
  const DayTotals({
    this.actual = 0,
    this.estimated = 0,
    this.included = 0,
    this.review = 0,
    this.active = 0,
  });
  final int actual;
  final int estimated;
  final int included;
  final int review;
  final int active;
  int get combined => actual + estimated;
}

List<DayTotals> calculate(
  List<RowData> rows,
  DateTime start,
  int days,
  int now, {
  Map<String, List<int>>? credited,
}) {
  final actual = List<int>.filled(days, 0);
  final estimated = List<int>.filled(days, 0);
  final included = List<int>.filled(days, 0);
  final review = List<int>.filled(days, 0);
  final active = List<int>.filled(days, 0);
  final intervals = <RowData>[];
  for (final row in rows) {
    if (row['deleted'] == 1) continue;
    final needsReview = needsTimeReview(row);
    if (row['start_at'] != null && !needsReview) intervals.add(row);
    for (var index = 0; index < days; index++) {
      final date = daysAfter(start, index);
      if (!appliesToDay(row, date, now)) continue;
      if (ongoing(row)) active[index]++;
      if (needsReview) {
        review[index]++;
      } else if (row['start_at'] == null) {
        final total = row['seconds'] as int;
        final extra = switch (row['classification']) {
          'outside' => total,
          'partial' => row['extra_seconds'] as int,
          _ => 0,
        };
        if (credited != null && extra > 0) {
          (credited[row['id'] as String] ??= List<int>.filled(
            days,
            0,
          ))[index] += extra;
        }
        included[index] += total - extra;
        if (row['unit_estimate'] == null) {
          actual[index] += extra;
        } else {
          estimated[index] += extra;
        }
      }
    }
  }
  intervals.sort((a, b) {
    final byTime = (a['start_at'] as int).compareTo(b['start_at'] as int);
    if (byTime != 0) return byTime;
    final byPriority = (a['kind'] == 'clock' ? 0 : 1).compareTo(
      b['kind'] == 'clock' ? 0 : 1,
    );
    return byPriority == 0
        ? (a['id'] as String).compareTo(b['id'] as String)
        : byPriority;
  });
  var coveredUntil = -1 << 62;
  final intervalSeconds = List<int>.filled(days, 0);
  for (final row in intervals) {
    final from = math.max(coveredUntil, row['start_at'] as int);
    final to = row['end_at'] as int? ?? now;
    if (from >= to) continue;
    coveredUntil = to;
    final zone = row['zone'] as String;
    for (var index = 0; index < days; index++) {
      final date = daysAfter(start, index);
      final low = math.max(from, midnight(date, zone));
      final high = math.min(to, midnight(daysAfter(date, 1), zone));
      // Count whole UTC seconds consistently across segment and day boundaries.
      if (high > low) {
        final seconds = high ~/ 1000 - low ~/ 1000;
        intervalSeconds[index] += seconds;
        if (credited != null) {
          (credited[row['id'] as String] ??= List<int>.filled(
            days,
            0,
          ))[index] += seconds;
        }
      }
    }
  }
  return [
    for (var index = 0; index < days; index++)
      DayTotals(
        actual: actual[index] + intervalSeconds[index],
        estimated: estimated[index],
        included: included[index],
        review: review[index],
        active: active[index],
      ),
  ];
}

String workLabel(RowData record) => switch (record['kind']) {
  'clock' => 'Clocked work',
  'call_in' => 'Incoming call',
  'call_out' => 'Outgoing call',
  final String kind =>
    communicationLabels[kind] ?? record['category'] as String,
  _ => record['category'] as String,
};
