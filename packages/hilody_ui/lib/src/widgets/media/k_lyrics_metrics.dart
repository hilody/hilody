import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';

/// Where lyrics are drawn; each surface has its own size rule.
enum KLyricsSurface {
  /// The mobile full lyrics screen.
  screen,

  /// The desktop "Lyrics" tab of the Now Playing side pane.
  tab,

  /// The mobile Now Playing card (three lines).
  card,

  /// The lyrics side of the mobile Now Playing cover.
  cover,
}

/// Sizes of one lyrics area, before the user's font scale (the caller
/// multiplies [lineSize] by it). Width rules live here so `lib/src/` never
/// reads a width to size lyrics.
class KLyricsMetrics {
  const KLyricsMetrics({
    required this.lineSize,
    required this.sidePadding,
    required this.viewportHeight,
    this.chatSidePadding = chatEdge,
    this.chatColumn = double.infinity,
    this.codeColumn = double.infinity,
    this.chatBubbleCap = double.infinity,
    this.wideScene = false,
  });

  /// Chat style: space at each side of the column, the column's widest on the
  /// desktop tab (two sides must not drift apart) and a bubble's widest there.
  static const double chatEdge = 14;
  static const double chatTabEdge = 24;
  static const double chatTabColumn = 760;
  static const double chatTabBubble = 560;

  /// The widest the column of the lyrics written as code may be.
  static const double codeMaxColumn = 760;

  /// Room a bubble leaves in its column; with large text its share instead.
  static const double chatBubbleRoom = 84;
  static const double chatBigShare = 0.96;

  /// Space between the area's edge and the chat column.
  final double chatSidePadding;

  /// Width of the chat column.
  final double chatColumn;

  /// Width of a row of the lyrics written as code, its paddings in it.
  final double codeColumn;
  final double chatBubbleCap;

  /// The desktop tab is wide enough to blur the cover behind the dialog style.
  final bool wideScene;

  /// Widest a chat bubble may be; [big] for large text.
  double chatBubbleMax({required bool big}) {
    if (big) return chatColumn * chatBigShare;
    final room = chatColumn - chatBubbleRoom;
    return room < chatBubbleCap ? (room < 0 ? 0 : room) : chatBubbleCap;
  }

  /// Font size of a synced line, in dp.
  final double lineSize;

  /// Space between the area's edge and the text.
  final double sidePadding;

  /// Height of the area: the synced view sizes its anchor padding from it and
  /// puts the current line back after a resize.
  final double viewportHeight;

  /// Plain (unsynchronized) lyrics are this fraction of [lineSize].
  static const double plainScale = 0.7;

  /// Mobile screen: from this width on, the tablet sizes apply.
  static const double tabletWidth = 600;

  /// Desktop tab: below this pane width the narrow sizes apply.
  static const double narrowPaneWidth = 900;

  /// Share of the pane width used as side padding when the cover column is
  /// hidden.
  static const double hiddenColumnPaddingShare = 0.12;

  /// Card: synced line size and plain line size.
  static const double cardLineSize = 18;
  static const double cardPlainLineSize = 15;

  /// Synced line size over a cover narrower than [smallCover].
  static const double smallCoverLineSize = 16;
  static const double smallCover = 260;

  /// Side padding of the lyrics over the cover.
  static const double coverPadding = 20;

  /// Mobile screen of a phone held sideways, and the most the system's text
  /// size grows its lyrics there.
  static const double lowLineSize = 22;
  static const double lowMaxTextScale = 1.5;

  /// The metrics of a [surface] [width] x [height] dp big. [coverColumnShown]
  /// matters on the desktop tab only.
  static KLyricsMetrics resolve({
    required KLyricsSurface surface,
    required double width,
    required double height,
    bool coverColumnShown = true,
    bool low = false,
  }) {
    final (size, padding) = switch (surface) {
      KLyricsSurface.screen when low => (lowLineSize, 24.0),
      KLyricsSurface.screen =>
        width >= tabletWidth ? (34.0, 56.0) : (25.0, 24.0),
      KLyricsSurface.tab when width < narrowPaneWidth => (22.0, 24.0),
      KLyricsSurface.tab when coverColumnShown => (28.0, 40.0),
      KLyricsSurface.tab => (36.0, width * hiddenColumnPaddingShare),
      KLyricsSurface.card => (cardLineSize, 0.0),
      KLyricsSurface.cover => (
        width < smallCover ? smallCoverLineSize : cardLineSize,
        coverPadding,
      ),
    };
    final tab = surface == KLyricsSurface.tab;
    var column = width - 2 * (tab ? chatTabEdge : chatEdge);
    if (tab && column > chatTabColumn) column = chatTabColumn;
    if (column < 0) column = 0;
    return KLyricsMetrics(
      chatSidePadding: (width - column) / 2,
      chatColumn: column,
      codeColumn: width < codeMaxColumn ? width : codeMaxColumn,
      chatBubbleCap: tab ? chatTabBubble : double.infinity,
      lineSize: size,
      sidePadding: padding,
      viewportHeight: height,
      wideScene: tab && width >= narrowPaneWidth,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KLyricsMetrics &&
      other.lineSize == lineSize &&
      other.sidePadding == sidePadding &&
      other.viewportHeight == viewportHeight &&
      other.chatSidePadding == chatSidePadding &&
      other.chatColumn == chatColumn &&
      other.codeColumn == codeColumn &&
      other.chatBubbleCap == chatBubbleCap &&
      other.wideScene == wideScene;

  @override
  int get hashCode => Object.hash(
    lineSize,
    sidePadding,
    viewportHeight,
    chatSidePadding,
    chatColumn,
    chatBubbleCap,
    codeColumn,
    wideScene,
  );
}

/// Measures its box and hands [builder] the [KLyricsMetrics] for [surface].
/// The one place that turns the available width into lyrics sizes.
class KLyricsMetricsBuilder extends StatelessWidget {
  const KLyricsMetricsBuilder({
    super.key,
    required this.surface,
    this.coverColumnShown = true,
    required this.builder,
  });

  final KLyricsSurface surface;
  final bool coverColumnShown;
  final Widget Function(BuildContext context, KLyricsMetrics metrics) builder;

  @override
  Widget build(BuildContext context) {
    final low = surface == KLyricsSurface.screen && isLowLandscape(context);
    // Always there, so that turning the phone keeps the state below.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: low ? KLyricsMetrics.lowMaxTextScale : double.infinity,
      child: LayoutBuilder(
        builder: (context, box) => builder(
          context,
          KLyricsMetrics.resolve(
            surface: surface,
            width: box.maxWidth,
            // Unbounded (inside a scroll view): no anchor room can be
            // computed.
            height: box.hasBoundedHeight ? box.maxHeight : 0,
            coverColumnShown: coverColumnShown,
            low: low,
          ),
        ),
      ),
    );
  }
}
