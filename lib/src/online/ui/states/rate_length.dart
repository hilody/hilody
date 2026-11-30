import '../../../../l10n/gen/app_localizations.dart';

/// "1 phút" / "45 giây": whole minutes rounded up from one minute on,
/// seconds below it.
String rateLengthText(AppLocalizations l10n, Duration span) {
  final seconds = (span.inMilliseconds / 1000).ceil();
  if (seconds >= 60) return l10n.onlineRateMinutes((seconds / 60).ceil());
  return l10n.onlineRateSeconds(seconds < 1 ? 1 : seconds);
}
