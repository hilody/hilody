import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_choice.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/domain/skin_seek_style.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../playback/ui/seek_bar_look.dart' show seekColoursOf;
import 'seek_bar_previews.dart';
import 'seek_bar_skin_preview_tile.dart';
import 'seek_bar_style_labels.dart';

/// Picture box of a fallback picker row: 96 x 48 with a radius of 8.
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
      DrawnSkin(:final skin) => SkinFallback(skin.installId),
      null => null,
    };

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

/// Opens the "Kiểu dự phòng ★" picker for the skins seek bar page: eligible
/// built-ins (`squiggle`, `strands`, `flat`) followed by readable installed
/// skins whose base needs no waveform (plus a dimmed row when the stored ★
/// skin is currently unreadable). Choosing closes the picker without changing
/// the main style.
Future<void> showSeekBarSkinFallbackPicker(
  BuildContext context,
  WidgetRef ref, {
  FocusNode? returnFocus,
}) async {
  final l10n = AppLocalizations.of(context);
  final resolved = ref.read(resolvedSeekStyleProvider);
  final tuning = ref.read(seekStyleTuningProvider);
  final paint = ref.read(seekPaintProvider);
  final scheme = Theme.of(context).colorScheme;
  final colors = seekColoursOf(paint, scheme);
  final failures = ref.read(skinDecodeFailuresProvider);
  final installed =
      ref.read(installedSkinSeekStylesProvider).value?.list ??
      const <InstalledSkinSeekStyle>[];

  Widget picture(Widget child) => ExcludeSemantics(
    child: SizedBox(
      width: _pickPreviewWidth,
      height: _pickPreviewHeight,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: KRadius.md,
          border: Border.all(color: scheme.outlineVariant),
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

  SelectionOption<SeekFallbackChoice> skinOption(InstalledSkinSeekStyle s) {
    final readable = s.isReadable;
    return SelectionOption<SeekFallbackChoice>(
      value: SkinFallback(s.installId),
      title: Text(s.name),
      subtitle: Text(
        readable
            ? l10n.skinsSeekBarFallbackSub(seekBarStyleTitle(l10n, s.base))
            : l10n.skinsStateUnreadable,
      ),
      enabled: readable,
      leading: readable
          ? picture(
              SkinSeekPreviewTile(
                skin: s,
                height: _pickPreviewHeight,
                iconSize: KIconSize.sm,
                borderRadius: KRadius.md,
              ),
            )
          : picture(Icon(KIcons.errorCircle, color: scheme.error)),
    );
  }

  final storedStar = ref.read(seekFallbackChoiceProvider);
  final skinOptions = <SelectionOption<SeekFallbackChoice>>[];
  for (final raw in installed) {
    final skin = raw.applyingFailures(failures);
    if ((skin.isReadable && skin.canBeFallback) ||
        (!skin.isReadable && storedStar == SkinFallback(skin.installId))) {
      skinOptions.add(skinOption(skin));
    }
  }

  final picked = await showSelectionPicker<SeekFallbackChoice>(
    context,
    presentation: SelectionPickerPresentation.sheet,
    title: Text(l10n.settingsSeekBarFallbackPickerTitle),
    header: Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.x4, 0, KSpace.x4, KSpace.x2),
      child: Text(
        l10n.skinsSeekBarFallbackPickerCaption,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: scheme.onSurfaceVariant),
      ),
    ),
    closeTooltip: l10n.settingsSeekBarCustomiseClose,
    returnFocus: returnFocus,
    options: [
      for (final v in SeekBarFallback.values) builtin(v),
      ...skinOptions,
    ],
    selected: seekFallbackChoiceOf(resolved.shownFallback),
  );
  if (picked == null || !context.mounted) return;
  if (picked != ref.read(seekFallbackChoiceProvider)) {
    await ref.read(seekFallbackChoiceProvider.notifier).set(picked);
  }
}
