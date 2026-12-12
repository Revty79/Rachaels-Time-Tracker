import 'dart:math' as math;

import 'calendar.dart';
import 'mileage.dart';
import 'store.dart';
import 'work.dart';

const caregiverColors = {
  'Teal': 0xff087c70,
  'Blue': 0xff3467a7,
  'Purple': 0xff8061a5,
  'Rose': 0xffb74963,
  'Amber': 0xffad681e,
  'Green': 0xff557b34,
};

class ShiftDraft {
  const ShiftDraft({
    required this.day,
    required this.start,
    required this.end,
    required this.zone,
    this.caregiver,
    this.label = '',
    this.note = '',
  });
  final DateTime day;
  final int start;
  final int end;
  final String zone;
  final String? caregiver;
  final String label;
  final String note;

  factory ShiftDraft.fromRow(RowData row) => ShiftDraft(
    day: DateTime.parse('${row['local_day']}T00:00:00Z'),
    start: row['start_minute'] as int,
    end: row['end_minute'] as int,
    zone: row['zone'] as String,
    caregiver: row['caregiver_id'] as String?,
    label: row['label'] as String,
    note: row['note'] as String,
  );

  ShiftDraft onDate(DateTime date, {bool leaveUnassigned = false}) =>
      ShiftDraft(
        day: date,
        start: start,
        end: end,
        zone: zone,
        caregiver: leaveUnassigned ? null : caregiver,
        label: label,
        note: note,
      );

  RowData row() {
    if (start == end || start < 0 || start >= 1440 || end < 0 || end >= 1440) {
      throw const FormatException(
        'Choose different valid start and end times.',
      );
    }
    if (label.length > 100 || note.length > 1200) {
      throw const FormatException('Shorten the label or notes.');
    }
    final endDay = end < start ? daysAfter(day, 1) : day;
    final starts = wallInstants(day, start ~/ 60, start % 60, zone);
    final ends = wallInstants(endDay, end ~/ 60, end % 60, zone);
    if (starts.isEmpty || ends.isEmpty || ends.first <= starts.first) {
      throw FormatException(
        'The shift on ${dayLabel(day)} crosses a clock change. Choose valid local times.',
      );
    }
    return {
      'local_day': dayKey(day),
      'zone': zone,
      'start_minute': start,
      'end_minute': end,
      'start_at': starts.first,
      'end_at': ends.first,
      'caregiver_id': caregiver,
      'label': label.trim(),
      'note': note.trim(),
    };
  }
}

List<ShiftDraft> repeatShifts(
  ShiftDraft seed,
  Set<int> weekdays,
  DateTime end,
) {
  final days = civil(end).difference(civil(seed.day)).inDays;
  if (days < 0 || days > 366) {
    throw const FormatException('Choose a repeat end date within one year.');
  }
  final shifts = [
    for (var index = 0; index <= days; index++)
      if (weekdays.contains(daysAfter(seed.day, index).weekday))
        seed.onDate(daysAfter(seed.day, index)),
  ];
  if (shifts.isEmpty) {
    throw const FormatException(
      'Pick at least one repeat day before the end date.',
    );
  }
  return shifts;
}

class ScheduledShift {
  const ScheduledShift(this.row);
  final RowData row;
  String get id => row['id'] as String;
  String? get caregiver => row['caregiver_id'] as String?;
  String? get series => row['series_id'] as String?;
  bool get canceled => row['deleted'] == 1;
  int get start => row['start_at'] as int;
  int get end => row['end_at'] as int;
  String get zone => row['zone'] as String;
  String get day => row['local_day'] as String;

  int secondsOn(DateTime day) {
    final low = math.max(start, midnight(day, zone));
    final high = math.min(end, midnight(daysAfter(day, 1), zone));
    return math.max(0, high - low) ~/ 1000;
  }

  bool overlaps(ScheduledShift other) => start < other.end && end > other.start;
}

class ScheduleData {
  ScheduleData(this.caregivers, this.shifts);
  final Map<String, RowData> caregivers;
  final List<ScheduledShift> shifts;
  String name(String? id) =>
      caregivers[id]?['label'] as String? ?? 'Unassigned';
  int? color(String? id) => caregivers[id]?['color'] as int?;
  List<ScheduledShift> on(DateTime day, {bool showCanceled = false}) {
    final key = dayKey(day);
    final prior = dayKey(daysAfter(day, -1));
    return [
      for (final shift in shifts)
        if ((!shift.canceled || showCanceled) &&
            (shift.day == key || shift.day == prior) &&
            shift.secondsOn(day) > 0)
          shift,
    ];
  }

  late final Set<String> conflicts = _collectConflicts();

  Set<String> _collectConflicts() {
    final conflict = <String>{};
    final active = shifts
        .where((shift) => shift.caregiver != null && !shift.canceled)
        .toList();
    for (var i = 0; i < active.length; i++) {
      for (var j = i + 1; j < active.length; j++) {
        final first = active[i];
        final second = active[j];
        if (second.start >= first.end) break;
        if (first.caregiver == second.caregiver && first.overlaps(second)) {
          conflict.addAll([first.id, second.id]);
        }
      }
    }
    return conflict;
  }

