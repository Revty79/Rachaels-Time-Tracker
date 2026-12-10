import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/app_lock.dart';
import 'package:rachaels_timeclock/backup.dart';
import 'package:rachaels_timeclock/mileage.dart';
import 'package:rachaels_timeclock/practice.dart';
import 'package:rachaels_timeclock/report_data.dart';
import 'package:rachaels_timeclock/schedule.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:rachaels_timeclock/xlsx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    'backup restores notes, corrections, original and revised reports, roster and shifts; rejects corrupt data',
    () async {
      final origin = await Directory.systemTemp.createTemp();
      final target = await Directory.systemTemp.createTemp();
      Future<Store> open(Directory dir, bool practice) => Store.open(
        practice: practice,
        directory: dir.path,
        factory: databaseFactoryFfi,
      );
      final source = await open(origin, false);
      final practice = await open(origin, true);
      var destination = await open(target, false);
      addTearDown(() async {
        await source.db.close();
        await practice.db.close();
        await destination.db.close();
        await origin.delete(recursive: true);
        await target.delete(recursive: true);
      });
      final day = DateTime.utc(2026, 12, 9);
      const zone = 'America/Denver';
      final at = wallInstants(day, 9, 0, zone).first;
      final settings = Preferences.defaults(
        day,
      ).copy({'employee': 'Rachael QA', 'ready': true});
      await source.savePreferences(settings);
      await source.clockIn(Moment(at, zone), note: 'Start shift');
      final id = await source.clockOut(Moment(at + 3600000, zone));
      await source.saveNotes(await source.recordById('work', id), {
        'end_note': 'Covered staffing',
        'note': 'Planning',
      });
      await source.saveMileage(day, units: 20000);
      final caregiver = await source.saveCaregiver(
        'QA caregiver',
        caregiverColors.values.first,
        true,
      );
      await source.saveShifts([
        ShiftDraft(
          day: day,
          start: 9 * 60,
          end: 17 * 60,
          zone: zone,
          caregiver: caregiver,
        ),
      ]);
      final initial = await source.saveReport(
        day,
        settings,
        ReportLayout.standard,
        '',
        makeReport,
      );
      await source.submitReport(initial, settings);
      await source.reopenPeriod(day);
      final updated = await source.saveReport(
        day,
        settings,
        ReportLayout.both,
        '',
        makeReport,
      );
      await source.submitReport(updated, settings);
      final backups = Backups(source);
      final payload = await backups.create();
      final doRestore = Backups(destination);
      await destination.savePreferences(
        settings.copy({'employee': 'Before recovery'}),
      );
      await destination.saveMileage(day, units: 19000);
      final clone = await doRestore.inspect(payload);
      final corrupt = Uint8List.fromList(payload)..[24] ^= 1;
      await expectLater(doRestore.inspect(corrupt), throwsFormatException);
      await practice.preparePractice(Moment(at, zone));
      await practice.preparePractice(Moment(at, zone));
      expect(await practice.workRecords(), hasLength(2));
      expect(await source.workRecords(), hasLength(1));
      await expectLater(
        doRestore.inspect(await Backups(practice).create()),
        throwsFormatException,
      );
      final invalid = await doRestore.inspect(payload);
      invalid.tables['shifts']!.single['caregiver_id'] = 'missing caregiver';
      await expectLater(
        doRestore.restore(invalid),
        throwsA(isA<DatabaseException>()),
      );
      expect((await destination.preferences(day)).employee, 'Before recovery');
      expect(mileageUnits(await destination.mileageRecords()), 19000);
      await doRestore.restore(clone);
      await destination.db.close();
      destination = await open(target, false);
      expect((await destination.preferences(day)).employee, 'Rachael QA');
      expect(mileageUnits(await destination.mileageRecords()), 20000);
      expect((await destination.recordById('work', id))['note'], 'Planning');
      expect(
        (await destination.recordById('work', id))['end_note'],
        'Covered staffing',
      );
      expect(await destination.correctionHistory(id), hasLength(1));
      expect(
        (await destination.scheduleData()).name(caregiver),
        'QA caregiver',
      );
      expect((await destination.scheduleData()).on(day), hasLength(1));
      expect(
        (await destination.archivedReport(initial.id)).bytes,
        initial.bytes,
      );
      expect(
        (await destination.archivedReport(updated.id)).bytes,
        updated.bytes,
      );
      expect((await destination.archivedReport(initial.id)).submitted, true);
      expect((await destination.archivedReport(updated.id)).submitted, true);
      final safety = await Backups(
        destination,
      ).inspect(await File(doRestore.safetyPath).readAsBytes());
      expect(safety.tables['mileage']!.single['units'], 19000);
    },
  );

  test(
    'PIN verifier persists, rejects incorrect values, and is absent from portable backups',
    () async {
      final folder = await Directory.systemTemp.createTemp();
      Future<Store> open() => Store.open(
        practice: false,
        directory: folder.path,
        factory: databaseFactoryFfi,
      );
      var store = await open();
      addTearDown(() async {
        await store.db.close();
        await folder.delete(recursive: true);
      });
      final lock = AppLock(store);
      await lock.enable('749126', biometrics: false);
      expect(await lock.verify('749126'), true);
      expect(await lock.verify('000000'), false);
      expect((await lock.status())!['failed'], 1);
      await store.db.update('app_lock', {'failed': 4});
      final now = DateTime.now();
      expect(await lock.verify('000000', at: now), false);
      await expectLater(lock.verify('749126', at: now), throwsFormatException);
      expect(
        await lock.verify('749126', at: now.add(const Duration(minutes: 2))),
        true,
      );
      final backup = await Backups(
        store,
      ).inspect(await Backups(store).create());
      expect(backup.tables.containsKey('app_lock'), false);
      await store.db.close();
      store = await open();
      expect(await AppLock(store).verify('749126'), true);
    },
  );
}
