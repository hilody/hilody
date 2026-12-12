import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/playback_speed.dart';

/// The decimal separator of the app's language ("," for Vietnamese).
String soundDecimalSeparator(BuildContext context) =>
    NumberFormat.decimalPattern(Localizations.localeOf(context).toString())
        .symbols
        .DECIMAL_SEP;

/// "1,25×" / "1.25×" (always two decimals) for [speed] in the app's language.
String formatSpeed(BuildContext context, double speed) => PlaybackSpeed.format(
  speed,
  decimalSeparator: soundDecimalSeparator(context),
);

/// [formatSpeed] without the times sign ("1,25"): the quick picks and the
/// typing field start from it.
String formatSpeedNumber(BuildContext context, double speed) =>
    PlaybackSpeed.formatNumber(
      speed,
      decimalSeparator: soundDecimalSeparator(context),
    );
