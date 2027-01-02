import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/lyrics_status.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/now_playing_lyric_state.dart';
import '../../../../lyrics/ui/now_playing_lyric_tap.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/remote_sources.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../online/state/match/other_places.dart';
import '../../../../playback/domain/queue_neighbours.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/state/up_next_provider.dart';
import '../../../../playback/ui/track_cover.dart';
import '../../../../plugins/state/remote_sources_provider.dart';
import 'deck_info_page.dart';
import 'deck_lyrics_page.dart';
import 'deck_queue_page.dart';

/// The deck at the bottom of the phone Now Playing page: facts of the current
/// song, what plays next and, where the page has no other place for them, the
/// lyrics.
class NowPlayingDeck extends ConsumerStatefulWidget {
  const NowPlayingDeck({
    super.key,
    required this.onQueue,
    required this.onInfo,
    this.page,
    this.row,
    this.lyricsPage = false,
    this.onOpenLyrics,
  });

  final VoidCallback onQueue;
  final VoidCallback onInfo;

  /// The page the user swiped to, kept by the owner while the deck is gone;
  /// null keeps it in the deck.
  final ValueNotifier<String?>? page;

  /// Height of the deck's row; null is the compact one.
  final double? row;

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
  late final _own = ValueNotifier<String?>(null);
  ValueNotifier<String?> get _picked => widget.page ?? _own;

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  final _tap = LyricTap();

  /// A page of the deck, so it never asks the deck to leave the one the user
  /// chose: the lyrics come back where they were left.
  String get _shown {
    if (widget.lyricsPage) return _picked.value ?? deckLyricsPage;
    final page = _picked.value;
    return page == null || page == deckLyricsPage ? deckNextPage : page;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final row = widget.row;
    final compact =
        KBottomDeck.heightOf(
          scaler: MediaQuery.textScalerOf(context),
          bottomInset: 0,
        ) -
        KBottomDeck.headHeight;
    return KBottomDeck(
      row: row,
      pages: [
        DeckInfoPage(
          label: l10n.playbackDeckInfo,
          spoken: _infoText(l10n),
          onOpen: widget.onInfo,
        ),
        _upNext(l10n, tall: row != null && row > compact),
        if (widget.lyricsPage) _lyrics(l10n),
      ],
      page: _shown,
      onChanged: (id) => setState(() => _picked.value = id),
      fallback: deckNextPage,
      bottomInset: MediaQuery.viewPaddingOf(context).bottom,
      previousLabel: l10n.playbackDeckPreviousPage,
      nextLabel: l10n.playbackDeckNextPage,
    );
  }

  /// The sung line, else the state in words with its action. The line draws
  /// itself, so a new one rebuilds nothing else of the deck.
  DeckLyricsPage _lyrics(AppLocalizations l10n) {
    final playing = ref.watch(playingLyricsProvider);
    final state = NowPlayingLyricState.of(l10n, playing);
    final open = widget.onOpenLyrics;
    final lyrics = playing.lyrics;
    return DeckLyricsPage(
      label: lyrics is LyricsShown && !lyrics.lyrics.synced
          ? state.text
          : l10n.playbackLyricsCard,
      playing: playing,
      state: state,
      visible: _shown == deckLyricsPage,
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
    if (remote != null) {
      final name = _sourceName(l10n, remote.installId);
      final from = ref.watch(playingFromProvider(remote));
      return name == null || from == null
          ? name
          : l10n.onlineMatchHeadFrom(
              name,
              from.name ?? l10n.onlineMatchLibraryCopy,
            );
    }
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

  /// A [tall] page also counts what the queue still holds.
  DeckQueuePage _upNext(AppLocalizations l10n, {required bool tall}) {
    final left = tall
        ? ref.watch(upcomingProvider(1).select((u) => u.left))
        : 0;
    DeckQueuePage page(String? text, {TrackId? next, Widget? cover}) =>
        DeckQueuePage(
          label: left > 0
              ? l10n.playbackDeckNextLeft(left)
              : l10n.playbackDeckNext,
          spoken: text,
          next: next,
          cover: cover,
          onOpen: widget.onQueue,
        );
    return switch (ref.watch(upNextProvider)) {
      NoNeighbour() => page(l10n.playbackNoticeQueueEnd),
      UnknownNeighbour() => page(l10n.playbackDeckReshuffle),
      KnownNeighbour(:final item) => _song(l10n, item.trackId, page),
    };
  }

  DeckQueuePage _song(
    AppLocalizations l10n,
    TrackId id,
    DeckQueuePage Function(String?, {TrackId? next, Widget? cover}) page,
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
      return page(pending ? null : l10n.libraryInfoUnknown, next: id);
    }
    return page(
      artist == null || artist.isEmpty ? title : '$title – $artist',
      next: id,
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
