import 'package:material_ui/material_ui.dart';

import '../../layout/drawn_text_style.dart';
import '../../layout/large_text.dart';
import '../../tokens/k_space.dart';
import 'k_action_tile.dart';

/// The row of [KActionTile]s: equal widths, [KSpace.x2] apart, and the one
/// place that decides whether their captions show.
///
/// **All or none.** Captions show on every tile or on none, so the glyphs
/// never sit at two heights. They are hidden from 200 % text, or when any
/// caption in [captions] does not fit a tile: in width (the tile minus
/// [KActionTile.captionAir] at each side) or in height (glyph, gap, the
/// caption's line and [KActionTile.captionAir] above and below inside
/// [KActionTile.height]). A hidden caption is never cut with an ellipsis.
///
/// [captions] lists every text any tile can show **in this run**, the widest
/// value of a ticking one included, so the decision does not flip while the
/// value counts down. The row measures, in the style `Text` really draws
/// (system bold text and spacing overrides included), again only when
/// [captions], that style, the scale or the locale change, never on a tick, and the tiles rebuild only
/// when the decision flips. The tiles are the [tiles]; each reads the decision
/// itself, so the screen never reads a width.
class KActionTileRow extends StatefulWidget {
  const KActionTileRow({super.key, required this.tiles, required this.captions})
    : assert(tiles.length > 0, 'a row needs a tile');

  final List<Widget> tiles;
  final List<String> captions;

  /// Whether the tiles under [context] show their captions: the row's
  /// decision, or true outside a row. Rebuilds the caller when it flips.
  static bool captionsShown(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CaptionsScope>()?.shown ??
      true;

  @override
  State<KActionTileRow> createState() => _KActionTileRowState();
}

class _CaptionsScope extends InheritedWidget {
  const _CaptionsScope({required this.shown, required super.child});

  final bool shown;

  @override
  bool updateShouldNotify(_CaptionsScope old) => shown != old.shown;
}

/// Width of the widest caption and height of one caption line.
typedef _Extent = ({double width, double height});

class _KActionTileRowState extends State<KActionTileRow> {
  // Measuring runs only when one of these changes.
  List<String>? _keyCaptions;
  TextStyle? _keyStyle;
  TextScaler? _keyScaler;
  TextDirection? _keyDirection;
  Locale? _keyLocale;
  _Extent _extent = (width: 0, height: 0);

  _Extent _measure(
    List<String> captions,
    TextStyle style,
    TextScaler scaler,
    TextDirection direction,
    Locale? locale,
  ) {
    if (_keyCaptions != null &&
        _sameStrings(_keyCaptions!, captions) &&
        _keyStyle == style &&
        _keyScaler == scaler &&
        _keyDirection == direction &&
        _keyLocale == locale) {
      return _extent;
    }
    var width = 0.0;
    var height = 0.0;
    for (final text in [...captions, if (captions.isEmpty) ' ']) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        locale: locale,
        maxLines: 1,
      );
      try {
        painter.layout();
        if (painter.width > width) width = painter.width;
        if (painter.height > height) height = painter.height;
      } finally {
        painter.dispose();
      }
    }
    _keyCaptions = List.of(captions);
    _keyStyle = style;
    _keyScaler = scaler;
    _keyDirection = direction;
    _keyLocale = locale;
    return _extent = (width: width, height: height);
  }

  static bool _sameStrings(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // Floating-point slack of the fit tests (a tile built to the exact size).
  static const double _slack = 0.001;

  @override
  Widget build(BuildContext context) {
    final large = isLargeText(context);
    final extent = large
        ? _extent
        : _measure(
            widget.captions,
            drawnTextStyle(context, KActionTile.captionStyle(context)),
            MediaQuery.textScalerOf(context),
            Directionality.of(context),
            Localizations.maybeLocaleOf(context),
          );
    final tiles = widget.tiles;
    final fitsHeight =
        KActionTile.glyphSize +
            KActionTile.captionGap +
            extent.height +
            2 * KActionTile.captionAir <=
        KActionTile.height + _slack;
    return LayoutBuilder(
      builder: (context, box) {
        final gaps = KSpace.x2 * (tiles.length - 1);
        final tileWidth = (box.maxWidth - gaps) / tiles.length;
        final shown =
            !large &&
            fitsHeight &&
            extent.width + 2 * KActionTile.captionAir <= tileWidth + _slack;
        return _CaptionsScope(
          shown: shown,
          child: Row(
            spacing: KSpace.x2,
            children: [for (final tile in tiles) Expanded(child: tile)],
          ),
        );
      },
    );
  }
}
