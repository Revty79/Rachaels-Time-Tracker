import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/backup.dart';
import 'package:rachaels_timeclock/calendar.dart';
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
}
