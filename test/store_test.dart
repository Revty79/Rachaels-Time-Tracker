import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    'v0 database migrates, persists setup once, and separates practice',
    () async {
      final directory = await Directory.systemTemp.createTemp();
      addTearDown(() => directory.delete(recursive: true));
      final today = DateTime.utc(2026, 12, 9);
      final prior = await databaseFactoryFfi.openDatabase(
        path.join(directory.path, 'timeclock.sqlite'),
      );
      await prior.close();
      Future<Store> open(bool practice) => Store.open(
        practice: practice,
        directory: directory.path,
        factory: databaseFactoryFfi,
      );
      var real = await open(false);
      expect(await real.db.getVersion(), Store.schemaVersion);
      final defaults = await real.preferences(today);
      final settings = defaults.copy({'employee': 'Rachael', 'ready': true});
      await real.savePreferences(settings);
      await real.db.close();
      real = await open(false);
      await real.savePreferences(await real.preferences(today));
      expect((await real.preferences(today)).employee, 'Rachael');
      expect(await real.db.query('estimate_history'), hasLength(1));
      final practice = await open(true);
      expect((await practice.preferences(today)).employee, 'Practice Employee');
      expect(await practice.db.query('estimate_history'), isEmpty);
      await real.db.close();
      await practice.db.close();
      expect(
        periodStart(DateTime.utc(2026, 12, 8), today),
        DateTime.utc(2026, 11, 25),
      );
    },
  );
}
