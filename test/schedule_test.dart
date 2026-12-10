import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/activities.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/schedule.dart';
import 'package:rachaels_timeclock/schedule_export.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    'overnight shifts, repeated assignments, moves, conflicts, week copy and roster persistence',
    () async {
      final directory = await Directory.systemTemp.createTemp();
      Future<Store> open() => Store.open(
        practice: false,
        directory: directory.path,
        factory: databaseFactoryFfi,
      );
      addTearDown(() => directory.delete(recursive: true));
      var store = await open();
      final first = DateTime.utc(2026, 12, 7);
      final alice = await store.saveCaregiver(
        'Alex QA',
        caregiverColors['Teal']!,
        true,
      );
      final robin = await store.saveCaregiver(
        'Robin QA',
        caregiverColors['Blue']!,
        true,
      );
      ShiftDraft shift(DateTime d, int start, int end, String? caregiver) =>
          ShiftDraft(
            day: d,
            start: start,
            end: end,
            zone: 'America/Denver',
            caregiver: caregiver,
          );
      final overnight = shift(first, 23 * 60, 2 * 60, alice);
      await store.saveShifts(
        repeatShifts(overnight, {1, 3}, daysAfter(first, 14)),
        series: true,
      );
      await store.saveShifts([shift(first, 9 * 60, 11 * 60, null)]);
      await expectLater(
        store.saveShifts([overnight]),
        throwsA(
          isA<ScheduleConflict>().having(
            (e) => e.canOverride,
            'override',
            false,
          ),
        ),
      );
      await expectLater(
        store.saveShifts([shift(daysAfter(first, 1), 60, 180, alice)]),
        throwsA(
          isA<ScheduleConflict>().having(
            (e) => e.canOverride,
            'override',
            true,
          ),
        ),
      );
      await store.saveShifts([
        shift(daysAfter(first, 1), 60, 180, alice),
      ], allowConflicts: true);
      var schedule = await store.scheduleData();
      expect(schedule.on(first).length, 2);
      expect(schedule.on(daysAfter(first, 1)).length, 2);
      expect(schedule.conflicts.length, 2);
      expect(schedule.hoursFor(first, 1)[alice], 3600);
      expect(schedule.hoursFor(daysAfter(first, 1), 1)[alice], 14400);
      final original = schedule.on(first).last;
      final future = schedule.shifts
          .where(
            (shift) =>
                shift.series == original.series &&
                shift.day.compareTo(dayKey(first)) > 0,
          )
          .toList();
      expect(future, hasLength(4));
      await store.saveShifts(
        [
          for (final item in [original, ...future])
            shift(
              DateTime.parse('${item.day}T00:00:00Z'),
              23 * 60,
              2 * 60,
              robin,
            ),
        ],
        replacing: [original, ...future],
      );
      schedule = await store.scheduleData();
      expect(schedule.conflicts, isEmpty);
      expect(schedule.hoursFor(first, 1)[robin], 3600);
      expect(await store.correctionHistory(original.id), hasLength(1));
      final target = daysAfter(first, 28);
      await store.saveShifts(copyWeek(schedule, first, target));
      final copied = await store.scheduleData();
      expect(copied.on(target).length, 2);
      await expectLater(
        store.saveShifts(copyWeek(schedule, first, target)),
        throwsA(isA<ScheduleConflict>()),
      );
      final targetShift = copied.on(target).last;
      await store.removeRecord('shifts', targetShift.row);
      expect(
        (await store.scheduleData())
            .on(target, showCanceled: true)
            .last
            .canceled,
        true,
      );
      final person = copied.caregivers[robin]!;
      await store.saveCaregiver(
        'Robin edited',
        caregiverColors['Rose']!,
        false,
        original: person,
      );
      await store.db.close();
      store = await open();
      schedule = await store.scheduleData();
      expect(schedule.caregivers[robin]!['deleted'], 1);
      expect(schedule.name(robin), 'Robin edited');
      expect(schedule.on(first).last.caregiver, robin);
      final copiedAfterDeactivation = copyWeek(
        schedule,
        first,
        daysAfter(first, 42),
      );
      expect(
        copiedAfterDeactivation.where((draft) => draft.caregiver == null),
        hasLength(3),
      );
      await store.saveShifts(copiedAfterDeactivation);
      expect((await store.scheduleData()).on(first).last.caregiver, robin);
      expect(await store.workRecords(), isEmpty);
      final output = Directory('build/qa')..createSync(recursive: true);
      File('${output.path}/schedule.xlsx').writeAsBytesSync(
        makeScheduleWorkbook(schedule, first, practice: false),
      );
      await store.db.close();
    },
  );

  test(
    '120 planned caregiver hours leave only 30 minutes of personal work',
    () async {
      final directory = await Directory.systemTemp.createTemp();
      final store = await Store.open(
        practice: false,
        directory: directory.path,
        factory: databaseFactoryFfi,
      );
      addTearDown(() async {
        await store.db.close();
        await directory.delete(recursive: true);
      });
      final first = DateTime.utc(2026, 12, 7);
      const zone = 'America/Denver';
      final employee1 = await store.saveCaregiver(
        'Jordan',
        caregiverColors['Teal']!,
        true,
      );
      final employee2 = await store.saveCaregiver(
        'Lee',
        caregiverColors['Blue']!,
        true,
      );
      await store.saveShifts([
        for (var day = 0; day < 5; day++)
          for (final person in [employee1, employee2])
            ShiftDraft(
              day: daysAfter(first, day),
              start: 6 * 60,
              end: 18 * 60,
              zone: zone,
              caregiver: person,
            ),
      ]);
      final planned = (await store.scheduleData())
          .hoursFor(first, 7)
          .values
          .fold(0, (a, b) => a + b);
      expect(planned, 120 * 3600);
      expect(await store.workRecords(), isEmpty);
      final start = wallInstants(first, 9, 0, zone).single;
      await store.clockIn(Moment(start, zone));
      await store.startTask(Moment(start, zone), 'Scheduling');
      final stopped = await store.stopTask(Moment(start + 1800000, zone));
      await store.clockOut(Moment(start + 1800000, zone));
      await store.saveNotes(stopped, {
        'note': 'Coordinated caregiver assignments',
      });
      final personal = calculate(
        await store.workRecords(),
        first,
        1,
        start + 1800000,
      ).single;
      expect(personal.combined, 1800);
    },
  );
}
