import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/lyrics_for_track_modal.dart';
import '../../../../lyrics/ui/lyrics_source_button.dart';
import '../../../../lyrics/ui/translation/translate_entry.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/track_cover.dart';
import '../favorite_button.dart';

/// Height of the lyrics screen header.
const double _headerHeight = 56;

/// Height from 200 % text on, so the title and artist lines fit.
const double _headerTallHeight = 72;

/// Height on a phone held sideways: one line, no cover.
const double _headerLowHeight = 48;

/// Header of the lyrics screen: `[⌄] · cover 40 · title / artist · [source]
/// [Dịch] · [♥]`. The source button opens "Lời cho bài này" for the playing
/// song; the translate button opens "Dịch lời" (dimmed and inert without
/// lyrics).
/// The three action buttons sit together, with no gap but their own padding.
class LyricsScreenHeader extends ConsumerWidget {
  const LyricsScreenHeader({
    super.key,
    required this.onClose,
    this.low = false,
  });

  final VoidCallback onClose;

  /// A phone held sideways: `[⌄] · title · artist · buttons`.
  final bool low;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    final info = id == null ? null : ref.watch(trackInfoProvider(id)).value;
    final tall = MediaQuery.textScalerOf(context).scale(1) >= 2;
    return SizedBox(
      height: low
          ? _headerLowHeight
          : tall
          ? _headerTallHeight
          : _headerHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KLayout.mobileHeaderEdge,
        ),
        child: Row(
          spacing: KSpace.x3,
          children: [
            KIconButton(
              icon: KIcons.collapse,
              tooltip: l10n.playbackMinimize,
              onPressed: onClose,
            ),
            if (!low)
              TrackCover(
                art: TrackArt.ofOrNone(info),
                size: CoverSize.thumb,
                dimension: KSpace.x8,
                radius: KRadius.xs,
              ),
            Expanded(
              child: low
                  ? Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: info?.title ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (info?.artist case final artist?
                              when artist.isNotEmpty)
                            TextSpan(
                              text: ' · $artist',
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium,
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          info?.title ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (info?.artist != null)
                          Text(
                            info!.artist!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LyricsSourceButton(
                  onOpen: () {
                    final playing = ref.read(playingLyricsProvider).trackId;
                    if (playing == null) return;
                    unawaited(
                      showLyricsForTrack(
                        context,
                        playing,
                        followsPlaying: true,
                      ),
                    );
                  },
                ),
                const TranslateButton(),
                if (id != null) FavoriteButton(trackId: id),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
