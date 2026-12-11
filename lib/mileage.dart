import 'calendar.dart';
import 'jobs.dart';
import 'store.dart';
import 'work.dart';

const unitsPerMile = 1000;
int parseMiles(String value, {bool allowZero = false}) {
  final input = value.trim();
  final match = RegExp(r'^(\d{0,8})(?:[.,](\d{1,3}))?$').firstMatch(input);
  if (input.isEmpty || match == null) {
    throw const FormatException('Enter miles with up to three decimal places.');
  }
  final whole = int.tryParse(match.group(1) ?? '') ?? 0;
  final fractional = int.parse((match.group(2) ?? '').padRight(3, '0'));
  final units = whole * unitsPerMile + fractional;
  if (units == 0 && !allowZero) {
    throw const FormatException('Mileage must be greater than zero.');
  }
  return units;
}

String miles(int units) {
  var fractional = (units % unitsPerMile).toString().padLeft(3, '0');
  while (fractional.length > 1 && fractional.endsWith('0')) {
    fractional = fractional.substring(0, fractional.length - 1);
  }
  return '${units ~/ unitsPerMile}.$fractional';
}

List<RowData> tripsBetween(
  List<RowData> trips,
  DateTime from,
  DateTime through,
) {
  final low = dayKey(from);
  final high = dayKey(through);
  return trips.where((row) {
    final day = row['local_day'] as String;
    return day.compareTo(low) >= 0 && day.compareTo(high) <= 0;
  }).toList();
}

int mileageUnits(List<RowData> trips) =>
    trips.fold(0, (sum, row) => sum + (row['units'] as int));

DateTime weekStart(DateTime day, int weekday) =>
    daysAfter(day, -((day.weekday - weekday) % 7));

extension Mileage on Store {
  Future<List<RowData>> mileageRecords() => db.query(
    'mileage',
    where: 'deleted = 0',
    orderBy: 'local_day DESC, created_at DESC',
  );

  Future<String> saveMileage(
    DateTime day, {
    int? units,
    int? from,
    int? to,
    String note = '',
    RowData? original,
  }) async {
    if ((from == null) != (to == null) ||
        (from != null && (from < 0 || to! <= from))) {
      throw const FormatException(
        'Enter an ending odometer reading greater than the starting reading.',
      );
    }
    final distance = from == null ? units : to! - from;
    if (distance == null || distance <= 0) {
      throw const FormatException('Enter a positive distance.');
    }
    if (note.length > 1200) {
      throw const FormatException('Keep the note under 1,200 characters.');
    }
    final id = (original?['id'] as String?) ?? Store.id.v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    final row = {
      'id': id,
      'local_day': dayKey(day),
      'units': distance,
      'start_units': from,
      'end_units': to,
      'note': note.trim(),
      'updated_at': now,
      'created_at': original?['created_at'] ?? now,
    };
    if (original == null) {
      await db.transaction((txn) async {
        await txn.insert('mileage', {...row, 'job_id': await entryJobId(txn)});
      });
    } else {
      await db.transaction(
        (txn) => changeRecord(txn, 'mileage', original, row),
      );
    }
    return id;
  }
}
