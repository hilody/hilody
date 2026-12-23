import 'now_playing_scroll_page.dart';
import 'turntable_geometry.dart';

/// Where the turntable stands on the phone Now Playing page: the height of its
/// stage from the top edge of the screen, and its geometry.
typedef NowPlayingTurntable = ({double stage, TurntableGeometry geometry});

/// The turntable over [layout], the full-bleed layout of the same window
/// ([nowPlayingLayout] with `bleed`, the seek block counted as there): the
/// stage takes the picture's room and, the page drawing no seek band, the
/// band's [seekBand] height too, so everything under it stands where the full
/// bleed puts it, less the band.
///
/// Null where it does not fit: not an upright window (no full-bleed picture),
/// or too little height for the arm to end above the text. The page then draws
/// [layout] as it is. The disc kind needs no layout of its own: it is the
/// square cover's, the box [NowPlayingLayout.side] wide.
NowPlayingTurntable? nowPlayingTurntable(
  NowPlayingLayout layout, {
  required double width,
  required double topInset,
  required double seekBand,
}) {
  if (layout.picture == 0 || layout.arc != null) return null;
  final stage =
      NowPlayingScrollPage.bleedHeight(layout, topInset) -
      NowPlayingScrollPage.lineGap +
      seekBand;
  final geometry = TurntableGeometry.fit(
    width: width,
    topInset: topInset,
    limit: stage - turntableFoot,
  );
  return geometry == null ? null : (stage: stage, geometry: geometry);
}
