import 'now_playing_scroll_page.dart';
import 'turntable_geometry.dart';

/// Where the turntable stands on the phone Now Playing page: the height of its
/// stage from the top edge of the screen, and its geometry.
typedef NowPlayingTurntable = ({double stage, TurntableGeometry geometry});

/// How the page of the turntable is laid out: [turntable] stands over
/// [layout]; null, and the page draws [layout] as it is, the full bleed.
///
/// [layoutFor] is [nowPlayingLayout] of the window with `bleed` and no `arc`,
/// the seek block counted, for a place of the lyrics. It is asked for [chosen];
/// where the turntable does not fit and the lyrics are then drawn under the
/// cover or the title, it is asked for the card as well, so that a taller
/// window does not lose the turntable a lower one has.
///
/// The stage ends on a whole pixel ([pixelRatio]): in a row it covers only in
/// part, the fade over its foot would leave a line.
///
/// The stage takes the picture's room and, the page drawing no seek band, the
/// band's [seekBand] height too, so everything under it stands where the full
/// bleed puts it, less the band. It does not fit a window that is not upright
/// (no full-bleed picture) or too low for the arm to end above the text. The
/// disc kind needs no layout of its own: it is the square cover's, the box
/// [NowPlayingLayout.side] wide.
({NowPlayingLayout layout, NowPlayingTurntable? turntable})
nowPlayingTurntable({
  required NowPlayingLayout Function(NowPlayingLyricsKind chosen) layoutFor,
  required NowPlayingLyricsKind chosen,
  required double width,
  required double topInset,
  required double seekBand,
  required double pixelRatio,
}) {
  NowPlayingTurntable? over(NowPlayingLayout layout) {
    if (layout.picture == 0 || layout.arc != null) return null;
    final height =
        NowPlayingScrollPage.bleedHeight(layout, topInset) -
        NowPlayingScrollPage.lineGap +
        seekBand;
    final stage = (height * pixelRatio).floorToDouble() / pixelRatio;
    final geometry = TurntableGeometry.fit(
      width: width,
      topInset: topInset,
      limit: stage - turntableFoot,
    );
    return geometry == null ? null : (stage: stage, geometry: geometry);
  }

  final layout = layoutFor(chosen);
  final turntable = over(layout);
  if (turntable == null &&
      (layout.lyrics == NowPlayingLyricsKind.under ||
          layout.lyrics == NowPlayingLyricsKind.title)) {
    final card = layoutFor(NowPlayingLyricsKind.card);
    if (over(card) case final fits?) return (layout: card, turntable: fits);
  }
  return (layout: layout, turntable: turntable);
}
