import '../../../l10n/gen/app_localizations.dart';

/// 44100 -> "44.1", 48000 -> "48": one decimal only when not whole.
String khzText(int hz) {
  final k = hz / 1000;
  return k == k.roundToDouble() ? '${k.round()}' : k.toStringAsFixed(1);
}

/// Candidate format lines for the time row, longest first:
/// `format · bit depth · rate · bitrate`, then without the bitrate, without
/// the rate, without the bit depth. Missing parts are left out (a lossy file
/// has no bit depth) and duplicates removed; empty when nothing is known.
List<String> trackFormatLines(
  AppLocalizations l10n, {
  String? format,
  int? bitDepth,
  int? sampleRate,
  int? bitrate,
}) {
  final head = [?format];
  final rate = sampleRate == null
      ? null
      : l10n.playbackInfoSampleRate(khzText(sampleRate));
  final depthAndHead = [
    ...head,
    if (bitDepth != null) l10n.libraryInfoBitDepthValue(bitDepth),
  ];
  final rateAndHead = [...depthAndHead, ?rate];
  final all = [
    ...rateAndHead,
    if (bitrate != null) l10n.playbackInfoBitrate(bitrate),
  ];
  final lines = <String>[];
  for (final parts in [all, rateAndHead, depthAndHead, head]) {
    if (parts.isEmpty) continue;
    final line = parts.join(' · ');
    if (!lines.contains(line)) lines.add(line);
  }
  return lines;
}
