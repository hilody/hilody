import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../media/domain/track_info.dart';
import '../../../../platform/domain/system_accent.dart';
import '../../../../platform/state/app_wallpaper_seed.dart';
import '../../../../platform/state/system_accent_provider.dart';
import '../../../../playback/state/app_cover_seed.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/player_ready.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/track_cover.dart';
import '../../state/app_color_settings.dart';
import 'app_color_labels.dart';
import 'colour_suggestions.dart';
import 'seek_bar_colour_labels.dart' show appColourPickerLabels;

/// The "Color" row: where the app colour comes from, a swatch of it, and the
/// picker that changes it.
class AppColorRow extends ConsumerStatefulWidget {
  const AppColorRow({super.key});

  @override
  ConsumerState<AppColorRow> createState() => _AppColorRowState();
}

class _AppColorRowState extends ConsumerState<AppColorRow> {
  final _anchor = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final config = ref.watch(appColorConfigProvider);
    return SetupValueRow(
      anchorKey: _anchor,
      icon: KIcons.colorSource,
      title: Text(l10n.settingsAppearanceColor),
      value: Text(switch (config.kind) {
        AppColorKind.cover => l10n.settingsAppearanceColorFromCover,
        AppColorKind.wallpaper => l10n.settingsAppearanceColorFromWallpaper,
        AppColorKind.custom => l10n.settingsAppearanceColorCustom,
      }),
      trailing: _swatch(Theme.of(context).colorScheme, config),
      onTap: () => showKColorSourcePicker(
        context,
        anchor: _anchor,
        builder: (_, {required compact}) => _AppColorPicker(compact: compact),
      ),
    );
  }

  Widget _swatch(ColorScheme scheme, AppColorConfig config) {
    if (config.kind != AppColorKind.custom) {
      return KColorSwatch.diagonal(scheme.primary, scheme.tertiary);
    }
    if (!config.separateDark) return KColorSwatch.solid(scheme.primary);
    return KColorSwatch.split(
      _toned(Color(config.effectiveLightArgb), Brightness.light),
      _toned(Color(config.effectiveDarkArgb), Brightness.dark),
    );
  }
}

/// The colour a theme of [brightness] uses for a picked one.
Color _toned(Color color, Brightness brightness) =>
    hilodyColorScheme(color, brightness).primary;

class _AppColorPicker extends ConsumerWidget {
  const _AppColorPicker({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final config = ref.watch(appColorConfigProvider);
    final notifier = ref.read(appColorConfigProvider.notifier);
    final (:id, :track) = _playing(ref);
    final art = track == null ? null : TrackArt.of(track);
    final accent = ref.watch(systemAccentProvider);
    final wallpaper = switch (accent) {
      SystemAccentAvailable(:final argb) => argb,
      // Not answered yet: the colour in use, when there is one.
      SystemAccentPending() => ref.watch(appWallpaperSeedProvider),
      SystemAccentUnavailable() => null,
    };
    return KColorSourcePicker(
      compact: compact,
      labels: appColourSourceLabels(l10n),
      source: switch (config.kind) {
        AppColorKind.cover => KColorSource.cover,
        AppColorKind.wallpaper => KColorSource.wallpaper,
        AppColorKind.custom => KColorSource.custom,
      },
      imageSource: config.imageKind == AppColorKind.wallpaper
          ? KColorSource.wallpaper
          : KColorSource.cover,
      onSource: (source) => switch (source) {
        KColorSource.cover => notifier.selectCover(),
        KColorSource.wallpaper => notifier.selectWallpaper(),
        // Starts from the seed in use, so the theme does not jump.
        KColorSource.custom => notifier.selectCustom(
          ref
              .read(resolvedAppSeedProvider(Theme.of(context).brightness))
              .toARGB32(),
        ),
      },
      cover: art == null || (art.coverKey == null && art.remote == null)
          ? null
          : TrackCover(
              art: art,
              size: CoverSize.thumb,
              dimension: 160,
              radius: BorderRadius.zero,
            ),
      coverCaption: id == null
          ? l10n.settingsAppearanceColorNoTrack
          : track?.title,
      coverSeed: Color(ref.watch(appCoverSeedProvider) ?? hilodySeedArgb),
      // iOS never gives apps a wallpaper colour; elsewhere a newer system can.
      showWallpaper: defaultTargetPlatform != TargetPlatform.iOS,
      wallpaperSeed: wallpaper == null ? null : Color(wallpaper),
      wallpaperCaption: appWallpaperCaption(
        l10n,
        accent,
        hasColour: wallpaper != null,
      ),
      light: Color(config.effectiveLightArgb),
      dark: Color(config.effectiveDarkArgb),
      separateDark: config.separateDark,
      onPickLight: () => _pick(context, ref, Brightness.light),
      onPickDark: () => _pick(context, ref, Brightness.dark),
      onSeparateDark: notifier.setSeparateDark,
    );
  }

  /// The playing track, its info null while it loads. No id until the player
  /// is ready: reading it earlier would create the player during a build.
  ({TrackId? id, TrackInfo? track}) _playing(WidgetRef ref) {
    if (!ref.watch(playerReadyProvider)) return (id: null, track: null);
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    return (
      id: id,
      track: id == null ? null : ref.watch(trackInfoProvider(id)).value,
    );
  }

  /// The colour dialog for one box; linked boxes share the light colour.
  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    Brightness target,
  ) async {
    final l10n = AppLocalizations.of(context);
    final config = ref.read(appColorConfigProvider);
    // Taken before the wait: the picker may be gone when the answer comes.
    final notifier = ref.read(appColorConfigProvider.notifier);
    final dark = target == Brightness.dark;
    // A linked colour is shown as the theme in use draws it. Read now: the
    // picker's context may be gone while the dialog is open.
    final shownIn = config.separateDark ? target : Theme.of(context).brightness;
    final choice = await showKColorPicker(
      context,
      title: !config.separateDark
          ? l10n.settingsAppearanceColor
          : dark
          ? l10n.settingsAppearanceColorDialogDark
          : l10n.settingsAppearanceColorDialogLight,
      initial: Color(
        dark ? config.effectiveDarkArgb : config.effectiveLightArgb,
      ),
      suggestions: playingCoverSuggestions(ref),
      wallpaperColor: systemAccentColor(ref.read(systemAccentProvider)),
      toned: (c) => _toned(c, shownIn),
      labels: appColourPickerLabels(l10n),
    );
    if (choice case KColorChoiceCustom(:final color)) {
      final argb = color.toARGB32();
      await (dark
          ? notifier.setCustomDark(argb)
          : notifier.setCustomLight(argb));
    }
  }
}
