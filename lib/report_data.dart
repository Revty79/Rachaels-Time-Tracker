import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'calendar.dart';
import 'mileage.dart';
import 'payroll.dart';
import 'store.dart';
import 'work.dart';

enum ReportLayout {
  clean('Timesheet with extra tabs'),
  combined('Timesheet for employer'),
  standard('Original timesheet'),
  supporting('Detailed supporting work report'),
  both('Timesheet with supporting detail'),
  personal('Private notes and correction log');

  const ReportLayout(this.label);
  final String label;
  bool get supportingNotes => this == both || this == supporting;
  String get description => switch (this) {
    clean => 'Includes separate Activity Details and Mileage sheets.',
    combined => 'One sheet with daily time, details and business miles.',
    standard => 'Original timesheet and activity summary for compatibility.',
    supporting => 'Supporting records with work and trip notes. No timesheet.',
    both =>
      'Original timesheet plus supporting detail with work and trip notes.',
    personal => 'For your records only.',
  };
}

// Only public categories and activity labels appear here. Notes belong to
// the explicit supporting layout or the separately opted-in trip column.
String publicActivity(RowData row) {
  final category = row['category'] as String?;
  final kind = row['kind'];
  final label = kind == 'task' || kind == 'manual'
      ? 'Other work'
      : row['activity'] as String;
  return category != null &&
          category != label &&
          category != 'Other work' &&
          category != 'Regular work'
      ? '$label\n$category'
      : label;
}

class ReportSnapshot {
  ReportSnapshot(this.data);
  final Map<String, dynamic> data;

  static Future<ReportSnapshot> read(
    DatabaseExecutor db,
    Preferences prefs,
    PayPeriod period,
    int now,
  ) async {
    if (!period.isValid) {
      throw const FormatException('Choose dates within a 366-day pay period.');
    }
    return build(prefs, period, now, await _work(db), await _trips(db));
  }

  static Future<List<RowData>> _work(DatabaseExecutor db) async =>
      (await db.query(
        'work',
        where: 'deleted = 0',
        orderBy: 'created_at, id',
      )).where(activeWork).toList();
  static Future<List<RowData>> _trips(DatabaseExecutor db) => db.query(
    'mileage',
    where: 'deleted = 0',
    orderBy: 'local_day, created_at, id',
  );

  static ReportSnapshot build(
    Preferences prefs,
    PayPeriod period,
    int now,
    List<RowData> records,
    List<RowData> trips,
  ) {
    final first = period.first;
    final dates = List.generate(
      period.dayCount,
      (index) => daysAfter(first, index),
    );
    final work = records
        .where((row) => workDates(row, now).intersects(period))
        .toList();
    final mileage = tripsBetween(trips, period.first, period.last);
    final allocated = <String, List<int>>{};
    final totals = calculate(
      records,
      first,
      dates.length,
      now,
      credited: allocated,
    );
    return ReportSnapshot({
      'employee': prefs.employee,
      'employer': prefs.employer,
      'workweek': prefs.workweek,
      if (!prefs.weeklySubtotals) 'weekly_subtotals': false,
      if (work.any(ongoing)) 'as_of': now,
      'first': dayKey(first),
      if (dates.length != defaultPayPeriodDays) 'last': dayKey(period.last),
      'days': [
        for (final (index, total) in totals.indexed)
          {
            'day': dayKey(dates[index]),
            'actual': total.actual,
            'estimated': total.estimated,
            'included': total.included,
            'review': total.review,
            'active': total.active,
            'miles': mileageUnits(
              tripsBetween(mileage, dates[index], dates[index]),
            ),
          },
      ],
      'work': work,
      'mileage': mileage,
      'allocated': allocated,
    });
  }

  bool get tripNotes => data['trip_notes'] == true;
  bool get weeklySubtotals => data['weekly_subtotals'] != false;
  int get reviewCount => work.where(needsTimeReview).length;
  int get timerCount => work.where(ongoing).length;
  String get recordState => jsonEncode([
    data['days'],
    data['work'],
    data['mileage'],
    data['allocated'],
  ]);
  String closeout(DateTime today, String? status) {
    if (status == 'submitted') return 'Submitted';
    if (status == 'reopened') return 'Reopened for corrections';
    if (needsReview) return 'Needs review';
    if (!last.isBefore(civil(today)) || work.isEmpty && mileage.isEmpty) {
      return 'In progress';
    }
    return 'Ready to submit';
  }

