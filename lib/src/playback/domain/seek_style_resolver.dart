import 'plugin_seek_style.dart';
import 'seek_bar_options.dart';
import 'seek_bar_style.dart';
import 'seek_style_choice.dart';

/// A style the seek bar draws: a built-in kind or a readable plugin.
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
  });

  final SeekStyleChoice main;
  final SeekFallbackChoice fallback;
  final DrawnSeekStyle? shownMain;
  final DrawnSeekStyle? shownFallback;

  /// The stored plugin that still exists but cannot be drawn (for the broken
  /// card and the notice); null when it is missing, readable or built-in.
  final InstalledSeekStyle? unreadableMain;
  final InstalledSeekStyle? unreadableFallback;

  /// The main style is a stored plugin and the installed plugins still load:
  /// Now Playing holds its band on this alone.
  bool get mainPending => shownMain == null;

  /// The ★ is a stored plugin and the plugins still load: only matters while
  /// a song has no waveform; never holds the band.
  bool get fallbackPending => shownFallback == null;

  @override
  bool operator ==(Object other) =>
      other is ResolvedSeekStyles &&
      other.main == main &&
      other.fallback == fallback &&
      other.shownMain == shownMain &&
      other.shownFallback == shownFallback &&
      other.unreadableMain == unreadableMain &&
      other.unreadableFallback == unreadableFallback;

  @override
  int get hashCode => Object.hash(
    main,
    fallback,
    shownMain,
    shownFallback,
    unreadableMain,
    unreadableFallback,
  );
}

const _vach = DrawnBuiltin(SeekBarStyle.bars);
const _flat = DrawnBuiltin(SeekBarStyle.flat);

/// Resolves the stored [main] and [fallback] against [installed] (by install
/// id). [installed] null means the installed plugins are still loading.
ResolvedSeekStyles resolveSeekStyle(
  SeekStyleChoice main,
  SeekFallbackChoice fallback,
  Map<String, InstalledSeekStyle>? installed,
) {
  DrawnSeekStyle? shownMain;
  InstalledSeekStyle? unreadableMain;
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
  }
  DrawnSeekStyle? shownFallback;
  InstalledSeekStyle? unreadableFallback;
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
  }
  return ResolvedSeekStyles(
    main: main,
    fallback: fallback,
    shownMain: shownMain,
    shownFallback: shownFallback,
    unreadableMain: unreadableMain,
    unreadableFallback: unreadableFallback,
  );
}

/// Whether the waveform has to be decoded for [drawn]: the wave kinds, a
/// squiggle while its motion follows the music, a plugin on such a base.
/// [squiggle] are the options the squiggle is drawn with (a plugin's origin
/// and tuning for a plugin base). Pending (null) needs nothing. A flat bar
/// never does. The squiggle used as ★ never does either: callers do not ask
/// for the ★.
bool drawnNeedsWaveform(
  DrawnSeekStyle? drawn,
  SquiggleSeekOptions squiggle,
  StrandsSeekOptions strands,
) => switch (drawn) {
  null => false,
  DrawnBuiltin(:final style) => needsWaveform(style, squiggle, strands),
  DrawnPlugin(:final plugin) => needsWaveform(plugin.base, squiggle, strands),
};
