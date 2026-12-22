import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../theme/hilody_theme.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../k_modal_title.dart';
import '../k_row_edges.dart';
import '../k_segmented.dart';
import '../picker_frame.dart';
import 'k_color_choice.dart';
import 'k_color_field.dart';
import 'k_color_field_pair.dart';
import 'k_color_source_labels.dart';
import 'k_color_source_previews.dart';
import 'k_hex_color_field.dart';
import 'k_switch_row.dart';
import 'preview_card.dart';

export 'k_color_source_labels.dart';
export 'show_k_color_source_picker.dart';

/// Picks where the app colour comes from: an image (cards for the cover and
/// the system wallpaper) or custom colours (light and dark, linked unless
/// [separateDark]). Holds no state: the caller passes the current values.
class KColorSourcePicker extends StatelessWidget {
  const KColorSourcePicker({
    super.key,
    required this.labels,
    required this.source,
    required this.onSource,
    required this.cover,
    required this.coverCaption,
    required this.coverSeed,
    required this.wallpaperCaption,
    required this.wallpaperSeed,
    required this.light,
    required this.dark,
    required this.separateDark,
    required this.onPickLight,
    required this.onPickDark,
    required this.onSeparateDark,
    this.imageSource = KColorSource.cover,
    this.compact = false,
  });

  final KColorSourceLabels labels;
  final KColorSource source;
  final ValueChanged<KColorSource> onSource;

  /// Where the "From an image" tab goes back to: the last image source. The
  /// cover when that is the wallpaper and it has no colour now.
  final KColorSource imageSource;

  /// The playing cover (see [KColorCoverPreview.cover]); null shows the logo.
  final Widget? cover;
  final String coverCaption;
  final Color coverSeed;

  /// What the wallpaper card says; the reason when [wallpaperSeed] is null.
  final String? wallpaperCaption;

  /// Null: the system gives no colour, so the card is off.
  final Color? wallpaperSeed;

  /// The picked colours, before toning. [dark] is only used with
  /// [separateDark].
  final Color light;
  final Color dark;
  final bool separateDark;
  final VoidCallback onPickLight;
  final VoidCallback onPickDark;
  final ValueChanged<bool> onSeparateDark;

  /// In an anchored panel: the small title, without a close button.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sheet = kHostIsSheet(context);
    final custom = source == KColorSource.custom;
    final side = sheet ? KSpace.x6 : KSpace.x4;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(side, KSpace.x4, side, KSpace.x4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          kModalTitleRow(
            context,
            Text(
              labels.title,
              style: pickerTitleStyle(theme.textTheme, compact: compact),
            ),
            compact: compact,
          ),
          const KGap(KSpace.x2),
          Text(labels.caption, style: pickerCaptionStyle(theme)),
          const KGap(KSpace.x3),
          KSegmented<bool>(
            semanticLabel: labels.sourceGroup,
            trackColor: sheet
                ? null
                : theme.colorScheme.surfaceContainerHighest,
            value: custom,
            segments: [
              KSegment(value: false, label: labels.image),
              KSegment(value: true, label: labels.custom),
            ],
            onChanged: (value) {
              if (value == custom) return;
              onSource(
                value
                    ? KColorSource.custom
                    : imageSource == KColorSource.wallpaper &&
                          wallpaperSeed != null
                    ? KColorSource.wallpaper
                    : KColorSource.cover,
              );
            },
          ),
          const KGap(KSpace.x4),
          if (custom) ..._custom(theme, sheet) else ..._image(theme, sheet),
        ],
      ),
    );
  }

  List<Widget> _image(ThemeData theme, bool sheet) => [
    Semantics(
      container: true,
      explicitChildNodes: true,
      label: labels.imageGroup,
      child: KPreviewCardGroup<KColorSource>(
        compact: !sheet,
        selected: source,
        onChanged: onSource,
        options: [
          KPreviewOption(
            value: KColorSource.cover,
            title: labels.cover,
            caption: coverCaption,
            fullPicture: true,
            preview: KColorCoverPreview(cover: cover, seed: coverSeed),
          ),
          KPreviewOption(
            value: KColorSource.wallpaper,
            title: labels.wallpaper,
            caption: wallpaperCaption,
            fullPicture: true,
            enabled: wallpaperSeed != null,
            preview: KColorWallpaperPreview(seed: wallpaperSeed),
          ),
        ],
      ),
    ),
    const KGap(KSpace.x3),
    Text(labels.imageNote, style: pickerCaptionStyle(theme)),
  ];

  List<Widget> _custom(ThemeData theme, bool sheet) {
    KColorField field(
      String label,
      Color color,
      Brightness brightness,
      VoidCallback onTap, {
      bool follows = false,
    }) => KColorField(
      label: label,
      value: follows ? const KColorChoice.app() : KColorChoice.custom(color),
      shown: hilodyColorScheme(color, brightness).primary,
      source: follows ? labels.followsLight : hexCodeOf(color),
      onTap: onTap,
    );
    return [
      KColorFieldPair(
        icon: separateDark ? null : KIcons.colorLink,
        first: field(labels.light, light, Brightness.light, onPickLight),
        second: separateDark
            ? field(labels.dark, dark, Brightness.dark, onPickDark)
            : field(
                labels.dark,
                light,
                Brightness.dark,
                onPickLight,
                follows: true,
              ),
      ),
      KSwitchRow(
        title: Text(labels.separateDark),
        value: separateDark,
        onChanged: onSeparateDark,
        horizontalPadding: 0,
        dense: !sheet,
        inline: sheet,
      ),
      const KGap(KSpace.x2),
      Text(labels.customNote, style: pickerCaptionStyle(theme)),
    ];
  }
}
