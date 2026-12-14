import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/activities.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/dashboard.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory folder;
  late Store store;
  final day = DateTime.utc(2026, 12, 13);
  final now = day.add(const Duration(hours: 18)).millisecondsSinceEpoch;
  Future<Store> open() => Store.open(
    practice: false,
    directory: folder.path,
    factory: databaseFactoryFfi,
  );
  setUp(() async {
    folder = await Directory.systemTemp.createTemp();
    store = await open();
  });
  tearDown(() async {
    await store.db.close();
    await folder.delete(recursive: true);
  });

  Future<String> batch(String kind, String choice, {DateTime? date}) {
    final unit = defaultEstimates[kind]!;
    return store.saveWork({
      'kind': kind,
      'category': 'Other work',
      'zone': 'offset:0',
      'local_day': dayKey(date ?? day),
      'quantity': 3,
      'unit_estimate': unit,
      'applied_estimate': unit,
      'seconds': unit * 3,
      'classification': choice,
      if (choice == 'partial') 'extra_seconds': unit,
    });
  }

  test('clocking out must not reopen batches accepted at entry', () async {
    await store.clockIn(Moment(now - 3600000, 'offset:0'));
    await batch('text_in', 'outside');
    await batch('text_out', 'partial');
    final saved = await store.workRecords();
    expect(saved.where(needsTimeReview), isEmpty);
    await store.clockOut(Moment(now, 'offset:0'));
    await store.db.close();
    store = await open();
    final rows = await store.workRecords();
    expect(rows.where(needsTimeReview).length, 0);
    expect(calculate(rows, day, 1, now).single.combined, 4140);
  });

  test(
    'a later timed call must not reopen the twelve daily acceptances',
    () async {
      for (var i = 0; i < 12; i++) {
        await batch(i.isEven ? 'text_in' : 'text_out', 'review');
      }
      final original = await store.workRecords();
      expect(original.where(needsTimeReview), hasLength(12));
      expect(calculate(original, day, 1, now).single.combined, 0);
      expect(await store.markReviewed(day, original, [], now: now), (
        accepted: 12,
        remaining: 0,
      ));
      final accepted = await store.workRecords();
      expect(accepted.where(needsTimeReview), isEmpty);
      expect(calculate(accepted, day, 1, now).single.estimated, 5400);
      expect(await store.markReviewed(day, accepted, [], now: now), (
        accepted: 0,
        remaining: 0,
      ));
      await store.saveWork({
        'kind': 'call_out',
        'category': 'Other work',
        'zone': 'offset:0',
        'local_day': dayKey(day),
        'start_at': now - 4020000,
        'end_at': now,
        'classification': 'interval',
      });
      final rows = await store.workRecords();
      expect(rows.where(needsTimeReview).length, 0);
      expect(calculate(rows, day, 1, now).single.combined, 9420);
    },
  );

  test(
    'Reviewed today can coexist with twelve unresolved entries on another date',
    () async {
      for (var i = 0; i < 12; i++) {
        await batch(
          i.isEven ? 'text_in' : 'text_out',
          'review',
          date: daysAfter(day, -1),
        );
      }
      await store.saveWork({
        'kind': 'manual',
        'category': 'Other work',
        'zone': 'offset:0',
        'local_day': dayKey(day),
        'seconds': 9420,
        'classification': 'outside',
      });
      final rows = await store.workRecords();
      await store.markReviewed(day, rows, [], now: now);
      final current = await store.workRecords();
      expect(
        (await DashboardData.load(
          store,
          day,
        )).reviewStatus(day, current, now: now),
        'Reviewed today',
      );
      expect(current.where(needsTimeReview), hasLength(12));
      expect(calculate(current, day, 1, now).single.combined, 9420);
    },
  );

  test(
    'all duration and timed entry kinds persist, individual edits, day and later work stay independent',
    () async {
      const base = {
        'zone': 'offset:0',
        'local_day': '2026-12-13',
        'category': 'Other work',
      };
      for (final kind in [
        'manual',
        'task',
        'text_in',
        'text_out',
        'email_in',
        'email_out',
        'call_in',
        'call_out',
      ]) {
        for (final choice in ['outside', 'included', 'partial', 'review']) {
          await store.saveWork({
            ...base,
            'kind': kind,
            'classification': choice,
            'seconds': 120,
            if (choice == 'partial') 'extra_seconds': 60,
          });
        }
        await store.saveWork({
          ...base,
          'kind': kind,
          'classification': 'interval',
          'start_at': now - 600000,
          'end_at': now,
        }, pending: true);
      }
      await store.saveWork({
        ...base,
        'kind': 'manual',
        'category': 'Work-related travel',
        'classification': 'outside',
        'seconds': 120,
      });
      await store.startTask(Moment(now - 300000, 'offset:0'), 'Scheduling');
      await store.stopTask(Moment(now, 'offset:0'));
      final other = await batch(
        'email_out',
        'review',
        date: daysAfter(day, -1),
      );
      final start = await store.workRecords();
      expect(start, hasLength(43));
      expect(pendingTimeForDay(day, start, now), hasLength(16));
      expect(calculate(start, day, 1, now).single.combined, 1860);
      final partial = start.firstWhere((r) => r['classification'] == 'partial');
      final id = partial['id'] as String;
      Future<RowData> current() => store.recordById('work', id);
      await store.setNeedsReview(partial, true);
      expect((await current())['review_status'], 'pending');
      await store.saveWork(
        {
          ...await current(),
          'classification': 'review',
          'note': 'Edited description',
          'extra_seconds': null,
        },
        original: await current(),
        pending: true,
      );
      expect((await current())['extra_seconds'], 60);
      await store.setNeedsReview(await current(), false, now: now);
      expect((await current())['note'], 'Edited description');
      expect((await current())['review_status'], 'accepted');
      expect((await current())['classification'], 'partial');
      await expectLater(
        store.removeRecord('work', partial),
        throwsFormatException,
      );
      await expectLater(
        store.markReviewed(day, start, [], now: now),
        throwsFormatException,
      );
      expect(
        await store.markReviewed(day, await store.workRecords(), [], now: now),
        (accepted: 16, remaining: 0),
      );
      final accepted = await store.workRecords();
      expect(accepted, hasLength(43));
      expect(calculate(accepted, day, 1, now).single.combined, 3120);
      expect(accepted.where(needsTimeReview).single['id'], other);
      final newId = await batch('email_in', 'review');
      await store.db.close();
      store = await open();
      final later = await store.workRecords();
      expect(pendingTimeForDay(day, later, now).single['id'], newId);
      expect(
        (await DashboardData.load(
          store,
          day,
        )).reviewStatus(day, later, now: now),
        'Entries still need review',
      );
      expect(
        await store.markReviewed(daysAfter(day, -1), later, [], now: now),
        (accepted: 1, remaining: 0),
      );
      final unresolved = (await store.workRecords())
          .where(needsTimeReview)
          .single;
      expect(unresolved['id'], newId);
      await store.removeRecord('work', unresolved);
      await store.db.close();
      store = await open();
      expect((await store.workRecords()).where(needsTimeReview), isEmpty);
      expect((await store.recordById('work', newId))['deleted'], 1);
      expect(
        calculate(await store.workRecords(), day, 1, now).single.combined,
        3120,
      );
    },
  );

  for (final failure in ['second update', 'completion marker']) {
    test(
      'ignored $failure rolls back acceptance, audit and day marker',
      () async {
        await batch('text_in', 'review');
        final second = await batch('email_out', 'review');
        final work = await store.workRecords();
        final target = failure == 'second update'
            ? "UPDATE ON work WHEN OLD.id = '$second'"
            : 'INSERT ON learning';
        await store.db.execute(
          'CREATE TRIGGER ignore_write BEFORE $target BEGIN SELECT RAISE(IGNORE); END',
        );
        await expectLater(
          store.markReviewed(day, work, [], now: now),
          throwsFormatException,
        );
        expect(await store.workRecords(), work);
        expect(await store.db.query('corrections'), isEmpty);
        expect(await store.db.query('learning'), isEmpty);
        await store.db.execute('DROP TRIGGER ignore_write');
        expect(await store.markReviewed(day, work, [], now: now), (
          accepted: 2,
          remaining: 0,
        ));
      },
    );
  }
}
