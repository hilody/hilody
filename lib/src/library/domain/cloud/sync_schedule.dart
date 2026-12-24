import 'package:hilody_source_api/hilody_source_api.dart';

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

Duration fullScanInterval(
  String setting, {
  DateTime? launchedAt,
  DateTime? now,
}) {
  if (setting == 'launch' && launchedAt != null) {
    return (now ?? DateTime.now()).difference(launchedAt);
  }
  if (setting == '15m') return const Duration(minutes: 15);
  if (setting == '1h') return const Duration(hours: 1);
  if (setting == '6h') return const Duration(hours: 6);
  final days = int.tryParse(
    setting.endsWith('d') ? setting.substring(0, setting.length - 1) : '',
  );
  return Duration(days: days != null && days > 0 && days <= 365 ? days : 1);
}
