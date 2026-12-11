import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/backup.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/jobs.dart';
import 'package:rachaels_timeclock/mileage.dart';
import 'package:rachaels_timeclock/report_data.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:rachaels_timeclock/xlsx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    '14 days reconcile from SQLite through Excel and preserve submitted revisions',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      Future<Store> open() => Store.open(
        practice: false,
        directory: dir.path,
        factory: databaseFactoryFfi,
      );
      var store = await open();
      final first = DateTime.utc(2026, 12, 9);
      const zone = 'America/Denver';
      int at(int index, int hour, [int minute = 0]) =>
          wallInstants(daysAfter(first, index), hour, minute, zone).single;
      RowData fields(int index, String kind) => {
        'kind': kind,
        'local_day': dayKey(daysAfter(first, index)),
        'zone': zone,
        'category': 'Other work',
      };
      var settings = (await store.preferences(first)).copy({
        'employee': 'Rachael QA',
        'employer': 'QA Employer',
        'ready': true,
      });
      await store.savePreferences(settings);
      for (var i = 0; i < 14; i++) {
        await store.clockIn(Moment(at(i, 9), zone));
        await store.clockOut(Moment(at(i, 11), zone));
      }
      await store.clockIn(Moment(at(6, 23, 50), zone));
      final overnight = await store.clockOut(Moment(at(7, 0, 10), zone));
      final original = await store.recordById('work', overnight);
      await store.saveNotes(original, {
        'note': 'Coordinated overnight coverage',
        'start_note': 'Reviewed assignments',
      });
      await store.saveWork({
        ...fields(0, 'call_in'),
        'start_at': at(0, 10, 45),
        'end_at': at(0, 11, 15),
        'classification': 'interval',
      });
      await store.saveWork({
        ...fields(3, 'manual'),
        'seconds': 1800,
        'classification': 'outside',
        'note': 'Checked scheduling records',
      });
      await store.saveWork({
        ...fields(2, 'text_in'),
        'classification': 'outside',
        'quantity': 4,
        'seconds': 480,
        'unit_estimate': 120,
        'applied_estimate': 120,
      });
      settings = settings.copy({
        'estimates': {...settings.estimates, 'text_in': 180},
      });
      await store.savePreferences(settings);
      await store.saveWork({
        ...fields(2, 'text_in'),
        'classification': 'outside',
        'quantity': 2,
        'seconds': 360,
        'unit_estimate': 180,
        'applied_estimate': 180,
      });
      await store.saveWork({
        ...fields(2, 'email_out'),
        'classification': 'outside',
        'seconds': 300,
        'unit_estimate': 300,
        'applied_estimate': 300,
      });
      await store.saveWork({
        ...fields(2, 'email_in'),
        'classification': 'included',
        'seconds': 180,
        'unit_estimate': 180,
        'applied_estimate': 180,
      });
      await store.saveWork({
        ...fields(2, 'text_out'),
        'classification': 'included',
        'seconds': 180,
        'unit_estimate': 180,
        'applied_estimate': 180,
      });
      await store.saveMileage(first, units: 12400);
      await store.saveMileage(first, from: 102400, to: 110000);
      await store.db.close();
      store = await open();
      final snap = await store.preview(first, settings);
      expect(snap.days, hasLength(14));
      expect(snap.weeks, [(0, 5), (5, 12), (12, 14)]);
      expect(snap.total('actual'), 104700);
      expect(snap.total('estimated'), 1140);
      expect(snap.total('miles'), 20000);
      expect(
        snap.detailRows().fold(0, (sum, row) => sum + (row['actual'] as int)),
        104700,
      );
      expect(
        snap.detailRows().fold(
          0,
          (sum, row) => sum + (row['estimated'] as int),
        ),
        1140,
      );
      expect(
        snap.detailRows().where((row) => row['status'] == 'Partly included'),
        hasLength(1),
      );
      final originalReport = await store.saveReport(
        first,
        settings,
        ReportLayout.standard,
        'Approved work records',
        makeReport,
      );
      expect(originalReport.submitted, false);
      await store.submitReport(originalReport, settings);
      expect((await store.archivedReport(originalReport.id)).submitted, true);
      await expectLater(
        store.saveReport(first, settings, ReportLayout.both, '', makeReport),
        throwsFormatException,
      );
      await store.reopenPeriod(first);
      final note = await store.recordById('work', overnight);
      await store.saveNotes(note, {
        'note': 'Updated overnight coverage summary',
      });
      final revised = await store.saveReport(
        first,
        settings,
        ReportLayout.both,
        '',
        makeReport,
      );
      expect(revised.revision, 2);
      expect(revised.snapshot.combined, snap.combined);
      expect(
        (await store.archivedReport(originalReport.id)).bytes,
        originalReport.bytes,
      );
      expect(
        (await store.archivedReport(originalReport.id)).snapshot
            .detailRows()
            .any((row) => (row['notes'] as String).contains('Coordinated')),
        true,
      );
      await store.submitReport(revised, settings);
      final output = Directory('build/qa')..createSync(recursive: true);
      File(
        '${output.path}/standard.xlsx',
      ).writeAsBytesSync(originalReport.bytes);
      File('${output.path}/supporting.xlsx').writeAsBytesSync(revised.bytes);
      File(
        '${output.path}/QA_Pay_Period.rtbak',
      ).writeAsBytesSync(await Backups(store).create());
      await store.db.close();
    },
  );

  test(
    'unfinished and unresolved work can be previewed but cannot finalize',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      final store = await Store.open(
        practice: false,
        directory: dir.path,
        factory: databaseFactoryFfi,
      );
      addTearDown(() async {
        await store.db.close();
        await dir.delete(recursive: true);
      });
      final now = DateTime.now();
      final first = civil(now);
      final settings = (await store.preferences(
        first,
      )).copy({'employee': 'Rachael'});
      final today = Moment(
        now.millisecondsSinceEpoch - 60000,
        'offset:${now.timeZoneOffset.inMinutes}',
      );
      await store.clockIn(today);
      final draft = await store.saveReport(
        first,
        settings,
        ReportLayout.standard,
        '',
        makeReport,
      );
      expect(draft.snapshot.needsReview, true);
      await expectLater(
        store.submitReport(draft, settings),
        throwsFormatException,
      );
    },
  );

  test(
    'exact pay periods survive the v6 upgrade, revision and backup',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final db = await databaseFactoryFfi.openDatabase(
        '${dir.path}/timeclock.sqlite',
        options: OpenDatabaseOptions(
          version: 6,
          onCreate: (db, version) => Store.migrate(db, 0, version),
        ),
      );
      final oldStore = Store(db, practice: false);
      final first = DateTime.utc(2026, 12, 16);
      final last = DateTime.utc(2026, 12, 31);
      var settings = Preferences.defaults(
        first,
      ).copy({'employee': 'QA Employee', 'ready': true});
      settings = Preferences.fromJson(
        Map.of(settings.values)..remove('period_end'),
      );
      await oldStore.savePreferences(settings);
      final legacyPeriod = payPeriodStarting(first);
      final now = DateTime.now();
      final snapshot = await ReportSnapshot.read(
        db,
        settings,
        legacyPeriod,
        now.millisecondsSinceEpoch,
      );
      await db.insert('periods', {
        'id': 'legacy-period',
        'start_day': dayKey(legacyPeriod.first),
        'end_day': dayKey(legacyPeriod.last),
      });
      await db.insert('reports', {
        'id': 'legacy-report',
        'period_id': 'legacy-period',
        'status': 'submitted',
      });
      final old = ArchivedReport({
        'id': 'legacy-revision',
        'report_id': 'legacy-report',
        'revision': 1,
        'generated_at': now.millisecondsSinceEpoch,
        'submitted_at': now.millisecondsSinceEpoch,
        'snapshot': jsonEncode(snapshot.data),
        'filename': 'legacy.xlsx',
        'workbook': makeReport(
          snapshot,
          ReportLayout.standard,
          1,
          now,
          '',
          false,
        ),
        'layout': 'standard',
        'comments': '',
      }, 'submitted');
      await db.insert('report_revisions', old.row);
      final legacy = BackupData(
        {
          for (final table in backupTables)
            if (table != 'jobs') table: await db.query(table),
        },
        false,
        now.millisecondsSinceEpoch,
      );
      final envelope = jsonDecode(utf8.decode(legacy.encode())) as Map;
      final payload = jsonDecode(envelope['payload'] as String) as Map;
      payload['schema'] = 6;
      final legacyPayload = jsonEncode(payload);
      final legacyBytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'payload': legacyPayload,
            'sha256': sha256.convert(utf8.encode(legacyPayload)).toString(),
          }),
        ),
      );
      await db.close();

      final store = await Store.open(
        practice: false,
        directory: dir.path,
        factory: databaseFactoryFfi,
      );
      final restored = await Store.open(
        practice: false,
        directory: '${dir.path}/restore',
        factory: databaseFactoryFfi,
      );
      addTearDown(() async {
        await restored.db.close();
        await store.db.close();
      });
      expect(await store.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect((await store.archivedReport(old.id)).bytes, old.bytes);
      expect((await store.archivedReport(old.id)).submitted, isTrue);
      await Backups(
        restored,
      ).restore(await Backups(restored).inspect(legacyBytes));
      expect((await restored.archivedReport(old.id)).bytes, old.bytes);
      expect(await restored.jobs(), isEmpty);
      settings = settings.withPayPeriod((first: first, last: last));
      await store.savePreferences(settings);
      for (final day in [daysAfter(first, -1), last, daysAfter(last, 1)]) {
        await store.saveWork({
          'kind': 'manual',
          'local_day': dayKey(day),
          'zone': 'America/Denver',
          'category': 'Scheduling',
          'classification': 'outside',
          'seconds': 1800,
        });
        await store.saveMileage(day, units: 4200);
      }

      final full = await store.saveReport(
        first,
        settings,
        ReportLayout.both,
        '',
        makeReport,
        last: last,
      );
      final day = await store.saveReport(
        first,
        settings,
        ReportLayout.standard,
        '',
        makeReport,
        last: first,
      );
      expect(full.snapshot.period, (first: first, last: last));
      expect(full.snapshot.days, hasLength(16));
      expect(full.snapshot.combined, 1800);
      expect(full.snapshot.total('miles'), 4200);
      expect(day.snapshot.days, hasLength(1));
      expect(day.snapshot.combined, 0);
      expect(full.filename, contains('2026-12-16_to_2026-12-31'));
      final february = await store.preview(
        DateTime.utc(2028, 2, 16),
        settings,
        last: DateTime.utc(2028, 2, 29),
      );
      expect(february.days, hasLength(14));
      expect(february.last, DateTime.utc(2028, 2, 29));
      await expectLater(
        store.preview(last, settings, last: first),
        throwsFormatException,
      );

      await store.submitReport(full, settings);
      await store.reopenPeriod(first, last: last);
      final revised = await store.saveReport(
        first,
        settings,
        ReportLayout.both,
        '',
        makeReport,
        last: last,
      );
      expect(revised.revision, 2);
      expect((await store.archivedReport(old.id)).status, 'submitted');
      expect((await store.archivedReport(day.id)).status, 'draft');
      final backup = await Backups(store).create();
      await Backups(restored).restore(await Backups(restored).inspect(backup));
      expect(
        (await restored.preferences(first)).selectedPayPeriod,
        full.snapshot.period,
      );
      expect((await restored.archivedReport(revised.id)).bytes, revised.bytes);
      final qa = Directory('build/qa')..createSync(recursive: true);
      File('${qa.path}/custom_period.xlsx').writeAsBytesSync(full.bytes);
    },
  );

  test('job invoices isolate work, mileage, rates and revisions', () async {
    final directory = await Directory.systemTemp.createTemp();
    final store = await Store.open(
      practice: false,
      directory: directory.path,
      factory: databaseFactoryFfi,
    );
    final restored = await Store.open(
      practice: false,
      directory: '${directory.path}/restored',
      factory: databaseFactoryFfi,
    );
    addTearDown(() async {
      await restored.db.close();
      await store.db.close();
      await directory.delete(recursive: true);
    });
    final first = DateTime.utc(2026, 11, 30);
    final last = daysAfter(first, 1);
    final prefs = Preferences.defaults(first).copy({
      'employee': 'Taylor Morgan',
      'employer': 'General employer',
      'ready': true,
    });
    await store.savePreferences(prefs);
    await store.saveJob('Design', 'Acme Studio', parseHourlyRate('27.50'));
    await store.saveJob('Research', 'Bright Work', parseHourlyRate('50'));
    final [design, research] = await store.jobs();
    expect(parseHourlyRate('0'), isNull);
    expect(parseHourlyRate('-27'), isNull);
    expect(parseHourlyRate('1.234'), isNull);
    expect(parseHourlyRate('1.2'), 120);
    expect(invoiceAmountCents(2700, design.rateCents), 2063);
    Future<String> manual(DateTime day, int seconds) => store.saveWork({
      'kind': 'manual',
      'local_day': dayKey(day),
      'zone': 'UTC',
      'category': 'Regular work',
      'classification': 'outside',
      'seconds': seconds,
    });
    final prior = await manual(last, 900);
    await store.selectEntryJob(design.id);
    await manual(first, 1800);
    await store.saveMileage(last, units: 1250);
    await store.assignJob(
      'work',
      await store.recordById('work', prior),
      design.id,
    );
    await store.selectEntryJob(research.id);
    await manual(last, 5400);
    await store.saveMileage(last, units: 3000);
    final general = await store.preview(first, prefs, last: last);
    expect(general.combined, 8100);
    expect(general.total('miles'), 4250);
    final invoice = await store.saveReport(
      first,
      prefs,
      ReportLayout.standard,
      '',
      makeReport,
      last: last,
      jobId: design.id,
    );
    expect(invoice.snapshot.job?.client, 'Acme Studio');
    expect(invoice.snapshot.combined, 2700);
    expect(invoice.snapshot.total('miles'), 1250);
    await store.submitReport(invoice, prefs);
    final researchInvoice = await store.saveReport(
      first,
      prefs,
      ReportLayout.standard,
      '',
      makeReport,
      last: last,
      jobId: research.id,
    );
    expect(researchInvoice.revision, 1);
    expect(researchInvoice.snapshot.combined, 5400);
    expect(researchInvoice.snapshot.job?.rateCents, 5000);
    expect(await store.reportIndex(), isEmpty);
    expect(
      (await store.reportIndex(jobId: design.id)).single['status'],
      'submitted',
    );
    await store.saveJob(design.name, design.client, 3000, original: design);
    await store.reopenPeriod(first, last: last, jobId: design.id);
    final revision = await store.saveReport(
      first,
      prefs,
      ReportLayout.standard,
      '',
      makeReport,
      last: last,
      jobId: design.id,
    );
    expect(revision.revision, 2);
    expect(revision.snapshot.job?.rateCents, 3000);
    expect(
      (await store.archivedReport(invoice.id)).snapshot.job?.rateCents,
      2750,
    );
    expect((await store.archivedReport(researchInvoice.id)).status, 'draft');
    await Backups(
      restored,
    ).restore(await Backups(restored).inspect(await Backups(store).create()));
    expect((await restored.archivedReport(invoice.id)).bytes, invoice.bytes);
    expect(await entryJobId(restored.db), research.id);
    expect(
      (await restored.preview(
        first,
        prefs,
        last: last,
        jobId: design.id,
      )).combined,
      2700,
    );
    final qa = Directory('build/qa')..createSync(recursive: true);
    File('${qa.path}/invoice.xlsx').writeAsBytesSync(invoice.bytes);

    final overlapDay = daysAfter(last, 2);
    Future<String> interval(String jobId, int start, int end) =>
        store.saveWork({
          'job_id': jobId,
          'kind': 'manual',
          'local_day': dayKey(overlapDay),
          'zone': 'UTC',
          'start_at': overlapDay
              .add(Duration(hours: start))
              .millisecondsSinceEpoch,
          'end_at': overlapDay.add(Duration(hours: end)).millisecondsSinceEpoch,
          'category': 'Regular work',
          'classification': 'interval',
        });
    await interval(design.id, 8, 11);
    final conflicting = await interval(research.id, 10, 12);
    expect(
      (await store.preview(
        overlapDay,
        prefs,
        last: overlapDay,
        jobId: research.id,
      )).jobConflicts,
      [conflicting],
    );
    await expectLater(
      store.saveReport(
        overlapDay,
        prefs,
        ReportLayout.standard,
        '',
        makeReport,
        last: overlapDay,
        jobId: research.id,
      ),
      throwsFormatException,
    );
    expect(
      (await store.preview(overlapDay, prefs, last: overlapDay)).combined,
      4 * 3600,
    );
  });
}
