import 'dart:convert';
import 'dart:typed_data';

import 'calendar.dart';
import 'report_data.dart';
import 'store.dart';
import 'work.dart';

const breakdownTitle = 'Detailed Work Breakdown';

typedef BreakdownEntry = ({
  DateTime day,
  String item,
  int seconds,
  String description,
});

// The preview, Excel file and archived copy all use the same credited entries.
class WorkBreakdown {
  WorkBreakdown(this.employee, this.employer, this.draft, this.entries);

  final String employee, employer;
  final bool draft;
  final List<BreakdownEntry> entries;
  int get total => entries.fold(0, (sum, row) => sum + row.seconds);

  factory WorkBreakdown.fromReport(ReportSnapshot report) {
    final entries = <BreakdownEntry>[];
    for (final row in report.detailRows()) {
      if (row['kind'] == 'mileage' || row['status'] == 'Denied') continue;
      final credit = (row['actual'] as int) + (row['estimated'] as int);
      final activity = row['activity'] as String;
      final category = row['category'] as String?;
      final batch = communicationLabels.containsKey(row['kind']);
      final quantity = row['quantity'] as int;
      final item = batch && quantity > 1 ? '${activity}s' : activity;
      final start = row['start'] as String?;
      final end = row['end'] as String?;
      final included = (row['raw'] as int) - credit;
      final context = [
        if (batch) '$quantity ${item.toLowerCase()}.',
        if (start != null)
          '${_clock(start)}–${end == null ? "open" : _clock(end)}',
        if (category != null &&
            category != item &&
            category != 'Regular work' &&
            category != 'Other work' &&
            category.isNotEmpty)
          category,
        if (row['status'] == 'Needs review')
          'Needs review.'
        else ...[
          if (row['status'] == 'In progress') 'In progress.',
          if (included > 0 && credit == 0) 'Already included in recorded time.',
          if (included > 0 && credit > 0)
            '${Duration(seconds: included).toString().split('.').first} already included in recorded time.',
        ],
      ].join('   ');
      final notes = row['notes'] as String;
      final oneLine =
          context.length + notes.length <= 55 && !notes.contains('\n');
      final description = [
        if (context.isNotEmpty) context,
        if (notes.isNotEmpty) notes,
      ].join(oneLine ? '   ' : '\n');
      entries.add((
        day: DateTime.parse('${row["day"]}T00:00:00Z'),
        item: item,
        seconds: credit,
        description: description,
      ));
    }
    final data = WorkBreakdown(
      report.employee,
      report.employer,
      report.needsReview,
      entries,
    );
    if (data.total != report.combined) {
      throw const FormatException(
        'The breakdown does not match the timesheet. Check the work entries before exporting.',
      );
    }
    return data;
  }

  static String _clock(String value) =>
      value.endsWith(':00') ? value.substring(0, 5) : value;

  // Keep only the fields that were actually shown, never the correction log.
  String encode() => jsonEncode({
    'employee': employee,
    'employer': employer,
    'draft': draft,
    'entries': [
      for (final e in entries)
        {
          'day': dayKey(e.day),
          'item': e.item,
          'seconds': e.seconds,
          'description': e.description,
        },
    ],
  });

  factory WorkBreakdown.decode(String text) {
    final data = jsonDecode(text) as Map<String, dynamic>;
    return WorkBreakdown(
      data['employee'] as String,
      data['employer'] as String,
      data['draft'] as bool,
      [
        for (final e in (data['entries'] as List).cast<Map<String, dynamic>>())
          (
            day: DateTime.parse('${e["day"]}T00:00:00Z'),
            item: e['item'] as String,
            seconds: e['seconds'] as int,
            description: e['description'] as String,
          ),
      ],
    );
  }

  void validate(PayPeriod period) {
    if (entries.any(
      (e) =>
          e.seconds < 0 ||
          e.day.isBefore(period.first) ||
          e.day.isAfter(period.last),
    )) {
      throw const FormatException(
        'A saved work breakdown has invalid entries.',
      );
    }
  }
}

class SavedBreakdown {
  SavedBreakdown(this.row);
  final RowData row;
  PayPeriod get period => reportPeriod(row);
  int get copy => row['copy'] as int;
  DateTime get generated =>
      DateTime.fromMillisecondsSinceEpoch(row['generated_at'] as int);
  String get filename => row['filename'] as String;
  Uint8List get bytes => row['workbook'] as Uint8List;
  late final data = WorkBreakdown.decode(row['snapshot'] as String);
}

typedef BreakdownWriter =
    Uint8List Function(
      WorkBreakdown data,
      PayPeriod period,
      DateTime generated,
      bool practice,
    );

extension Breakdowns on Store {
  Future<List<RowData>> breakdownIndex() => db.query(
    'breakdowns',
    columns: ['id', 'start_day', 'end_day', 'copy', 'generated_at'],
    orderBy: 'start_day DESC, end_day DESC, copy DESC',
  );

  Future<SavedBreakdown> archivedBreakdown(String id) async => SavedBreakdown(
    (await db.query('breakdowns', where: 'id=?', whereArgs: [id])).single,
  );

  Future<SavedBreakdown> saveBreakdown(
    PayPeriod period,
    Preferences prefs,
    BreakdownWriter write,
  ) => db.transaction((txn) async {
    final generated = DateTime.now();
    final report = await ReportSnapshot.read(
      txn,
      prefs,
      period,
      generated.millisecondsSinceEpoch,
    );
    final data = WorkBreakdown.fromReport(report);
    final first = dayKey(period.first), last = dayKey(period.last);
    final latest =
        (await txn.rawQuery(
              'SELECT MAX(copy) FROM breakdowns WHERE start_day=? AND end_day=?',
              [first, last],
            )).single.values.single
            as int?;
    final copy = (latest ?? 0) + 1;
    final name = data.employee
        .split(RegExp(r'\s+'))
        .first
        .replaceAll(RegExp('[^A-Za-z0-9_-]'), '');
    final row = {
      'id': Store.id.v4(),
      'start_day': first,
      'end_day': last,
      'copy': copy,
      'generated_at': generated.millisecondsSinceEpoch,
      'snapshot': data.encode(),
      'filename':
          '${practice ? "PRACTICE_" : ""}${name.isEmpty ? "Employee" : name}_Detailed_Work_Breakdown_${first}_to_${last}_$copy.xlsx',
      'workbook': write(data, period, generated, practice),
    };
    await txn.insert('breakdowns', row);
    return SavedBreakdown(row);
  });
}
