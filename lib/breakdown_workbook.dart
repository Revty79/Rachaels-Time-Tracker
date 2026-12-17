part of 'xlsx.dart';

Uint8List makeBreakdown(
  WorkBreakdown data,
  PayPeriod period,
  DateTime generated,
  bool practice,
) {
  final sheet = ExcelSheet(breakdownTitle, [23, 27, 18, 75], inset: false);
  sheet.span('A', 'D');
  sheet.title(
    '${practice ? "PRACTICE  /  " : ""}${data.draft ? "DRAFT  /  " : ""}$breakdownTitle',
  );
  sheet.rows[2] = ExcelRow([
    'Generated',
    ExcelValue.date(generated, compact: true),
  ], height: 18);
  void identity(String label, DateTime date, String role, String name) {
    sheet.row([
      label,
      ExcelValue.date(date, compact: true),
      role,
      ExcelValue(name, ExcelFormat.timeNote),
    ], height: _height(name, 52) + 5);
  }

  identity('Report begins', period.first, 'Employee', data.employee);
  identity('Report ends', period.last, 'Employer', data.employer);
  sheet.row([]);
  final summary = <Object?>[];
  sheet.span('A', 'B');
  sheet.row(summary, style: RowStyle.total, height: 26);
  sheet.row([]);
  sheet.heading(['Date', 'Item', 'Time Allotted', 'Description']);
  sheet.frozen = sheet.next - 1;
  final first = sheet.next;
  for (final (index, entry) in data.entries.indexed) {
    final parts = _paragraphs(entry.description, 50);
    for (final (part, description) in parts.indexed) {
      final item = part == 0 ? entry.item : 'Continued';
      sheet.row(
        [
          part == 0 ? ExcelValue.date(entry.day) : null,
          ExcelValue(item, ExcelFormat.wrap),
          part == 0 ? ExcelValue.time(entry.seconds) : null,
          ExcelValue(description, ExcelFormat.timeNote),
        ],
        style: index.isOdd ? RowStyle.alternate : RowStyle.plain,
        height: _height(description, 50).clamp(_height(item, 19), 400) + 6,
      );
    }
  }
  final total = sheet.next;
  final seconds = data.total;
  sheet.row(
    [
      null,
      'Total Time',
      ExcelValue.time(
        seconds,
        total == first ? null : 'SUM(C$first:C${total - 1})',
      ),
      null,
    ],
    style: RowStyle.total,
    height: 24,
  );
  summary.addAll([
    'Total working time',
    null,
    ExcelValue(seconds / 86400, ExcelFormat.headline, 'C$total'),
    null,
  ]);
  sheet.fitShortReport();
  return writeWorkbook([sheet]);
}
