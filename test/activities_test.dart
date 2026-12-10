import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/activities.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    'required scenario, historical estimates, actual override, Undo and later overlap',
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
      final day = DateTime.utc(2026, 12, 9);
      const zone = 'America/Denver';
      int at(int h, [int m = 0]) => wallInstants(day, h, m, zone).single;
      RowData base(String kind) => {
        'kind': kind,
        'local_day': '2026-12-09',
        'zone': zone,
        'category': 'Other work',
      };
      Future<String> call(int start, int stop) => store.saveWork({
        ...base('call_in'),
        'start_at': start,
        'end_at': stop,
        'classification': 'interval',
      });
      Future<String> texts(
        String kind,
        int count,
        int estimate, {
        String classification = 'outside',
      }) => store.saveWork({
        ...base(kind),
        'quantity': count,
        'seconds': count * estimate,
        'unit_estimate': estimate,
        'applied_estimate': estimate,
        'classification': classification,
      });
      await store.clockIn(Moment(at(9), zone));
      final included = await texts(
        'text_in',
        1,
        120,
        classification: 'included',
      );
      final byMistake = await texts(
        'text_out',
        2,
        180,
        classification: 'included',
      );
      await store.undoTextBatch(byMistake);
      await store.clockOut(Moment(at(11), zone));
      await call(at(9, 30), at(10));
      await call(at(10, 50), at(11, 20));
      await call(at(12), at(12, 30));
      final received = await texts('text_in', 4, 120);
      await texts('text_out', 2, 180);
      Future<DayTotals> totals() async =>
          calculate(await store.workRecords(), day, 1, at(18)).single;
      final required = await totals();
      expect(
        [
          required.actual,
          required.estimated,
          required.combined,
          required.included,
        ],
        [10200, 840, 11040, 120],
      );
      final prefs = (await store.preferences(day)).copy({
        'ready': true,
        'employee': 'Rachael',
        'estimates': {...defaultEstimates, 'text_in': 360},
      });
      await store.savePreferences(prefs);
      expect((await totals()).estimated, 840);
      final original = await store.recordById('work', received);
      expect(original['applied_estimate'], 120);
      await store.saveWork({
        ...original,
        'seconds': 300,
        'unit_estimate': null,
      }, original: original);
      expect((await totals()).actual, 10500);
      expect((await totals()).estimated, 360);
      final scheduled = await store.startTask(
        Moment(at(10), zone),
        'Scheduling',
      );
      expect(
        await store
            .startTask(Moment(at(10), zone), 'Other work')
            .then<Object>((v) => v, onError: (Object e) => e),
        isA<FormatException>(),
      );
      await store.stopTask(Moment(at(10, 30), zone));
      expect((await store.recordById('work', scheduled))['seconds'], 1800);
      expect((await totals()).combined, 10860);
      await call(at(15), at(15, 20));
      expect((await totals()).review, 2);
      expect(
        (await store.recordById('work', included))['classification'],
        'included',
      );
    },
  );
}
