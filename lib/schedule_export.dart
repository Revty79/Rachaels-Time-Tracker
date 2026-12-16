import 'dart:typed_data';

import 'calendar.dart';
import 'schedule.dart';
import 'xlsx.dart';

Uint8List makeScheduleWorkbook(
  ScheduleData schedule,
  DateTime day, {
  required bool practice,
}) {
  final last = daysAfter(day, 6);
  final shifts = {
    for (var i = 0; i < 7; i++) ...schedule.on(daysAfter(day, i)),
  }.toList()..sort((a, b) => a.start.compareTo(b.start));
  final conflicts = schedule.conflicts;
  final detail = ExcelSheet('Weekly schedule', [
    24,
    24,
    25,
    17,
    17,
    17,
    31,
    22,
  ], frozen: 7);
  final totals = ExcelSheet('Scheduled hours', [
    23,
    14,
    14,
    14,
    14,
    14,
    14,
    14,
    17,
  ], frozen: 7);
  for (final sheet in [detail, totals]) {
    sheet.title(
      practice
          ? 'PRACTICE REPORT - Caregiver schedule'
          : 'Weekly caregiver schedule',
    );
    sheet.row([
      'Week begins',
      ExcelValue.date(day, compact: true),
      'Week ends',
      ExcelValue.date(last, compact: true),
    ]);
    sheet.row([
      'Scheduled hours are planned. Overnight hours are split across dates.',
    ]);
  }
  detail.heading([
    'Caregiver',
    'Shift starts on',
    'Shift ends on',
    'Start time',
    'End time',
    'Hours this week',
    'Assignment',
    'Coverage',
  ]);
  String clock(int minute) => '${minute ~/ 60}:${minute % 60}:0';
  for (final (index, shift) in shifts.indexed) {
    final plan = ShiftDraft.fromRow(shift.row);
    final seconds = List.generate(
      7,
      (i) => shift.secondsOn(daysAfter(day, i)),
    ).fold(0, (a, b) => a + b);
    detail.row(
      [
        schedule.name(shift.caregiver),
        ExcelValue.date(plan.day),
        ExcelValue.date(
          plan.end < plan.start ? daysAfter(plan.day, 1) : plan.day,
        ),
        ExcelValue.clock(clock(plan.start)),
        ExcelValue.clock(clock(plan.end)),
        ExcelValue.time(seconds),
        ExcelValue(shift.row['label'] as String, ExcelFormat.timeNote),
        shift.caregiver == null
            ? 'Unassigned'
            : conflicts.contains(shift.id)
            ? 'Overlapping shifts'
            : '',
      ],
      style: index.isOdd ? RowStyle.alternate : RowStyle.plain,
      height: 18.0 + 14.0 * ((shift.row['label'] as String).length ~/ 23),
    );
  }
  totals.heading([
    'Caregiver',
    for (var i = 0; i < 7; i++) dayLabel(daysAfter(day, i)),
    'Planned hours',
  ]);
  final weekly = schedule.hoursFor(day, 7);
  for (final (index, entry) in weekly.entries.indexed) {
    final line = totals.next;
    totals.row(
      [
        schedule.name(entry.key),
        for (var i = 0; i < 7; i++)
          ExcelValue.time(
            schedule.hoursFor(daysAfter(day, i), 1)[entry.key] ?? 0,
          ),
        ExcelValue.time(entry.value, 'SUM(C$line:I$line)'),
      ],
      style: index.isOdd ? RowStyle.alternate : RowStyle.plain,
      height: 18,
    );
  }
  totals.fitShortReport();
  return writeWorkbook([detail, totals]);
}
