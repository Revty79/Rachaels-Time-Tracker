import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/activities.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/dashboard.dart';
import 'package:rachaels_timeclock/mileage.dart';
import 'package:rachaels_timeclock/report_data.dart';
import 'package:rachaels_timeclock/review_day.dart';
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
    final day = daysAfter(civil(DateTime.now()), -2);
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
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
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
    final dailyCard = find.ancestor(
      of: find.text('Today’s hours'),
      matching: find.byType(Card),
    );
    expect(dailyCard, findsOneWidget);
    expect(
      find.descendant(of: dailyCard, matching: find.text('Clock Out')),
      findsNothing,
    );
    expect(find.text('00:15:20'), findsOneWidget);
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:15:21'), findsOneWidget);

    now = nextDay.add(const Duration(seconds: 12));
    await tester.pump(const Duration(seconds: 1));
    await load();
    expect(find.text('00:00:12'), findsOneWidget);
    expect(find.text('Clocked in • Current session 00:00:42'), findsOneWidget);
    expect(find.textContaining('Session still open.'), findsOneWidget);

    now = nextDay.add(const Duration(minutes: 14));
    await tester.tap(find.text('Edit open session'));
    await load();
    expect(find.byType(WorkEditor), findsOneWidget);
    await tester.tap(find.text('End date and time'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Switch to input'));
    await tester.pumpAndSettle();
    final dateDialog = find.byType(DatePickerDialog);
    final dateField = find.descendant(
      of: dateDialog,
      matching: find.byType(TextFormField),
    );
    final localizations = MaterialLocalizations.of(tester.element(dateDialog));
    await tester.enterText(dateField, localizations.formatCompactDate(nextDay));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(localizations.inputTimeModeButtonLabel));
    await tester.pumpAndSettle();
    final timeFields = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(timeFields.at(0), '00');
    await tester.enterText(timeFields.at(1), '10');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final save = find.text('Save session');
    await tester.scrollUntilVisible(
      save,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(save);
    await load();
    expect(find.text('Clocked out'), findsOneWidget);
    expect(find.text('00:10:00'), findsOneWidget);
    expect(find.textContaining('Session still open.'), findsNothing);
    expect(await tester.runAsync(store.activeClock), isNull);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.runAsync(() async {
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

  testWidgets('Review My Day refreshes saved changes and shows live time', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(645, 910));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final folder = Directory.systemTemp.createTempSync();
    final day = daysAfter(civil(DateTime.now()), -1);
    var now = day.add(const Duration(hours: 14));
    final store = (await tester.runAsync(() async {
      final store = await Store.open(
        practice: false,
        directory: folder.path,
        factory: databaseFactoryFfi,
      );
      Moment before(int seconds) => Moment(
        now.subtract(Duration(seconds: seconds)).millisecondsSinceEpoch,
        'offset:0',
      );
      await store.clockIn(before(600));
      await store.clockOut(before(581));
      await store.clockIn(before(10));
      await store.saveWork({
        'kind': 'text_in',
        'local_day': dayKey(day),
        'zone': 'offset:0',
        'seconds': 120,
        'unit_estimate': 120,
        'classification': 'review',
        'category': 'Administrative work',
      });
      return store;
    }))!;
    addTearDown(() async {
      await store.db.close();
      await folder.delete(recursive: true);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      DayReview(store: store, day: day, now: () => now),
                ),
              ),
              child: const Text('Open review'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String text) async {
      final button = find.text(text);
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      for (var attempt = 0; attempt < 25; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tap('Open review');
    await tap('Continue');
    await tap('Continue');
    expect(
      find.textContaining('Complete review accepts 1 pending entry'),
      findsOneWidget,
    );
    final combinedTotal = find.widgetWithText(
      ListTile,
      'Combined working time',
    );
    expect(
      find.descendant(of: combinedTotal, matching: find.text('00:02:29')),
      findsOneWidget,
    );
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.descendant(of: combinedTotal, matching: find.text('00:02:30')),
      findsOneWidget,
    );

    await tap('Add a missed trip');
    await tester.enterText(
      find.byKey(const ValueKey('Miles driven for work')),
      '2.5',
    );
    await tap('Save mileage');
    await tap('Done');
    expect(tester.takeException(), isNull);
    expect(find.text('2.5 miles'), findsOneWidget);
    expect(
      find.descendant(of: combinedTotal, matching: find.text('00:02:30')),
      findsOneWidget,
    );
    await tap('Complete review');
    expect(find.text('Open review'), findsOneWidget);
    final saved = (await tester.runAsync(store.workRecords))!;
    final text = saved.singleWhere((row) => row['kind'] == 'text_in');
    expect(text['classification'], 'outside');
    expect(
      calculate(saved, day, 1, now.millisecondsSinceEpoch).single.combined,
      150,
    );
    final reviewed = await tester.runAsync(
      () async => store.reviewedDay(day, saved, await store.mileageRecords()),
    );
    expect(reviewed, isTrue);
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
        last: payPeriodStarting(old).last,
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
