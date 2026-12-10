import 'package:intl/intl.dart';

/// Civil calendar dates use UTC as a container, never device-midnight arithmetic.
DateTime civil(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);
String dayKey(DateTime day) => DateFormat('yyyy-MM-dd').format(day);
String dayLabel(DateTime day) => DateFormat('EEE, MMM d').format(day);
DateTime daysAfter(DateTime day, int count) =>
    civil(day).add(Duration(days: count));

DateTime periodStart(DateTime day, DateTime anchor) => daysAfter(
  anchor,
  ((civil(day).difference(civil(anchor)).inDays) / 14).floor() * 14,
);

String hours(int seconds) {
  final minutes = seconds ~/ 60;
  return '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')} m';
}
