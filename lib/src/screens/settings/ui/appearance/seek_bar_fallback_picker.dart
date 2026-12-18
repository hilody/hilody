import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/plugin_seek_style.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_choice.dart';
import '../../../../playback/domain/seek_style_draw.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../playback/ui/seek_bar_look.dart' show seekColoursOf;
import 'seek_bar_draw_views.dart';
import 'seek_bar_previews.dart';
import 'seek_bar_style_labels.dart';

/// Picture of a picker row: 96 x 48 with a radius of 8.
const double _pickPreviewWidth = 96;
const double _pickPreviewHeight = 48;

/// The built-in style a fallback value draws.
SeekBarStyle seekFallbackStyle(SeekBarFallback fallback) => switch (fallback) {
  SeekBarFallback.squiggle => SeekBarStyle.squiggle,
  SeekBarFallback.strands => SeekBarStyle.strands,
  SeekBarFallback.flat => SeekBarStyle.flat,
};

/// The ★ choice a drawn style stands for (null while pending).
SeekFallbackChoice? seekFallbackChoiceOf(DrawnSeekStyle? drawn) =>
    switch (drawn) {
      DrawnBuiltin(:final style) => switch (style) {
        SeekBarStyle.squiggle => const BuiltinFallback(
          SeekBarFallback.squiggle,
        ),
        SeekBarStyle.strands => const BuiltinFallback(SeekBarFallback.strands),
        SeekBarStyle.flat ||
        SeekBarStyle.bars ||
        SeekBarStyle.dots ||
        SeekBarStyle.line ||
        SeekBarStyle.mirror => const BuiltinFallback(SeekBarFallback.flat),
      },
      DrawnPlugin(:final plugin) => PluginFallback(plugin.installId),
      DrawnSkin(:final skin) => SkinFallback(skin.installId),
      null => null,
    };

/// Opens the "Kiểu dự phòng ★" picker: the styles that need no waveform as
/// icon rows (a still picture of the style, its name, "no waveform needed" or
/// "Plugin · nền X"). An unreadable plugin that holds ★ is a dimmed row that
/// cannot be chosen. The row marked chosen is the value that is **shown**; a
/// choice is written whenever it differs from the **stored** value, so
/// choosing the shown row repairs a stored value that resolves to something
/// else. Choosing closes the picker and never touches the chosen style.
Future<void> showSeekBarFallbackPicker(
  BuildContext context,
  WidgetRef ref, {
  FocusNode? returnFocus,
}) async {
  final l10n = AppLocalizations.of(context);
  final resolved = ref.read(resolvedSeekStyleProvider);
  final tuning = ref.read(seekStyleTuningProvider);
  final paint = ref.read(seekPaintProvider);
  final colors = seekColoursOf(paint, Theme.of(context).colorScheme);
  final surface = Theme.of(context).colorScheme.surface;
  final edge = Theme.of(context).colorScheme.outlineVariant;
  final installed =
      ref.read(installedSeekStylesProvider).value?.list ??
      const <InstalledSeekStyle>[];
  Widget picture(Widget child) => ExcludeSemantics(
    child: SizedBox(
      width: _pickPreviewWidth,
      height: _pickPreviewHeight,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: KRadius.md,
          // The sheet is `surface` too: the 1 px edge keeps the box visible
          // in light and dark.
          border: Border.all(color: edge),
        ),
        child: ClipRRect(
          borderRadius: KRadius.md,
          child: Center(child: child),
        ),
      ),
    ),
  );
  SelectionOption<SeekFallbackChoice> builtin(SeekBarFallback value) {
    final style = seekFallbackStyle(value);
    return SelectionOption<SeekFallbackChoice>(
      value: BuiltinFallback(value),
      title: Text(seekBarStyleTitle(l10n, style)),
      subtitle: Text(l10n.settingsSeekBarFallbackNoWave),
      // The still frame: nothing here moves.
      leading: picture(
        SeekStylePreview(
          style: style,
          squiggle: squiggleOptionsOf(tuning, style),
          strands: strandsOptionsOf(tuning, style),
          flat: flatOptionsOf(tuning, style),
          paint: paint,
          colors: colors,
          animate: false,
          scale: _pickPreviewHeight / seekBandHeight,
        ),
      ),
    );
  }

  SelectionOption<SeekFallbackChoice> plugin(InstalledSeekStyle p) {
    final readable = p.isReadable;
    return SelectionOption<SeekFallbackChoice>(
      value: PluginFallback(p.installId),
      title: Text(p.name),
      subtitle: Text(
        readable
            ? l10n.settingsSeekBarFallbackPluginSub(
                seekBarStyleTitle(l10n, p.base),
              )
            : l10n.settingsSeekBarUnreadableCaption,
      ),
      enabled: readable,
      leading: readable
          ? picture(
              SeekDrawPreview(
                draw: seekStyleDrawOf(DrawnPlugin(p), tuning),
                animate: false,
                scale: _pickPreviewHeight / seekBandHeight,
              ),
            )
          : picture(
              Icon(
                KIcons.errorCircle,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
    );
  }

  final storedStar = ref.read(seekFallbackChoiceProvider);
  final picked = await showSelectionPicker<SeekFallbackChoice>(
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
    options: [
      for (final v in SeekBarFallback.values) builtin(v),
      for (final p in installed)
        if (p.canBeFallback ||
            (!p.isReadable && storedStar == PluginFallback(p.installId)))
          plugin(p),
    ],
    selected: seekFallbackChoiceOf(resolved.shownFallback),
  );
  if (picked == null || !context.mounted) return;
  // Compared with what is stored, not with what was shown.
  if (picked != ref.read(seekFallbackChoiceProvider)) {
    await ref.read(seekFallbackChoiceProvider.notifier).set(picked);
  }
}

/// The fallback value a card of [style] stands for; null for a style that
/// needs the waveform and so can never be the fallback.
SeekBarFallback? seekFallbackOf(SeekBarStyle style) => switch (style) {
  SeekBarStyle.squiggle => SeekBarFallback.squiggle,
  SeekBarStyle.strands => SeekBarFallback.strands,
  SeekBarStyle.flat => SeekBarFallback.flat,
  SeekBarStyle.bars ||
  SeekBarStyle.dots ||
  SeekBarStyle.line ||
  SeekBarStyle.mirror => null,
};