  String get employee => data['employee'] as String;
  String get employer => data['employer'] as String;
  int get workweek => data['workweek'] as int;
  DateTime get first => DateTime.parse('${data['first']}T00:00:00Z');
  DateTime get last => data['last'] == null
      ? payPeriodStarting(first).last
      : DateTime.parse('${data['last']}T00:00:00Z');
  PayPeriod get period => (first: first, last: last);
  List<RowData> get days => _rows('days');
  List<RowData> get work => _rows('work');
  List<RowData> get mileage => _rows('mileage');
  Map<String, List<int>> get allocated => (data['allocated'] as Map).map(
    (key, values) => MapEntry(key as String, List<int>.from(values as List)),
  );
  List<RowData> _rows(String key) => (data[key] as List)
      .map((row) => Map<String, Object?>.from(row as Map))
      .toList();
  int total(String key) => days.fold(0, (sum, row) => sum + (row[key] as int));
  bool get needsReview => total('review') > 0 || total('active') > 0;
  int get combined => total('actual') + total('estimated');

  List<(int, int)> get weeks {
    final result = <(int, int)>[];
    final count = period.dayCount;
    var start = 0;
    for (var end = 1; end <= count; end++) {
      if (end == count || daysAfter(first, end).weekday == workweek) {
        result.add((start, end));
        start = end;
      }
    }
    return result;
  }

  List<RowData> detailRows() {
    final allocations = allocated;
    final output = <RowData>[];
    final count = period.dayCount;
    for (final row in work) {
      final from = row['start_at'] as int?;
      final to = row['end_at'] as int?;
      final zone = row['zone'] as String;
      for (var index = 0; index < count; index++) {
        final day = daysAfter(first, index);
        if (!appliesToDay(row, day, to ?? data['as_of'] as int? ?? from ?? 0) &&
            (allocations[row['id']]?[index] ?? 0) == 0) {
          continue;
        }
        if (from != null &&
            to != null &&
            to > from &&
            (to <= midnight(day, zone) ||
                from >= midnight(daysAfter(day, 1), zone))) {
          continue;
        }
        final start = from == null
            ? null
            : (from < midnight(day, zone) ? midnight(day, zone) : from);
        final stop = to == null
            ? null
            : (to > midnight(daysAfter(day, 1), zone)
                  ? midnight(daysAfter(day, 1), zone)
                  : to);
        final effectiveEnd =
            stop ??
            (data['as_of'] as int?)?.clamp(
              0,
              midnight(daysAfter(day, 1), zone),
            );
        final raw =
            start == null || effectiveEnd == null || effectiveEnd < start
            ? row['seconds'] as int? ?? 0
            : effectiveEnd ~/ 1000 - start ~/ 1000;
        final credited = allocations[row['id']]?[index] ?? 0;
        final estimate = from == null ? row['unit_estimate'] as int? : null;
        // Older archived snapshots could retain a denied row. Zero credit
        // alone does not mean that its time was already counted elsewhere.
        final status = reviewState(row) == 'denied'
            ? 'Denied'
            : ongoing(row)
            ? 'In progress'
            : needsTimeReview(row)
            ? 'Needs review'
            : raw > credited
            ? (credited == 0 ? 'Already included' : 'Partly included')
            : 'Counted';
        final notes = <String>[
          if ((row['start_note'] as String? ?? '').isNotEmpty && from == start)
            'Clock-in note\n${row['start_note']}',
          if ((row['end_note'] as String? ?? '').isNotEmpty && to == stop)
            'Clock-out note\n${row['end_note']}',
          if ((row['note'] as String).isNotEmpty) row['note'] as String,
        ];
        output.add({
          'day': dayKey(day),
          'sort': start ?? midnight(day, zone),
          'kind': row['kind'],
          'activity': workLabel(row),
          'category': row['category'],
          'start': start == null
              ? null
              : localAt(start, zone).toString().substring(11, 19),
          'end': stop == null
              ? null
              : localAt(
                  stop,
                  stop == to ? row['end_zone'] as String? ?? zone : zone,
                ).toString().substring(11, 19),
          'quantity': from == null ? row['quantity'] : 1,
          'estimate': estimate,
          'raw': raw,
          'actual': estimate == null ? credited : 0,
          'estimated': estimate == null ? 0 : credited,
          'miles': 0,
          'status': status,
          'notes': notes.join('\n'),
        });
      }
    }
    for (final trip in mileage) {
      output.add({
        'day': trip['local_day'],
        'sort': trip['created_at'],
        'activity': 'Business mileage',
        'kind': 'mileage',
        'actual': 0,
        'estimated': 0,
        'miles': trip['units'],
        'notes': trip['note'],
      });
    }
    return output..sort((a, b) {
      final byDay = (a['day'] as String).compareTo(b['day'] as String);
      return byDay == 0
          ? (a['sort'] as int).compareTo(b['sort'] as int)
          : byDay;
    });
  }

