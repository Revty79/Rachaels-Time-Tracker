import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const zone = 'America/Denver';
int instant(String stamp) => DateTime.parse(stamp).millisecondsSinceEpoch;

void main() {
  sqfliteFfiInit();

  test(
    'correcting an open clock start keeps it running and saves the correction',
    () async {
      final folder = await Directory.systemTemp.createTemp();
      final store = await Store.open(
        practice: false,
        directory: folder.path,
        factory: databaseFactoryFfi,
      );
      addTearDown(() async {
        await store.db.close();
        await folder.delete(recursive: true);
      });
      final start = instant('2026-12-09T18:00:00Z');
      await store.clockIn(Moment(start, zone, boot: 1, uptime: 1000000));
      final original = (await store.activeClock())!;
      final correctedStart = start - 600000;
      final id = await store.saveWork({
        ...original,
        'start_at': correctedStart,
      }, original: original);
      final active = (await store.activeClock())!;
      expect(active['id'], id);
      expect(active['start_at'], correctedStart);
      expect(active['boot_count'], isNull);
      expect(active['boot_elapsed'], isNull);
      expect(await store.correctionHistory(id), hasLength(1));

      await store.clockOut(
        Moment(start + 1200000, zone, boot: 1, uptime: 2200000),
      );
      final saved = await store.recordById('work', id);
      expect(saved['issue'], isNull);
      expect(saved['seconds'], 1800);
      expect(await store.activeClock(), isNull);
    },
  );

  test(
    'an installed v1 database upgrades and live clock is recovered after a reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final old = await databaseFactoryFfi.openDatabase(
        path.join(dir.path, 'timeclock.sqlite'),
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) => Store.migrate(db, 0, 1),
        ),
      );
      await old.insert('categories', {'id': 'old', 'label': 'Old category'});
      await old.close();
      Future<Store> open() => Store.open(
        practice: false,
        directory: dir.path,
        factory: databaseFactoryFfi,
      );
      var store = await open();
      expect(await store.categoryLabels(), contains('Old category'));
      final start = instant('2026-12-10T06:50:00Z');
      await store.clockIn(
        Moment(start, zone, boot: 1, uptime: 2000),
        note: 'Reviewed schedules',
      );
      await expectLater(
        store.clockIn(Moment(start, zone)),
        throwsFormatException,
      );
      await store.db.close();
      store = await open();
      expect((await store.activeClock())!['start_at'], start);
      final id = await store.clockOut(
        Moment(start + 1200000, zone, boot: 2, uptime: 3000),
      );
      final saved = await store.recordById('work', id);
      expect(saved['seconds'], 1200);
      expect(saved['start_note'], 'Reviewed schedules');
      await store.saveNotes(saved, {
        'end_note': 'Completed handoff',
        'note': 'Summary\nSecond line',
      });
      final after = await store.recordById('work', id);
      expect(after['start_at'], saved['start_at']);
      expect(after['end_at'], saved['end_at']);
      expect(after['seconds'], saved['seconds']);
      expect(after['note'], 'Summary\nSecond line');
      final rows = await store.workRecords();
      final days = calculate(
        rows,
        DateTime.utc(2026, 12, 9),
        2,
        start + 1200000,
      );
      expect(days.map((day) => day.actual), [600, 600]);
      expect(await store.correctionHistory(id), hasLength(1));
      await store.saveWork({
        'kind': 'clock',
        'zone': zone,
        'local_day': '2026-12-09',
        'start_at': start,
        'end_at': start + 1500000,
        'classification': 'interval',
        'category': 'Regular work',
        'issue': null,
      }, original: after);
      expect((await store.recordById('work', id))['seconds'], 1500);
      expect(await store.correctionHistory(id), hasLength(2));
      await store.clockIn(Moment(start + 4000000, zone, boot: 4, uptime: 1000));
      final adjusted = await store.clockOut(
        Moment(start + 7800000, 'America/Chicago', boot: 4, uptime: 3000),
      );
      expect(
        (await store.recordById('work', adjusted))['issue'],
        contains('clock may have changed'),
      );
      await store.db.close();
    },
  );

  test(
    'DST gaps, repeated times, interval union and work-period boundaries',
    () {
      expect(wallInstants(DateTime.utc(2026, 3, 8), 2, 30, zone), isEmpty);
      final repeat = wallInstants(DateTime.utc(2026, 11, 1), 1, 30, zone);
      expect(repeat[1] - repeat[0], 3600000);
      RowData row(String id, String start, String end, {String tz = zone}) => {
        'id': id,
        'kind': 'clock',
        'local_day': '2026-03-08',
        'zone': tz,
        'start_at': instant(start),
        'end_at': instant(end),
        'classification': 'interval',
      };
      final now = instant('2026-03-09T00:00:00Z');
      final dates = calculate(
        [
          row('1', '2026-03-08T06:50:00Z', '2026-03-08T09:30:00Z'),
          row(
            '2',
            '2026-03-08T08:10:00Z',
            '2026-03-08T10:30:00Z',
            tz: 'America/Chicago',
          ),
          row('3', '2026-03-08T14:00:00Z', '2026-03-08T14:30:00Z'),
          row('4', '2026-03-08T14:10:00Z', '2026-03-08T14:15:00Z'),
        ],
        DateTime.utc(2026, 3, 7),
        2,
        now,
      );
      expect(dates.map((day) => day.actual), [600, 14400]);
    },
  );
}
