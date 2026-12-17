import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'breakdown.dart';
import 'calendar.dart';
import 'mileage.dart';
import 'report_data.dart';
import 'store.dart';
import 'work.dart';

part 'payroll_workbook.dart';
part 'breakdown_workbook.dart';

const _sheetNs = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _relNs =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _packageNs =
    'http://schemas.openxmlformats.org/package/2006/relationships';
const _xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';

String _escape(String input) => input.runes
    .where(
      (rune) =>
          rune == 9 ||
          rune == 10 ||
          rune == 13 ||
          (rune >= 32 && rune != 0xfffe && rune != 0xffff),
    )
    .map(
      (rune) => switch (rune) {
        38 => '&amp;',
        60 => '&lt;',
        62 => '&gt;',
        34 => '&quot;',
        39 => '&apos;',
        _ => String.fromCharCode(rune),
      },
    )
    .join();

enum ExcelFormat {
  text,
  date,
  duration,
  miles,
  clock,
  wrap,
  shortDate,
  timeNote,
  headline,
  caption,
  wall,
  quantity,
}

enum RowStyle { plain, alternate, heading, subtotal, title, total }

class ExcelValue {
  const ExcelValue(this.value, [this.format = ExcelFormat.text, this.formula]);
  final Object value;
  final ExcelFormat format;
  final String? formula;
  static ExcelValue date(DateTime day, {bool compact = false}) => ExcelValue(
    civil(day).difference(DateTime.utc(1899, 12, 30)).inDays,
    compact ? ExcelFormat.shortDate : ExcelFormat.date,
  );
  static ExcelValue time(int seconds, [String? formula]) =>
      ExcelValue(seconds / 86400, ExcelFormat.duration, formula);
  static ExcelValue distance(int units, [String? formula]) =>
      ExcelValue(units / unitsPerMile, ExcelFormat.miles, formula);
  static ExcelValue clock(String? time) {
    if (time == null || time.isEmpty) return const ExcelValue('');
    final parts = time.split(':').map(int.parse).toList();
    return ExcelValue(
      (parts[0] * 3600 + parts[1] * 60 + parts[2]) / 86400,
      ExcelFormat.clock,
    );
  }
}

class ExcelRow {
  const ExcelRow(this.cells, {this.style = RowStyle.plain, this.height = 14});
  final List<Object?> cells;
  final RowStyle style;
  final double height;
}

class ExcelSheet {
  ExcelSheet(
    this.name,
    this.widths, {
    this.frozen = 0,
    this.singlePage = false,
    this.portrait = false,
    this.inset = true,
  });
  final String name;
  final List<double> widths;
  int frozen;
  final bool portrait;
  final bool inset;
  int get _first => inset ? 66 : 65;
  String get firstColumn => String.fromCharCode(_first);
  final merges = <String>[];
  void span(String from, String to) => merges.add('$from$next:$to$next');
  bool singlePage;
  final rows = <ExcelRow>[const ExcelRow([])];
  int get next => rows.length + 1;
  void comments(String value) {
    for (final (i, part) in _paragraphs(value, 45).indexed) {
      span('C', endColumn);
      row([
        i == 0 ? 'Employee comments' : 'Continued',
        ExcelValue(part, ExcelFormat.wrap),
      ], height: _height(part, 45) + 8);
    }
  }

  void fitShortReport() {
    final points = rows.fold<double>(0, (s, r) => s + r.height);
    singlePage = points <= (portrait ? 790 : 680);
  }

  String get endColumn => String.fromCharCode(_first + widths.length - 1);
  void title(String title) {
    rows.add(
      ExcelRow(
        [title, ...List.filled(widths.length - 1, '')],
        style: RowStyle.title,
        height: 22,
      ),
    );
    row([name]);
    row([]);
  }

  void row(
    List<Object?> cells, {
    RowStyle style = RowStyle.plain,
    double height = 14,
  }) => rows.add(ExcelRow(cells, style: style, height: height));
  void heading(List<String> labels) =>
      row(labels, style: RowStyle.heading, height: 30);

