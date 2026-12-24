import 'package:timeago/timeago.dart' as timeago;

/// "pre 5 min" in Latin script; the package only has Cyrillic. The short units
/// stay right for every number (1 min, 2 min, 5 min).
class SerbianLatinMessages implements timeago.LookupMessages {
  @override
  String prefixAgo() => 'pre';
  @override
  String prefixFromNow() => 'za';
  @override
  String suffixAgo() => '';
  @override
  String suffixFromNow() => '';
  @override
  String lessThanOneMinute(int seconds) => 'par sekundi';
  @override
  String aboutAMinute(int minutes) => '1 min';
  @override
  String minutes(int minutes) => '$minutes min';
  @override
  String aboutAnHour(int minutes) => '1 h';
  @override
  String hours(int hours) => '$hours h';
  @override
  String aDay(int hours) => '1 dan';
  @override
  String days(int days) => '$days dana';
  @override
  String aboutAMonth(int days) => 'mesec dana';
  @override
  String months(int months) => '$months mes.';
  @override
  String aboutAYear(int year) => 'godinu dana';
  @override
  String years(int years) => '$years god.';
  @override
  String wordSeparator() => ' ';
}
