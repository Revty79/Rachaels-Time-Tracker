import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:rachaels_timeclock/activities.dart';
import 'package:rachaels_timeclock/backup.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/report_data.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:rachaels_timeclock/xlsx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory folder;
  final day = DateTime.utc(2026, 12, 13);
  final stamp = day.millisecondsSinceEpoch;
  final tomorrow = stamp + 86400000;
  setUp(() async => folder = await Directory.systemTemp.createTemp());
  tearDown(() async => folder.delete(recursive: true));
  // Reproduce the archived 1.0.8 upgrader only for its original regression suite.
  Future<Store> open({bool practice = false}) async => Store(
    await databaseFactoryFfi.openDatabase(
      path.join(folder.path, practice ? 'practice.sqlite' : 'timeclock.sqlite'),
      options: OpenDatabaseOptions(
        version: 9,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, to) => Store.migrate(db, 0, to),
        onUpgrade: (db, from, to) => Store.migrate(
          db,
          from,
          to,
          practice: practice,
          replay108Fixture: true,
        ),
      ),
    ),
    practice: practice,
  );

  Future<Database> seed({bool practice = false}) async {
    final db = await databaseFactoryFfi.openDatabase(
      path.join(folder.path, practice ? 'practice.sqlite' : 'timeclock.sqlite'),
      options: OpenDatabaseOptions(
        version: 7,
        onCreate: (db, _) => Store.migrate(db, 0, 7),
      ),
    );
    final old = Store(db, practice: practice);
    await old.savePreferences(
      Preferences.defaults(day).copy({'employee': 'Synthetic', 'ready': true}),
    );
    Future<void> add(String id, RowData values) async {
      await db.insert('work', {
        'id': id,
        'local_day': dayKey(day),
        'kind': 'manual',
        'category': 'Other work',
        'seconds': 600,
        'zone': 'offset:0',
        'note': 'Original $id',
        'created_at': stamp,
        'updated_at': stamp,
        ...values,
      });
    }

    await add('outside', {'classification': 'outside'});
    await add('included', {'classification': 'included', 'issue': 'Old flag'});
    await add('pending', {
      'kind': 'text_in',
      'quantity': 5,
      'unit_estimate': 120,
      'applied_estimate': 120,
    });
    await add('split', {
      'kind': 'text_out',
      'quantity': 4,
      'seconds': 720,
      'unit_estimate': 180,
      'extra_seconds': 180,
      'issue': 'Recorded time changed on this day.',
    });
    await add('flag', {
      'classification': 'outside',
      'issue': 'Check this duration.',
    });
    await add('timed', {
      'classification': 'interval',
      'kind': 'call_in',
      'start_at': stamp,
      'end_at': stamp + 600000,
    });
    await add('overlap', {
      'kind': 'call_out',
      'start_at': stamp + 300000,
      'end_at': stamp + 900000,
    });
    await add('denied', {
      'classification': 'denied',
      'issue': 'Old flag',
      'start_at': stamp,
      'end_at': stamp + 3600000,
    });
    await add('deleted', {'deleted': 1});
    await add('later', {'local_day': '2026-12-14'});
    await add('backdated', {'created_at': tomorrow, 'updated_at': tomorrow});
    await add('newerEdit', {'updated_at': tomorrow});
    await add('boundary', {
      'start_at': tomorrow - 300000,
      'end_at': tomorrow + 300000,
    });
    await db.insert('mileage', {
      'id': 'trip',
      'local_day': dayKey(day),
      'units': 2500,
      'created_at': stamp,
      'updated_at': stamp,
    });
    await db.insert('caregivers', {
      'id': 'a',
      'label': 'Sample',
      'color': 1,
      'created_at': stamp,
      'updated_at': stamp,
    });
    await db.insert('shifts', {
      'id': 's',
      'caregiver_id': 'a',
      'local_day': dayKey(day),
      'zone': 'offset:0',
      'start_minute': 0,
      'end_minute': 10,
      'start_at': stamp,
      'end_at': stamp + 600000,
      'created_at': stamp,
      'updated_at': stamp,
    });
    await db.execute(
      "INSERT INTO app_lock(id,salt,verifier,biometric) VALUES (1,x'0102',x'0304',0)",
    );
    await db.insert('learning', {
      'name': 'daily-2026-12-13',
      'value': 'legacy',
    });
    await db.insert('corrections', {
      'id': 'prior',
      'target_id': 'pending',
      'collection': 'work',
      'prior': '{}',
      'updated': '{}',
      'changed_at': stamp,
    });
    return db;
  }

  test(
    'v7 repair backs up, reconciles and preserves every non-review field, then runs only once',
    () async {
      final old = await seed();
      final before = await BackupData.capture(old, false);
      final lock = await old.query('app_lock');
      await old.close();
      var store = await open();
      addTearDown(() => store.db.close());
      expect(await store.db.getVersion(), 9);
      final receipt = (await store.db.query('review_upgrade')).single;
      expect(receipt['corrected'], 5);
      expect(receipt['unresolved'], 0);
      expect(receipt['before_seconds'], 1200);
      expect(receipt['after_seconds'], 2880);
      expect(await store.db.query('app_lock'), lock);
      final migrated = await BackupData.capture(store.db, false);
      for (final name in backupTables.where(
        (name) => !['work', 'corrections'].contains(name),
      )) {
        expect(migrated.tables[name], before.tables[name], reason: name);
      }
      final saved = migrated.tables['work']!;
      expect(saved, hasLength(13));
      final fields = {'issue', 'classification', 'review_status'};
      for (final (i, row) in saved.indexed) {
        final original = before.tables['work']![i];
        expect(
          Map.of(row)..removeWhere((k, _) => fields.contains(k)),
          Map.of(original)..removeWhere((k, _) => fields.contains(k)),
        );
      }
      expect(saved.where(needsTimeReview).map((r) => r['id']), [
        'later',
        'backdated',
        'newerEdit',
        'boundary',
      ]);
      expect(
        saved.firstWhere((r) => r['id'] == 'denied')['review_status'],
        'denied',
      );
      expect(
        saved.firstWhere((r) => r['id'] == 'split')['classification'],
        'partial',
      );
      expect(
        saved.firstWhere((r) => r['id'] == 'included')['classification'],
        'included',
      );
      expect(migrated.tables['corrections'], hasLength(6));
      expect(
        migrated.tables['corrections']!.first,
        before.tables['corrections']!.single,
      );
      expect(
        (await store.workRecords()).map((r) => r['id']),
        isNot(contains('denied')),
      );
      final totals = calculate(saved, day, 1, tomorrow).single;
      expect(
        [totals.actual, totals.estimated, totals.combined],
        [2100, 780, 2880],
      );
      final backup = File(
        path.join(folder.path, receipt['backup_name'] as String),
      );
      final bytes = await backup.readAsBytes();
      expect(BackupData.decode(bytes, practice: false).tables, before.tables);
      final restored = await Backups(store).inspect(bytes);
      await store.db.close();
      store = await open();
      final newId = await store.saveWork({
        'kind': 'email_in',
        'zone': 'offset:0',
        'seconds': 120,
        'local_day': dayKey(day),
        'classification': 'review',
        'category': 'Other work',
      });
      final after = await BackupData.capture(store.db, false);
      await store.db.close();
      store = await open();
      await Store.migrate(
        store.db,
        7,
        9,
      ); // Explicit replay must also do nothing.
      expect((await BackupData.capture(store.db, false)).tables, after.tables);
      expect(await store.db.query('review_upgrade'), [receipt]);
      expect(
        (await store.recordById('work', newId))['review_status'],
        'pending',
      );
      expect(await backup.readAsBytes(), bytes);
      expect(await store.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await store.db.rawQuery(
          'PRAGMA integrity_check',
        )).single.values.single,
        'ok',
      );
      await Backups(store).restore(restored);
      await store.db.close();
      store = await open();
      expect(
        (await store.recordById('work', 'pending'))['review_status'],
        'pending',
      );
      expect(
        (await store.recordById('work', 'denied'))['review_status'],
        'denied',
      );
      expect(await store.db.query('app_lock'), lock);
      expect(await store.db.query('review_upgrade'), [receipt]);
      expect(await store.db.query('work'), hasLength(13));
    },
  );

  test(
    'failed upgrade rolls back the schema, work and audit, then a retry succeeds',
    () async {
      final old = await seed();
      final file = old.path;
      final original = await BackupData.capture(old, false);
      await old.execute(
        """CREATE TRIGGER fail_repair BEFORE INSERT ON corrections
      WHEN new.target_id='split' BEGIN SELECT RAISE(ABORT, 'simulated failure'); END""",
      );
      await old.close();
      await expectLater(open(), throwsA(anything));
      final check = await databaseFactoryFfi.openDatabase(file);
      expect(await check.getVersion(), 7);
      expect((await BackupData.capture(check, false)).tables, original.tables);
      expect(
        (await check.rawQuery('PRAGMA table_info(work)')).map((r) => r['name']),
        isNot(contains('review_status')),
      );
      expect(
        folder.listSync().where((f) => f.path.endsWith('.rtbak')),
        hasLength(1),
      );
      await check.execute('DROP TRIGGER fail_repair');
      await check.close();
      final store = await open();
      addTearDown(() => store.db.close());
      expect((await store.db.query('review_upgrade')).single['corrected'], 5);
    },
  );

  test(
    'a failure after writing the receipt rolls back the entire upgrade',
    () async {
      final old = await seed();
      final file = old.path;
      final original = await BackupData.capture(old, false, schema: 7);
      await old.close();
      var reachedReceipt = false;
      await expectLater(
        databaseFactoryFfi.openDatabase(
          file,
          options: OpenDatabaseOptions(
            version: Store.schemaVersion,
            onUpgrade: (db, from, to) async {
              await Store.migrate(db, from, to, replay108Fixture: true);
              final receipt = (await db.query('review_upgrade')).single;
              final bytes = await File(
                path.join(folder.path, receipt['backup_name'] as String),
              ).readAsBytes();
              expect(
                BackupData.decode(bytes, practice: false).tables,
                original.tables,
              );
              expect(receipt['corrected'], 5);
              reachedReceipt = true;
              throw const FormatException('Interrupted before commit');
            },
          ),
        ),
        throwsFormatException,
      );
      expect(reachedReceipt, isTrue);
      final check = await databaseFactoryFfi.openDatabase(file);
      expect(await check.getVersion(), 7);
      expect(
        await check.rawQuery(
          "SELECT name FROM sqlite_master WHERE name='review_upgrade'",
        ),
        isEmpty,
      );
      expect(
        (await BackupData.capture(check, false, schema: 7)).tables,
        original.tables,
      );
      await check.close();
      final retry = await open();
      addTearDown(retry.db.close);
      expect((await retry.db.query('review_upgrade')).single['corrected'], 5);
      expect(await retry.db.query('corrections'), hasLength(6));
    },
  );

  test(
    'fresh install and two portable restores never repair backdated work',
    () async {
      var store = await open();
      addTearDown(() => store.db.close());
      expect(await store.db.query('review_upgrade'), isEmpty);
      expect(
        folder.listSync().where((f) => f.path.endsWith('.rtbak')),
        isEmpty,
      );
      final priorDay = daysAfter(day, -10);
      final id = await store.saveWork({
        'kind': 'manual',
        'zone': 'offset:0',
        'local_day': dayKey(priorDay),
        'category': 'Other work',
        'seconds': 300,
        'classification': 'review',
      });
      final backups = Backups(store);
      final saved = await backups.create();
      final first = await store.recordById('work', id);
      await store.setNeedsReview(first, false);
      final accepted = await store.recordById('work', id);
      expect(accepted['review_status'], 'accepted');
      await backups.restore(await backups.inspect(saved));
      await store.db.close();
      store = await open();
      expect(await store.workRecords(), [first]);
      expect((await store.workRecords()).single['review_status'], 'pending');
      expect(await store.db.query('review_upgrade'), isEmpty);
      final recovery = Backups(store);
      final safety = await File(recovery.safetyPath).readAsBytes();
      await recovery.restore(await recovery.inspect(safety));
      await store.db.close();
      store = await open();
      expect(await store.workRecords(), [accepted]);
      expect(await store.db.query('review_upgrade'), isEmpty);
      expect(
        calculate(
          await store.workRecords(),
          priorDay,
          1,
          stamp,
        ).single.combined,
        300,
      );
    },
  );

  test('archived denied work is never described as already included', () async {
    // 1.0.6 could archive a non-deleted denied row with zero credit.
    final old = await seed();
    final denied = (await old.query('work', where: "id = 'denied'")).single;
    await old.close();
    final snapshot = ReportSnapshot({
      'first': dayKey(day),
      'last': dayKey(day),
      'work': [denied],
      'mileage': [],
      'allocated': <String, List<int>>{},
    });
    final detail = snapshot.detailRows().single;
    expect(detail['status'], 'Denied');
    expect(detail['actual'], 0);
    expect(detail['estimated'], 0);
    expect(snapshot.work.single, denied);
  });

  test(
    'practice records get the schema but no personal verification',
    () async {
      final old = await seed(practice: true);
      await old.close();
      final store = await open(practice: true);
      addTearDown(() => store.db.close());
      expect(
        (await store.recordById('work', 'pending'))['review_status'],
        'pending',
      );
      expect((await store.db.query('review_upgrade')).single['corrected'], 0);
    },
  );

  test(
    'mixed day excludes denied and deleted rows through report and restart',
    () async {
      var store = await open();
      addTearDown(() => store.db.close());
      final prefs = Preferences.defaults(
        day,
      ).copy({'employee': 'Sample', 'ready': true});
      final base = {
        'zone': 'offset:0',
        'local_day': dayKey(day),
        'category': 'Other work',
      };
      final fixed = await store.saveWork({
        ...base,
        'kind': 'manual',
        'seconds': 4020,
        'classification': 'outside',
      });
      final denied = await store.saveWork({
        ...base,
        'kind': 'call_out',
        'start_at': stamp,
        'end_at': stamp + 3600000,
        'classification': 'interval',
      });
      await store.db.update(
        'work',
        {'review_status': 'denied', 'issue': 'Old warning'},
        where: 'id=?',
        whereArgs: [denied],
      );
      final deniedRow = await store.recordById('work', denied);
      await expectLater(
        store.setNeedsReview(deniedRow, false),
        throwsFormatException,
      );
      await expectLater(
        store.saveWork(deniedRow, original: deniedRow),
        throwsFormatException,
      );
      final deleted = await store.saveWork({
        ...base,
        'kind': 'email_out',
        'seconds': 300,
        'classification': 'review',
      });
      await store.removeRecord('work', await store.recordById('work', deleted));
      for (var i = 0; i < 12; i++) {
        final unit = i.isEven ? 120 : 180;
        await store.saveWork({
          ...base,
          'kind': i.isEven ? 'text_in' : 'text_out',
          'quantity': 3,
          'unit_estimate': unit,
          'seconds': unit * 3,
          'classification': 'review',
        });
      }
      final old = await store.preview(day, prefs, last: day);
      expect(old.total('review'), 12);
      expect(old.combined, 4020);
      expect(old.work, hasLength(13));
      final output = Directory('build/qa')..createSync(recursive: true);
      File(
        '${output.path}/pending.xlsx',
      ).writeAsBytesSync(makeReport(old, ReportLayout.both, 1, day, '', false));
      for (var pass = 0; pass < 2; pass++) {
        expect(
          await store.markReviewed(
            day,
            await store.workRecords(),
            [],
            now: tomorrow,
          ),
          (accepted: pass == 0 ? 12 : 0, remaining: 0),
        );
      }
      await store.db.close();
      store = await open();
      expect(await store.db.query('work'), hasLength(15));
      expect(await store.correctionHistory(fixed), isEmpty);
      expect(await store.recordById('work', denied), deniedRow);
      expect((await store.recordById('work', deleted))['deleted'], 1);
      expect(
        await store.reviewedDay(day, await store.workRecords(), []),
        isTrue,
      );
      final report = await store.saveReport(
        day,
        prefs,
        ReportLayout.both,
        '',
        makeReport,
        last: day,
      );
      expect(report.snapshot.combined, 9420);
      expect(report.snapshot.detailRows(), hasLength(13));
      expect(report.snapshot.needsReview, isFalse);
      await store.submitReport(report, prefs);
      File('${output.path}/reviewed.xlsx').writeAsBytesSync(report.bytes);
    },
  );

  test('unrestorable safety backup blocks every change to v7', () async {
    final old = await seed();
    final file = old.path;
    // Simulate an invalid legacy pay period. No review writes are safe when
    // this backup would fail the same checks during a future restore.
    await old.update('preferences', {
      'payload':
          '{"employee":"Sample","anchor":"2026-12-13","period_end":"2026-12-01"}',
    });
    final before = await BackupData.capture(old, false, schema: 7);
    await old.close();
    await expectLater(open(), throwsFormatException);
    final check = await databaseFactoryFfi.openDatabase(file);
    addTearDown(check.close);
    expect(await check.getVersion(), 7);
    expect(
      (await BackupData.capture(check, false, schema: 7)).tables,
      before.tables,
    );
    expect(
      (await check.rawQuery('PRAGMA table_info(work)')).map((r) => r['name']),
      isNot(contains('review_status')),
    );
  });

  test(
    'upgrade preserves an unfinished timer and never invents invalid durations',
    () async {
      final old = await seed();
      for (final id in ['missing', 'running', 'reversed']) {
        await old.insert('work', {
          'id': id,
          'kind': id == 'running' ? 'task' : 'manual',
          'local_day': dayKey(day),
          'zone': 'offset:0',
          'category': 'Other work',
          'created_at': stamp,
          'updated_at': stamp,
          if (id != 'missing') 'start_at': stamp,
          if (id == 'reversed') 'end_at': stamp - 60000,
        });
      }
      await old.close();
      final store = await open();
      addTearDown(store.db.close);
      final receipt = (await store.db.query('review_upgrade')).single;
      expect(receipt['unresolved'], 3);
      expect(receipt['corrected'], 5);
      expect((await store.activeTask())!['id'], 'running');
      for (final id in ['missing', 'running', 'reversed']) {
        final record = await store.recordById('work', id);
        expect(needsTimeReview(record), isTrue);
        await expectLater(
          store.setNeedsReview(record, false),
          throwsFormatException,
        );
        expect(await store.correctionHistory(id), isEmpty);
      }
    },
  );
}
