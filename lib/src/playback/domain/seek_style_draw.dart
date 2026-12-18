import 'plugin_seek_style.dart';
import 'plugin_style_origin.dart';
import 'seek_bar_options.dart';
import 'seek_bar_style.dart';
import 'seek_style_resolver.dart';
import 'seek_style_tuning.dart';
import 'skin_seek_style.dart';

/// Where the colours of a plugin style come from (the three rows of the
/// colour rule): the plugin's own `#hex` colours, the page's colours because
/// the user chose "Màu của tôi", or the page's colours because the plugin has
/// none of its own. A built-in style is always [page].
enum SeekColourSource { plugin, mine, page }

/// One style as it is drawn: the resolved [drawn] style with the options of
/// its base (a plugin's origin, the user's changes and the locks applied) and
/// where its colours come from.
///
/// Only the options of [base] are meaningful; the other two stay at their
/// defaults, so a change of an unrelated style's tuning never makes two
/// values differ.
class SeekStyleDraw {
  const SeekStyleDraw({
    required this.drawn,
    required this.base,
    this.wave = WaveSeekOptions.defaults,
    this.squiggle = SquiggleSeekOptions.defaults,
    this.strands = StrandsSeekOptions.defaults,
    this.flat = FlatSeekOptions.defaults,
    this.source = SeekColourSource.page,
  });

  final DrawnSeekStyle drawn;

  /// The built-in style the bar is drawn on.
  final SeekBarStyle base;
  final WaveSeekOptions wave;
  final SquiggleSeekOptions squiggle;
  final StrandsSeekOptions strands;
  final FlatSeekOptions flat;
  final SeekColourSource source;

  /// The plugin being drawn, or null for a built-in or skin style.
  InstalledSeekStyle? get plugin => switch (drawn) {
    DrawnPlugin(:final plugin) => plugin,
    DrawnBuiltin() || DrawnSkin() => null,
  };

  /// The skin being drawn, or null for a built-in or plugin style.
  InstalledSkinSeekStyle? get skin => switch (drawn) {
    DrawnSkin(:final skin) => skin,
    DrawnBuiltin() || DrawnPlugin() => null,
  };

  /// Whether the bar draws the track's waveform (a decoder has to run).
  bool get needsWaveform => drawnNeedsWaveform(drawn, squiggle, strands);

  @override
  bool operator ==(Object other) =>
      other is SeekStyleDraw &&
      other.drawn == drawn &&
      other.base == base &&
      other.wave == wave &&
      other.squiggle == squiggle &&
      other.strands == strands &&
      other.flat == flat &&
      other.source == source;

  @override
  int get hashCode =>
      Object.hash(drawn, base, wave, squiggle, strands, flat, source);
}

/// The options and colour source of [drawn] under [tuning].
SeekStyleDraw seekStyleDrawOf(DrawnSeekStyle drawn, SeekStyleTuning tuning) {
  switch (drawn) {
    case DrawnBuiltin(:final style):
      return SeekStyleDraw(
        drawn: drawn,
        base: style,
        wave: waveSeekBarStyles.contains(style)
            ? tuning.waveOptions(style.name)
            : WaveSeekOptions.defaults,
        squiggle: style == SeekBarStyle.squiggle
            ? tuning.squiggleOptions(style.name)
            : SquiggleSeekOptions.defaults,
        strands: style == SeekBarStyle.strands
            ? tuning.strandsOptions(style.name)
            : StrandsSeekOptions.defaults,
        flat: style == SeekBarStyle.flat
            ? tuning.flatOptions(style.name)
            : FlatSeekOptions.defaults,
      );
    case DrawnPlugin(:final plugin):
      final spec = plugin.spec!;
      final origin = pluginOrigin(spec);
      final base = origin.base;
      final id = plugin.installId;
      return SeekStyleDraw(
        drawn: drawn,
        base: base,
        wave: waveSeekBarStyles.contains(base)
            ? origin.waveOptions(tuning, id)
            : WaveSeekOptions.defaults,
        squiggle: base == SeekBarStyle.squiggle
            ? origin.squiggleOptions(tuning, id)
            : SquiggleSeekOptions.defaults,
        strands: base == SeekBarStyle.strands
            ? origin.strandsOptions(tuning, id)
            : StrandsSeekOptions.defaults,
        flat: base == SeekBarStyle.flat
            ? origin.flatOptions(tuning, id)
            : FlatSeekOptions.defaults,
        source: !origin.ownColours
            ? SeekColourSource.page
            : origin.usesMyColour(tuning, id)
            ? SeekColourSource.mine
            : SeekColourSource.plugin,
      );
    case DrawnSkin(:final skin):
      final spec = skin.spec!;
      final origin = pluginOrigin(spec);
      final base = origin.base;
      final id = skin.installId;
      return SeekStyleDraw(
        drawn: drawn,
        base: base,
        wave: waveSeekBarStyles.contains(base)
            ? origin.waveOptions(tuning, id, skin: true)
            : WaveSeekOptions.defaults,
        squiggle: base == SeekBarStyle.squiggle
            ? origin.squiggleOptions(tuning, id, skin: true)
            : SquiggleSeekOptions.defaults,
        strands: base == SeekBarStyle.strands
            ? origin.strandsOptions(tuning, id, skin: true)
            : StrandsSeekOptions.defaults,
        flat: base == SeekBarStyle.flat
            ? origin.flatOptions(tuning, id, skin: true)
            : FlatSeekOptions.defaults,
        source: !origin.ownColours
            ? SeekColourSource.page
            : origin.usesMyColour(tuning, id, skin: true)
            ? SeekColourSource.mine
            : SeekColourSource.plugin,
      );
  }
}
