import '../../../storage/domain/cloud/scan_cursor.dart';

bool needsFullScan(
  ScanCursor? cursor,
  Iterable<String> keys,
  DateTime now,
  Duration interval,
) {
  for (final key in keys) {
    final last = cursor?.folders[key]?.fullAt;
    if (last == null ||
        now.isBefore(last) ||
        now.difference(last) >= interval) {
      return true;
    }
  }
  return false;
}

Duration fullScanInterval(String setting) {
  final days = int.tryParse(
    setting.endsWith('d') ? setting.substring(0, setting.length - 1) : '',
  );
  return Duration(days: days != null && days > 0 && days <= 365 ? days : 1);
}
