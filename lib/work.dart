import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:sqflite/sqflite.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'calendar.dart';
import 'payroll.dart';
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
    where: activeWorkSql,
    orderBy: 'local_day DESC, created_at DESC',
  );

  Future<RowData?> activeClock() async => (await db.query(
    'work',
    where: "kind = 'clock' AND end_at IS NULL AND $activeWorkSql",
  )).firstOrNull;

  Future<void> clockIn(Moment now, {String note = ''}) async {
    await db.transaction((txn) async {
      final active = await txn.query(
        'work',
        where: "kind = 'clock' AND end_at IS NULL AND $activeWorkSql",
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
        'review_status': 'accepted',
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
      where: "kind = 'clock' AND end_at IS NULL AND $activeWorkSql",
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
      'review_status': issue == null ? 'accepted' : 'pending',
      'updated_at': now.at,
    };
    final count = await txn.update(
      'work',
      updated,
      where: 'id = ?',
      whereArgs: [active['id']],
    );

    if (count != 1) {
      throw const FormatException('The clock-out could not be saved.');
    }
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

  Future<String> saveWork(
    RowData changes, {
    RowData? original,
    bool? pending,
  }) async {
    if (original != null && !activeWork(original)) {
      throw const FormatException('This record is no longer active.');
    }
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
    // Returning an entry to review keeps the prior allocation. Changing the
    // duration or its units requires a fresh choice when that split is stale.
    final retainAllocation =
        original != null &&
        changes['classification'] == 'review' &&
        start == null &&
        original['start_at'] == null &&
        seconds == original['seconds'] &&
        changes['unit_estimate'] == original['unit_estimate'];
    final classification = retainAllocation
        ? original['classification']
        : changes['classification'] ?? 'review';
    if (start == null && !classifications.containsKey(classification) ||
        start != null &&
            classification != 'interval' &&
            classification != 'review') {
      throw const FormatException('Choose how to count this activity.');
    }
    final extra =
        (retainAllocation
                ? original['extra_seconds']
                : changes['extra_seconds'])
            as int?;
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
        'deleted': 0,
        'classification': classification,
        'extra_seconds': extra,
        'review_status':
            (pending ?? (original != null && needsTimeReview(original))) ||
                changes['classification'] == 'review' ||
                changes['issue'] != null ||
                classification == 'review'
            ? 'pending'
            : 'accepted',
        'issue': changes['issue'],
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
        final saved = (await txn.query(
          'work',
          where: 'id = ?',
          whereArgs: [id],
        )).singleOrNull;
        if (saved == null ||
            updated.entries.any((e) => saved[e.key] != e.value)) {
          throw const FormatException(
            'The saved activity could not be verified.',
          );
        }
      } else {
        await changeRecord(txn, 'work', original, updated);
      }
      // An interval cannot establish where an untimed duration occurred.
      // Only the owner of that duration can change its overlap allocation.
      return id;
    });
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
  if ((table == 'work' &&
          (!activeWork(current) || !mapEquals(current, original))) ||
      current['updated_at'] != original['updated_at'] ||
      current['deleted'] != original['deleted']) {
    throw const FormatException(
      'This entry changed. Reopen it before editing.',
    );
  }
  final marker = math.max(
    (current['updated_at'] as int) + 1,
    updated['updated_at'] as int,
  );
  final count = await txn.update(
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
  if (count != 1 ||
      !mapEquals(next, {...current, ...updated, 'updated_at': marker})) {
    throw const FormatException('The change could not be verified. Try again.');
  }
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
const activeWorkSql = "deleted = 0 AND review_status != 'denied'";

// Read old portable backups, immutable report snapshots and correction history.
// Live rows always carry a review_status, independent of overlap and issue text.
String legacyReviewStatus(RowData row) {
  final choice = (row['classification'] as String?)?.trim().toLowerCase();
  if (const {'denied', 'rejected', 'deleted'}.contains(choice)) return 'denied';
  return row['issue'] != null || choice == 'review' ? 'pending' : 'accepted';
}

String reviewState(RowData row) =>
    row['review_status'] as String? ?? legacyReviewStatus(row);
bool activeWork(RowData row) =>
    row['deleted'] != 1 && reviewState(row) != 'denied';
bool needsTimeReview(RowData row) =>
    activeWork(row) && reviewState(row) == 'pending';
String reviewLabel(RowData row) => switch (reviewState(row)) {
  'pending' => 'Needs review',
  'denied' => 'Denied',
  _ => 'Accepted',
};

bool appliesToDay(RowData row, DateTime day, int now) {
  final from = row['start_at'] as int?;
  if (from == null) return row['local_day'] == dayKey(day);
  final to = row['end_at'] as int? ?? now;
  final zone = row['zone'] as String;
  return row['local_day'] == dayKey(day) ||
      (from < midnight(daysAfter(day, 1), zone) && to > midnight(day, zone));
}

/// Include every civil date touched, even for an open clock, but never the
/// following day for an interval that stops exactly at midnight.
PayPeriod workDates(RowData row, int now) {
  final first = payrollDate(row['local_day'] as String);
  final start = row['start_at'] as int?;
  final stop = row['end_at'] as int? ?? now;
  if (start == null || stop <= start) return (first: first, last: first);
  final last = civil(localAt(stop - 1, row['zone'] as String));
  return (first: first, last: last.isBefore(first) ? first : last);
}

Set<DateTime> activityDates(List<RowData> work, List<RowData> trips, int now) =>
    {
      for (final row in work.where(activeWork))
        for (final date in datesOf(workDates(row, now))) date,
      for (final row in trips)
        if (row['deleted'] != 1) payrollDate(row['local_day'] as String),
    };

Iterable<DateTime> datesOf(PayPeriod period) sync* {
  for (var d = period.first; !d.isAfter(period.last); d = daysAfter(d, 1)) {
    yield d;
  }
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

int durationCredit(RowData row) => switch (row['classification']) {
  'outside' => row['seconds'] as int,
  'partial' => row['extra_seconds'] as int,
  _ => 0,
};

// Both daily allocation and the upgrade reconciliation use this interval union.
Iterable<(RowData, int, int)> creditedIntervals(
  List<RowData> intervals,
  int now,
) sync* {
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
  for (final row in intervals) {
    final from = math.max(coveredUntil, row['start_at'] as int);
    final to = row['end_at'] as int? ?? now;
    if (from >= to) continue;
    coveredUntil = to;
    yield (row, from, to);
  }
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
    if (!activeWork(row)) continue;
    final needsReview = needsTimeReview(row);
    if (row['start_at'] != null && !needsReview) intervals.add(row);
    final span = workDates(row, now);
    final low = math.max(0, span.first.difference(civil(start)).inDays);
    final high = math.min(days - 1, span.last.difference(civil(start)).inDays);
    for (var index = low; index <= high; index++) {
      final date = daysAfter(start, index);
      if (!appliesToDay(row, date, now)) continue;
      if (ongoing(row)) active[index]++;
      if (needsReview) {
        review[index]++;
      } else if (row['start_at'] == null) {
        final total = row['seconds'] as int;
        final extra = durationCredit(row);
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
  final intervalSeconds = List<int>.filled(days, 0);
  for (final (row, from, to) in creditedIntervals(intervals, now)) {
    final zone = row['zone'] as String;
    final begin = math.max(
      0,
      civil(localAt(from, zone)).difference(civil(start)).inDays,
    );
    final end = math.min(
      days - 1,
      civil(localAt(to - 1, zone)).difference(civil(start)).inDays,
    );
    for (var index = begin; index <= end; index++) {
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
