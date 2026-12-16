import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/main.dart';
import 'package:rachaels_timeclock/payroll.dart';
import 'package:rachaels_timeclock/report_data.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'payroll_fixture.dart';

void main() {
  sqfliteFfiInit();
  testWidgets(
    'Phone payroll setup, history filters, temporary browsing and saved preferences',
    (tester) async {
      final folder = Directory.systemTemp.createTempSync();
      final today = civil(DateTime.now());
      final start = daysAfter(today, -18);
      final prefs = legacyPrefs.withPayPeriod(payPeriodStarting(start));
      final store = (await tester.runAsync(() async {
        final db = await Store.open(
          practice: false,
          directory: folder.path,
          factory: databaseFactoryFfi,
        );
        await db.savePreferences(prefs);
        await db.saveLearning('intro-offered', 'yes');
        for (final date in [start, today]) {
          await db.saveWork({
            'kind': 'manual',
            'category': 'Documentation',
            'zone': 'offset:0',
            'local_day': dayKey(date),
            'seconds': 55,
            'classification': 'outside',
          });
        }
        return db;
      }))!;
      addTearDown(() async {
        await store.db.close();
        await folder.delete(recursive: true);
        await tester.binding.setSurfaceSize(null);
      });
      Future<void> settle() async {
        for (var i = 0; i < 18; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(tester.takeException(), isNull);
      }

      Future<void> tap(Finder target, {bool scroll = false}) async {
        if (scroll) {
          await tester.scrollUntilVisible(
            target,
            120,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
        }
        await tester.tap(target);
        await settle();
      }

      Future<void> nav(String name) =>
          tap(find.widgetWithText(NavigationDestination, name));
      await tester.binding.setSurfaceSize(const Size(360, 720));
      await tester.pumpWidget(Timeclock(open: (_) async => store));
      await settle();
      await nav('Settings');
      await tap(find.text('Pay-period configuration'));
      await tap(find.text('Choose a schedule'));
      await tap(find.text('Every two weeks').last);
      await tap(find.text('Save pay schedule'), scroll: true);
      await tap(find.text('Confirm schedule'));
      final configured = (await tester.runAsync(
        () => store.preferences(today),
      ))!;
      expect(
        configured.payPeriodFor(today),
        payPeriodStarting(daysAfter(start, 14)),
      );
      await nav('Home');
      expect(find.text('Current pay period'), findsOneWidget);
      await nav('History');
      await tap(find.text('Pay period'));
      await tap(find.byTooltip('Previous period'));
      expect(find.textContaining('Historical dates'), findsOneWidget);
      await tap(find.text('Return to current period'));
      await tap(find.text('All history'));
      await tap(find.text('All entries'));
      await tap(find.text('Other work').last);
      await tap(find.text('${dayLabel(start)}, ${start.year}'), scroll: true);
      expect(find.textContaining('Historical records'), findsOneWidget);
      await tester.pageBack();
      await settle();
      await nav('Reports');
      await tap(find.byTooltip('Previous period'));
      expect(find.textContaining('Ready to submit'), findsOneWidget);
      await tap(find.text('Return to current period'));
      expect(find.textContaining('Current pay period'), findsOneWidget);
      await nav('Settings');
      await tap(find.text('Reporting preferences'), scroll: true);
      await tap(find.text('Include weekly subtotals'));
      await tap(find.text('Save settings'));
      final changed = (await tester.runAsync(() => store.preferences(today)))!;
      expect(changed.weeklySubtotals, isTrue);
      expect(changed.payroll.at(today), configured.payroll.at(today));
      expect(changed.payroll.rules.single.frequency, Frequency.biweekly);
      expect(changed.selectedPayPeriod, prefs.selectedPayPeriod);
      for (final size in [
        const Size(320, 640),
        const Size(412, 892),
        const Size(1152, 720),
      ]) {
        await tester.binding.setSurfaceSize(size);
        for (final name in ['Home', 'History', 'Settings', 'Reports']) {
          await nav(name);
          expect(find.widgetWithText(AppBar, name), findsOneWidget);
        }
      }
      expect(
        (await tester.runAsync(
          store.workRecords,
        ))!.every((r) => reviewState(r) == 'accepted'),
        isTrue,
      );
      expect(await tester.runAsync(store.reportIndex), isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
