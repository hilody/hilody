import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/lyrics_status.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/now_playing_deck_line.dart';
import '../../../../lyrics/ui/now_playing_lyric_state.dart';
import '../../../../lyrics/ui/now_playing_lyric_tap.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/remote_sources.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/domain/queue_neighbours.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/state/up_next_provider.dart';
import '../../../../playback/ui/track_cover.dart';
import '../../../../plugins/state/remote_sources_provider.dart';

const _infoPage = 'info';
const _nextPage = 'next';
const _lyricsPage = 'lyrics';

/// The card at the bottom of the phone Now Playing page: facts of the current
/// song, what plays next and, where the page has no other place for them, the
/// lyrics.
class NowPlayingDeck extends ConsumerStatefulWidget {
  const NowPlayingDeck({
    super.key,
    required this.onQueue,
    required this.onInfo,
    this.lyricsPage = false,
    this.onOpenLyrics,
  });

  final VoidCallback onQueue;
  final VoidCallback onInfo;

  /// Whether the deck has the lyrics page. It is the one shown until the user
  /// swipes to another.
  final bool lyricsPage;

  /// Null leaves a tap on the lyrics page without effect.
  final VoidCallback? onOpenLyrics;

  @override
  ConsumerState<NowPlayingDeck> createState() => _NowPlayingDeckState();
}

class _NowPlayingDeckState extends ConsumerState<NowPlayingDeck> {
  /// The page the user swiped to; null before that.
  String? _page;
  final _tap = LyricTap();

  /// A page of the deck, so it never asks the deck to leave the one the user
  /// chose: the lyrics come back where they were left.
  String get _shown {
    if (widget.lyricsPage) return _page ?? _lyricsPage;
    final page = _page;
    return page == null || page == _lyricsPage ? _nextPage : page;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KBottomDeck(
      pages: [
        KDeckPage(
          id: _infoPage,
          label: l10n.playbackDeckInfo,
          text: _infoText(l10n),
          icon: KIcons.info,
          onOpen: widget.onInfo,
        ),
        _upNext(l10n),
        if (widget.lyricsPage) _lyrics(l10n),
      ],
      page: _shown,
      onChanged: (id) => setState(() => _page = id),
      fallback: _nextPage,
      bottomInset: MediaQuery.viewPaddingOf(context).bottom,
      previousLabel: l10n.playbackDeckPreviousPage,
      nextLabel: l10n.playbackDeckNextPage,
    );
  }

  /// The sung line, else the state in words with its action. The line draws
  /// itself, so a new one rebuilds nothing else of the deck.
  KDeckPage _lyrics(AppLocalizations l10n) {
    final playing = ref.watch(playingLyricsProvider);
    final state = NowPlayingLyricState.of(l10n, playing);
    final lyrics = playing.lyrics;
    final synced = lyrics is LyricsShown && lyrics.lyrics.synced;
    final open = widget.onOpenLyrics;
    final id = playing.trackId;
    return KDeckPage(
      id: _lyricsPage,
      label: l10n.playbackLyricsCard,
      text: state.text.isEmpty ? null : state.text,
      action: state.text.isEmpty ? null : state.action,
      content: synced && id != null
          ? DeckLyricLine(trackId: id, lyrics: lyrics.lyrics)
          : null,
      icon: KIcons.lyrics,
      onOpen: open == null || state.target == LyricTapTarget.none
          ? null
          : () => unawaited(
              _tap.run(context, ref, shown: playing, openLyrics: open),
            ),
    );
  }

  /// Null only while a read is pending: a failed read or a song that is gone
  /// reads as unknown.
  String? _infoText(AppLocalizations l10n) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    if (id == null) return null;
    final (pending, known, album, plays, remote) = ref.watch(
      trackInfoProvider(id).select(
        (a) => (
          !a.hasValue && !a.hasError,
          a.value != null,
          a.value?.album,
          a.value?.playCount ?? 0,
          a.value?.remote,
        ),
      ),
    );
    if (pending) return null;
    if (!known) return l10n.libraryInfoUnknown;
    // The app counts no listens of a plugin's source: its name only.
    if (remote != null) return _sourceName(l10n, remote.installId);
    final parts = [
      if (album != null && album.isNotEmpty) album,
      if (plays > 0) l10n.playbackDeckPlays(plays),
    ];
    return parts.isEmpty ? l10n.libraryInfoUnknown : parts.join(' · ');
  }

  String? _sourceName(AppLocalizations l10n, String installId) {
    final (name, unread) = ref.watch(
      remoteSourcesProvider.select(
        (s) => (s.nameOf(installId), s == RemoteSources.unknown),
      ),
    );
    if (name != null) return name;
    // Rows that cannot be read stay unknown for good: no skeleton then.
    if (unread &&
        !ref.watch(streamingPluginRowsProvider.select((a) => a.hasError))) {
      return null;
    }
    return l10n.libraryInfoUnknown;
  }

  KDeckPage _upNext(AppLocalizations l10n) {
    KDeckPage page(String? text, {Widget? cover}) => KDeckPage(
      id: _nextPage,
      label: l10n.playbackDeckNext,
      text: text,
      icon: KIcons.queue,
      leading: cover,
      onOpen: widget.onQueue,
    );
    return switch (ref.watch(upNextProvider)) {
      NoNeighbour() => page(l10n.playbackNoticeQueueEnd),
      UnknownNeighbour() => page(l10n.playbackDeckReshuffle),
      KnownNeighbour(:final item) => _song(l10n, item.trackId, page),
    };
  }

  KDeckPage _song(
    AppLocalizations l10n,
    TrackId id,
    KDeckPage Function(String?, {Widget? cover}) page,
  ) {
    final (pending, title, artist, art) = ref.watch(
      trackInfoProvider(id).select(
        (a) => (
          !a.hasValue && !a.hasError,
          a.value?.title,
          a.value?.artist,
          TrackArt.ofOrNone(a.value),
        ),
      ),
    );
    if (title == null) {
      return page(pending ? null : l10n.libraryInfoUnknown);
    }
    return page(
      artist == null || artist.isEmpty ? title : '$title – $artist',
      cover: TrackCover(
        art: art,
        size: CoverSize.thumb,
        dimension: KBottomDeck.leadingSize,
        decodeSize: KBottomDeck.leadingSize,
        radius: KRadius.xs,
      ),
    );
  }
}
