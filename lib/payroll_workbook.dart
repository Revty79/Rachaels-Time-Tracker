part of 'xlsx.dart';

String _reportTitle(String title, ReportSnapshot data, bool practice) =>
    '${practice ? "PRACTICE  /  " : ""}${data.needsReview ? "DRAFT  /  " : ""}$title';

void _identity(
  ExcelSheet sheet,
  ReportSnapshot data,
  int revision,
  DateTime generated,
) {
  void line(String name, String value, String key, Object amount) {
    sheet.span('C', 'D');
    sheet.row([
      name,
      ExcelValue(value, ExcelFormat.wrap),
      null,
      key,
      amount,
    ], height: _height(value, 28) + 4);
  }

  line(
    'Employee',
    data.employee,
    'Generated',
    ExcelValue.date(generated, compact: true),
  );
  line(
    'Employer',
    data.employer,
    'Revision',
    ExcelValue(revision, ExcelFormat.quantity),
  );
  sheet.row([
    'Pay period begins',
    ExcelValue.date(data.first, compact: true),
    null,
    'Pay period ends',
    ExcelValue.date(data.last, compact: true),
  ], height: 19);
}

ExcelSheet _payrollSheet(
  ReportSnapshot data,
  bool practice,
  int revision,
  DateTime generated,
  String comments,
) {
  final sheet = ExcelSheet('Timesheet', [24, 17, 86, 17]);
  sheet.span('B', 'E');
  sheet.title(_reportTitle('Pay-period timesheet', data, practice));
  sheet.rows[2] = ExcelRow([
    'Timesheet',
    'Revision $revision',
    const ExcelValue('Generated', ExcelFormat.caption),
    ExcelValue.date(generated, compact: true),
  ], height: 18);
  void identity(String label, DateTime day, String role, String name) {
    sheet.span('D', 'E');
    sheet.row([
      label,
      ExcelValue.date(day, compact: true),
      ExcelValue('$role    $name', ExcelFormat.timeNote),
    ], height: _height(name, 65) + 5);
  }

  identity('Pay period begins', data.first, 'Employee', data.employee);
  identity('Pay period ends', data.last, 'Employer', data.employer);
  sheet.row([]);
  final top = <Object?>[], bottom = <Object?>[];
  sheet.row(top, style: RowStyle.total, height: 25);
  sheet.row(bottom, style: RowStyle.subtotal, height: 19);
  sheet.row([]);
  sheet.heading(['Date', 'Time worked', 'Time details', 'Business miles']);
  sheet.frozen = sheet.next - 1;
  final days = data.days;
  final details = data.creditLines();
  final start = sheet.next;
  final weekly = <int>[];
  for (final (from, end) in data.weeks) {
    final first = sheet.next;
    for (var i = from; i < end; i++) {
      final day = days[i];
      final recorded = day['actual'] as int;
      final extra = day['estimated'] as int;
      final lines = details[day['day']] ?? [];
      final style = i.isOdd ? RowStyle.alternate : RowStyle.plain;
      // Keep a single duration and mileage value even across continuation lines.
      final pieces = _paragraphs(lines.join('\n'), 73);
      for (final (j, note) in pieces.indexed) {
        sheet.row(
          [
            j == 0 ? ExcelValue.date(excelDay(day)) : 'Continued',
            if (j == 0) ExcelValue.time(recorded + extra) else null,
            ExcelValue(note, ExcelFormat.timeNote),
            if (j == 0) ExcelValue.distance(day['miles'] as int) else null,
          ],
          height: _height(note, 73) + 3,
          style: style,
        );
      }
    }
    if (data.weeklySubtotals) {
      final last = sheet.next - 1;
      weekly.add(sheet.next);
      int sum(String key) =>
          days.sublist(from, end).fold(0, (n, r) => n + (r[key] as int));
      String formula(String col) => 'SUM($col$first:$col$last)';
      sheet.row(
        [
          end - from == 7 ? 'Week subtotal' : 'Partial week subtotal',
          ExcelValue.time(sum('actual') + sum('estimated'), formula('C')),
          null,
          ExcelValue.distance(sum('miles'), formula('E')),
        ],
        style: RowStyle.subtotal,
        height: 19,
      );
    }
  }
  final total = sheet.next;
  String rollup(String col) => weekly.isEmpty
      ? 'SUM($col$start:$col${total - 1})'
      : 'SUM(${weekly.map((n) => "$col$n").join(",")})';
  final miles = data.total('miles');
  sheet.row(
    [
      'Pay-period total',
      ExcelValue.time(data.combined, rollup('C')),
      null,
      ExcelValue.distance(miles, rollup('E')),
    ],
    style: RowStyle.total,
    height: 22,
  );
  top.addAll([
    'Total time worked',
    ExcelValue(data.combined / 86400, ExcelFormat.headline, 'C$total'),
    const ExcelValue('Recorded time', ExcelFormat.caption),
    ExcelValue.time(data.total('actual')),
  ]);
  bottom.addAll([
    'Business miles',
    ExcelValue.distance(miles, 'E$total'),
    const ExcelValue('Additional activity time', ExcelFormat.caption),
    ExcelValue.time(data.total('estimated')),
  ]);
  sheet.row([]);
  sheet.comments(comments);
  sheet.row(
    ['Employee signature', null, 'Approval', 'Approval date'],
    style: RowStyle.subtotal,
    height: 20,
  );
  sheet.row([
    '____________________',
    null,
    '______________________________________',
    '______________',
  ], height: 31);
  sheet.fitShortReport();
  return sheet;
}

