/// "09:05" / "21:05": a time of day in the device's time zone, always 24
/// hours (never the device's 12 / 24 hour setting), no date, no seconds.
String timeOfDayText(DateTime time) {
  final t = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}';
}
