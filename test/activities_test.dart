import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/activities.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/mileage.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test(
    'daily review accepts pending time atomically and keeps existing overlap decisions',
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
      final tomorrow = daysAfter(day, 1);
      const zone = 'America/Denver';
      int at(int hour, [int minute = 0]) =>
          wallInstants(day, hour, minute, zone).single;
      final now = at(16, 1);
      final common = {
        'local_day': dayKey(day),
        'zone': zone,
        'category': 'Other work',
      };
      await store.clockIn(Moment(at(9), zone));
      final clock = await store.clockOut(Moment(at(10), zone));
      final flagged = await store.saveWork({
        ...common,
        'kind': 'call_in',
        'start_at': at(9, 30),
        'end_at': at(10, 30),
        'classification': 'interval',
        'issue': 'Check these times.',
        'note': 'Saved note',
      });
      final partial = await store.saveWork({
        ...common,
        'kind': 'manual',
        'seconds': 600,
        'extra_seconds': 180,
        'classification': 'partial',
      });
      await store.saveWork({
        ...common,
        'kind': 'call_in',
        'start_at': at(10, 15),
        'end_at': at(10, 20),
        'classification': 'interval',
      });
      final estimate = await store.saveWork({
        ...common,
        'kind': 'text_in',
        'seconds': 240,
        'unit_estimate': 120,
        'quantity': 2,
        'classification': 'review',
      });
      final included = await store.saveWork({
        ...common,
        'kind': 'text_in',
        'seconds': 120,
        'unit_estimate': 120,
        'classification': 'included',
      });
      final otherDate = await store.saveWork({
        ...common,
        'local_day': dayKey(tomorrow),
        'kind': 'manual',
        'seconds': 600,
        'classification': 'review',
      });
      final badTimer = await store.startTask(
        Moment(at(14), zone),
        'Scheduling',
      );
      await store.stopTask(Moment(at(13), zone));
      await store.clockIn(Moment(at(16), zone));

      final before = await store.workRecords();
      expect(calculate(before, day, 1, now).single.combined, 4140);
      expect(
        (await store.recordById('work', partial))['classification'],
        'partial',
      );
      await store.saveMileage(day, units: 2500);
      await expectLater(
        store.markReviewed(day, before, [], now: now),
        throwsFormatException,
      );
      expect(await store.learningValue('daily-${dayKey(day)}'), isNull);
      expect(await store.workRecords(), before);

      final mileage = await store.mileageRecords();
      expect(await store.markReviewed(day, before, mileage, now: now), (
        accepted: 2,
        remaining: 1,
      ));
      final after = await store.workRecords();
      final result = calculate(after, day, 1, now).single;
      expect(
        [
          result.actual,
          result.estimated,
          result.combined,
          result.active,
          result.review,
        ],
        [5640, 240, 5880, 1, 1],
      );
      expect((await store.recordById('work', flagged))['note'], 'Saved note');
      expect((await store.recordById('work', flagged))['issue'], isNull);
      expect((await store.recordById('work', partial))['extra_seconds'], 180);
      expect(
        (await store.recordById('work', included))['classification'],
        'included',
      );
      expect(
        (await store.recordById('work', otherDate))['classification'],
        'review',
      );
      expect(needsTimeReview(await store.recordById('work', badTimer)), isTrue);
      expect(await store.correctionHistory(clock), isEmpty);
      expect(await store.correctionHistory(estimate), hasLength(1));
      expect(await store.reviewedDay(day, after, mileage), isFalse);
      expect(await store.markReviewed(day, after, mileage, now: now), (
        accepted: 0,
        remaining: 1,
      ));
      expect(await store.correctionHistory(estimate), hasLength(1));
    },
  );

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
      expect((await totals()).review, 0);
      expect((await totals()).combined, 12060);
      expect(
        (await store.recordById('work', included))['classification'],
        'included',
      );
    },
  );
}