  String worksheet() {
    final out = StringBuffer(_xml)
      ..write(
        '<worksheet xmlns="$_sheetNs"><sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>',
      )
      ..write('<dimension ref="A1:$endColumn${rows.length}"/>')
      ..write('<sheetViews><sheetView showGridLines="0" workbookViewId="0">');
    if (frozen > 0) {
      out.write(
        '<pane ySplit="$frozen" topLeftCell="A${frozen + 1}" activePane="bottomLeft" state="frozen"/>',
      );
      out.write(
        '<selection pane="bottomLeft" activeCell="$firstColumn${frozen + 1}" sqref="$firstColumn${frozen + 1}"/>',
      );
    }
    out.write(
      '</sheetView></sheetViews><sheetFormatPr defaultRowHeight="14"/><cols>',
    );
    if (inset) out.write('<col min="1" max="1" width="2" customWidth="1"/>');
    for (final (index, width) in widths.indexed) {
      final column = index + (inset ? 2 : 1);
      out.write(
        '<col min="$column" max="$column" width="$width" customWidth="1"/>',
      );
    }
    out.write('</cols><sheetData>');
    for (final (index, row) in rows.indexed) {
      if (row.cells.isEmpty) continue;
      out.write('<row r="${index + 1}" ht="${row.height}" customHeight="1">');
      for (final (col, cell) in row.cells.indexed) {
        if (cell == null && row.style == RowStyle.plain) continue;
        final ref = '${String.fromCharCode(_first + col)}${index + 1}';
        final value = cell is ExcelValue ? cell : ExcelValue(cell ?? '');
        final style =
            row.style.index * ExcelFormat.values.length + value.format.index;
        if (cell == null) {
          out.write('<c r="$ref" s="$style"/>');
        } else if (value.value is num) {
          out.write(
            '<c r="$ref" s="$style">${value.formula == null ? '' : '<f>${_escape(value.formula!)}</f>'}<v>${value.value}</v></c>',
          );
        } else {
          out.write(
            '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">${_escape(value.value.toString())}</t></is></c>',
          );
        }
      }
      out.write('</row>');
    }
    out.write('</sheetData>');
    if (merges.isNotEmpty) {
      out.write('<mergeCells count="${merges.length}">');
      for (final m in merges) {
        out.write('<mergeCell ref="$m"/>');
      }
      out.write('</mergeCells>');
    }
    out.write(
      '<printOptions horizontalCentered="1"/><pageMargins left="0.25" right="0.25" top="0.25" bottom="0.45" header="0.1" footer="0.18"/>'
      '<pageSetup paperSize="1" orientation="${portrait ? "portrait" : "landscape"}" fitToWidth="1" fitToHeight="${singlePage ? 1 : 0}"/><headerFooter><oddFooter>&amp;L&amp;A&amp;RPage &amp;P of &amp;N</oddFooter></headerFooter></worksheet>',
    );
    return out.toString();
  }
}

String _styles() {
  final out = StringBuffer(_xml)
    ..write(
      '<styleSheet xmlns="$_sheetNs"><numFmts count="6">'
      '<numFmt numFmtId="164" formatCode="ddd, mmm d, yyyy"/>'
      '<numFmt numFmtId="165" formatCode="[h]:mm:ss"/>'
      '<numFmt numFmtId="166" formatCode="0.0##"/>'
      '<numFmt numFmtId="167" formatCode="h:mm:ss AM/PM"/>'
      '<numFmt numFmtId="168" formatCode="yyyy-mm-dd"/><numFmt numFmtId="169" formatCode="hh:mm:ss"/></numFmts>',
    );
  out.write('<fonts count="4">');
  for (final (index, color) in [
    '233B50',
    'FFFFFF',
    '233B50',
    '233B50',
  ].indexed) {
    out.write(
      '<font>${index > 0 ? '<b/>' : ''}<sz val="${index == 3 ? 14 : 10}"/><color rgb="FF$color"/><name val="Calibri"/><family val="2"/></font>',
    );
  }
  out.write(
    '</fonts><fills count="6"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>',
  );
  for (final color in ['F4F8FA', '233B50', 'E2EEF3', 'CFDFE7']) {
    out.write(
      '<fill><patternFill patternType="solid"><fgColor rgb="FF$color"/><bgColor indexed="64"/></patternFill></fill>',
    );
  }
  out.write(
    '</fills><borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>'
    '<border><left/><right/><top/><bottom style="thin"><color rgb="FF84A8BA"/></bottom><diagonal/></border></borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="${RowStyle.values.length * ExcelFormat.values.length}">',
  );
  for (final style in RowStyle.values) {
    final (font, fill, border) = switch (style) {
      RowStyle.plain => (0, 0, 0),
      RowStyle.alternate => (0, 2, 0),
      RowStyle.heading => (1, 3, 0),
      RowStyle.subtotal => (2, 4, 0),
      RowStyle.title => (3, 0, 1),
      RowStyle.total => (2, 5, 1),
    };
    for (final format in ExcelFormat.values) {
      final code = switch (format) {
        ExcelFormat.date => 164,
        ExcelFormat.duration || ExcelFormat.headline => 165,
        ExcelFormat.wall => 169,
        ExcelFormat.quantity => 1,
        ExcelFormat.miles => 166,
        ExcelFormat.clock => 167,
        ExcelFormat.shortDate => 168,
        _ => 0,
      };
      final alignment = format == ExcelFormat.caption
          ? 'right'
          : style == RowStyle.heading
          ? 'center'
          : code == 0 || code == 164 || code == 168
          ? 'left'
          : 'right';
      out.write(
        '<xf numFmtId="$code" fontId="${format == ExcelFormat.headline ? 3 : font}" fillId="$fill" borderId="$border" xfId="0" applyNumberFormat="1" applyAlignment="1">'
        '<alignment horizontal="$alignment" vertical="center"'
        '${style == RowStyle.heading || format == ExcelFormat.wrap || format == ExcelFormat.timeNote ? ' wrapText="1"' : ''}'
        '${format == ExcelFormat.timeNote ? ' indent="1"' : ''}/></xf>',
      );
    }
  }
  out.write(
    '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>',
  );
  return out.toString();
}

