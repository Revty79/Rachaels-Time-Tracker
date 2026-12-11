import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/main.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('setup can go back, resume and reach each destination', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(540, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    sqfliteFfiInit();
    final directory = Directory.systemTemp.createTempSync();
    final store = await tester.runAsync(
      () => Store.open(
        practice: false,
        directory: directory.path,
        factory: databaseFactoryFfi,
      ),
    );
    addTearDown(() async {
      await store!.db.close();
      await directory.delete(recursive: true);
    });
    Future<void> settle() async {
      for (var i = 0; i < 25; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(String label) async {
      final button = find.widgetWithText(FilledButton, label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await settle();
    }

    await tester.pumpWidget(Timeclock(open: (_) async => store!));
    await settle();
    expect(find.text('Work Time Tracker'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('employee')))
          .initialValue,
      isEmpty,
    );
    await tap('Continue');
    expect(find.text('Enter your name to continue.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('employee')),
      'Alex Rivera',
    );
    await tap('Continue');
    expect(find.text('Your pay period'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle();
    await tester.pumpWidget(Timeclock(open: (_) async => store!));
    await settle();
    expect(find.text('Your pay period'), findsOneWidget);
    final back = find.widgetWithText(OutlinedButton, 'Back');
    await tester.ensureVisible(back);
    await tester.tap(back);
    await settle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('employee')))
          .initialValue,
      'Alex Rivera',
    );
    await tap('Continue');
    await tap('Continue');
    await tap('Continue');
    await tap('Finish setup');
    for (final size in [const Size(540, 760), const Size(980, 620)]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pump();
      for (final label in [
        'Schedule',
        'History',
        'Reports',
        'Settings',
        'Home',
      ]) {
        await tester.tap(find.widgetWithText(NavigationDestination, label));
        await settle();
        expect(find.widgetWithText(AppBar, label), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$label at $size');
        if (label == 'Schedule') {
          expect(
            find.text('Export Weekly Schedule').hitTestable(),
            findsOneWidget,
          );
        }
        if (label == 'Reports') {
          expect(
            find.text('Change Pay Period Dates').hitTestable(),
            findsOneWidget,
          );
          expect(find.text('Export Timesheet').hitTestable(), findsOneWidget);
        }
      }
    }

    expect(find.text('Received Text'), findsNothing);
    expect(find.text('Sent Text'), findsNothing);
    final batch = find.text('Batch texts');
    await tester.ensureVisible(batch);
    await tester.tap(batch);
    await settle();
    expect(find.text('Record texts'), findsOneWidget);
    await tester.tap(find.text('Received text'));
    await settle();
    expect(find.text('Sent text'), findsOneWidget);
    await tester.tap(find.text('Sent text'));
    await settle();
    expect(find.text('Sent text'), findsOneWidget);

    await tester.pageBack();
    await settle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Reports'));
    await settle();
    await tester.tap(find.text('Change Pay Period Dates'));
    await settle();

    Future<void> enterDate(String label, String date) async {
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining(label),
        ),
      );
      await settle();
      await tester.tap(find.byTooltip('Switch to input'));
      await settle();
      await tester.enterText(find.byType(TextFormField), date);
      await tester.tap(find.text('OK'));
      await settle();
    }

    await enterDate('Pay period begins', '12/16/2026');
    await enterDate('Pay period ends', '12/31/2026');
    await tap('Save Dates');
    final selected = await tester.runAsync(
      () => store!.preferences(DateTime.now()),
    );
    expect(selected!.selectedPayPeriod, (
      first: DateTime.utc(2026, 12, 16),
      last: DateTime.utc(2026, 12, 31),
    ));
    await tester.tap(find.text('Export Timesheet'));
    await settle();
    await tap('Preview Timesheet');
    expect(find.textContaining('Pay period ends Dec 31, 2026'), findsOneWidget);
    expect(find.text('Save a Copy').hitTestable(), findsOneWidget);

    await tester.pageBack();
    await settle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Schedule'));
    await settle();
    await tester.tap(find.text('Export Weekly Schedule'));
    await settle();
    expect(find.text('Weekly schedule preview'), findsOneWidget);
    expect(find.text('Save a Copy').hitTestable(), findsOneWidget);

    await tester.pageBack();
    await settle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Settings'));
    await settle();
    await tester.tap(find.text('Jobs and rates'));
    await settle();
    await tester.tap(find.text('Add job'));
    await settle();
    Future<void> fillJob(String label, String value) =>
        tester.enterText(find.widgetWithText(TextFormField, label), value);
    await fillJob('Job name', 'Design');
    await fillJob('Client name', 'Acme Studio');
    await fillJob('Hourly rate (USD)', '27.50');
    await tap('Save job');
    expect(find.text('Design'), findsOneWidget);

    await tester.pageBack();
    await settle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
    await settle();
    await tester.tap(find.text('No job'));
    await settle();
    await tester.tap(find.text('Design (Acme Studio)').last);
    await settle();
    await tester.runAsync(
      () => store!.saveWork({
        'kind': 'manual',
        'local_day': '2026-12-16',
        'zone': 'UTC',
        'category': 'Regular work',
        'classification': 'outside',
        'seconds': 2700,
      }),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, 'Reports'));
    await settle();
    await tester.tap(find.text('All work'));
    await settle();
    await tester.tap(find.text('Design (Acme Studio)').last);
    await settle();
    await tester.tap(find.text('Export Invoice'));
    await settle();
    expect(find.textContaining('Bill to Acme Studio'), findsOneWidget);
    await tap('Preview Invoice');
    final due = find.text('\$20.63');
    await tester.scrollUntilVisible(due, 120);
    expect(due, findsOneWidget);
  });

  testWidgets(
    'practice tour can be used, exited, resumed and restarted without changing real work',
    (tester) async {
      final folder = Directory.systemTemp.createTempSync();
      final stores = await tester.runAsync(() async {
        Future<Store> open(bool practice) => Store.open(
          practice: practice,
          directory: folder.path,
          factory: databaseFactoryFfi,
        );
        final real = await open(false);
        await real.savePreferences(
          Preferences.defaults(
            DateTime.now(),
          ).copy({'employee': 'Rachael', 'ready': true}),
        );
        return (real, await open(true));
      });
      final (real, practice) = stores!;
      addTearDown(() async {
        await real.db.close();
        await practice.db.close();
        await folder.delete(recursive: true);
      });

      Future<void> settle() async {
        for (var i = 0; i < 25; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await settle();
      }

      await tester.pumpWidget(
        Timeclock(open: (sample) async => sample ? practice : real),
      );
      await settle();
      await tap(find.text('Learn with practice records'));
      expect(find.text('Practice Mode'), findsOneWidget);
      expect(find.textContaining('Practice lesson • 1 of'), findsOneWidget);
      await tap(find.text('Clock In'));
      expect(await tester.runAsync(practice.activeClock), isNotNull);
      expect(await tester.runAsync(real.activeClock), isNull);
      await tap(find.text('Next'));
      await tap(find.text('Clock Out'));
      expect(find.text('Work summary (optional)'), findsOneWidget);
      await tap(find.widgetWithText(TextButton, 'Exit'));
      expect(find.text('Practice Mode'), findsNothing);
      expect(await tester.runAsync(real.workRecords), isEmpty);
      await tap(find.widgetWithText(NavigationDestination, 'Settings'));
      await tap(find.text('Help and learning'));
      await tap(find.text('Start or resume tour'));
      expect(find.textContaining('Practice lesson • 2 of'), findsOneWidget);
      await tap(find.widgetWithText(TextButton, 'Skip'));
      expect(find.textContaining('Practice lesson • 3 of'), findsOneWidget);
      await tap(find.widgetWithText(TextButton, 'Back'));
      expect(find.textContaining('Practice lesson • 2 of'), findsOneWidget);
      await tap(find.widgetWithText(TextButton, 'Exit'));
      await tap(find.text('Restart Tour'));
      expect(find.textContaining('Practice lesson • 1 of'), findsOneWidget);
      await tap(find.widgetWithText(TextButton, 'Exit'));
      final mileage = find.text('Record business mileage');
      await tester.scrollUntilVisible(
        mileage,
        280,
        scrollable: find.byType(Scrollable).last,
      );
      await tap(mileage);
      expect(find.text('Practice lesson • 1 of 1'), findsOneWidget);
      expect(find.text('Finish'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
