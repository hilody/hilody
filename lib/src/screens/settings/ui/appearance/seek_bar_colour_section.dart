import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../platform/state/system_accent_provider.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_paint.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/domain/waveform.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../playback/state/waveform_providers.dart';
import '../../../../playback/ui/seek_bar_look.dart';
import '../../state/app_color_settings.dart';
import 'colour_suggestions.dart';
import 'seek_bar_colour_boxes.dart';
import 'seek_bar_colour_labels.dart';
import 'seek_bar_style_labels.dart';

/// The colour dialog as the section calls it: [showKColorPicker] unless a
/// test brings its own.
typedef SeekColourPicker = Future<KColorChoice?> Function(
  BuildContext context, {
  required String title,
  required Color initial,
  Color? appColor,
  bool followsApp,
  List<Color> suggestions,
  Color? wallpaperColor,
  Color Function(Color)? toned,
  required KColorPickerLabels labels,
});

/// The Màu section of the seek bar page: Kiểu tô, the colour boxes and a ↺
/// that puts everything back to the app colours. Every change is one write of
/// [seekPaintProvider]; the dialog keeps its own draft until Chọn.
class SeekBarColourSection extends ConsumerWidget {
  const SeekBarColourSection({super.key, this.pickColour = showKColorPicker});

  final SeekColourPicker pickColour;

