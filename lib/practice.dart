import 'dart:convert';

import 'calendar.dart';
import 'payroll.dart';
import 'schedule.dart';
import 'store.dart';
import 'work.dart';

extension PracticeSetup on Store {
  Future<void> preparePractice(Moment now) async {
    if (!practice) {
      throw StateError('Practice records require a separate workspace.');
    }
    await db.transaction((txn) async {
      final marker = await txn.query(
        'learning',
        where: 'name = ?',
        whereArgs: ['practice_seed'],
      );
      if (marker.isNotEmpty) return;
      final today = now.day;
      final previous = daysAfter(today, -1);
      final prefs = Preferences.defaults(today).copy({
        'employee': 'Practice Employee',
        'employer': 'Sample Employer',
        'anchor': dayKey(daysAfter(today, -5)),
        'payroll': [
          PayrollRule(Frequency.biweekly, daysAfter(today, -5)).toJson(),
        ],
        'ready': true,
      });
      final currentPrefs = await txn.query('preferences');
      if (currentPrefs.isEmpty) {
        await txn.insert('preferences', {
          'id': 1,
          'payload': jsonEncode(prefs.values),
        });
        await txn.insert('estimate_history', {
          'id': Store.id.v4(),
          'changed_at': now.at,
          'payload': jsonEncode(prefs.estimates),
        });
      }
      final existingWork = await txn.query('work', limit: 1);
      if (existingWork.isEmpty) {
        final start = wallInstants(previous, 9, 0, now.zone).first;
        final end = wallInstants(previous, 11, 30, now.zone).first;
        await txn.insert('work', {
          'id': Store.id.v4(),
          'kind': 'clock',
          'local_day': dayKey(previous),
          'zone': now.zone,
          'start_at': start,
          'end_at': end,
          'start_offset': offsetAt(start, now.zone),
          'end_offset': offsetAt(end, now.zone),
          'end_zone': now.zone,
          'seconds': (end - start) ~/ 1000,
          'review_status': 'accepted',
          'classification': 'interval',
          'category': 'Regular work',
          'note': 'Reviewed coverage and updated the sample schedule.',
          'created_at': start,
          'updated_at': end,
        });
        await txn.insert('work', {
          'id': Store.id.v4(),
          'kind': 'text_in',
          'local_day': dayKey(previous),
          'zone': now.zone,
          'quantity': 4,
          'seconds': 480,
          'unit_estimate': 120,
          'applied_estimate': 120,
          'review_status': 'accepted',
          'classification': 'outside',
          'category': 'Other work',
          'created_at': end,
          'updated_at': end,
        });
        await txn.insert('mileage', {
          'id': Store.id.v4(),
          'local_day': dayKey(previous),
          'units': 8500,
          'note': 'Sample work trip',
          'created_at': end,
          'updated_at': end,
        });
      }
      if ((await txn.query('caregivers', limit: 1)).isEmpty) {
        final id = Store.id.v4();
        await txn.insert('caregivers', {
          'id': id,
          'label': 'Sample Casey',
          'color': caregiverColors['Teal'],
          'created_at': now.at,
          'updated_at': now.at,
        });
        for (final shift in [
          ShiftDraft(
            day: today,
            start: 8 * 60,
            end: 12 * 60,
            zone: now.zone,
            caregiver: id,
            label: 'Sample morning assignment',
          ),
          ShiftDraft(
            day: today,
            start: 12 * 60,
            end: 16 * 60,
            zone: now.zone,
            label: 'Sample open shift',
          ),
        ]) {
          await txn.insert('shifts', {
            ...shift.row(),
            'id': Store.id.v4(),
            'created_at': now.at,
            'updated_at': now.at,
          });
        }
      }
      await txn.insert('learning', {'name': 'practice_seed', 'value': '1'});
    });
  }
}
