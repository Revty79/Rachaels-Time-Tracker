import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/backup.dart';
import 'package:rachaels_timeclock/breakdown.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/mileage.dart';
import 'package:rachaels_timeclock/payroll.dart';
import 'package:rachaels_timeclock/report_data.dart';
import 'package:rachaels_timeclock/schedule.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:rachaels_timeclock/xlsx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'payroll_fixture.dart' as payroll;

final dates = payPeriodStarting(DateTime.utc(2026, 12, 14), 4);
final prefs = payroll.legacyPrefs.withPayPeriod(dates);
final qa = Directory('build/qa/breakdown111');
final generated = DateTime(2026, 12, 17);

Future<void> sample(Store store) async {
  await store.savePreferences(prefs);
  await store.saveLearning('intro-offered', 'yes');
  Future<String> add(
    int day,
    String kind,
    String category,
    int seconds,
    String note, {
    int? minute,
    int? qty,
    String allocation = 'outside',
    int? partial,
    String? startNote,
    String? endNote,
  }) {
    final date = daysAfter(dates.first, day);
    final at = date.millisecondsSinceEpoch + (minute ?? 0) * 60000;
    return store.saveWork({
      'kind': kind,
      'category': category,
      'local_day': dayKey(date),
      'zone': 'offset:0',
      if (minute != null) ...{'start_at': at, 'end_at': at + seconds * 1000},
      if (qty != null) ...{'quantity': qty, 'unit_estimate': seconds ~/ qty},
      'classification': minute == null ? allocation : 'interval',
      'seconds': seconds,
      'extra_seconds': partial,
      'note': note,
      if (startNote != null) 'start_note': startNote,
      if (endNote != null) 'end_note': endNote,
    });
  }

  await add(
    0,
    'clock',
    'Regular work',
    28800,
    '',
    minute: 480,
    startNote: 'Reviewed the morning handoff.',
    endNote: 'Completed the shift log.',
  );
  await add(
    0,
    'call_in',
    'Other work',
    900,
    'Discussed weekend availability.',
    minute: 570,
  );
  await add(
    0,
    'text_out',
    'Other work',
    900,
    'Sent schedule changes.',
    qty: 5,
    allocation: 'partial',
    partial: 360,
  );
  await add(
    1,
    'manual',
    'Documentation',
    14400,
    'Updated the weekly service records.',
    minute: 480,
  );
  await add(
    1,
    'task',
    'Scheduling',
    10800,
    'Prepared the weekend schedule.',
    minute: 750,
  );
  await add(
    1,
    'text_in',
    'Other work',
    1200,
    'Confirmed availability.',
    qty: 10,
  );
  await add(
    2,
    'manual',
    'Training',
    23400,
    'Led the staff orientation session.',
    minute: 510,
  );
  await add(
    2,
    'email_in',
    'Other work',
    540,
    'Reviewed training questions.',
    qty: 3,
    allocation: 'included',
  );
  await add(
    2,
    'call_out',
    'Other work',
    900,
    'Confirmed evening coverage.',
    minute: 900,
  );
  await add(
    2,
    'clock',
    'Regular work',
    11432,
    '',
    minute: 1380,
    startNote: 'Began overnight coverage.',
    endNote: 'Handed over to the next team.',
  );
  final denied = await add(1, 'manual', 'Meetings', 480, 'DENIED');
  await store.db.update(
    'work',
    {'review_status': 'denied'},
    where: 'id=?',
    whereArgs: [denied],
  );
  final deleted = await add(2, 'manual', 'Training', 480, 'DELETED');
  await store.removeRecord('work', await store.recordById('work', deleted));
  await store.saveMileage(dates.first, units: 44600, note: 'TRIP NOTE');
  final caregiver = await store.saveCaregiver(
    prefs.employee,
    caregiverColors.values.first,
    true,
  );
  await store.saveShifts([
    ShiftDraft(
      day: dates.first,
      start: 300,
      end: 1200,
      zone: 'offset:0',
      caregiver: caregiver,
      label: 'PLANNED SHIFT',
    ),
  ]);
}

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late Store db;
  Future<Store> open() => Store.open(
    practice: false,
    directory: directory.path,
    factory: databaseFactoryFfi,
  );
  setUp(() async {
    directory = Directory.systemTemp.createTempSync();
    qa.createSync(recursive: true);
  });
  tearDown(() async {
    if (db.db.isOpen) await db.db.close();
    await directory.delete(recursive: true);
  });
  File output(String name) => File('${qa.path}/$name');
  Future<SavedBreakdown> generate([PayPeriod? period]) =>
      db.saveBreakdown(period ?? dates, prefs, makeBreakdown);
  test(
    'Individual entries, batches, credit, clock notes, scheduled shifts and overnight splits',
    () async {
      db = await open();
      await sample(db);
      final saved = await generate();
      final report = await db.preview(dates.first, prefs, last: dates.last);
      final data = saved.data;
      expect(data.total, 91292);
      expect(data.total, report.combined);
      expect(data.draft, isFalse);
      expect(data.entries, hasLength(11));
      expect(
        data.entries.map((e) => e.day),
        orderedEquals(data.entries.map((e) => e.day).toList()..sort()),
      );
      BreakdownEntry item(String name) =>
          data.entries.singleWhere((e) => e.item == name);
      expect(item('Incoming call').seconds, 0);
      expect(item('Incoming call').description, contains('Already included'));
      expect(item('Sent texts').seconds, 360);
      expect(item('Sent texts').description, contains('5 sent texts.'));
      expect(
        item('Sent texts').description,
        contains('0:09:00 already included'),
      );
      expect(item('Received texts').seconds, 1200);
      expect(item('Received emails').seconds, 0);
      expect(
        item('Documentation').description,
        contains('Updated the weekly service records.'),
      );
      expect(item('Scheduling').seconds, 10800);
      expect(
        data.encode(),
        isNot(
          matches(
            RegExp(
              'DENIED|DELETED|TRIP NOTE|PLANNED SHIFT|corrections|mileage',
            ),
          ),
        ),
      );
      final clocks = data.entries
          .where((r) => r.item == 'Clocked work')
          .toList();
      expect(clocks.map((e) => e.seconds), [28800, 3600, 7832]);
      expect(clocks.first.description, contains('08:00–16:00'));
      expect(clocks[1].description, contains('23:00–00:00'));
      expect(clocks[1].description, contains('Began overnight coverage.'));
      expect(clocks.last.description, contains('00:00–02:10:32'));
      expect(clocks.last.description, isNot(contains('Began overnight')));
      expect(clocks.last.description, contains('Handed over'));
      for (final (index, day) in report.days.indexed) {
        final period = payPeriodStarting(daysAfter(dates.first, index), 1);
        final cut = await generate(period);
        expect(cut.period, period);
        expect(
          cut.data.total,
          (day['actual'] as int) + (day['estimated'] as int),
        );
        expect(cut.data.entries.every((r) => r.day == period.first), isTrue);
      }
      final xlsx = makeBreakdown(data, dates, generated, false);
      final zip = ZipDecoder().decodeBytes(xlsx);
      expect(
        zip.files.where((f) => f.name.startsWith('xl/worksheets/')),
        hasLength(1),
      );
      output('Detailed-Work-Breakdown.xlsx').writeAsBytesSync(xlsx);
      output('regular.xlsx').writeAsBytesSync(
        makeReport(report, ReportLayout.combined, 1, generated, '', false),
      );
    },
  );

  test(
    'Upgrade from 1.1.0 preserves submitted workbooks, statuses, schedules and archives',
    () async {
      final old = await databaseFactoryFfi.openDatabase(
        '${directory.path}/timeclock.sqlite',
        options: OpenDatabaseOptions(
          version: 9,
          onCreate: (db, to) => Store.migrate(db, 0, to),
        ),
      );
      db = Store(old, practice: false);
      await sample(db);
      final configured = prefs.withPayroll(
        Payroll([PayrollRule(Frequency.fixed, dates.first, length: 4)]),
      );
      await db.savePreferences(configured);
      final previous = await db.saveReport(
        dates.first,
        configured,
        ReportLayout.combined,
        '',
        makeReport,
        last: dates.last,
      );
      // Keep a synthetic schema-9 profile for the native update and export checks.
      final draft = File('${directory.path}/unsubmitted.sqlite');
      await old.execute('VACUUM INTO ?', [draft.path]);
      await draft.copy(output('unsubmitted.sqlite').path);
      await db.submitReport(previous, configured);
      final before = await BackupData.capture(old, false);
      final receipt = await old.query('review_upgrade');
      await old.close();
      output(
        'legacy.sqlite',
      ).writeAsBytesSync(File(old.path).readAsBytesSync());
      db = await open();
      expect(await db.db.getVersion(), 10);
      expect(await db.db.query('review_upgrade'), receipt);
      expect((await db.preferences(dates.first)).payroll.rules, hasLength(1));
      final saved = await generate();
      final second = await generate();
      expect(saved.copy, 1);
      expect(second.copy, 2);
      expect(saved.filename, isNot(second.filename));
      expect((await db.archivedReport(previous.id)).submitted, isTrue);
      expect((await db.archivedReport(previous.id)).bytes, previous.bytes);
      final after = await BackupData.capture(db.db, false);
      for (final key in before.tables.keys) {
        expect(after.tables[key], before.tables[key], reason: key);
      }
      expect(await db.changedSubmissions(configured), isEmpty);
      final backups = Backups(db);
      final updated = await backups.create();
      await backups.restore(await backups.inspect(before.encode()));
      expect(await db.breakdownIndex(), isEmpty);
      expect((await db.archivedReport(previous.id)).bytes, previous.bytes);
      await backups.restore(await backups.inspect(updated));
      await db.db.close();
      db = await open();
      final recovered = await db.archivedBreakdown(saved.row['id'] as String);
      expect(recovered.bytes, saved.bytes);
      expect(recovered.data.entries, saved.data.entries);
      expect((await db.reportIndex()).single['status'], 'submitted');
      await db.reopenPeriod(dates.first, last: dates.last);
      await generate();
      expect((await db.reportIndex()).single['status'], 'reopened');
      final revised = await db.saveReport(
        dates.first,
        configured,
        ReportLayout.combined,
        '',
        makeReport,
        last: dates.last,
      );
      expect(revised.revision, 2);
      expect((await db.archivedReport(previous.id)).bytes, previous.bytes);
      expect(await db.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );

  test(
    'Independent drafts, pending entries, open timers, empty periods and archived notes',
    () async {
      db = await open();
      await db.savePreferences(prefs);
      final empty = await generate();
      expect(empty.data.entries, isEmpty);
      output('empty.xlsx').writeAsBytesSync(empty.bytes);
      final id = await db.saveWork({
        'kind': 'manual',
        'category': 'Training',
        'zone': 'offset:0',
        'local_day': dayKey(dates.first),
        'classification': 'review',
        'seconds': 1234,
        'note': 'Still checking',
      });
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.clockIn(Moment(now - 300000, 'offset:0'));
      final pending = await generate(payPeriodStarting(dates.first, 1));
      expect(pending.data.draft, isTrue);
      expect(pending.data.entries.single.seconds, 0);
      expect(pending.data.entries.single.description, contains('Needs review'));
      expect(
        pending.data.entries.single.description,
        isNot(contains('included')),
      );
      output('draft.xlsx').writeAsBytesSync(pending.bytes);
      final timer = await generate(
        payPeriodStarting(
          civil(DateTime.fromMillisecondsSinceEpoch(now - 300000, isUtc: true)),
          1,
        ),
      );
      expect(timer.data.draft, isTrue);
      expect(
        timer.data.entries.any((r) => r.description.contains('In progress')),
        isTrue,
      );
      await db.saveNotes(await db.recordById('work', id), {'note': 'Changed'});
      final saved = await db.archivedBreakdown(pending.row['id'] as String);
      expect(saved.data.entries.single.description, contains('Still checking'));
      expect(saved.bytes, pending.bytes);
      expect(await db.db.query('periods'), isEmpty);
      expect(await db.reportIndex(), isEmpty);
      expect(
        (await PeriodIndex.load(db, prefs)).periodStatus(dates),
        'No report generated',
      );
      expect((await db.preferences(dates.first)).values, prefs.values);
    },
  );

  test(
    'Weekly options do not change the breakdown, long notes keep one credit',
    () async {
      db = await open();
      await payroll.populate(db);
      final period = (first: payroll.first, last: payroll.last);
      for (final weekly in [false, true]) {
        final report = await db.preview(
          period.first,
          payroll.legacyPrefs.copy({'weekly_subtotals': weekly}),
          last: period.last,
        );
        final data = WorkBreakdown.fromReport(report);
        expect(data.total, report.combined);
        expect(data.total, 91292);
        output(
          'weekly-$weekly.xlsx',
        ).writeAsBytesSync(makeBreakdown(data, period, generated, false));
      }
      final entries = [
        for (int i = 0; i < 90; i++)
          (
            day: dates.first,
            item: 'Documentation',
            seconds: 120,
            description: i == 0 ? 'W' * 1200 : '=1+2\nWork entry $i',
          ),
      ];
      output('long.xlsx').writeAsBytesSync(
        makeBreakdown(
          WorkBreakdown('Sam', 'Office', false, entries),
          dates,
          generated,
          false,
        ),
      );
    },
  );
}
