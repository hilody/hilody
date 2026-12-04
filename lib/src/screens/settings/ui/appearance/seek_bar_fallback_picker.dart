import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../playback/ui/seek_bar_look.dart' show seekColoursOf;
import 'seek_bar_previews.dart';
import 'seek_bar_style_labels.dart';

/// Picture of a picker row: 96 x 48 with a radius of 8.
const double _pickPreviewWidth = 96;
const double _pickPreviewHeight = 48;

/// The built-in style a fallback value draws.
SeekBarStyle seekFallbackStyle(SeekBarFallback fallback) => switch (fallback) {
  SeekBarFallback.squiggle => SeekBarStyle.squiggle,
  SeekBarFallback.flat => SeekBarStyle.flat,
};

/// Opens the "Kiểu dự phòng ★" picker: the styles that need no waveform as
/// icon rows (a still picture of the style, its name, "no waveform needed").
/// The row marked chosen is the value that is **shown**; a choice is written
/// whenever it differs from the **stored** value, so choosing the shown row
/// repairs a stored value that resolves to something else. Choosing closes the
/// picker and never touches the chosen style.
Future<void> showSeekBarFallbackPicker(
  BuildContext context,
  WidgetRef ref, {
  FocusNode? returnFocus,
}) async {
  final l10n = AppLocalizations.of(context);
  final shown = ref.read(seekBarFallbackShownProvider);
  final tuning = ref.read(seekStyleTuningProvider);
  final paint = ref.read(seekPaintProvider);
  final colors = seekColoursOf(paint, Theme.of(context).colorScheme);
  final surface = Theme.of(context).colorScheme.surface;
  final edge = Theme.of(context).colorScheme.outlineVariant;
  SelectionOption<SeekBarFallback> option(SeekBarFallback value) {
    final style = seekFallbackStyle(value);
    return SelectionOption<SeekBarFallback>(
      value: value,
      title: Text(seekBarStyleTitle(l10n, style)),
      subtitle: Text(l10n.settingsSeekBarFallbackNoWave),
      leading: ExcludeSemantics(
        child: SizedBox(
          width: _pickPreviewWidth,
          height: _pickPreviewHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: KRadius.md,
              // The sheet is `surface` too: the 1 px edge keeps the box
              // visible in light and dark.
              border: Border.all(color: edge),
            ),
            child: ClipRRect(
              borderRadius: KRadius.md,
              child: Center(
                // The still frame: nothing here moves.
                child: SeekStylePreview(
                  style: style,
                  squiggle: squiggleOptionsOf(tuning, style),
                  flat: flatOptionsOf(tuning, style),
                  paint: paint,
                  colors: colors,
                  animate: false,
                  scale: _pickPreviewHeight / seekBandHeight,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  final picked = await showSelectionPicker<SeekBarFallback>(
    context,
    presentation: SelectionPickerPresentation.sheet,
    title: Text(l10n.settingsSeekBarFallbackPickerTitle),
    header: Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.x4, 0, KSpace.x4, KSpace.x2),
      child: Text(
        l10n.settingsSeekBarFallbackPickerCaption,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
    closeTooltip: l10n.settingsSeekBarCustomiseClose,
    returnFocus: returnFocus,
    options: [for (final v in SeekBarFallback.values) option(v)],
    selected: shown,
  );
  if (picked == null || !context.mounted) return;
  // Compared with what is stored, not with what was shown.
  if (picked != ref.read(seekBarFallbackProvider)) {
    await ref.read(seekBarFallbackProvider.notifier).set(picked);
  }
}

/// The fallback value a card of [style] stands for; null for a style that
/// needs the waveform and so can never be the fallback.
SeekBarFallback? seekFallbackOf(SeekBarStyle style) => switch (style) {
  SeekBarStyle.squiggle => SeekBarFallback.squiggle,
  SeekBarStyle.flat => SeekBarFallback.flat,
  _ => null,
};
