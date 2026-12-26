import '../../../foundation/format/date_text.dart';
import '../../../foundation/format/time_of_day_text.dart';

/// "14:32 · 14/11/2026", what the footer time shows when it is opened.
String chatClockWithDate(DateTime at) {
  final t = at.toLocal();
  return '${timeOfDayText(t)} · ${dayText(t)}';
}

/// "14/11", the day and month of a history row older than today.
String chatDayMonth(DateTime at) => dayMonthText(at);
