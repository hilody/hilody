import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../lyrics/domain/lyrics_display_prefs.dart';

/// A small drawing of the phone's Now Playing with the lyrics (in `primary`)
/// where [place] puts them.
class LyricsPlacePreview extends StatelessWidget {
  const LyricsPlacePreview({super.key, required this.place});

  final LyricsNowPlayingPlace place;

  static const double height = 120;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = scheme.onSurface.withValues(alpha: 0.18);
    Widget block(double width, double height, [Color? color]) => Container(
      width: width,
      height: height,
      margin: const EdgeInsets.only(top: KSpace.x1),
      decoration: BoxDecoration(color: color ?? ink, borderRadius: KRadius.xs),
    );
    return SizedBox(
      height: height,
      child: Column(
        children: [
          block(52, 52),
          if (place == LyricsNowPlayingPlace.under)
            block(64, 6, scheme.primary),
          block(56, 6),
          if (place == LyricsNowPlayingPlace.title)
            block(64, 6, scheme.primary),
          block(72, 3),
          const Spacer(),
          Container(
            width: 80,
            height: 16,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: KRadius.xs,
            ),
            child: place == LyricsNowPlayingPlace.card
                ? Container(width: 52, height: 6, color: scheme.primary)
                : Container(width: 40, height: 4, color: ink),
          ),
        ],
      ),
    );
  }
}
