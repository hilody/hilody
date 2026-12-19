import 'plugin_seek_style.dart';
import 'seek_bar_options.dart';
import 'seek_bar_style.dart';
import 'seek_style_choice.dart';
import 'skin_seek_style.dart';

/// A style the seek bar draws: a built-in kind, a readable plugin, or a
/// readable skin.
sealed class DrawnSeekStyle {
  const DrawnSeekStyle();
}

final class DrawnBuiltin extends DrawnSeekStyle {
  const DrawnBuiltin(this.style);

  final SeekBarStyle style;

  @override
  bool operator ==(Object other) =>
      other is DrawnBuiltin && other.style == style;

  @override
  int get hashCode => Object.hash(DrawnBuiltin, style);
}

final class DrawnPlugin extends DrawnSeekStyle {
  const DrawnPlugin(this.plugin);

  final InstalledSeekStyle plugin;

  @override
  bool operator ==(Object other) =>
      other is DrawnPlugin && other.plugin == plugin;

  @override
  int get hashCode => Object.hash(DrawnPlugin, plugin);
}

final class DrawnSkin extends DrawnSeekStyle {
  const DrawnSkin(this.skin);

  final InstalledSkinSeekStyle skin;

  @override
  bool operator ==(Object other) => other is DrawnSkin && other.skin == skin;

  @override
  int get hashCode => Object.hash(DrawnSkin, skin);
}

/// What the stored choices come to at render time.
///
/// [main] and [fallback] are the stored choices, never rewritten. [shownMain]
/// and [shownFallback] are what is drawn and marked: a missing or unreadable
/// plugin is Vạch (bars) as the main style and Thanh phẳng (flat) as the ★.
/// A null shown value means pending: the installed plugins are still loading
/// and the choice names a plugin, so nothing is drawn, no waveform is decoded
/// and no notice is shown yet.
class ResolvedSeekStyles {
  const ResolvedSeekStyles({
    required this.main,
    required this.fallback,
    required this.shownMain,
    required this.shownFallback,
    this.unreadableMain,
    this.unreadableFallback,
    this.unreadableSkinMain,
    this.unreadableSkinFallback,
  });

  final SeekStyleChoice main;
  final SeekFallbackChoice fallback;
  final DrawnSeekStyle? shownMain;
  final DrawnSeekStyle? shownFallback;

  /// The stored plugin that still exists but cannot be drawn (for the broken
  /// card and the notice); null when it is missing, readable or built-in.
  final InstalledSeekStyle? unreadableMain;
  final InstalledSeekStyle? unreadableFallback;

  /// The stored skin that still exists but cannot be drawn (package unreadable
  /// or in the runtime decode-failure set, reported with
  /// [UnreadableReason.broken]); null when missing, readable, or not a skin.
  final InstalledSkinSeekStyle? unreadableSkinMain;
  final InstalledSkinSeekStyle? unreadableSkinFallback;

  /// The main style is a stored plugin or skin and its installed list still
  /// loads: Now Playing holds its band on this alone.
  bool get mainPending => shownMain == null;

  /// The ★ is a stored plugin or skin and its installed list still loads: only
  /// matters while a song has no waveform; never holds the band.
  bool get fallbackPending => shownFallback == null;

  @override
  bool operator ==(Object other) =>
      other is ResolvedSeekStyles &&
      other.main == main &&
      other.fallback == fallback &&
      other.shownMain == shownMain &&
      other.shownFallback == shownFallback &&
      other.unreadableMain == unreadableMain &&
      other.unreadableFallback == unreadableFallback &&
      other.unreadableSkinMain == unreadableSkinMain &&
      other.unreadableSkinFallback == unreadableSkinFallback;

  @override
  int get hashCode => Object.hash(
    main,
    fallback,
    shownMain,
    shownFallback,
    unreadableMain,
    unreadableFallback,
    unreadableSkinMain,
    unreadableSkinFallback,
  );
}

const _vach = DrawnBuiltin(SeekBarStyle.bars);
const _flat = DrawnBuiltin(SeekBarStyle.flat);

