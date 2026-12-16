import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/backup.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/dashboard.dart';
import 'package:rachaels_timeclock/mileage.dart';
import 'package:rachaels_timeclock/payroll.dart';
import 'package:rachaels_timeclock/report_data.dart';
import 'package:rachaels_timeclock/schedule.dart';
import 'package:rachaels_timeclock/schedule_export.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:rachaels_timeclock/xlsx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'payroll_fixture.dart';

void main() {
  sqfliteFfiInit();
  final anchor = DateTime.utc(2026, 12, 12);
  for (final (frequency, n) in [
    (Frequency.daily, 1),
    (Frequency.weekly, 7),
    (Frequency.biweekly, 14),
    (Frequency.fixed, 17),
  ]) {
    test('$frequency rolls across years and missed boundaries', () {
      final plan = Payroll([PayrollRule(frequency, anchor, length: n)]);
      for (final jump in [0, 1, 2, 10, 100]) {
        final start = daysAfter(anchor, n * jump);
        expect(plan.at(daysAfter(start, n - 1)), payPeriodStarting(start, n));
        expect(plan.at(daysAfter(start, n))!.first, daysAfter(start, n));
      }
      expect(plan.at(daysAfter(anchor, -1)), isNull);
    });
  }
  test(
    '6 and 12 starts, leap February, many monthly starts and short months',
    () {
      final schedule = Payroll([
        PayrollRule(Frequency.twice, anchor, starts: [12, 6]),
      ]);
      expect(
        schedule
            .upcoming(anchor, 7)
            .take(4)
            .map((r) => (dayKey(r.first), dayKey(r.last))),
        [
          ('2026-12-12', '2027-01-05'),
          ('2027-01-06', '2027-01-11'),
          ('2027-01-12', '2027-02-05'),
          ('2027-02-06', '2027-02-11'),
        ],
      );
      final many = PayrollRule(
        Frequency.calendar,
        anchor,
        starts: [1, 6, 12, 31],
      );
      for (final leap in [false, true]) {
        final rule = PayrollRule(
          Frequency.monthly,
          DateTime.utc(2026, 12, 31),
          starts: [31],
          skipShortMonths: leap,
        );
        for (final y in [2027, 2028]) {
          final feb = DateTime.utc(y, 3, 0);
          expect(many.at(feb)!.first, feb);
          expect(rule.at(feb)!.first, leap ? DateTime.utc(y, 1, 31) : feb);
          expect(rule.at(feb)!.last, DateTime.utc(y, 3, 30));
          for (final m in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]) {
            final d = DateTime.utc(y, m + 1, 0);
            expect(many.at(d)!.dayCount, 1);
            expect(many.at(daysAfter(d, 1))!.first, daysAfter(d, 1));
          }
        }
      }
    },
  );
  test(
    'collisions, silent date normalization, gaps, invalid lengths and expired schedules',
    () {
      for (final starts in [
        [1, 1],
        [0],
        [31, 30],
        [32],
      ]) {
        expect(
          () => PayrollRule(Frequency.calendar, anchor, starts: starts),
          throwsFormatException,
        );
      }
      expect(() => payrollDate('2027-02-29'), throwsFormatException);
      expect(
        () => PayrollRule(Frequency.fixed, anchor, length: 0),
        throwsFormatException,
      );
      final one = payPeriodStarting(anchor, 6);
      for (final d in [5, 7]) {
        expect(
          () => PayrollRule(
            Frequency.irregular,
            anchor,
            periods: [one, payPeriodStarting(daysAfter(anchor, d), 3)],
          ),
          throwsFormatException,
        );
      }
      final plan = Payroll([
        PayrollRule(
          Frequency.irregular,
          anchor,
          periods: [one, payPeriodStarting(one.after, 3)],
        ),
      ]);
      expect(plan.upcoming(anchor, 7), hasLength(2));
      expect(plan.at(daysAfter(anchor, 9)), isNull);
      expect(
        plan
            .change(
              PayrollRule(Frequency.weekly, daysAfter(anchor, 9)),
              daysAfter(anchor, 20),
            )
            .at(anchor),
        one,
      );
    },
  );
  test(
    'changes require a boundary and preserve history and submitted ranges',
    () {
      final original = Payroll([PayrollRule(Frequency.biweekly, anchor)]);
      final next = daysAfter(anchor, 14);
      final day = daysAfter(anchor, 5);
      expect(
        () => original.change(PayrollRule(Frequency.daily, day), day),
        throwsFormatException,
      );
      expect(
        () => original.change(PayrollRule(Frequency.daily, anchor), day),
        throwsFormatException,
      );
      expect(
        () => original.change(
          PayrollRule(Frequency.daily, next),
          day,
          submitted: [payPeriodStarting(next, 14)],
        ),
        throwsFormatException,
      );
      final updated = original.change(PayrollRule(Frequency.weekly, next), day);
      expect(updated.at(day), original.at(day));
      expect(updated.at(next)!.dayCount, 7);
      expect(updated.at(daysAfter(next, 77))!.dayCount, 7);
    },
  );
  test('overnight work splits at midnight including both DST changes', () {
    const zone = 'America/Denver';
    for (final (date, seconds) in [
      (DateTime.utc(2026, 3, 8), 23 * 3600),
      (DateTime.utc(2026, 11, 1), 25 * 3600),
    ]) {
      final before = daysAfter(date, -1);
      final from = midnight(date, zone) - 1800000;
      final end = midnight(daysAfter(date, 1), zone);
      final row = {
        'id': 'test',
        'local_day': dayKey(before),
        'start_at': from,
        'end_at': end,
        'zone': zone,
        'review_status': 'accepted',
        'classification': 'interval',
      };
      expect(calculate([row], before, 3, end).map((t) => t.actual), [
        1800,
        seconds,
        0,
      ]);
    }
  });

  group('populated installation', () {
    late Directory folder;
    late Store db;
    final qa = Directory('build/qa/personal110')..createSync(recursive: true);
    Future<Store> open({bool practice = false, String? dir}) => Store.open(
      practice: practice,
      directory: dir ?? folder.path,
      factory: databaseFactoryFfi,
    );
    setUp(() async {
      folder = await Directory.systemTemp.createTemp();
      db = await open();
    });
    tearDown(() async {
      await db.db.close();
      await folder.delete(recursive: true);
    });
    test(
      'v9 preferences upgrade, restart, backup, revision and practice isolation',
      () async {
        await populate(db);
        final before = (await BackupData.capture(db.db, false)).tables;
        final sent = (await db.reportIndex()).firstWhere(
          (r) => r['submitted_at'] != null,
        );
        final old = await db.archivedReport(sent['id'] as String);
        await db.db.close();
        db = await open();
        final prefs = await db.preferences(first);
        expect(prefs.payroll.configured, isFalse);
        expect(prefs.reportLayout, 'combined');
        expect(prefs.weeklySubtotals, isFalse);
        expect(prefs.payPeriodFor(daysAfter(last, 1)), isNull);
        expect((await BackupData.capture(db.db, false)).tables, before);
        final configured = prefs.withPayroll(
          prefs.payroll.change(PayrollRule(Frequency.biweekly, first), first),
        );
        await db.savePreferences(configured);
        final after = (await BackupData.capture(db.db, false)).tables;
        for (final key in backupTables.where((key) => key != 'preferences')) {
          expect(after[key], before[key], reason: key);
        }
        expect(await db.changedSubmissions(configured), isEmpty);
        await db.saveMileage(old.snapshot.first, units: 333);
        expect(await db.changedSubmissions(configured), {old.snapshot.period});
        await db.reopenPeriod(old.snapshot.first, last: old.snapshot.last);
        final revised = await db.saveReport(
          old.snapshot.first,
          configured,
          ReportLayout.clean,
          '',
          makeReport,
          last: old.snapshot.last,
        );
        expect(revised.revision, 3);
        expect(revised.submitted, isFalse);
        final backup = await Backups(db).create();
        final restored = await open(dir: '${folder.path}/copy');
        final demo = await open(practice: true);
        try {
          await expectLater(
            Backups(demo).inspect(backup),
            throwsFormatException,
          );
          expect(await demo.workRecords(), isEmpty);
          await Backups(
            restored,
          ).restore(await Backups(restored).inspect(backup));
          expect(
            (await restored.preferences(
              first,
            )).payPeriodFor(daysAfter(first, 70)),
            payPeriodStarting(daysAfter(first, 70)),
          );
          expect((await restored.archivedReport(old.id)).bytes, old.bytes);
          expect((await restored.archivedReport(old.id)).submitted, isTrue);
          expect(await restored.workRecords(), await db.workRecords());
          final tables = (await BackupData.capture(db.db, false)).tables;
          final bad = Map<String, dynamic>.from(configured.values)
            ..['payroll'] = [
              {'type': 'daily', 'from': '2026-02-30'},
            ];
          tables['preferences'] = [
            {'id': 1, 'payload': jsonEncode(bad)},
          ];
          await expectLater(
            Backups(restored).inspect(BackupData(tables, false, 1).encode()),
            throwsFormatException,
          );
        } finally {
          await restored.db.close();
          await demo.db.close();
        }
      },
    );
    test('direct v7 skips historical acceptance in 1.1.0', () async {
      await db.db.close();
      final dir = '${folder.path}/v7';
      final old = await databaseFactoryFfi.openDatabase(
        '$dir/timeclock.sqlite',
        options: OpenDatabaseOptions(
          version: 7,
          onCreate: (conn, v) => Store.migrate(conn, 0, v),
        ),
      );
      await old.insert('work', {
        'id': 'untouched',
        'kind': 'manual',
        'classification': 'review',
        'local_day': '2026-12-01',
        'zone': 'offset:0',
        'seconds': 120,
        'category': 'Other work',
        'created_at': 1,
        'updated_at': 1,
      });
      await old.close();
      db = await open(dir: dir);
      expect((await db.workRecords()).single['review_status'], 'pending');
      expect(await db.db.query('corrections'), isEmpty);
      expect((await db.db.query('review_upgrade')).single['corrected'], 0);
    });
    test(
      'missed rollovers, active clock, backdating and no empty period reminders',
      () async {
        final prefs = legacyPrefs.withPayroll(
          Payroll([PayrollRule(Frequency.daily, first)]),
        );
        await db.savePreferences(prefs);
        final start = first
            .add(const Duration(hours: 23, minutes: 30))
            .millisecondsSinceEpoch;
        await db.clockIn(Moment(start, 'offset:0'));
        final end = start + 5400000;
        final day = daysAfter(first, 1);
        final data = await DashboardData.load(db, day);
        final work = await db.workRecords();
        expect(data.pending(day, prefs, work, end), [
          payPeriodStarting(first, 1),
        ]);
        final live = ReportSnapshot.build(
          prefs,
          payPeriodStarting(day, 1),
          end,
          work,
          [],
        );
        expect(live.timerCount, 1);
        expect(live.detailRows().single['actual'], 3600);
        expect(live.combined, 3600);
        await db.db.close();
        db = await open();
        expect(await db.workRecords(), work);
        await db.clockOut(Moment(end, 'offset:0'));
        await db.saveMileage(daysAfter(first, 4), units: 8300);
        final current = daysAfter(first, 11);
        final index = await DashboardData.load(db, current);
        expect(
          index
              .pending(current, prefs, await db.workRecords(), end)
              .map((r) => r.first),
          [daysAfter(first, 4), day, first],
        );
        expect(await db.reportIndex(), isEmpty);
        expect((await db.preview(first, prefs)).combined, 1800);
        expect((await db.preview(day, prefs)).combined, 3600);
        expect((await db.preview(current, prefs)).combined, 0);
        expect((await db.workRecords()).single['review_status'], 'accepted');
      },
    );
    test('120 planned hours including Rachael never enter payroll', () async {
      await db.savePreferences(legacyPrefs);
      await db.saveWork({
        'kind': 'manual',
        'local_day': dayKey(first),
        'zone': 'offset:0',
        'seconds': 1800,
        'classification': 'outside',
        'category': 'Scheduling',
      });
      await db.saveMileage(first, units: 12345);
      final reference = await db.preview(first, legacyPrefs, last: last);
      final people = [
        for (final name in ['Rachael', 'Sam', 'Jordan'])
          await db.saveCaregiver(name, caregiverColors.values.first, true),
      ];
      ShiftDraft draft(int i, String? person, {int start = 480}) => ShiftDraft(
        day: daysAfter(first, i),
        start: start,
        end: 1080,
        zone: 'offset:0',
        caregiver: person,
        label: 'Area coverage',
      );
      await db.saveShifts([
        for (var i = 0; i < 12; i++) draft(i, people[i % 3]),
      ]);
      final schedule = await db.scheduleData();
      expect(
        schedule.hoursFor(first, 14).values.reduce((a, b) => a + b),
        120 * 3600,
      );
      expect(schedule.hoursFor(first, 14)[people.first], 40 * 3600);
      File('${qa.path}/caregivers.xlsx').writeAsBytesSync(
        makeScheduleWorkbook(schedule, first, practice: false),
      );
      Future<void> check() async {
        final current = await db.preview(first, legacyPrefs, last: last);
        expect(current.data, reference.data);
        expect(current.combined, 1800);
        expect(current.total('miles'), 12345);
        File('${qa.path}/isolation.xlsx').writeAsBytesSync(
          makeReport(current, ReportLayout.clean, 1, first, '', false),
        );
      }

      await check();
      await db.saveShifts(
        [draft(0, people.first, start: 600)],
        replacing: [schedule.shifts.first],
      );
      await check();
      await db.saveShifts(
        [draft(0, people[1])],
        replacing: [(await db.scheduleData()).shifts.first],
      );
      await check();
      await db.removeRecord(
        'shifts',
        (await db.scheduleData()).shifts.first.row,
      );
      await check();
    });
    test('exact reconciliation, all layouts and both weekly options', () async {
      await populate(db);
      final before = await db.db.query('work');
      for (final weekly in [true, false]) {
        final prefs = legacyPrefs.copy({'weekly_subtotals': weekly});
        await db.savePreferences(prefs);
        for (final layout in ReportLayout.values.where(
          (l) => l != ReportLayout.personal,
        )) {
          final result = await db.saveReport(
            first,
            prefs,
            layout,
            'Training and scheduling',
            makeReport,
            last: last,
            tripNotes: true,
          );
          final snap = result.snapshot;
          expect(snap.total('actual'), 18932);
          expect(snap.total('estimated'), 72360);
          expect(snap.combined, 91292);
          expect(snap.total('miles'), 44600);
          expect(snap.needsReview, isFalse);
          expect(
            snap.detailRows().fold(
              0,
              (int sum, r) =>
                  sum + (r['actual'] as int) + (r['estimated'] as int),
            ),
            91292,
          );
          File(
            '${qa.path}/${layout.name}${weekly ? "-weekly" : ""}.xlsx',
          ).writeAsBytesSync(result.bytes);
        }
      }
      final irregular = await db.preview(
        daysAfter(first, 1),
        legacyPrefs,
        last: daysAfter(first, 9),
      );
      File('${qa.path}/irregular.xlsx').writeAsBytesSync(
        makeReport(
          irregular,
          ReportLayout.clean,
          1,
          DateTime(2026, 12, 16),
          '',
          false,
        ),
      );
      expect(await db.db.query('work'), before);
      final empty = await db.preview(
        DateTime.utc(2028, 2, 1),
        legacyPrefs,
        last: DateTime.utc(2028, 2, 29),
      );
      File('${qa.path}/empty.xlsx').writeAsBytesSync(
        makeReport(empty, ReportLayout.clean, 1, first, '', false),
      );
      final standard = await db.saveReport(
        first,
        legacyPrefs,
        ReportLayout.clean,
        '',
        makeReport,
        last: last,
      );
      expect(standard.snapshot.tripNotes, isFalse);
      await db.submitReport(standard, legacyPrefs);
      File('${qa.path}/privacy.xlsx').writeAsBytesSync(standard.bytes);
    });
    test(
      'default employer export is one uninterrupted sheet and safe to submit',
      () async {
        await populate(db);
        final prefs = await db.preferences(first);
        final layout = ReportLayout.values.byName(prefs.reportLayout);
        expect(layout, ReportLayout.combined);
        final draft = await db.saveReport(
          first,
          prefs,
          layout,
          '=1+2',
          makeReport,
        );
        final snapshot = draft.snapshot;
        expect(snapshot.period, (first: first, last: last));
        expect(snapshot.weeklySubtotals, isFalse);
        expect(
          snapshot.creditLines()[dayKey(first)],
          contains('0:42:00    Received text × 21 at 0:02:00 each'),
        );
        expect(snapshot.combined, 91292);
        expect(draft.submitted, false);
        File('${qa.path}/employer.xlsx').writeAsBytesSync(draft.bytes);
        await db.savePreferences(prefs.copy({'weekly_subtotals': true}));
        await db.submitReport(draft, prefs);
        expect((await db.archivedReport(draft.id)).submitted, true);
        expect((await db.archivedReport(draft.id)).bytes, draft.bytes);
        await expectLater(
          db.preview(daysAfter(last, 1), prefs),
          throwsFormatException,
        );
      },
    );
    test(
      'each payroll rule exports the exact dates with either weekly setting',
      () async {
        await populate(db);
        final period = payPeriodStarting(first, 9);
        final cases = [
          PayrollRule(Frequency.daily, first),
          PayrollRule(Frequency.weekly, first),
          PayrollRule(Frequency.biweekly, first),
          PayrollRule(Frequency.twice, first, starts: [6, 12]),
          PayrollRule(Frequency.monthly, first, starts: [6]),
          PayrollRule(Frequency.fixed, first, length: 17),
          PayrollRule(Frequency.calendar, first, starts: [1, 6, 12]),
          PayrollRule(Frequency.irregular, first, periods: [period]),
        ];
        for (final rule in cases) {
          final prefs = legacyPrefs.withPayroll(Payroll([rule]));
          final dates = prefs.payPeriodFor(first)!;
          final original = await db.preview(first, prefs);
          for (final enabled in [false, true]) {
            final adjusted = prefs.copy({
              'workweek': DateTime.wednesday,
              'weekly_subtotals': enabled,
            });
            expect(adjusted.payPeriodFor(first), dates);
            final snap = await db.preview(first, adjusted);
            expect(snap.recordState, original.recordState);
            expect(
              snap.weeks.first.$2,
              dates.dayCount < 3 ? dates.dayCount : 3,
            );
            File(
              '${qa.path}/matrix-${rule.frequency.name}-$enabled.xlsx',
            ).writeAsBytesSync(
              makeReport(snap, ReportLayout.combined, 1, last, '', false),
            );
          }
        }
        final year = payPeriodStarting(DateTime.utc(2026, 1, 1), 366);
        final large = await db.preview(
          year.first,
          legacyPrefs,
          last: year.last,
        );
        File('${qa.path}/year.xlsx').writeAsBytesSync(
          makeReport(large, ReportLayout.combined, 1, last, 'W' * 1200, false),
        );
      },
    );

    test(
      'draft, private corrections and public activity descriptions remain distinct',
      () async {
        await populate(db);
        final draft = await db.preview(
          daysAfter(first, -8),
          legacyPrefs,
          last: daysAfter(first, -8),
        );
        expect(draft.needsReview, true);
        File('${qa.path}/draft.xlsx').writeAsBytesSync(
          makeReport(draft, ReportLayout.combined, 1, last, '', false),
        );
        final corrections = await db.db.query('corrections');
        final personal = await db.preview(first, legacyPrefs, last: last);
        File('${qa.path}/private.xlsx').writeAsBytesSync(
          writeWorkbook([
            privateSupportingWork(personal, false),
            privateCorrections(corrections, false),
          ]),
        );
        for (final category in workCategories) {
          await db.saveWork({
            'kind': 'manual',
            'local_day': dayKey(first),
            'zone': 'offset:0',
            'seconds': 75,
            'classification': 'outside',
            'category': category,
            'note': 'Never export this',
          });
        }
        final mix = await db.preview(first, legacyPrefs, last: last);
        final details = mix.creditLines()[dayKey(first)]!.join(' ');
        for (final label in workCategories.where((c) => c != 'Regular work')) {
          expect(details, contains(label));
        }
        expect(details, isNot(contains('Never export this')));
        File('${qa.path}/categories.xlsx').writeAsBytesSync(
          makeReport(mix, ReportLayout.combined, 1, last, '', false),
        );
      },
    );
    test('long descriptions and a busy leap day retain every credit', () async {
      final day = DateTime.utc(2028, 2, 29);
      final batch = db.db.batch();
      for (var i = 0; i < 300; i++) {
        batch.insert('work', {
          'id': 'work$i',
          'kind': 'manual',
          'local_day': dayKey(day),
          'zone': 'offset:0',
          'category': 'Extended documentation and administrative follow-up',
          'seconds': 60,
          'classification': 'outside',
          'review_status': 'accepted',
          'created_at': i,
          'updated_at': i,
        });
      }
      await batch.commit(noResult: true);
      final snap = await db.preview(day, legacyPrefs, last: day);
      expect(snap.combined, 18000);
      for (final l in [ReportLayout.clean, ReportLayout.combined]) {
        File(
          '${qa.path}/busy-${l.name}.xlsx',
        ).writeAsBytesSync(makeReport(snap, l, 1, day, '', false));
      }
    });
  });
}
