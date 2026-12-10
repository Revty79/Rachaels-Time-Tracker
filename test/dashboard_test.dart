import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rachaels_timeclock/activities.dart';
import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/dashboard.dart';
import 'package:rachaels_timeclock/mileage.dart';
import 'package:rachaels_timeclock/report_data.dart';
import 'package:rachaels_timeclock/schedule.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:rachaels_timeclock/xlsx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    'dashboard resolves review and submission status without mixing planned, practice or personal time',
    () async {
      final folder = await Directory.systemTemp.createTemp();
      Future<Store> open(bool practice) => Store.open(
        practice: practice,
        directory: folder.path,
        factory: databaseFactoryFfi,
      );
      final real = await open(false);
      final practice = await open(true);
      addTearDown(() async {
        await real.db.close();
        await practice.db.close();
        await folder.delete(recursive: true);
      });
      final now = DateTime.now();
      final day = civil(now);
      final old = daysAfter(day, -14);
      final settings = (await real.preferences(day))
          .withPayPeriod(payPeriodStarting(day))
          .copy({'ready': true, 'employee': 'QA Employee'});
      await real.savePreferences(settings);
      const zone = 'America/Denver';
      final oldWork = await real.saveWork({
        'kind': 'manual',
        'local_day': dayKey(old),
        'zone': zone,
        'seconds': 1800,
        'category': 'Other work',
        'classification': 'outside',
      });
      final oldRecord = await real.recordById('work', oldWork);
      await real.saveNotes(oldRecord, {'note': 'Previous period work'});
      await real.saveShifts([
        ShiftDraft(
          day: daysAfter(day, -1),
          start: 23 * 60,
          end: 2 * 60,
          zone: zone,
        ),
      ]);
      await practice.saveShifts([
        ShiftDraft(day: day, start: 9 * 60, end: 10 * 60, zone: zone),
      ]);
      await real.saveMileage(day, units: 20000);
      await practice.saveMileage(day, units: 500000);
      var dashboard = await DashboardData.load(real, day);
      var work = await real.workRecords();
      expect(dashboard.reviewStatus(day, work), 'Review not completed');
      expect(dashboard.schedule.on(day), hasLength(1));
      expect(dashboard.schedule.on(day).single.secondsOn(day), 7200);
      expect(mileageUnits(dashboard.trips), 20000);
      expect(
        calculate(work, day, 1, now.millisecondsSinceEpoch).single.combined,
        0,
      );
      final report = await real.saveReport(
        old,
        settings,
        ReportLayout.standard,
        '',
        makeReport,
      );
      dashboard = await DashboardData.load(real, day);
      expect(
        dashboard.pending(day, settings, work, now.millisecondsSinceEpoch),
        [payPeriodStarting(old)],
      );
      await real.submitReport(report, settings);
      await real.markReviewed(day, work, dashboard.trips);
      dashboard = await DashboardData.load(real, day);
      expect(
        dashboard.pending(day, settings, work, now.millisecondsSinceEpoch),
        isEmpty,
      );
      expect(dashboard.reviewStatus(day, work), 'Reviewed today');
      await real.saveMileage(day, units: 1000);
      dashboard = await DashboardData.load(real, day);
      work = await real.workRecords();
      expect(
        dashboard.reviewStatus(day, work),
        'Records changed since your review',
      );
    },
  );
}
