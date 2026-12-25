import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/equalizer.dart';

/// Short names of the ten frequencies, under the graph.
const equalizerShortNames = [
  '31', '62', '125', '250', '500', '1k', '2k', '4k', '8k', '16k', //
];

/// Full names of the ten frequencies.
const equalizerNames = [
  '31 Hz', '62 Hz', '125 Hz', '250 Hz', '500 Hz', //
  '1 kHz', '2 kHz', '4 kHz', '8 kHz', '16 kHz',
];

/// The bands of the three zones, both ends included.
const equalizerZones = [(0, 3), (4, 6), (7, 9)];

/// Ranges written under the quick knobs.
const equalizerZoneRanges = ['31–250 Hz', '500 Hz–2 kHz', '4–16 kHz'];

int equalizerZoneOf(int band) => equalizerZones.indexWhere((z) => band <= z.$2);

/// The average level of [zone], to the nearest drag step.
double equalizerZoneLevel(List<double> gains, int zone) {
  final (from, to) = equalizerZones[zone];
  var sum = 0.0;
  for (var i = from; i <= to; i++) {
    sum += gains[i];
  }
  return (sum / (to - from + 1) / equalizerStepDb).round() * equalizerStepDb;
}

/// [gains] with every band of [zone] moved by [offset] dB, each kept in range.
List<double> equalizerShiftZone(List<double> gains, int zone, double offset) {
  final (from, to) = equalizerZones[zone];
  return [
    for (var i = 0; i < gains.length; i++)
      i >= from && i <= to ? roundEqualizerDb(gains[i] + offset) : gains[i],
  ];
}

Color equalizerZoneColor(ColorScheme scheme, int zone) =>
    [scheme.primary, scheme.secondary, scheme.tertiary][zone];

String equalizerZoneName(AppLocalizations l10n, int zone) => [
  l10n.playbackEqZoneBass,
  l10n.playbackEqZoneMid,
  l10n.playbackEqZoneTreble,
][zone];

/// "+2,5" / "−12" / "0" with the decimal separator of the app's language.
String formatEqualizerDb(BuildContext context, double db) {
  final number = NumberFormat(
    '0.#',
    Localizations.localeOf(context).toString(),
  ).format(db.abs());
  if (number == '0') return number;
  return '${db > 0 ? '+' : '−'}$number';
}

String equalizerDbText(BuildContext context, double db) =>
    AppLocalizations.of(context).playbackEqDb(formatEqualizerDb(context, db));

String equalizerPresetName(AppLocalizations l10n, EqualizerPreset preset) =>
    switch (preset) {
      EqualizerPreset.flat => l10n.playbackEqPresetFlat,
      EqualizerPreset.bass => l10n.playbackEqPresetBass,
      EqualizerPreset.treble => l10n.playbackEqPresetTreble,
      EqualizerPreset.vocal => l10n.playbackEqPresetVocal,
      EqualizerPreset.pop => l10n.playbackEqPresetPop,
      EqualizerPreset.rock => l10n.playbackEqPresetRock,
      EqualizerPreset.edm => l10n.playbackEqPresetEdm,
      EqualizerPreset.jazz => l10n.playbackEqPresetJazz,
      EqualizerPreset.classic => l10n.playbackEqPresetClassic,
      EqualizerPreset.night => l10n.playbackEqPresetNight,
    };

/// The name of the preset in use; "edited" when there is none (or it is gone).
String equalizerCurrentName(
  AppLocalizations l10n,
  String? preset,
  List<EqualizerUserPreset> own,
) {
  for (final p in own) {
    if (p.id == preset) return p.name;
  }
  for (final p in EqualizerPreset.values) {
    if (p.name == preset) return equalizerPresetName(l10n, p);
  }
  return l10n.playbackEqEdited;
}

/// What the entry rows show: "Off", the preset, or "Edited".
String equalizerEntryValue(
  AppLocalizations l10n,
  EqualizerState state,
  List<EqualizerUserPreset> own,
) => state.enabled
    ? equalizerCurrentName(l10n, state.preset, own)
    : l10n.playbackEqOff;
