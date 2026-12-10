import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/mileage.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    'quick and odometer trips total exactly 20.0 miles and survive restart',
    () async {
      final directory = await Directory.systemTemp.createTemp();
      addTearDown(() => directory.delete(recursive: true));
      Future<Store> open() => Store.open(
        practice: false,
        directory: directory.path,
        factory: databaseFactoryFfi,
      );
      final day = DateTime.utc(2026, 12, 9);
      var store = await open();
      await store.saveMileage(day, units: parseMiles('12.4'));
      final trip = await store.saveMileage(
        day,
        from: parseMiles('1000.4'),
        to: parseMiles('1008.0'),
        note: 'Work meeting',
      );
      expect(() => parseMiles('-1'), throwsFormatException);
      await expectLater(
        store.saveMileage(day, from: 20, to: 10),
        throwsFormatException,
      );
      await store.db.close();
      store = await open();
      final rows = await store.mileageRecords();
      expect(rows, hasLength(2));
      expect(mileageUnits(rows), 20000);
      expect(miles(mileageUnits(rows)), '20.0');
      expect(await store.workRecords(), isEmpty);
      final old = await store.recordById('mileage', trip);
      await store.saveMileage(day, units: 7700, note: 'Updated', original: old);
      expect(miles(mileageUnits(await store.mileageRecords())), '20.1');
      expect(await store.correctionHistory(trip), hasLength(1));
      await store.db.close();
    },
  );
}