ExcelValue _wall(Object? value) => value == null
    ? const ExcelValue('')
    : ExcelValue(ExcelValue.clock(value as String).value, ExcelFormat.wall);

ExcelSheet _detailSheet(ReportSnapshot data, bool practice) {
  final sheet = ExcelSheet('Activity Details', [
    15,
    31,
    12,
    12,
    7,
    16,
    15,
    15,
    23,
  ]);
  sheet.span('B', 'J');
  sheet.title(_reportTitle('Work by activity', data, practice));
  sheet.merges.add('B3:J3');
  sheet.rows[2] = const ExcelRow([
    'Start and end times use the 24-hour clock.',
  ], height: 17);
  sheet.span('B', 'J');
  sheet.row([
    '${data.employee}    ${fullDate(data.first)} – ${fullDate(data.last)}',
  ], height: 20);
  sheet.row(
    [
      'Recorded',
      ExcelValue.time(data.total('actual'), 'Timesheet!E8'),
      null,
      null,
      null,
      'Additional',
      ExcelValue.time(data.total('estimated'), 'Timesheet!E9'),
      null,
      null,
    ],
    style: RowStyle.subtotal,
    height: 21,
  );
  sheet.heading([
    'Date',
    'Activity',
    'Start',
    'End',
    'Qty',
    'Basis',
    'Duration',
    'Time counted',
    'How counted',
  ]);
  sheet.frozen = sheet.next - 1;
  final first = sheet.next;
  for (final (index, row)
      in data.detailRows().where((r) => r['kind'] != 'mileage').indexed) {
    final name = publicActivity(row);
    final raw = ExcelValue.time(row['raw'] as int);
    final actual = row['actual'] as int;
    final extra = row['estimated'] as int;
    final status = row['status'] as String;
    sheet.row(
      [
        ExcelValue.date(excelDay(row), compact: true),
        ExcelValue(name, ExcelFormat.wrap),
        _wall(row['start']),
        _wall(row['end']),
        if (communicationLabels.containsKey(row['kind']))
          ExcelValue(row['quantity']!, ExcelFormat.quantity)
        else
          null,
        ExcelValue(
          row['estimate'] == null ? 'Recorded' : 'Estimated',
          ExcelFormat.timeNote,
        ),
        raw,
        ExcelValue.time(actual + extra),
        ExcelValue(status, ExcelFormat.timeNote),
      ],
      style: index.isOdd ? RowStyle.alternate : RowStyle.plain,
      height: _height(name, 18).clamp(_height(status, 16), 390) + 2,
    );
  }
  final end = sheet.next - 1;
  String? sum(String col) => end < first ? null : 'SUM($col$first:$col$end)';
  sheet.row(
    [
      'Total',
      null,
      null,
      null,
      null,
      null,
      null,
      ExcelValue.time(data.combined, sum('I')),
      '',
    ],
    style: RowStyle.total,
    height: 22,
  );
  sheet.fitShortReport();
  return sheet;
}

ExcelSheet _tripSheet(ReportSnapshot data, bool practice) {
  final sheet = ExcelSheet('Mileage', [24, 32, 16, 16, 16], portrait: true);
  sheet.span('B', 'F');
  sheet.title(_reportTitle('Business mileage', data, practice));
  sheet.span('B', 'F');
  sheet.row([
    ExcelValue(
      '${data.employee}    ${fullDate(data.first)} – ${fullDate(data.last)}',
      ExcelFormat.wrap,
    ),
  ], height: _height(data.employee, 60) + 8);
  final trips = data.mileage;
  final total = data.total('miles');
  final summary = <Object?>[];
  sheet.row(summary, style: RowStyle.total, height: 24);
  sheet.heading([
    'Date',
    'Trip purpose',
    'Odometer start',
    'Odometer end',
    'Business miles',
  ]);
  sheet.frozen = sheet.next - 1;
  final first = sheet.next;
  for (final (index, row) in trips.indexed) {
    final parts = _paragraphs(data.tripNotes ? row['note'] as String : '', 21);
    final notes = parts.first;
    sheet.row(
      [
        ExcelValue.date(DateTime.parse(row['local_day'] as String)),
        notes.isEmpty ? null : ExcelValue(notes, ExcelFormat.wrap),
        for (final key in ['start_units', 'end_units'])
          row[key] == null ? null : ExcelValue.distance(row[key] as int),
        ExcelValue.distance(row['units'] as int),
      ],
      style: index.isOdd ? RowStyle.alternate : RowStyle.plain,
      height: _height(notes, 21) + 6,
    );
    for (final part in parts.skip(1)) {
      sheet.row([
        'Continued',
        ExcelValue(part, ExcelFormat.wrap),
      ], height: _height(part, 21) + 6);
    }
  }
  summary.addAll([
    'Business miles',
    null,
    null,
    null,
    ExcelValue.distance(total, 'F${sheet.next}'),
  ]);
  sheet.row(
    [
      'Pay-period total',
      null,
      null,
      null,
      ExcelValue.distance(
        total,
        trips.isEmpty ? null : 'SUM(F$first:F${sheet.next - 1})',
      ),
    ],
    style: RowStyle.total,
    height: 22,
  );
  sheet.fitShortReport();
  return sheet;
}