  /// Height of the title row, so the ↺ appearing moves nothing.
  static const double _titleRowHeight = 40;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final paint = ref.watch(seekPaintProvider);
    final title = l10n.settingsSeekBarColourTitle;
    final slots = [false, if (paint.mode != SeekPaintMode.solid) true];
    return SetupSection(
      title: Text(title),
      hint: l10n.settingsSeekBarColourHint,
      hintTooltip: l10n.settingsSectionHintTooltip(title),
      hintTitle: title,
      inlineAction: true,
      action: paint.isDefault
          ? const SizedBox(height: _titleRowHeight)
          : KIconButton(
              icon: KIcons.reset,
              tooltip: l10n.settingsSeekBarColourReset,
              shape: KIconButtonShape.circle,
              onPressed: () => _reset(context, ref, paint),
            ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KSegmentedRow<SeekPaintMode>(
                title: l10n.settingsSeekBarFillTitle,
                value: paint.mode,
                onChanged: (mode) => ref
                    .read(seekPaintProvider.notifier)
                    .set(ref.read(seekPaintProvider).copyWith(mode: mode)),
                segments: [
                  KSegment(
                    value: SeekPaintMode.solid,
                    label: l10n.settingsSeekBarFillSolid,
                  ),
                  KSegment(
                    value: SeekPaintMode.gradient,
                    label: l10n.settingsSeekBarFillGradient,
                  ),
                  KSegment(
                    value: SeekPaintMode.height,
                    label: l10n.settingsSeekBarFillHeight,
                  ),
                ],
              ),
              if (paint.mode == SeekPaintMode.height)
                _caption(theme, _heightDesc(ref, l10n)),
              const KGap(KSpace.x2),
              SeekBarColourBoxes(
                boxes: [
                  for (final boxB in slots)
                    _box(context, ref, l10n, paint, boxB: boxB),
                ],
                note: seekColourNote(l10n, paint, theme.brightness),
              ),
              const KGap(KSpace.x4),
            ],
          ),
        ),
      ],
    );
  }

  Widget _caption(ThemeData theme, String text) => Text(
    text,
    style: theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );

  /// The line under Kiểu tô for height: how it reads, plus a warning when
  /// the style that is drawn has no height to follow.
  String _heightDesc(WidgetRef ref, AppLocalizations l10n) {
    final drawn = _drawnStyle(ref);
    final base = l10n.settingsSeekBarFillHeightDesc;
    final style = switch (drawn) {
      DrawnBuiltin(:final style) => style,
      DrawnSkin(:final skin) => skin.base,
      null => null,
    };
    if (style == SeekBarStyle.strands) {
      return l10n.settingsSeekBarFillHeightStrands;
    }
    // A scene's pictures are never filled, so there is nothing to warn about.
    if (drawn case DrawnSkin(:final skin) when skin.isScene) return base;
    if (style != SeekBarStyle.squiggle && style != SeekBarStyle.flat) {
      return base;
    }
    return '$base ${l10n.settingsSeekBarFillHeightFlat(seekBarDrawnTitle(l10n, drawn))}';
  }

  /// The style on screen: the one in use, or the ★ style while the playing
  /// track has no waveform for a wave style. The waveform is only read for
  /// a wave style, where the answer matters. Null while a stored plugin is
  /// still pending.
  DrawnSeekStyle? _drawnStyle(WidgetRef ref) {
    final resolved = ref.watch(resolvedSeekStyleProvider);
    final main = resolved.shownMain;
    final style = switch (main) {
      DrawnBuiltin(:final style) => style,
      DrawnSkin(:final skin) => skin.base,
      null => null,
    };
    if (style == null || !waveSeekBarStyles.contains(style)) return main;
    final entry = ref.watch(nowPlayingProvider.select((n) => n.value?.entryId));
    final view = ref.watch(waveformProvider).value;
    final none =
        entry != null &&
        view != null &&
        view.entryId == entry &&
        view.status == WaveformStatus.none;
    return none ? (resolved.shownFallback ?? main) : main;
  }

  SeekColourBox _box(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    SeekPaint paint, {
    required bool boxB,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final value = boxB ? paint.b : paint.a;
    return SeekColourBox(
      label: seekBoxLabel(l10n, paint.mode, boxB),
      value: switch (value) {
        SeekBoxApp() => const KColorChoice.app(),
        SeekBoxCustom(:final argb) => KColorChoice.custom(Color(argb)),
      },
      shown: seekBoxColourOf(paint, boxB: boxB, scheme: scheme),
      source: switch (value) {
        SeekBoxApp() => seekAppColourSource(
          l10n,
          ref.watch(appColorConfigProvider.select((c) => c.kind)),
        ),
        SeekBoxCustom(:final argb) => formatHexColor(argb),
      },
      onTap: () => _pick(context, ref, l10n, boxB: boxB),
    );
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n, {
    required bool boxB,
  }) async {
    final paint = ref.read(seekPaintProvider);
    final scheme = Theme.of(context).colorScheme;
    final brightness = scheme.brightness;
    final value = boxB ? paint.b : paint.a;
    final app = seekAppColourOf(paint.mode, boxB: boxB, scheme: scheme);
    final choice = await pickColour(
      context,
      title: seekBoxDialogTitle(l10n, paint.mode, boxB),
      // A picked colour reopens as picked (the dot shows it toned).
      initial: switch (value) {
        SeekBoxApp() => app,
        SeekBoxCustom(:final argb) => Color(argb),
      },
      appColor: app,
      followsApp: value is SeekBoxApp,
      suggestions: playingCoverSuggestions(ref),
      wallpaperColor: systemAccentColor(ref.read(systemAccentProvider)),
      toned: (c) => seekToneOf(c, brightness),
      labels: appColourPickerLabels(l10n),
    );
    // The page may be gone while the dialog was open.
    if (choice == null || !context.mounted) return;
    final box = switch (choice) {
      KColorChoiceApp() => const SeekBoxApp(),
      KColorChoiceCustom(:final color) => SeekBoxCustom(color.toARGB32()),
    };
    // Read again: the paint may have changed while the dialog was open.
    final now = ref.read(seekPaintProvider);
    ref
        .read(seekPaintProvider.notifier)
        .set(boxB ? now.copyWith(b: box) : now.copyWith(a: box));
  }

  void _reset(BuildContext context, WidgetRef ref, SeekPaint previous) {
    final l10n = AppLocalizations.of(context);
    // The snack bar outlives the page: undo reads through the container.
    final container = ProviderScope.containerOf(context);
    final notifier = ref.read(seekPaintProvider.notifier);
    notifier.set(SeekPaint.defaults);
    showAppSnackBar(
      context,
      l10n.settingsSeekBarColourResetDone,
      actionLabel: l10n.settingsSeekBarColourUndo,
      // Only while nothing was changed since: a later edit is not undone.
      onAction: () {
        if (container.read(seekPaintProvider).isDefault) notifier.set(previous);
      },
    );
  }
}