  /// Each line starts with its contribution to Time worked, including
  /// explicit zeroes for included and unresolved activities. Never use notes.
  Map<String, List<String>> creditLines() {
    final result = <String, List<String>>{};
    String duration(int seconds) =>
        [seconds ~/ 3600, (seconds ~/ 60) % 60, seconds % 60].indexed
            .map(
              (part) => part.$2.toString().padLeft(part.$1 == 0 ? 1 : 2, '0'),
            )
            .join(':');
    for (final row in detailRows()) {
      if (row['kind'] == 'mileage') continue;
      final credited = (row['actual'] as int) + (row['estimated'] as int);
      final activity = publicActivity(row).replaceAll('\n', ', ');
      final qty = communicationLabels.containsKey(row['kind'])
          ? ' × ${row["quantity"]}'
          : '';
      final per = row['estimate'] == null
          ? ''
          : ' at ${duration(row["estimate"] as int)} each';
      final span = row['start'] == null
          ? ''
          : '   ${_shortClock(row["start"] as String)}–${row["end"] == null ? "open" : _shortClock(row["end"] as String)}';
      final status = switch (row['status']) {
        'Counted' => '',
        'Already included' => '   (already included)',
        'Partly included' =>
          '   (${duration((row['raw'] as int) - credited)} already included)',
        _ => '   (${row["status"]})',
      };
      (result[row['day'] as String] ??= []).add(
        '${duration(credited)}    $activity$qty$per$span$status',
      );
    }
    return result;
  }

  /// Explains the credited time using activity labels without including private notes.
  Map<String, String> timeDetails() {
    final byDay = <String, List<RowData>>{};
    for (final record in detailRows()) {
      (byDay[record['day'] as String] ??= []).add(record);
    }

    return {
      for (final day in days)
        day['day'] as String: _describeTime(
          byDay[day['day']] ?? const [],
          needsReview: (day['review'] as int) > 0 || (day['active'] as int) > 0,
        ),
    };
  }
}

String _describeTime(List<RowData> records, {required bool needsReview}) {
  final sessions = <String>[];
  final actual = <String, int>{};
  final additional = <String, int>{};
  final messageCounts = <String, int>{};
  for (final record in records) {
    final kind = record['kind'];
    final category = record['category'];
    final label = switch (kind) {
      'clock' => 'Clocked work',
      'text_in' => 'Texts received',
      'text_out' => 'Texts sent',
      'email_in' => 'Emails received',
      'email_out' => 'Emails sent',
      'call_in' || 'call_out' => 'Calls',
      _ =>
        workCategories.contains(category) ? category as String : 'Other work',
    };
    final recorded = record['actual'] as int;
    final estimated = record['estimated'] as int;
    final start = record['start'] as String?;
    final end = record['end'] as String?;
    if (recorded > 0 && kind == 'clock' && start != null && end != null) {
      sessions.add(
        'Clocked ${_shortClock(start)}–${_shortClock(end)} (${durationText(recorded)})',
      );
    } else if (recorded > 0) {
      actual.update(
        label,
        (value) => value + recorded,
        ifAbsent: () => recorded,
      );
    }
    if (estimated > 0) {
      additional.update(
        label,
        (value) => value + estimated,
        ifAbsent: () => estimated,
      );
      if (communicationLabels.containsKey(kind)) {
        final count = record['quantity'] as int;
        messageCounts.update(
          label,
          (value) => value + count,
          ifAbsent: () => count,
        );
      }
    }
  }
  final actualParts = [
    ...sessions,
    for (final entry in actual.entries)
      '${entry.key} ${durationText(entry.value)}',
  ];
  final additionalParts = [
    for (final entry in additional.entries)
      '${entry.key}${messageCounts[entry.key] == null ? '' : ' (${messageCounts[entry.key]})'} ${durationText(entry.value)}',
  ];
  return [
    if (actualParts.isNotEmpty) actualParts.join(' • '),
    if (additionalParts.isNotEmpty) additionalParts.join(' • '),
    if (needsReview) 'Entries pending review',
    if (actualParts.isEmpty && additionalParts.isEmpty && !needsReview)
      'No working time recorded',
  ].join('\n');
}

