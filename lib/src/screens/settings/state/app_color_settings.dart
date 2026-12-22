import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart' show hilodySeedArgb;
import 'package:material_ui/material_ui.dart' show Brightness, Color, immutable;

import '../../../platform/domain/setting.dart';
import '../../../platform/domain/system_accent.dart';
import '../../../platform/state/app_wallpaper_seed.dart';
import '../../../platform/state/settings_providers.dart';
import '../../../playback/state/app_cover_seed.dart';

/// Where the app colour comes from.
enum AppColorKind { cover, wallpaper, custom }

/// The chosen source and the custom colours, which are kept while another
/// source is in use.
@immutable
class AppColorConfig {
  const AppColorConfig({
    this.kind = AppColorKind.cover,
    this.customLight,
    this.customDark,
    this.separateDark = false,
    this._lastImage = AppColorKind.cover,
  });

  /// Throws [FormatException] on a field it does not understand.
  factory AppColorConfig.fromJson(Object? json) {
    if (json is! Map) throw FormatException('Not a colour source: $json');
    int? argb(String key) =>
        json[key] == null ? null : decodeOpaqueArgb(json[key]);
    final separateDark = json['separateDark'] ?? false;
    if (separateDark is! bool) {
      throw FormatException('Not a switch value: $separateDark');
    }
    return AppColorConfig(
      kind: enumByName(AppColorKind.values, json['kind']),
      customLight: argb('customLight'),
      customDark: argb('customDark'),
      separateDark: separateDark,
      // Added later and only a memory: missing or unreadable is the cover.
      lastImage: json['lastImage'] == AppColorKind.wallpaper.name
          ? AppColorKind.wallpaper
          : AppColorKind.cover,
    );
  }

  final AppColorKind kind;

  /// Opaque ARGB; null = never picked.
  final int? customLight;
  final int? customDark;

  /// The dark theme has its own custom colour; else it follows the light one.
  final bool separateDark;

  final AppColorKind _lastImage;

  /// The image source in use, or the one to go back to from custom.
  AppColorKind get imageKind => kind == AppColorKind.custom ? _lastImage : kind;

  int get effectiveLightArgb => customLight ?? hilodySeedArgb;
  int get effectiveDarkArgb =>
      separateDark ? customDark ?? effectiveLightArgb : effectiveLightArgb;

  AppColorConfig copyWith({
    AppColorKind? kind,
    int? customLight,
    int? customDark,
    bool? separateDark,
  }) => AppColorConfig(
    kind: kind ?? this.kind,
    customLight: customLight ?? this.customLight,
    customDark: customDark ?? this.customDark,
    separateDark: separateDark ?? this.separateDark,
    lastImage: imageKind,
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'customLight': customLight,
    'customDark': customDark,
    'separateDark': separateDark,
    'lastImage': imageKind.name,
  };

  @override
  bool operator ==(Object other) =>
      other is AppColorConfig &&
      other.kind == kind &&
      other.customLight == customLight &&
      other.customDark == customDark &&
      other.separateDark == separateDark &&
      other.imageKind == imageKind;

  @override
  int get hashCode =>
      Object.hash(kind, customLight, customDark, separateDark, imageKind);
}

/// Settings key `app.color_source`, default: the playing cover.
final Setting<AppColorConfig> appColorConfigSetting = Setting(
  'app.color_source',
  const AppColorConfig(),
  decode: AppColorConfig.fromJson,
  encode: (v) => v.toJson(),
);

final appColorConfigProvider =
    NotifierProvider<AppColorConfigNotifier, AppColorConfig>(
      AppColorConfigNotifier.new,
    );

/// Every change starts from the current [state], so one made after an await
/// (a colour dialog) never writes back an older config.
class AppColorConfigNotifier extends SettingNotifier<AppColorConfig> {
  AppColorConfigNotifier() : super(appColorConfigSetting);

  Future<void> selectCover() => set(state.copyWith(kind: AppColorKind.cover));

  Future<void> selectWallpaper() =>
      set(state.copyWith(kind: AppColorKind.wallpaper));

  /// The first time, the custom colour starts as [fallbackSeedArgb] (the seed
  /// in use), so the theme does not jump; later the last custom colour is back.
  Future<void> selectCustom(int fallbackSeedArgb) => set(
    state.copyWith(
      kind: AppColorKind.custom,
      customLight: state.customLight ?? normalizeOpaqueArgb(fallbackSeedArgb),
    ),
  );

  Future<void> setCustomLight(int argb) => set(
    state.copyWith(
      kind: AppColorKind.custom,
      customLight: normalizeOpaqueArgb(argb),
    ),
  );

  Future<void> setCustomDark(int argb) => set(
    state.copyWith(
      kind: AppColorKind.custom,
      separateDark: true,
      customDark: normalizeOpaqueArgb(argb),
    ),
  );

  /// Off keeps the dark colour, so on again brings it back.
  Future<void> setSeparateDark(bool on) => set(
    state.copyWith(
      separateDark: on,
      customDark: on ? state.customDark ?? state.effectiveLightArgb : null,
    ),
  );
}

/// The seed the app theme is built from: the one place that decides it.
///
/// Reads only the settings store, so the first frame has the last colour and
/// the root never opens a platform channel, D-Bus or the player while it
/// builds. Only the source in use is watched: a track change does not touch
/// the theme on wallpaper or custom.
final resolvedAppSeedProvider = Provider.autoDispose.family<Color, Brightness>((
  ref,
  brightness,
) {
  final config = ref.watch(appColorConfigProvider);
  return Color(switch (config.kind) {
    AppColorKind.cover => ref.watch(appCoverSeedProvider) ?? hilodySeedArgb,
    AppColorKind.wallpaper =>
      ref.watch(appWallpaperSeedProvider) ?? hilodySeedArgb,
    AppColorKind.custom => switch (brightness) {
      Brightness.light => config.effectiveLightArgb,
      Brightness.dark => config.effectiveDarkArgb,
    },
  });
});
