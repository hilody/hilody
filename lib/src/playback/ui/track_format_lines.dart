import '../../../l10n/gen/app_localizations.dart';

/// 44100 -> "44.1", 48000 -> "48": one decimal only when not whole.
String khzText(int hz) {
  final k = hz / 1000;
  return k == k.roundToDouble() ? '${k.round()}' : k.toStringAsFixed(1);
}

/// Candidate format lines for the time row, longest first:
/// `[format · rate · bitrate, format · rate, format]`. Missing parts are left
/// out and duplicates removed; empty when nothing is known.
List<String> trackFormatLines(
  AppLocalizations l10n, {
  String? format,
  int? sampleRate,
  int? bitrate,
}) {
  final head = [?format];
  final rate = sampleRate == null
      ? null
      : l10n.playbackInfoSampleRate(khzText(sampleRate));
  final rateAndHead = [...head, ?rate];
  final all = [
    ...rateAndHead,
    if (bitrate != null) l10n.playbackInfoBitrate(bitrate),
  ];
  final lines = <String>[];
  for (final parts in [all, rateAndHead, head]) {
    if (parts.isEmpty) continue;
    final line = parts.join(' · ');
    if (!lines.contains(line)) lines.add(line);
  }
  return lines;
}