Uint8List writeWorkbook(List<ExcelSheet> sheets) {
  final zip = Archive();
  void add(String file, String xml) {
    final bytes = utf8.encode(xml);
    zip.addFile(ArchiveFile(file, bytes.length, bytes));
  }

  add(
    '[Content_Types].xml',
    '$_xml<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '${[for (var i = 1; i <= sheets.length; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join()}</Types>',
  );
  add(
    '_rels/.rels',
    '$_xml<Relationships xmlns="$_packageNs"><Relationship Id="rId1" Type="$_relNs/officeDocument" Target="xl/workbook.xml"/></Relationships>',
  );
  add(
    'xl/_rels/workbook.xml.rels',
    '$_xml<Relationships xmlns="$_packageNs">'
        '${[for (var i = 1; i <= sheets.length; i++) '<Relationship Id="rId$i" Type="$_relNs/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
        '<Relationship Id="rId${sheets.length + 1}" Type="$_relNs/styles" Target="styles.xml"/></Relationships>',
  );
  final entries = StringBuffer();
  final names = StringBuffer();
  for (final (i, sheet) in sheets.indexed) {
    entries.write(
      '<sheet name="${_escape(sheet.name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
    );
    final name = "'${sheet.name.replaceAll("'", "''")}'";
    names.write(
      '<definedName name="_xlnm.Print_Area" localSheetId="$i">${_escape(name)}!\$${sheet.firstColumn}\$2:\$${sheet.endColumn}\$${sheet.rows.length}</definedName>',
    );
    if (sheet.frozen > 0) {
      names.write(
        '<definedName name="_xlnm.Print_Titles" localSheetId="$i">${_escape(name)}!\$${sheet.frozen}:\$${sheet.frozen}</definedName>',
      );
    }
    add('xl/worksheets/sheet${i + 1}.xml', sheet.worksheet());
  }
  add(
    'xl/workbook.xml',
    '$_xml<workbook xmlns="$_sheetNs" xmlns:r="$_relNs"><bookViews><workbookView activeTab="0"/></bookViews>'
        '<sheets>$entries</sheets><definedNames>$names</definedNames>'
        '<calcPr calcId="191029" calcMode="autoNoTable" iterate="1" iterateCount="100" iterateDelta="0.001"/></workbook>',
  );
  add('xl/styles.xml', _styles());
  return ZipEncoder().encodeBytes(zip);
}

DateTime excelDay(RowData row) => DateTime.parse('${row['day']}T00:00:00Z');

void _heading(
  ExcelSheet sheet,
  String title,
  ReportSnapshot data,
  bool practice,
  int revision,
  DateTime generated,
) {
  sheet.title(practice ? 'PRACTICE REPORT - $title' : title);
  _identity(sheet, data, revision, generated);
  if (data.needsReview) {
    sheet.row(['DRAFT - Open timers or entries need review.']);
  }
}

ExcelSheet _timesheet(
  ReportSnapshot data,
  bool practice,
  int revision,
  DateTime generated,
  String comments,
) {
  final sheet = ExcelSheet('Timesheet', [
    26,
    18,
    19,
    19,
    67,
    15,
  ], frozen: data.needsReview ? 9 : 8);
  _heading(sheet, 'Timesheet', data, practice, revision, generated);
  sheet.heading([
    'Reporting date',
    'Actual recorded time',
    'Additional activity time',
    'Combined working time',
    'Time details',
    'Business miles',
  ]);
  final subtotalRows = <int>[];
  final days = data.days;
  final details = data.timeDetails();
  final dailyStart = sheet.next;
  for (final (from, end) in data.weeks) {
    final firstRow = sheet.next;
    for (var i = from; i < end; i++) {
      final daily = days[i];
      final row = sheet.next;
      final actual = daily['actual'] as int;
      final estimate = daily['estimated'] as int;
      final note = details[daily['day']] ?? '';
      sheet.row(
        [
          ExcelValue.date(excelDay(daily)),
          ExcelValue.time(actual),
          ExcelValue.time(estimate),
          ExcelValue.time(actual + estimate, 'SUM(C$row:D$row)'),
          ExcelValue(note, ExcelFormat.timeNote),
          ExcelValue.distance(daily['miles'] as int),
        ],
        style: i.isOdd ? RowStyle.alternate : RowStyle.plain,
        height: _height(note, 65),
      );
    }
    if (!data.weeklySubtotals) continue;
    final lastRow = sheet.next - 1;
    subtotalRows.add(sheet.next);
    int sum(String key) =>
        days.sublist(from, end).fold(0, (sum, row) => sum + (row[key] as int));
    String formula(String column) => 'SUM($column$firstRow:$column$lastRow)';
    sheet.row(
      [
        end - from == 7 ? 'Workweek subtotal' : 'Partial workweek subtotal',
        ExcelValue.time(sum('actual'), formula('C')),
        ExcelValue.time(sum('estimated'), formula('D')),
        ExcelValue.time(sum('actual') + sum('estimated'), formula('E')),
        '',
        ExcelValue.distance(sum('miles'), formula('G')),
      ],
      style: RowStyle.subtotal,
      height: 17,
    );
  }
  final dailyEnd = sheet.next - 1;
  String rollup(String col) => !data.weeklySubtotals
      ? 'SUM($col$dailyStart:$col$dailyEnd)'
      : 'SUM(${subtotalRows.map((row) => '$col$row').join(',')})';
  sheet.row(
    [
      'Pay-period total',
      ExcelValue.time(data.total('actual'), rollup('C')),
      ExcelValue.time(data.total('estimated'), rollup('D')),
      ExcelValue.time(data.combined, rollup('E')),
      '',
      ExcelValue.distance(data.total('miles'), rollup('G')),
    ],
    style: RowStyle.total,
    height: 20,
  );
  sheet.row([]);
  sheet.comments(comments);
  sheet.row([
    'Employee signature',
    '',
    'Approval',
    '',
    'Approval date',
  ], height: 23);
  sheet.fitShortReport();
  return sheet;
}

// Limit wrapped text to printable chunks without repeating any numeric cells.
List<String> _paragraphs(String text, int width) {
  final result = <String>[];
  final chunk = <String>[];
  var used = 0;
  void flush() {
    if (chunk.isNotEmpty) result.add(chunk.join('\n'));
    chunk.clear();
    used = 0;
  }

  for (final line in text.split('\n')) {
    final runes = line.runes.toList();
    for (var i = 0; i <= runes.length; i += width * 16) {
      final end = (i + width * 16).clamp(0, runes.length);
      final count = ((end - i) / width).ceil().clamp(1, 16);
      if (used + count > 16) flush();
      chunk.add(String.fromCharCodes(runes, i, end));
      used += count;
      if (end == runes.length) break;
    }
  }
  flush();
  return result;
}

double _height(String notes, int width) =>
    (14 *
            notes
                .split('\n')
                .fold<int>(
                  0,
                  (sum, line) =>
                      sum + (line.length / width).ceil().clamp(1, 35),
                ))
        .toDouble()
        .clamp(14, 400);

ExcelSheet _activity(
  ReportSnapshot data,
  bool practice,
  int revision,
  DateTime generated,
) {
  final sheet = ExcelSheet('Activity summary', [
    26,
    12,
    12,
    19,
    12,
    15,
    15,
    20,
    14,
  ], frozen: data.needsReview ? 10 : 9);
  _heading(
    sheet,
    'Daily activity summary',
    data,
    practice,
    revision,
    generated,
  );
  sheet.row([
    'Message columns show counts. Activity durations can overlap. Use the Timesheet for combined working time.',
  ]);
  sheet.heading([
    'Reporting date',
    'Texts received',
    'Texts sent',
    'Emails received',
    'Emails sent',
    'Call duration',
    'Other work',
    'Already included',
    'Business miles',
  ]);
  final details = data.detailRows();
  for (final (i, day) in data.days.indexed) {
    final rows = details.where((row) => row['day'] == day['day']).toList();
    int quantity(String kind) => rows
        .where((row) => row['kind'] == kind)
        .fold(0, (total, row) => total + (row['quantity'] as int));
    int raw(Iterable<RowData> rows) =>
        rows.fold(0, (sum, row) => sum + (row['raw'] as int));
    final calls = rows.where(
      (row) => (row['kind'] as String).startsWith('call_'),
    );
    final others = rows.where(
      (row) => ['manual', 'task'].contains(row['kind']),
    );
    final included = rows
        .where(
          (row) =>
              row['kind'] != 'clock' &&
              ['Already included', 'Partly included'].contains(row['status']),
        )
        .fold(
          0,
          (sum, row) =>
              sum +
              (row['raw'] as int) -
              (row['actual'] as int) -
              (row['estimated'] as int),
        );
    sheet.row([
      ExcelValue.date(excelDay(day)),
      for (final kind in communicationLabels.keys) quantity(kind),
      ExcelValue.time(raw(calls)),
      ExcelValue.time(raw(others)),
      ExcelValue.time(included),
      ExcelValue.distance(day['miles'] as int),
    ], style: i.isOdd ? RowStyle.alternate : RowStyle.plain);
  }
  return sheet;
}

ExcelSheet _supporting(
  ReportSnapshot data,
  bool practice,
  int revision,
  DateTime generated,
) {
  final sheet = ExcelSheet('Supporting work', [
    23,
    21,
    11,
    17,
    14,
    12,
    12,
    12,
    14,
    11,
    19,
    32,
  ], frozen: data.needsReview ? 10 : 9);
  _heading(
    sheet,
    'Detailed supporting work report',
    data,
    practice,
    revision,
    generated,
  );
  sheet.row([
    'Recorded time and additional activity time match the timesheet. Activity durations may overlap.',
  ]);
  sheet.heading([
    'Reporting date',
    'Activity / category',
    'Start',
    'End',
    'Message count',
    'Time per message',
    'Activity duration',
    'Recorded time',
    'Additional activity time',
    'Business miles',
    'Status',
    'Work notes',
  ]);
  final first = sheet.next;
  for (final (index, row) in data.detailRows().indexed) {
    final chunks = _paragraphs(row['notes'] as String, 22);
    final notes = chunks.first;
    final activity = row['activity'] as String;
    final category = row['category'] as String?;
    final label =
        category == null || category == activity || category == 'Other work'
        ? activity
        : '$activity\n$category';
    sheet.row(
      [
        ExcelValue.date(excelDay(row)),
        ExcelValue(label, ExcelFormat.wrap),
        _wall(row['start']),
        _wall(row['end']),
        communicationLabels.containsKey(row['kind']) ? row['quantity'] : null,
        if (row['estimate'] == null)
          null
        else
          ExcelValue.time(row['estimate'] as int),
        row['raw'] == null ? null : ExcelValue.time(row['raw'] as int),
        ExcelValue.time(row['actual'] as int),
        ExcelValue.time(row['estimated'] as int),
        ExcelValue.distance(row['miles'] as int),
        ExcelValue(row['status'] ?? '', ExcelFormat.timeNote),
        ExcelValue(notes, ExcelFormat.wrap),
      ],
      height:
          _height(notes, 22).clamp(_height(label, 16).clamp(28, 390), 390) + 4,
      style: index.isOdd ? RowStyle.alternate : RowStyle.plain,
    );
    for (final chunk in chunks.skip(1)) {
      sheet.row([
        'Notes continued',
        ...List.filled(10, null),
        ExcelValue(chunk, ExcelFormat.wrap),
      ], height: _height(chunk, 22) + 4);
    }
  }
  final last = sheet.next - 1;
  String? sum(String col) => first > last ? null : 'SUM($col$first:$col$last)';
  sheet.row(
    [
      'Pay-period total',
      null,
      null,
      null,
      null,
      null,
      null,
      ExcelValue.time(data.total('actual'), sum('I')),
      ExcelValue.time(data.total('estimated'), sum('J')),
      ExcelValue.distance(data.total('miles'), sum('K')),
    ],
    style: RowStyle.total,
    height: 20,
  );
  return sheet;
}

Uint8List makeReport(
  ReportSnapshot data,
  ReportLayout layout,
  int revision,
  DateTime generated,
  String comments,
  bool practice,
) => writeWorkbook([
  if (layout == ReportLayout.standard || layout == ReportLayout.both) ...[
    _timesheet(data, practice, revision, generated, comments),
    _activity(data, practice, revision, generated),
  ],
  if (layout == ReportLayout.clean || layout == ReportLayout.combined)
    _payrollSheet(data, practice, revision, generated, comments),
  if (layout == ReportLayout.clean) ...[
    _detailSheet(data, practice),
    _tripSheet(data, practice),
  ],
  if (layout.supportingNotes || layout == ReportLayout.personal)
    _supporting(data, practice, revision, generated),
]);

ExcelSheet privateSupportingWork(ReportSnapshot data, bool practice) =>
    _supporting(data, practice, 1, DateTime.now());

ExcelSheet privateCorrections(List<RowData> corrections, bool practice) {
  final sheet = ExcelSheet('Correction history', [
    26,
    26,
    27,
    50,
    50,
  ], frozen: 6);
  sheet.title(
    practice
        ? 'PRACTICE REPORT - Private correction history'
        : 'Private correction history',
  );
  sheet.row(['Personal records. Keep this workbook private.']);
  sheet.heading([
    'Corrected at',
    'Original work date',
    'Activity',
    'Before',
    'After',
  ]);
  for (final (index, correction) in corrections.indexed) {
    final prior = Map<String, Object?>.from(
      jsonDecode(correction['prior'] as String) as Map,
    );
    final updated = Map<String, Object?>.from(
      jsonDecode(correction['updated'] as String) as Map,
    );
    final mileage = correction['collection'] == 'mileage';
    String describe(RowData row) {
      if (row['deleted'] == 1) return 'Entry removed';
      return [
        if (mileage) '${miles(row['units'] as int)} miles',
        if (!mileage) ...[
          '${row['category']} • ${hours(row['seconds'] as int? ?? 0)}',
          if (row['start_at'] case final int start)
            'Start ${localAt(start, row['zone'] as String)}',
          if (row['end_at'] case final int end)
            'End ${localAt(end, row['end_zone'] as String? ?? row['zone'] as String)}',
          reviewLabel(row),
          if (row['classification'] != 'review' &&
              classifications.containsKey(row['classification']))
            classifications[row['classification']],
          if (row['unit_estimate'] != null) 'Estimated time',
          if ((row['start_note'] as String? ?? '').isNotEmpty)
            'Clock-in note ${row['start_note']}',
          if ((row['end_note'] as String? ?? '').isNotEmpty)
            'Clock-out note ${row['end_note']}',
        ],
        if ((row['note'] as String? ?? '').isNotEmpty) row['note'] as String,
      ].join('\n');
    }

    final before = describe(prior);
    final after = describe(updated);
    sheet.row(
      [
        DateTime.fromMillisecondsSinceEpoch(
          correction['changed_at'] as int,
        ).toString().substring(0, 19),
        prior['local_day'],
        mileage ? 'Business mileage' : workLabel(prior),
        ExcelValue(before, ExcelFormat.wrap),
        ExcelValue(after, ExcelFormat.wrap),
      ],
      height: _height('$before\n$after', 45),
      style: index.isOdd ? RowStyle.alternate : RowStyle.plain,
    );
  }
  return sheet;
}
