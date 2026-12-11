import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'calendar.dart';
import 'jobs.dart';
import 'mileage.dart';
import 'store.dart';
import 'work.dart';

enum ReportLayout {
  standard('Standard timesheet'),
  supporting('Detailed supporting work report'),
  both('Timesheet with supporting detail'),
  personal('Private notes and correction log');

  const ReportLayout(this.label);
  final String label;
}

class ReportSnapshot {
  ReportSnapshot(this.data);
  final Map<String, dynamic> data;

  static Future<ReportSnapshot> read(
    DatabaseExecutor db,
    Preferences prefs,
    PayPeriod period,
    int now, {
    Job? job,
  }) async {
    if (!period.isValid) {
      throw const FormatException('Choose dates within a 366-day pay period.');
    }
    final first = period.first;
    final dates = List.generate(
      period.dayCount,
      (index) => daysAfter(first, index),
    );
    final records = await db.query(
      'work',
      where: 'deleted = 0',
      orderBy: 'created_at, id',
    );
    final scoped = job == null
        ? records
        : records.where((row) => row['job_id'] == job.id).toList();
    final work = scoped
        .where((row) => dates.any((date) => appliesToDay(row, date, now)))
        .map(_snapshotRecord)
        .toList();
    final mileage = tripsBetween(
      await db.query(
        'mileage',
        where: job == null ? 'deleted = 0' : 'deleted = 0 AND job_id = ?',
        whereArgs: job == null ? null : [job.id],
        orderBy: 'local_day, created_at, id',
      ),
      dates.first,
      dates.last,
    ).map(_snapshotRecord).toList();
    final allocated = <String, List<int>>{};
    final totals = calculate(
      scoped,
      first,
      dates.length,
      now,
      credited: allocated,
    );
    final conflicts = job == null
        ? <String>[]
        : _crossJobOverlaps(work, records, job.id, period, now);
    return ReportSnapshot({
      'employee': prefs.employee,
      'employer': prefs.employer,
      if (job != null) 'job': job.toRow(),
      if (conflicts.isNotEmpty) 'job_conflicts': conflicts,
      'workweek': prefs.workweek,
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

  String get employee => data['employee'] as String;
  String get employer => data['employer'] as String;
  Job? get job => data['job'] == null
      ? null
      : Job.fromRow(data['job'] as Map<String, dynamic>);
  List<String> get jobConflicts =>
      List<String>.from(data['job_conflicts'] as List? ?? const []);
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
  bool get needsReview =>
      total('review') > 0 || total('active') > 0 || jobConflicts.isNotEmpty;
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
        if (!appliesToDay(row, day, to ?? from ?? 0) &&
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
        final raw = start == null || stop == null || stop < start
            ? row['seconds'] as int? ?? 0
            : stop ~/ 1000 - start ~/ 1000;
        final credited = allocations[row['id']]?[index] ?? 0;
        final estimate = row['unit_estimate'] as int?;
        final classification = row['classification'] as String;
        final status = ongoing(row)
            ? 'In progress'
            : row['issue'] != null || classification == 'review'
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

RowData _snapshotRecord(RowData row) =>
    row['job_id'] == null ? (Map.of(row)..remove('job_id')) : row;

List<String> _crossJobOverlaps(
  List<RowData> work,
  List<RowData> records,
  String jobId,
  PayPeriod period,
  int now,
) {
  final others = records
      .where(
        (row) =>
            row['job_id'] != null &&
            row['job_id'] != jobId &&
            row['start_at'] != null &&
            row['issue'] == null,
      )
      .toList();
  return [
    for (final row in work)
      if (row['start_at'] case final int start)
        if (row['issue'] == null)
          if (others.any((other) {
            final zone = row['zone'] as String;
            final from = math.max(start, midnight(period.first, zone));
            final until = math.min(
              row['end_at'] as int? ?? now,
              midnight(daysAfter(period.last, 1), zone),
            );
            return math.max(from, other['start_at'] as int) <
                math.min(until, other['end_at'] as int? ?? now);
          }))
            row['id'] as String,
  ];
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
        'Clocked ${_shortClock(start)}–${_shortClock(end)} (${_timeValue(recorded)})',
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
      '${entry.key} ${_timeValue(entry.value)}',
  ];
  final additionalParts = [
    for (final entry in additional.entries)
      '${entry.key}${messageCounts[entry.key] == null ? '' : ' (${messageCounts[entry.key]})'} ${_timeValue(entry.value)}',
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

String _timeValue(int seconds) {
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

String _jobFilter(String? jobId) =>
    jobId == null ? 'job_id IS NULL' : 'job_id = ?';

extension Reports on Store {
  Future<ReportSnapshot> preview(
    DateTime start,
    Preferences settings, {
    DateTime? last,
    String? jobId,
  }) => db.transaction(
    (txn) async => ReportSnapshot.read(
      txn,
      settings,
      (
        first: civil(start),
        last: last == null ? payPeriodStarting(start).last : civil(last),
      ),
      DateTime.now().millisecondsSinceEpoch,
      job: jobId == null ? null : await readJob(txn, jobId),
    ),
  );

  Future<ArchivedReport> saveReport(
    DateTime first,
    Preferences fallback,
    ReportLayout layout,
    String comments,
    MakeWorkbook workbook, {
    DateTime? last,
    String? jobId,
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
      (
        first: civil(first),
        last: last == null ? payPeriodStarting(first).last : civil(last),
      ),
      generated.millisecondsSinceEpoch,
      job: jobId == null ? null : await readJob(txn, jobId),
    );
    if (snap.jobConflicts.isNotEmpty) {
      throw const FormatException(
        'Resolve overlapping time assigned to different jobs before generating an invoice.',
      );
    }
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
      where: 'period_id = ? AND ${_jobFilter(jobId)}',
      whereArgs: [period['id'], if (jobId != null) jobId],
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
        'job_id': jobId,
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

  Future<List<RowData>> reportIndex({String? jobId}) => db.rawQuery(
    '''
    SELECT v.id, v.revision, v.filename, v.generated_at, v.submitted_at, v.layout, r.status, p.start_day, p.end_day
    FROM report_revisions v JOIN reports r ON r.id = v.report_id
    JOIN periods p ON p.id = r.period_id WHERE r.${_jobFilter(jobId)}
    ORDER BY p.start_day DESC, p.end_day DESC, v.revision DESC
  ''',
    [if (jobId != null) jobId],
  );

  Future<ArchivedReport> archivedReport(String id) async {
    final row = (await db.rawQuery(
      'SELECT v.*, r.status FROM report_revisions v JOIN reports r ON r.id = v.report_id WHERE v.id = ?',
      [id],
    )).single;
    return ArchivedReport(row, row['status'] as String);
  }

  Future<void> reopenPeriod(
    DateTime day, {
    DateTime? last,
    String? jobId,
  }) async {
    await db.rawUpdate(
      '''
      UPDATE reports SET status = 'reopened', reopened_at = ?
      WHERE status = 'submitted' AND ${_jobFilter(jobId)} AND period_id = (SELECT id FROM periods WHERE start_day = ? AND end_day = ?)
    ''',
      [
        DateTime.now().millisecondsSinceEpoch,
        if (jobId != null) jobId,
        dayKey(day),
        dayKey(last ?? payPeriodStarting(day).last),
      ],
    );
  }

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
          ReportLayout.standard.name,
          ReportLayout.both.name,
        ].contains(row['layout'])) {
      throw const FormatException(
        'Choose a new standard timesheet to mark this period as submitted.',
      );
    }
    final now = DateTime.now();
    final archived = ArchivedReport(row, row['status'] as String).snapshot;
    final current = await ReportSnapshot.read(
      txn,
      _settings(await txn.query('preferences'), fallback),
      archived.period,
      now.millisecondsSinceEpoch,
      job: archived.job,
    );
    if (current.needsReview) {
      throw const FormatException(
        'Finish open timers and resolve entries that need review first.',
      );
    }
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
  final job = snap.job;
  final jobName = job?.name.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_') ?? '';
  final shortJobName = jobName.substring(0, math.min(jobName.length, 40));
  final kind = switch (layout) {
    ReportLayout.supporting => 'Supporting_Work',
    ReportLayout.personal => 'Private_Corrections',
    _ =>
      job == null
          ? 'Timesheet'
          : 'Invoice_${shortJobName}_${job.id.split('-').first}',
  };
  return '${practice ? 'PRACTICE_' : ''}${employee.isEmpty ? 'Employee' : employee}_${kind}_${dayKey(snap.first)}_to_${dayKey(snap.last)}${revision > 1 ? '_Rev$revision' : ''}.xlsx';
}

String? correctionDay(String entry) =>
    (jsonDecode(entry) as Map<String, dynamic>)['local_day'] as String?;