String _shortClock(String time) =>
    time.endsWith(':00') ? time.substring(0, 5) : time;

String durationText(int seconds) {
  final minutes = (seconds ~/ 60 % 60).toString().padLeft(2, '0');
  final remainder = seconds % 60;
  return '${seconds ~/ 3600}:$minutes${remainder == 0 ? '' : ':${remainder.toString().padLeft(2, '0')}'}';
}

typedef MakeWorkbook =
    Uint8List Function(
      ReportSnapshot snapshot,
      ReportLayout layout,
      int revision,
      DateTime generated,
      String comments,
      bool practice,
    );

class ArchivedReport {
  ArchivedReport(this.row, this.status);
  final RowData row;
  final String status;
  String get id => row['id'] as String;
  int get revision => row['revision'] as int;
  String get filename => row['filename'] as String;
  String get comments => row['comments'] as String;
  ReportLayout get layout =>
      ReportLayout.values.byName(row['layout'] as String);
  bool get submitted => row['submitted_at'] != null;
  Uint8List get bytes => row['workbook'] as Uint8List;
  DateTime get generated =>
      DateTime.fromMillisecondsSinceEpoch(row['generated_at'] as int);
  ReportSnapshot get snapshot => ReportSnapshot(
    jsonDecode(row['snapshot'] as String) as Map<String, dynamic>,
  );
}

Preferences _settings(List<RowData> rows, Preferences fallback) => rows.isEmpty
    ? fallback
    : Preferences.fromJson(
        jsonDecode(rows.single['payload'] as String) as Map<String, dynamic>,
      );

extension Reports on Store {
  static PayPeriod _range(DateTime day, DateTime? last, Preferences settings) {
    if (last != null) return (first: civil(day), last: civil(last));
    return settings.payPeriodFor(day) ??
        (throw const FormatException('No pay period covers this date.'));
  }

  Future<ReportSnapshot> preview(
    DateTime start,
    Preferences settings, {
    DateTime? last,
  }) => db.transaction(
    (txn) => ReportSnapshot.read(
      txn,
      settings,
      _range(start, last, settings),
      DateTime.now().millisecondsSinceEpoch,
    ),
  );

