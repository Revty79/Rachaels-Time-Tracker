import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/main.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  testWidgets(
    'Home entry, attention, History menus and daily review use the same saved rows',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(740, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dir = Directory.systemTemp.createTempSync();
      final store = (await tester.runAsync(() async {
        final db = await Store.open(
          practice: false,
          directory: dir.path,
          factory: databaseFactoryFfi,
        );
        await db.savePreferences(
          Preferences.defaults(
            civil(DateTime.now()),
          ).copy({'employee': 'Test', 'ready': true}),
        );
        await db.saveLearning('intro-offered', 'yes');
        return db;
      }))!;
      addTearDown(() async {
        await store.db.close();
        await dir.delete(recursive: true);
      });
      // Widget time advances independently of the real SQLite worker.
      // Give the route time to animate, then wait for the actual saved state.
      Future<void> settle([Finder? until]) async {
        for (var i = 0; i < 150; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
          await tester.pump(const Duration(milliseconds: 85));
          if (i >= 13 && (until == null || until.evaluate().isNotEmpty)) break;
        }
        if (until != null) expect(until, findsWidgets);
        expect(tester.takeException(), isNull);
      }

      Future<void> tap(String text, {Finder? until}) async {
        final item = find.text(text).last;
        await tester.ensureVisible(item);
        await tester.pump();
        await tester.tap(item);
        await settle(until);
      }

      Future<List<RowData>> saved() async =>
          (await tester.runAsync(store.workRecords))!;
      await tester.pumpWidget(Timeclock(open: (_) async => store));
      await settle(find.text('Batch texts'));
      await tap('Batch texts');
      await tester.enterText(find.byType(TextFormField).first, '3');
      await tap('Needs review');
      await tap('Outside recorded time');
      expect(find.text('Accepted'), findsOneWidget);
      await tap('Save activity', until: find.text('00:06:00'));
      expect((await saved()).single['review_status'], 'accepted');
      expect(find.text('00:06:00'), findsOneWidget);
      expect(find.text('You’re caught up.'), findsOneWidget);
      await tap('Batch texts');
      await tap('Received text');
      await tap('Sent text');
      await tester.enterText(find.byType(TextFormField).first, '2');
      await tap('Save activity', until: find.text('1 item to check'));
      expect((await saved()).where(needsTimeReview).single['kind'], 'text_out');
      expect(find.text('1 item to check'), findsOneWidget);
      expect(find.textContaining('Received text •'), findsNothing);
      final title = find.textContaining('Sent text •');
      expect(title, findsOneWidget);
      await tester.tap(title);
      await settle();
      await tap('Accept', until: find.text('00:12:00'));
      expect(find.text('00:12:00'), findsOneWidget);
      expect(find.text('You’re caught up.'), findsOneWidget);
      await tap('History', until: find.text('Sent text'));
      await tap('Sent text');
      await tap('Needs review', until: find.textContaining('1 need review'));
      expect(find.textContaining('1 need review'), findsOneWidget);
      await tap('Sent text');
      await tap('Edit');
      await tester.enterText(find.byType(TextFormField).first, '3');
      await tap('Save activity');
      expect(await saved(), hasLength(2));
      expect((await saved()).where(needsTimeReview).single['quantity'], 3);
      await tap('Home', until: find.text('1 item to check'));
      expect(find.text('1 item to check'), findsOneWidget);
      await tap('Review My Day');
      await tap('Continue');
      await tap('Continue');
      await tap('Complete review', until: find.text('Reviewed today'));
      expect(find.text('Reviewed today'), findsOneWidget);
      expect(find.text('You’re caught up.'), findsOneWidget);
      expect(find.text('00:15:00'), findsOneWidget);
      expect((await saved()).where(needsTimeReview), isEmpty);
      await tap('History', until: find.text('Sent text'));
      await tap('Received text');
      await tap('Delete');
      await tap('Delete');
      expect(find.text('Received text'), findsNothing);
      await tap('Home', until: find.text('00:09:00'));
      expect(find.text('00:09:00'), findsOneWidget);
      expect(find.text('You’re caught up.'), findsOneWidget);
      expect((await saved()).single['kind'], 'text_out');
      await tester.pumpWidget(const SizedBox());
    },
  );
}
