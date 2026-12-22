import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../theme/hilody_theme.dart';
import '../../tokens/k_shape.dart';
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
import 'setup_row_frame.dart';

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
    this.showWallpaper = true,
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

  /// Null while the playing track's name is not known yet.
  final String? coverCaption;
  final Color coverSeed;

  /// False on a system that never has a wallpaper colour: no card for it.
  final bool showWallpaper;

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
    return SingleChildScrollView(
      // Each part sets its own side inset: the switch row reaches further out,
      // so its tint and ring keep off the words.
      padding: const EdgeInsets.symmetric(vertical: KSpace.x4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _inset(
            Column(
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
              ],
            ),
          ),
          if (custom)
            ..._custom(theme, sheet)
          else
            ..._image(theme, sheet).map(_inset),
        ],
      ),
    );
  }

  static Widget _inset(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
    child: child,
  );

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
          if (showWallpaper)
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
      _inset(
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
      ),
      const KGap(KSpace.x2),
      _switch(sheet),
      const KGap(KSpace.x2),
      _inset(Text(labels.customNote, style: pickerCaptionStyle(theme))),
    ];
  }

  /// In a sheet the row is as wide as the sheet, with a square tint; in a panel
  /// or dialog its tint and keyboard ring are rounded and inset.
  Widget _switch(bool sheet) {
    final row = KSwitchRow(
      title: Text(labels.separateDark),
      value: separateDark,
      onChanged: onSeparateDark,
      horizontalPadding: sheet ? KSpace.x4 : KSpace.x2,
      dense: !sheet,
      inline: sheet,
    );
    if (sheet) return row;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
      child: ClipRRect(
        borderRadius: KRadius.lg,
        child: SetupRowSlot(first: true, last: true, child: row),
      ),
    );
  }
}
