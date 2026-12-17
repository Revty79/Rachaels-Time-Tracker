import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/breakdown.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/main.dart';
import 'package:rachaels_timeclock/mileage.dart';
import 'package:rachaels_timeclock/payroll.dart';
import 'package:rachaels_timeclock/report_data.dart';
import 'package:rachaels_timeclock/report_ui.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:rachaels_timeclock/work_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'payroll_fixture.dart';

class Session {
  Session(this.t);
  final WidgetTester t;
  final today = civil(DateTime.now());
  late final Store store;
  Future<void> start({bool expired = false}) async {
    final folder = Directory.systemTemp.createTempSync();
    final prev = daysAfter(today, -1);
    final plan = expired
        ? PayrollRule(
            Frequency.irregular,
            prev,
            periods: [payPeriodStarting(prev, 1)],
          )
        : PayrollRule(Frequency.daily, prev);
    final prefs = legacyPrefs
        .withPayPeriod(payPeriodStarting(prev, 1))
        .withPayroll(Payroll([plan]));
    store = (await t.runAsync(() async {
      final db = await Store.open(
        practice: false,
        directory: folder.path,
        factory: databaseFactoryFfi,
      );
      await db.savePreferences(prefs);
      await db.saveLearning('intro-offered', 'yes');
      await db.saveMileage(prev, units: 4400);
      await db.saveMileage(today, units: 9000, note: 'Test trip');
      final at = today.millisecondsSinceEpoch;
      await db.clockIn(Moment(at, 'offset:0'));
      await db.clockOut(Moment(at + 3600000, 'offset:0'));
      for (final kind in ['manual', 'text_in']) {
        await db.saveWork({
          'kind': kind,
          'category': 'Documentation',
          'zone': 'offset:0',
          'local_day': dayKey(today),
          'seconds': 120,
          'classification': kind == 'manual' ? 'outside' : 'review',
          if (kind == 'text_in') ...{'quantity': 1, 'unit_estimate': 120},
        });
      }
      return db;
    }))!;
    addTearDown(() async {
      await store.db.close();
      await folder.delete(recursive: true);
      await t.binding.setSurfaceSize(null);
    });
    await t.binding.setSurfaceSize(const Size(400, 820));
    await t.pumpWidget(Timeclock(open: (_) async => store));
    await settle();
  }

  Future<void> settle() async {
    for (var i = 0; i < 12; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 14)),
      );
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(t.takeException(), isNull);
  }

  Future<void> tap(Finder f) async {
    if (f.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        f,
        225,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 24,
      );
    }
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle();
  }

  Future<void> label(String name) {
    final matches = find.text(name);
    return tap(matches.evaluate().length > 1 ? matches.last : matches);
  }

  Future<void> nav(String name) =>
      tap(find.widgetWithText(NavigationDestination, name));
  Future<void> back() async {
    await t.pageBack();
    await settle();
  }

  Future<Preferences> prefs() async =>
      (await t.runAsync(() => store.preferences(today)))!;
}