  Map<String?, int> hoursFor(DateTime day, int days) {
    final output = <String?, int>{};
    for (var i = 0; i < days; i++) {
      final date = daysAfter(day, i);
      for (final shift in on(date)) {
        output.update(
          shift.caregiver,
          (total) => total + shift.secondsOn(date),
          ifAbsent: () => shift.secondsOn(date),
        );
      }
    }
    return output;
  }
}

class ScheduleConflict implements Exception {
  const ScheduleConflict(this.message, {this.canOverride = false});
  final String message;
  final bool canOverride;
}

extension Schedule on Store {
  Future<ScheduleData> scheduleData() async {
    final people = await db.query(
      'caregivers',
      orderBy: 'label COLLATE NOCASE',
    );
    final shifts = await db.query('shifts', orderBy: 'start_at, id');
    return ScheduleData({
      for (final person in people) person['id'] as String: person,
    }, shifts.map(ScheduledShift.new).toList());
  }

  Future<String> saveCaregiver(
    String label,
    int color,
    bool active, {
    RowData? original,
  }) async {
    final name = label.trim();
    if (name.isEmpty || name.length > 80) {
      throw const FormatException('Enter a caregiver display name.');
    }
    if (!caregiverColors.containsValue(color)) {
      throw const FormatException('Choose a caregiver color.');
    }
    final id = original?['id'] as String? ?? Store.id.v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    final row = {
      'id': id,
      'label': name,
      'color': color,
      'deleted': active ? 0 : 1,
      'created_at': original?['created_at'] ?? now,
      'updated_at': now,
    };
    if (original == null) {
      await db.insert('caregivers', row);
    } else {
      await db.transaction(
        (txn) => changeRecord(txn, 'caregivers', original, row),
      );
    }
    return id;
  }

  Future<void> saveShifts(
    List<ShiftDraft> drafts, {
    List<ScheduledShift> replacing = const [],
    bool allowConflicts = false,
    bool series = false,
  }) async {
    if (drafts.isEmpty ||
        (replacing.isNotEmpty && replacing.length != drafts.length)) {
      throw const FormatException('Choose at least one shift.');
    }
    final newRows = drafts.map((draft) => draft.row()).toList();
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final affected = replacing.map((shift) => shift.id).toSet();
      final existing = (await txn.query('shifts', where: 'deleted = 0'))
          .where((row) => !affected.contains(row['id']))
          .map(ScheduledShift.new)
          .toList();
      final allCaregivers = {
        for (final person in await txn.query('caregivers'))
          person['id']: person,
      };
      final group = series ? Store.id.v4() : null;
      final pending = <RowData>[];
      for (final (i, value) in newRows.indexed) {
        final previous = replacing.isEmpty ? null : replacing[i];
        final caregiver = value['caregiver_id'];
        if (caregiver != null &&
            allCaregivers[caregiver]?['deleted'] != 0 &&
            caregiver != previous?.caregiver) {
          throw const FormatException(
            'Choose an active caregiver or leave the shift unassigned.',
          );
        }
        final row = {
          ...value,
          'id': previous?.id ?? Store.id.v4(),
          'series_id': previous?.series ?? group,
          'created_at': previous?.row['created_at'] ?? now,
          'updated_at': now,
        };
        final candidate = ScheduledShift(row);
        for (final other in existing) {
          if (candidate.caregiver != other.caregiver ||
              !candidate.overlaps(other)) {
            continue;
          }
          if (candidate.start == other.start &&
              candidate.end == other.end &&
              (candidate.caregiver != null ||
                  candidate.row['label'] == other.row['label'])) {
            throw ScheduleConflict(
              'A matching shift already exists on ${candidate.day}.',
            );
          }
          if (candidate.caregiver != null && !allowConflicts) {
            throw ScheduleConflict(
              '${allCaregivers[caregiver]?['label']} already has an overlapping shift on ${candidate.day}.',
              canOverride: true,
            );
          }
        }
        pending.add(row);
        existing.add(candidate);
      }
      for (final (index, row) in pending.indexed) {
        if (replacing.isEmpty) {
          await txn.insert('shifts', row);
        } else {
          await changeRecord(txn, 'shifts', replacing[index].row, row);
        }
      }
    });
  }
}

List<ShiftDraft> copyWeek(ScheduleData data, DateTime source, DateTime target) {
  final shiftDays = target.difference(source).inDays;
  final from = dayKey(source);
  final to = dayKey(daysAfter(source, 6));
  return [
    for (final shift in data.shifts)
      if (!shift.canceled &&
          shift.day.compareTo(from) >= 0 &&
          shift.day.compareTo(to) <= 0)
        ShiftDraft.fromRow(shift.row).onDate(
          daysAfter(DateTime.parse('${shift.day}T00:00:00Z'), shiftDays),
          leaveUnassigned: data.caregivers[shift.caregiver]?['deleted'] == 1,
        ),
  ];
}

DateTime scheduleWeek(DateTime day, Preferences settings) =>
    weekStart(day, settings.workweek);
