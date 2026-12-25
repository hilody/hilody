import 'seek_bar_options.dart';
import 'seek_bar_style.dart';
import 'seek_style_choice.dart';
import 'skin_seek_style.dart';

/// A style the seek bar draws: a built-in kind or a readable skin.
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
/// skin is Vạch (bars) as the main style and Thanh phẳng (flat) as the ★.
/// A null shown value means pending: the installed skins are still loading
/// and the choice names a skin, so nothing is drawn, no waveform is decoded
/// and no notice is shown yet.
class ResolvedSeekStyles {
  const ResolvedSeekStyles({
    required this.main,
    required this.fallback,
    required this.shownMain,
    required this.shownFallback,
    this.unreadableSkinMain,
    this.unreadableSkinFallback,
  });

  final SeekStyleChoice main;
  final SeekFallbackChoice fallback;
  final DrawnSeekStyle? shownMain;
  final DrawnSeekStyle? shownFallback;

  /// The stored skin that still exists but cannot be drawn (package unreadable
  /// or in the runtime decode-failure set, reported with
  /// [UnreadableReason.broken]); null when missing, readable, or not a skin.
  final InstalledSkinSeekStyle? unreadableSkinMain;
  final InstalledSkinSeekStyle? unreadableSkinFallback;

  /// The main style is a stored skin and its installed list still loads:
  /// Now Playing holds its band on this alone.
  bool get mainPending => shownMain == null;

  /// The ★ is a stored skin and its installed list still loads: only matters
  /// while a song has no waveform; never holds the band.
  bool get fallbackPending => shownFallback == null;

  @override
  bool operator ==(Object other) =>
      other is ResolvedSeekStyles &&
      other.main == main &&
      other.fallback == fallback &&
      other.shownMain == shownMain &&
      other.shownFallback == shownFallback &&
      other.unreadableSkinMain == unreadableSkinMain &&
      other.unreadableSkinFallback == unreadableSkinFallback;

  @override
  int get hashCode => Object.hash(
    main,
    fallback,
    shownMain,
    shownFallback,
    unreadableSkinMain,
    unreadableSkinFallback,
  );
}

const _vach = DrawnBuiltin(SeekBarStyle.bars);
const _flat = DrawnBuiltin(SeekBarStyle.flat);

/// Resolves the stored [main] and [fallback] against [installedSkins] (by
/// install id). A null map means the installed list is still loading (pending).
/// Skins matching [skinDecodeFailures] fall back and report
/// [UnreadableReason.broken] without mutating [installedSkins].
ResolvedSeekStyles resolveSeekStyle(
  SeekStyleChoice main,
  SeekFallbackChoice fallback, {
  Map<String, InstalledSkinSeekStyle>? installedSkins = const {},
  SkinDecodeFailures? skinDecodeFailures,
}) {
  DrawnSeekStyle? shownMain;
  InstalledSkinSeekStyle? unreadableSkinMain;
  switch (main) {
    case BuiltinSeekStyle(:final style):
      shownMain = DrawnBuiltin(style);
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
  InstalledSkinSeekStyle? unreadableSkinFallback;
  switch (fallback) {
    case BuiltinFallback(:final fallback):
      shownFallback = DrawnBuiltin(switch (fallback) {
        SeekBarFallback.squiggle => SeekBarStyle.squiggle,
        SeekBarFallback.strands => SeekBarStyle.strands,
        SeekBarFallback.flat => SeekBarStyle.flat,
      });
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
    unreadableSkinMain: unreadableSkinMain,
    unreadableSkinFallback: unreadableSkinFallback,
  );
}

/// Whether the waveform has to be decoded for [drawn]: the wave kinds, a
/// squiggle or strands style while its motion follows the music, a skin on
/// such a base, or a skin whose thumb or particles follow the music.
/// [squiggle] and [strands] are the options drawn with (origin and tuning
/// applied). Pending (null) needs nothing. A built-in flat bar never does.
/// Styles used as ★ never do either: callers do not ask for the ★, also not
/// when the bent bar draws it.
bool drawnNeedsWaveform(
  DrawnSeekStyle? drawn,
  SquiggleSeekOptions squiggle,
  StrandsSeekOptions strands,
) => switch (drawn) {
  null => false,
  DrawnBuiltin(:final style) => needsWaveform(style, squiggle, strands),
  DrawnSkin(:final skin) =>
    needsWaveform(skin.base, squiggle, strands) ||
        (skin.spec?.followsMusic ?? false),
};
