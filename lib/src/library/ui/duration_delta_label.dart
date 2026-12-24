import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/duration_delta.dart';

/// The difference of one result's length against the song's, with its
/// tooltip. Tabular figures so the digits do not jump between rows.
class DurationDeltaLabel extends StatelessWidget {
  const DurationDeltaLabel({
    super.key,
    required this.delta,
    this.spoken = false,
  });

  final DurationDelta delta;

  /// A screen reader says the tooltip's sentence in place of "−3 s".
  final bool spoken;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final (String text, String tip) = switch (delta.kind) {
      DurationDeltaKind.equal => (
        l10n.lyricsPickerDeltaEqual,
        l10n.lyricsPickerDeltaEqualTip,
      ),
      DurationDeltaKind.longer => (
        l10n.lyricsPickerDeltaLonger(delta.seconds),
        delta.beyond
            ? l10n.lyricsPickerDeltaLongerTip(delta.seconds)
            : l10n.lyricsPickerDeltaLongerNearTip(delta.seconds),
      ),
      DurationDeltaKind.shorter => (
        l10n.lyricsPickerDeltaShorter(delta.seconds),
        delta.beyond
            ? l10n.lyricsPickerDeltaShorterTip(delta.seconds)
            : l10n.lyricsPickerDeltaShorterNearTip(delta.seconds),
      ),
    };
    final color = delta.beyond ? scheme.error : scheme.onSurfaceVariant;
    final weight = delta.beyond ? FontWeight.w700 : null;
    return Tooltip(
      message: tip,
      excludeFromSemantics: spoken,
      // The label sits in a `WidgetSpan`, which the paragraph already scales
      // with the text size: its own text must not scale again.
      child: MediaQuery.withNoTextScaling(
        child: Text(
          text,
          semanticsLabel: spoken ? tip : null,
          style: TextStyle(
            color: color,
            fontWeight: weight,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