void main() {
  sqfliteFfiInit();
  testWidgets(
    'Timesheet and independent breakdown share selected and custom dates',
    (t) async {
      final s = Session(t);
      await s.start();
      await s.nav('Reports');
      final today = payPeriodStarting(s.today, 1);
      final previous = daysAfter(s.today, -1);
      final custom = (first: previous, last: s.today);
      for (final period in [today, custom]) {
        if (period == custom) {
          t
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .jumpTo(0);
          await s.settle();
          await s.label('Custom report dates');
          await s.tap(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.textContaining('Pay period begins'),
            ),
          );
          await s.tap(find.byTooltip('Switch to input'));
          await t.enterText(
            find.byType(TextFormField),
            '${previous.month}/${previous.day}/${previous.year}',
          );
          await s.label('OK');
          await s.label('Use dates');
        }
        expect(
          t.getTopLeft(find.text('Export Detailed Breakdown')).dy,
          greaterThan(t.getTopLeft(find.text('Export Timesheet')).dy),
        );
        await s.label('Export Timesheet');
        await s.label('Preview Timesheet');
        expect(
          find.textContaining('Pay period begins ${fullDate(period.first)}'),
          findsOneWidget,
        );
        await s.back();
        final prior = (await t.runAsync(s.store.reportIndex))!;
        await s.label('Export Detailed Breakdown');
        expect(find.text('Breakdown preview'), findsOneWidget);
        expect(find.textContaining(period.label), findsOneWidget);
        expect(find.textContaining('Draft •'), findsOneWidget);
        expect(find.text('Save a Copy'), findsOneWidget);
        expect(find.text('Mark as Submitted'), findsNothing);
        expect(find.text('Other formats'), findsNothing);
        await s.back();
        final copies = (await t.runAsync(s.store.breakdownIndex))!;
        expect(copies.where((r) => reportPeriod(r) == period), hasLength(1));
        expect(prior.where((r) => reportPeriod(r) == period), hasLength(1));
        expect(await t.runAsync(s.store.reportIndex), prior);
        await s.label('Detailed Work Breakdown • Copy 1');
        expect(find.textContaining(period.label), findsOneWidget);
        await s.back();
        expect(await t.runAsync(s.store.breakdownIndex), copies);
      }
      expect((await s.prefs()).payPeriodFor(s.today), today);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'An expired finite schedule can be extended without rewriting past dates',
    (t) async {
      final s = Session(t);
      await s.start(expired: true);
      expect(find.textContaining('dates have run out'), findsWidgets);
      await s.label('Add payroll dates');
      await s.label('Choose a schedule');
      await s.label('Enter individual periods');
      await s.label('Add another period');
      await s.label('Save pay schedule');
      await s.label('Confirm schedule');
      final prefs = await s.prefs();
      for (final i in [-1, 0, 1]) {
        final day = daysAfter(s.today, i);
        expect(prefs.payPeriodFor(day), payPeriodStarting(day, 1));
      }
      expect(prefs.payPeriodFor(daysAfter(s.today, 2)), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Home links and every History filter open the correct records', (
    t,
  ) async {
    final s = Session(t);
    await s.start();
    await s.label('Current pay period');
    expect(find.text('Filter records'), findsOneWidget);
    await s.back();
    await s.label('1 need review');
    expect(find.text('Needs review'), findsWidgets);
    await s.back();
    await s.label('0 active timers');
    expect(find.text('No matching dates.'), findsOneWidget);
    await s.back();
    await s.label('1 awaiting submission');
    expect(find.textContaining('Awaiting submission'), findsWidgets);
    await s.nav('History');
    await s.label('Pay period');
    var last = 'All entries';
    for (final entry in {
      'Accepted': 'Documentation',
      'Needs review': 'Received text',
      'Work sessions': 'Clocked work',
      'Communications': 'Received text',
      'Other work': 'Documentation',
      'Mileage': 'Test trip',
    }.entries) {
      await s.label(last);
      await s.label(entry.key);
      last = entry.key;
      await s.label('${dayLabel(s.today)}, ${s.today.year}');
      final match = find.text(entry.value);
      if (match.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          match,
          200,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(match, findsWidgets);
      await s.back();
    }
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Period arrows, list, find by date, private export and other report layouts',
    (t) async {
      final s = Session(t);
      await s.start();
      await s.nav('Reports');
      await s.tap(find.byTooltip('Previous period'));
      expect(find.textContaining('Historical dates'), findsOneWidget);
      await s.tap(find.byTooltip('Next period'));
      await s.tap(find.textContaining('Current pay period'));
      final prev = payPeriodStarting(daysAfter(s.today, -1), 1);
      await t.scrollUntilVisible(
        find.text(prev.label),
        180,
        scrollable: find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Scrollable),
            )
            .last,
      );
      await s.label(prev.label);
      expect(find.textContaining('Historical dates'), findsOneWidget);
      await s.tap(find.textContaining('Historical dates'));
      await s.label('Find by work date');
      await s.label('OK');
      await s.label('Return to current period');
      await s.label('Export Timesheet');
      await s.label('Other formats');
      for (final layout in [
        ReportLayout.clean,
        ReportLayout.standard,
        ReportLayout.supporting,
        ReportLayout.both,
        ReportLayout.combined,
      ]) {
        await s.tap(find.byType(DropdownButtonFormField<ReportLayout>));
        await s.label(layout.label);
        if (layout != ReportLayout.combined) {
          await t.scrollUntilVisible(
            find.text(layout.description),
            -200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text(layout.description), findsOneWidget);
        }
      }
      await s.back();
      await s.label('Private correction report');
      expect(find.text('Private corrections'), findsOneWidget);
      expect(
        t.widget<ExportButtons>(find.byType(ExportButtons)).allowShare,
        isFalse,
      );
      expect(await t.runAsync(s.store.reportIndex), isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Settings edits persist separately and leave the schedule alone',
    (t) async {
      final s = Session(t);
      await s.start();
      await s.nav('Settings');
      for (final entry in {
        'Personal information': 'employee',
        'Communication time estimates': 'text_in',
      }.entries) {
        await s.label(entry.key);
        final text = entry.value == 'employee' ? 'Morgan Test' : '8';
        final field = find.byKey(ValueKey(entry.value));
        await t.enterText(field, text);
        await s.label('Save settings');
        await s.label(entry.key);
        expect(find.text(text), findsWidgets);
        await s.back();
      }
      for (final (section, from, to) in [
        ('Calendar and workweek', 'Monday', 'Wednesday'),
        ('Appearance', 'Match device', 'Dark'),
      ]) {
        await s.label(section);
        await s.label(from);
        await s.label(to);
        await s.label('Save settings');
        await s.label(section);
        expect(find.text(to), findsOneWidget);
        await s.back();
      }
      final p = await s.prefs();
      expect(p.employee, 'Morgan Test');
      expect(p.estimates['text_in'], 480);
      expect(p.appearance, 'dark');
      expect(p.workweek, DateTime.wednesday);
      expect(p.payPeriodFor(s.today), payPeriodStarting(s.today, 1));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Narrow large-text note keeps privacy and character hints separate',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: noteField(
                  label: 'Employee comments (optional)',
                  initial: '',
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      final reminder = t.getRect(find.text(noteReminder));
      final count = t.getRect(find.text('0/1200'));
      expect(reminder.top, greaterThanOrEqualTo(count.bottom));
      expect(reminder.bottom, lessThan(640));
      expect(t.takeException(), isNull);
    },
  );
}
