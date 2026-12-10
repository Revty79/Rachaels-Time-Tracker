import 'package:intl/intl.dart';

/// Civil calendar dates use UTC as a container, never device-midnight arithmetic.
DateTime civil(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);
String dayKey(DateTime day) => DateFormat('yyyy-MM-dd').format(day);
String dayLabel(DateTime day) => DateFormat('EEE, MMM d').format(day);
String fullDate(DateTime day) => DateFormat.yMMMd().format(day);
DateTime daysAfter(DateTime day, int count) =>
    civil(day).add(Duration(days: count));

typedef PayPeriod = ({DateTime first, DateTime last});

const defaultPayPeriodDays = 14;
const maxPayPeriodDays = 366;

extension PayPeriodDates on PayPeriod {
  int get dayCount => civil(last).difference(civil(first)).inDays + 1;
  bool get isValid => dayCount >= 1 && dayCount <= maxPayPeriodDays;
}

PayPeriod payPeriodStarting(
  DateTime first, [
  int days = defaultPayPeriodDays,
]) => (first: civil(first), last: daysAfter(first, days - 1));

DateTime periodStart(DateTime day, DateTime anchor) => daysAfter(
  anchor,
  ((civil(day).difference(civil(anchor)).inDays) / defaultPayPeriodDays)
          .floor() *
      defaultPayPeriodDays,
);

String hours(int seconds) {
  final minutes = seconds ~/ 60;
  return '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')} m';
}
