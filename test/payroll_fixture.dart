import 'package:rachaels_timeclock/calendar.dart';
import 'package:rachaels_timeclock/mileage.dart';
import 'package:rachaels_timeclock/report_data.dart';
import 'package:rachaels_timeclock/schedule.dart';
import 'package:rachaels_timeclock/store.dart';
import 'package:rachaels_timeclock/work.dart';
import 'package:rachaels_timeclock/xlsx.dart';

final first = DateTime.utc(2026, 12, 6);
final last = daysAfter(first, 13);
final legacyPrefs = Preferences.defaults(first)
    .withPayPeriod((first: first, last: last))
    .copy({
      'ready': true,
      'employee': 'Morgan Reed',
      'employer': 'Cedar Valley Services',
    });

Future<void> populate(Store db) async {
  await db.savePreferences(legacyPrefs);
  await db.saveLearning('intro-offered', 'yes');
  Future<String> entry(
    int index,
    String kind,
    int qty,
    int estimate, {
    String allocation = 'outside',
    int? extra,
  }) => db.saveWork({
    'kind': kind,
    'quantity': qty,
    'seconds': qty * estimate,
    'unit_estimate': estimate,
    'applied_estimate': estimate,
    'local_day': dayKey(daysAfter(first, index)),
    'zone': 'America/Denver',
    'category': 'Other work',
    'classification': allocation,
    'extra_seconds': extra,
    'note': 'Private activity note',
  });

  Future<void> timed(
    int index,
    int hour,
    int seconds,
    String kind,
    String category,
  ) async {
    final day = daysAfter(first, index);
    final time = wallInstants(day, hour, 0, 'America/Denver').single;
    await db.saveWork({
      'kind': kind,
      'category': category,
      'classification': 'interval',
      'start_at': time,
      'end_at': time + seconds * 1000,
      'local_day': dayKey(day),
      'zone': 'America/Denver',
      'note': 'Private session note',
    });
  }

  await timed(0, 8, 11732, 'clock', 'Documentation');
  await timed(0, 9, 1800, 'call_in', 'Meetings');
  await timed(3, 23, 3600, 'clock', 'Regular work');
  await timed(8, 10, 3600, 'manual', 'Work-related travel');
  await entry(0, 'text_in', 21, 120);
  await entry(1, 'email_out', 6, 300);
  await entry(1, 'text_out', 5, 180, allocation: 'partial', extra: 360);
  await entry(0, 'email_in', 3, 180, allocation: 'included');
  for (final i in [2, 4, 5, 6, 7, 9, 10, 11]) {
    await entry(i, 'text_out', 47, 180);
  }
  await db.saveMileage(
    first,
    from: 23120000,
    to: 23138500,
    note: 'Office to training center',
  );
  await db.saveMileage(
    daysAfter(first, 8),
    units: 26100,
    note: 'Regional staff meeting',
  );
  final denied = await entry(1, 'text_in', 3, 120);
  await db.db.update(
    'work',
    {'review_status': 'denied'},
    where: 'id=?',
    whereArgs: [denied],
  );
  final deleted = await entry(1, 'text_out', 4, 180);
  await db.removeRecord('work', await db.recordById('work', deleted));
  final prior = daysAfter(first, -5);
  await db.saveMileage(prior, units: 5200);
  await db.saveReport(
    prior,
    legacyPrefs,
    ReportLayout.supporting,
    '',
    makeReport,
    last: daysAfter(first, -1),
  );
  final sent = await db.saveReport(
    prior,
    legacyPrefs,
    ReportLayout.standard,
    '',
    makeReport,
    last: daysAfter(first, -1),
  );
  await db.submitReport(sent, legacyPrefs);
  await entry(-8, 'email_in', 4, 180, allocation: 'review');
  await db.saveMileage(daysAfter(first, -9), units: 2300);
  final person = await db.saveCaregiver(
    'Taylor',
    caregiverColors.values.first,
    true,
  );
  await db.saveShifts([
    ShiftDraft(
      day: daysAfter(first, 10),
      start: 480,
      end: 900,
      zone: 'America/Denver',
      caregiver: person,
    ),
  ]);
}