  Future<ArchivedReport> saveReport(
    DateTime first,
    Preferences fallback,
    ReportLayout layout,
    String comments,
    MakeWorkbook workbook, {
    bool tripNotes = false,
    DateTime? last,
  }) async => db.transaction((txn) async {
    if (layout == ReportLayout.personal) {
      throw ArgumentError(
        'Private corrections are not archived with timesheets.',
      );
    }
    final prefs = _settings(await txn.query('preferences'), fallback);
    final generated = DateTime.now();
    final snap = await ReportSnapshot.read(
      txn,
      prefs,
      _range(first, last, prefs),
      generated.millisecondsSinceEpoch,
    );
    if (tripNotes && layout == ReportLayout.clean) {
      snap.data['trip_notes'] = true;
    }
    first = snap.first;
    await txn.insert('periods', {
      'id': Store.id.v4(),
      'start_day': dayKey(first),
      'end_day': dayKey(snap.last),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    final period = (await txn.query(
      'periods',
      where: 'start_day = ? AND end_day = ?',
      whereArgs: [dayKey(first), dayKey(snap.last)],
    )).single;
    final previous = (await txn.query(
      'reports',
      where: 'period_id = ?',
      whereArgs: [period['id']],
    )).firstOrNull;
    if (previous?['status'] == 'submitted') {
      throw const FormatException(
        'Reopen this pay period before creating a revised report.',
      );
    }
    final report = previous?['id'] as String? ?? Store.id.v4();
    if (previous == null) {
      await txn.insert('reports', {
        'id': report,
        'period_id': period['id'],
        'status': 'draft',
      });
    }
    final maxRevision =
        (await txn.rawQuery(
              'SELECT MAX(revision) AS latest FROM report_revisions WHERE report_id = ?',
              [report],
            )).single['latest']
            as int? ??
        0;
    final revision = maxRevision + 1;
    final name = reportFilename(snap, layout, revision, practice);
    final row = {
      'id': Store.id.v4(),
      'report_id': report,
      'revision': revision,
      'generated_at': generated.millisecondsSinceEpoch,
      'snapshot': jsonEncode(snap.data),
      'filename': name,
      'workbook': workbook(
        snap,
        layout,
        revision,
        generated,
        comments,
        practice,
      ),
      'layout': layout.name,
      'comments': comments,
    };
    await txn.insert('report_revisions', row);
    return ArchivedReport(row, previous?['status'] as String? ?? 'draft');
  });

  Future<Set<PayPeriod>> changedSubmissions(
    Preferences prefs,
  ) => db.transaction((txn) async {
    final changed = <PayPeriod>{};
    final rows = await txn.rawQuery('''SELECT v.snapshot FROM report_revisions v
      JOIN reports r ON r.id=v.report_id WHERE r.status='submitted' AND v.submitted_at IS NOT NULL
      AND v.revision=(SELECT MAX(s.revision) FROM report_revisions s
        WHERE s.report_id=r.id AND s.submitted_at IS NOT NULL)''');
    final now = DateTime.now().millisecondsSinceEpoch;
    if (rows.isEmpty) return changed;
    final records = await ReportSnapshot._work(txn);
    final mileage = await ReportSnapshot._trips(txn);
    for (final row in rows) {
      final saved = ReportSnapshot(
        jsonDecode(row['snapshot'] as String) as Map<String, dynamic>,
      );
      final current = ReportSnapshot.build(
        prefs,
        saved.period,
        now,
        records,
        mileage,
      );
      if (saved.recordState != current.recordState) changed.add(saved.period);
    }
    return changed;
  });

  Future<List<RowData>> reportIndex() => db.rawQuery('''
    SELECT v.id, v.revision, v.filename, v.generated_at, v.submitted_at, v.layout, r.status, p.start_day, p.end_day
    FROM report_revisions v JOIN reports r ON r.id = v.report_id
    JOIN periods p ON p.id = r.period_id ORDER BY p.start_day DESC, p.end_day DESC, v.revision DESC
  ''');

  Future<ArchivedReport> archivedReport(String id) async {
    final row = (await db.rawQuery(
      'SELECT v.*, r.status FROM report_revisions v JOIN reports r ON r.id = v.report_id WHERE v.id = ?',
      [id],
    )).single;
    return ArchivedReport(row, row['status'] as String);
  }

  Future<void> reopenPeriod(DateTime day, {DateTime? last}) async =>
      db.transaction((txn) async {
        final matches = await txn.rawQuery(
          '''SELECT r.id, p.end_day FROM reports r
        JOIN periods p ON p.id=r.period_id WHERE r.status='submitted' AND p.start_day=?''',
          [dayKey(day)],
        );
        final selected = matches.where(
          (row) => last == null || row['end_day'] == dayKey(last),
        );
        if (selected.length != 1) {
          throw const FormatException(
            'Choose the exact dates of a submitted report.',
          );
        }
        await txn.update(
          'reports',
          {
            'status': 'reopened',
            'reopened_at': DateTime.now().millisecondsSinceEpoch,
          },
          where: "id=? AND status='submitted'",
          whereArgs: [selected.single['id']],
        );
      });

  Future<void> submitReport(
    ArchivedReport selected,
    Preferences fallback,
  ) async => db.transaction((txn) async {
    final row = (await txn.rawQuery(
      'SELECT v.*, r.status FROM report_revisions v JOIN reports r ON r.id = v.report_id WHERE v.id = ?',
      [selected.id],
    )).single;
    if (row['status'] == 'submitted' ||
        row['submitted_at'] != null ||
        ![
          ReportLayout.clean.name,
          ReportLayout.combined.name,
          ReportLayout.standard.name,
          ReportLayout.both.name,
        ].contains(row['layout'])) {
      throw const FormatException(
        'Choose a new timesheet to mark this period as submitted.',
      );
    }
    final now = DateTime.now();
    final current = await ReportSnapshot.read(
      txn,
      // Use this revision's presentation flag when rebuilding its snapshot.
      // Adding it later changes JSON key order and can reject untouched work.
      _settings(
        await txn.query('preferences'),
        fallback,
      ).copy({'weekly_subtotals': selected.snapshot.weeklySubtotals}),
      selected.snapshot.period,
      now.millisecondsSinceEpoch,
    );
    if (current.needsReview) {
      throw const FormatException(
        'Finish open timers and resolve entries that need review first.',
      );
    }
    if (selected.snapshot.tripNotes) current.data['trip_notes'] = true;
    if (jsonEncode(current.data) != row['snapshot']) {
      throw const FormatException(
        'Your records changed. Generate a fresh timesheet first.',
      );
    }
    await txn.update(
      'report_revisions',
      {'submitted_at': now.millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [selected.id],
    );
    await txn.update(
      'reports',
      {'status': 'submitted'},
      where: 'id = ?',
      whereArgs: [row['report_id']],
    );
  });
}

PayPeriod reportPeriod(RowData row) => (
  first: DateTime.parse('${row['start_day']}T00:00:00Z'),
  last: DateTime.parse('${row['end_day']}T00:00:00Z'),
);

String reportFilename(
  ReportSnapshot snap,
  ReportLayout layout,
  int revision,
  bool practice,
) {
  final employee = snap.employee
      .split(RegExp(r'\s+'))
      .first
      .replaceAll(RegExp('[^A-Za-z0-9_-]'), '');
  final kind = switch (layout) {
    ReportLayout.supporting => 'Supporting_Work',
    ReportLayout.personal => 'Private_Corrections',
    _ => 'Timesheet',
  };
  return '${practice ? 'PRACTICE_' : ''}${employee.isEmpty ? 'Employee' : employee}_${kind}_${dayKey(snap.first)}_to_${dayKey(snap.last)}${revision > 1 ? '_Rev$revision' : ''}.xlsx';
}

String? correctionDay(String entry) =>
    (jsonDecode(entry) as Map<String, dynamic>)['local_day'] as String?;

/// Closeout depends solely on personal records and report history.
class PeriodIndex {
  PeriodIndex(this.reports, this.trips, this.changed);
  final List<RowData> reports, trips;
  final Set<PayPeriod> changed;
  static Future<PeriodIndex> load(Store store, Preferences prefs) async =>
      PeriodIndex(
        await store.reportIndex(),
        await store.mileageRecords(),
        await store.changedSubmissions(prefs),
      );

  String periodStatus(PayPeriod period) => switch (reports
      .where((row) => reportPeriod(row) == period)
      .firstOrNull?['status']) {
    'submitted' => 'Submitted',
    'reopened' => 'Reopened for corrections',
    'draft' => 'Draft saved',
    _ => 'No report generated',
  };

  Set<DateTime>? _dates;
  List<RowData>? _source;
  DateTime? _today;
  Set<DateTime> dates(DateTime today, List<RowData> work, int now) {
    if (_source != work || today != _today) {
      _today = today;
      _source = work;
      _dates = activityDates(work, trips, now);
    }
    return _dates!;
  }

  List<PayPeriod> pending(
    DateTime today,
    Preferences settings,
    List<RowData> work,
    int now,
  ) {
    final candidates = <PayPeriod>{};
    final saved = reports.map(reportPeriod).toSet();
    for (final d in dates(today, work, now).where((d) => d.isBefore(today))) {
      final p = settings.payPeriodFor(d);
      if (p != null) {
        candidates.add(p);
      } else {
        candidates.addAll(saved.where((period) => period.contains(d)));
      }
    }
    return candidates
        .where((p) => p.last.isBefore(today) && periodStatus(p) != 'Submitted')
        .toList()
      ..sort((a, b) => b.first.compareTo(a.first));
  }

  Set<DateTime> uncovered(
    DateTime today,
    Preferences settings,
    List<RowData> work,
    int now,
  ) => dates(today, work, now)
      .where(
        (date) =>
            date.isBefore(today) &&
            settings.payPeriodFor(date) == null &&
            !reports.any((row) => reportPeriod(row).contains(date)),
      )
      .toSet();
}