/// Resolves the stored [main] and [fallback] against [installed] plugins and
/// [installedSkins] (by install id). A null map means that installed list is
/// still loading (pending). Skins matching [skinDecodeFailures] fall back and
/// report [UnreadableReason.broken] without mutating [installedSkins].
ResolvedSeekStyles resolveSeekStyle(
  SeekStyleChoice main,
  SeekFallbackChoice fallback,
  Map<String, InstalledSeekStyle>? installed, {
  Map<String, InstalledSkinSeekStyle>? installedSkins = const {},
  SkinDecodeFailures? skinDecodeFailures,
}) {
  DrawnSeekStyle? shownMain;
  InstalledSeekStyle? unreadableMain;
  InstalledSkinSeekStyle? unreadableSkinMain;
  switch (main) {
    case BuiltinSeekStyle(:final style):
      shownMain = DrawnBuiltin(style);
    case PluginSeekStyle(:final installId):
      if (installed == null) {
        shownMain = null;
      } else {
        final plugin = installed[installId];
        if (plugin != null && plugin.isReadable) {
          shownMain = DrawnPlugin(plugin);
        } else {
          shownMain = _vach;
          unreadableMain = plugin;
        }
      }
    case SkinSeekStyle(:final installId):
      if (installedSkins == null) {
        shownMain = null;
      } else {
        final skin = installedSkins[installId]?.applyingFailures(
          skinDecodeFailures,
        );
        if (skin != null && skin.isReadable) {
          shownMain = DrawnSkin(skin);
        } else {
          shownMain = _vach;
          unreadableSkinMain = skin;
        }
      }
  }
  DrawnSeekStyle? shownFallback;
  InstalledSeekStyle? unreadableFallback;
  InstalledSkinSeekStyle? unreadableSkinFallback;
  switch (fallback) {
    case BuiltinFallback(:final fallback):
      shownFallback = DrawnBuiltin(switch (fallback) {
        SeekBarFallback.squiggle => SeekBarStyle.squiggle,
        SeekBarFallback.strands => SeekBarStyle.strands,
        SeekBarFallback.flat => SeekBarStyle.flat,
      });
    case PluginFallback(:final installId):
      if (installed == null) {
        shownFallback = null;
      } else {
        final plugin = installed[installId];
        if (plugin != null && plugin.isReadable && plugin.canBeFallback) {
          shownFallback = DrawnPlugin(plugin);
        } else {
          shownFallback = _flat;
          // An unreadable plugin is reported; a readable one on a wave base
          // is simply not eligible.
          if (plugin != null && !plugin.isReadable) unreadableFallback = plugin;
        }
      }
    case SkinFallback(:final installId):
      if (installedSkins == null) {
        shownFallback = null;
      } else {
        final skin = installedSkins[installId]?.applyingFailures(
          skinDecodeFailures,
        );
        if (skin != null && skin.isReadable && skin.canBeFallback) {
          shownFallback = DrawnSkin(skin);
        } else {
          shownFallback = _flat;
          // An unreadable skin is reported; a readable one on a wave base
          // is simply not eligible.
          if (skin != null && !skin.isReadable) unreadableSkinFallback = skin;
        }
      }
  }
  return ResolvedSeekStyles(
    main: main,
    fallback: fallback,
    shownMain: shownMain,
    shownFallback: shownFallback,
    unreadableMain: unreadableMain,
    unreadableFallback: unreadableFallback,
    unreadableSkinMain: unreadableSkinMain,
    unreadableSkinFallback: unreadableSkinFallback,
  );
}

/// Whether the waveform has to be decoded for [drawn]: the wave kinds, a
/// squiggle or strands style while its motion follows the music, or a plugin
/// or skin on such a base. [squiggle] and [strands] are the options drawn with
/// (origin and tuning applied). Pending (null) needs nothing. A flat bar never
/// does. Styles used as ★ never do either: callers do not ask for the ★.
bool drawnNeedsWaveform(
  DrawnSeekStyle? drawn,
  SquiggleSeekOptions squiggle,
  StrandsSeekOptions strands,
) => switch (drawn) {
  null => false,
  DrawnBuiltin(:final style) => needsWaveform(style, squiggle, strands),
  DrawnPlugin(:final plugin) => needsWaveform(plugin.base, squiggle, strands),
  DrawnSkin(:final skin) => needsWaveform(skin.base, squiggle, strands),
};
