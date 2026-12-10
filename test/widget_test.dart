import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/main.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('setup can go back, resume and reach each destination', (
    tester,
  ) async {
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
    await tap('Continue');
    expect(find.text('Enter your name to continue.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('employee')), 'Rachael');
    await tap('Continue');
    expect(find.text('Your pay schedule'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle();
    await tester.pumpWidget(Timeclock(open: (_) async => store!));
    await settle();
    expect(find.text('Your pay schedule'), findsOneWidget);
    final back = find.widgetWithText(OutlinedButton, 'Back');
    await tester.ensureVisible(back);
    await tester.tap(back);
    await settle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('employee')))
          .initialValue,
      'Rachael',
    );
    await tap('Continue');
    await tap('Continue');
    await tap('Continue');
    await tap('Finish setup');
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
    }
  });
}
