import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/activities.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/dashboard.dart';
import 'package:rachaels_timeclock/mileage.dart';
import 'package:rachaels_timeclock/report_data.dart';
import 'package:rachaels_timeclock/schedule.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:rachaels_timeclock/work_ui.dart';
import 'package:rachaels_timeclock/xlsx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  testWidgets('Home keeps a live daily total across midnight and resume', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync();
    final day = DateTime.utc(2026, 12, 9);
    final nextDay = daysAfter(day, 1);
    var now = day.add(const Duration(hours: 23, minutes: 59, seconds: 50));
    Moment moment(DateTime time) =>
        Moment(time.millisecondsSinceEpoch, 'offset:0');
    final store = (await tester.runAsync(() async {
      final store = await Store.open(
        practice: false,
        directory: folder.path,
        factory: databaseFactoryFfi,
      );
      await store.clockIn(moment(now.subtract(const Duration(minutes: 30))));
      await store.clockOut(moment(now.subtract(const Duration(minutes: 15))));
      await store.clockIn(moment(now.subtract(const Duration(seconds: 20))));
      return store;
    }))!;
    addTearDown(() async {
      await store.db.close();
      await folder.delete(recursive: true);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkHome(
            store: store,
            settings: Preferences.defaults(
              day,
            ).withPayPeriod((first: day, last: day)),
            openReports: () {},
            openSchedule: () {},
            now: () => now,
          ),
        ),
      ),
    );
    Future<void> load() async {
      for (var attempt = 0; attempt < 25; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await load();
    expect(find.text('Today’s total'), findsOneWidget);
    expect(find.text('00:15:20'), findsOneWidget);
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:15:21'), findsOneWidget);

    now = nextDay.add(const Duration(seconds: 12));
    await tester.pump(const Duration(seconds: 1));
    await load();
    expect(find.text('00:00:12'), findsOneWidget);
    expect(find.text('Clocked in • Current session 00:00:42'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.runAsync(() async {
      await store.clockOut(moment(nextDay.add(const Duration(minutes: 10))));
      await store.saveWork({
        'kind': 'clock',
        'local_day': dayKey(nextDay),
        'zone': 'offset:0',
        'start_at': moment(nextDay.add(const Duration(minutes: 11))).at,
        'end_at': moment(nextDay.add(const Duration(minutes: 12))).at,
        'category': 'Regular work',
        'classification': 'interval',
        'issue': 'Check these times.',
      });
      await store.clockIn(moment(nextDay.add(const Duration(minutes: 15))));
    });
    now = nextDay.add(const Duration(minutes: 15, seconds: 14));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await load();
    expect(find.text('00:10:14'), findsOneWidget);
    expect(find.text('Clocked in • Current session 00:00:14'), findsOneWidget);

    final review = find.text('Review 1 entry excluded from today’s total');
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.text('Time entries to review'), findsOneWidget);
    expect(find.textContaining('Check these times.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'dashboard resolves review and submission status without mixing planned, practice or personal time',
    () async {
      final folder = await Directory.systemTemp.createTemp();
      Future<Store> open(bool practice) => Store.open(
        practice: practice,
        directory: folder.path,
        factory: databaseFactoryFfi,
      );
      final real = await open(false);
      final practice = await open(true);
      addTearDown(() async {
        await real.db.close();
        await practice.db.close();
        await folder.delete(recursive: true);
      });
      final now = DateTime.now();
      final day = civil(now);
      final old = daysAfter(day, -14);
      final settings = (await real.preferences(day))
          .withPayPeriod(payPeriodStarting(day))
          .copy({'ready': true, 'employee': 'QA Employee'});
      await real.savePreferences(settings);
      const zone = 'America/Denver';
      final oldWork = await real.saveWork({
        'kind': 'manual',
        'local_day': dayKey(old),
        'zone': zone,
        'seconds': 1800,
        'category': 'Other work',
        'classification': 'outside',
      });
      final oldRecord = await real.recordById('work', oldWork);
      await real.saveNotes(oldRecord, {'note': 'Previous period work'});
      await real.saveShifts([
        ShiftDraft(
          day: daysAfter(day, -1),
          start: 23 * 60,
          end: 2 * 60,
          zone: zone,
        ),
      ]);
      await practice.saveShifts([
        ShiftDraft(day: day, start: 9 * 60, end: 10 * 60, zone: zone),
      ]);
      await real.saveMileage(day, units: 20000);
      await practice.saveMileage(day, units: 500000);
      var dashboard = await DashboardData.load(real, day);
      var work = await real.workRecords();
      expect(dashboard.reviewStatus(day, work), 'Review not completed');
      expect(dashboard.schedule.on(day), hasLength(1));
      expect(dashboard.schedule.on(day).single.secondsOn(day), 7200);
      expect(mileageUnits(dashboard.trips), 20000);
      expect(
        calculate(work, day, 1, now.millisecondsSinceEpoch).single.combined,
        0,
      );
      final report = await real.saveReport(
        old,
        settings,
        ReportLayout.standard,
        '',
        makeReport,
      );
      dashboard = await DashboardData.load(real, day);
      expect(
        dashboard.pending(day, settings, work, now.millisecondsSinceEpoch),
        [payPeriodStarting(old)],
      );
      await real.submitReport(report, settings);
      await real.markReviewed(day, work, dashboard.trips);
      dashboard = await DashboardData.load(real, day);
      expect(
        dashboard.pending(day, settings, work, now.millisecondsSinceEpoch),
        isEmpty,
      );
      expect(dashboard.reviewStatus(day, work), 'Reviewed today');
      await real.saveMileage(day, units: 1000);
      dashboard = await DashboardData.load(real, day);
      work = await real.workRecords();
      expect(
        dashboard.reviewStatus(day, work),
        'Records changed since your review',
      );
    },
  );
}
