import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/format/duration_clock.dart';
import '../../../../library/domain/history/history_days.dart';
import '../../../../library/domain/info/song_details.dart';
import '../../../../library/state/info/song_details_providers.dart';
import '../../../../library/ui/info/song_info_formats.dart';
import '../../../../lyrics/domain/lyrics_status.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/now_playing_deck_line.dart';
import '../../../../lyrics/ui/now_playing_deck_lyrics.dart';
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

  /// Height of the card's row; null is the compact one.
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
    if (widget.lyricsPage) return _picked.value ?? _lyricsPage;
    final page = _picked.value;
    return page == null || page == _lyricsPage ? _nextPage : page;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final row = widget.row;
    // How many rows fit under the first one of a tall page; null is compact.
    final scaler = MediaQuery.textScalerOf(context);
    final text = Theme.of(context).textTheme;
    final compact =
        KBottomDeck.heightOf(scaler: scaler, text: text, bottomInset: 0) -
        KBottomDeck.headHeight;
    final rows = row == null || row <= compact
        ? null
        // The last row may run 2 past the card, under its fade.
        : ((row - KBottomDeck.firstRowHeight(scaler, text) + 2) /
                  KBottomDeck.extraRowHeight(scaler))
              .floor()
              .clamp(0, 8);
    return KBottomDeck(
      row: row,
      pages: [
        KDeckPage(
          id: _infoPage,
          label: l10n.playbackDeckInfo,
          text: _infoText(l10n),
          icon: KIcons.info,
          tall: rows == null || rows == 0
              ? null
              : (context, first, _) => Column(
                  children: [
                    first,
                    _InfoRows(count: rows),
                  ],
                ),
          onOpen: widget.onInfo,
        ),
        _upNext(l10n, rows),
        if (widget.lyricsPage) _lyrics(l10n),
      ],
      page: _shown,
      onChanged: (id) => setState(() => _picked.value = id),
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
      fade: false,
      tall: (context, _, size) => DeckLyrics(
        playing: playing,
        state: state,
        size: size,
        visible: _shown == _lyricsPage,
      ),
      label: l10n.playbackLyricsCard,
      text: state.text.isEmpty ? null : state.text,
      action: state.text.isEmpty ? null : state.action,
      content: synced && id != null
          ? DeckLyricLine(
              trackId: id,
              lyrics: lyrics.lyrics,
              visible: _shown == _lyricsPage,
            )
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

  /// With [rows] the page is tall: the songs after the next one stand under
  /// it, and the label counts what the queue still holds.
  KDeckPage _upNext(AppLocalizations l10n, int? rows) {
    final upcoming = rows == null
        ? null
        : ref.watch(upcomingProvider(rows + 1));
    final left = upcoming?.left ?? 0;
    final more = upcoming == null ? const <TrackId>[] : upcoming.ids.skip(1);
    KDeckPage page(String? text, {Widget? cover}) => KDeckPage(
      id: _nextPage,
      label: left > 0 ? l10n.playbackDeckNextLeft(left) : l10n.playbackDeckNext,
      text: text,
      icon: KIcons.queue,
      leading: cover,
      tall: (context, first, _) => Column(
        children: [
          first,
          for (final (i, id) in more.indexed) _SongRow(id, key: ValueKey(i)),
        ],
      ),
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

/// One song of the tall Next page; it watches that song alone.
class _SongRow extends ConsumerWidget {
  const _SongRow(this.id, {super.key});

  final TrackId id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (title, artist, duration, art) = ref.watch(
      trackInfoProvider(id).select(
        (a) => (
          a.value?.title,
          a.value?.artist,
          a.value?.durationMs,
          TrackArt.ofOrNone(a.value),
        ),
      ),
    );
    if (title == null) return const KDeckRow(text: null);
    return KDeckRow(
      text: artist == null || artist.isEmpty ? title : '$title – $artist',
      leading: TrackCover(
        art: art,
        size: CoverSize.thumb,
        dimension: KBottomDeck.leadingSize,
        decodeSize: KBottomDeck.leadingSize,
        radius: KRadius.xs,
      ),
      trailing: duration == null
          ? null
          : formatClock(Duration(milliseconds: duration)),
    );
  }
}

/// "today" / "yesterday" inside a sentence, else the date.
String _listenDay(AppLocalizations l10n, int epochMs) {
  final day = localDay(DateTime.fromMillisecondsSinceEpoch(epochMs));
  return switch (dayLabelKind(day, localDay(DateTime.now()))) {
    DayLabelKind.today => l10n.historyDayToday.toLowerCase(),
    DayLabelKind.yesterday => l10n.historyDayYesterday.toLowerCase(),
    _ => formatInfoDay(epochMs, l10n.localeName),
  };
}

/// The further facts of the current song under the tall Info page, at most
/// [count]; a fact the app does not have is left out.
class _InfoRows extends ConsumerStatefulWidget {
  const _InfoRows({required this.count});

  final int count;

  @override
  ConsumerState<_InfoRows> createState() => _InfoRowsState();
}

class _InfoRowsState extends ConsumerState<_InfoRows> {
  /// What the page last showed: the read stops while it is off screen.
  SongDetails? _last;

  @override
  Widget build(BuildContext context) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    if (id == null) return const SizedBox.shrink();
    if (KBottomDeck.pageShownOf(context)) {
      _last = ref.watch(songCardDetailsProvider(id)).value ?? _last;
    }
    final d = _last;
    if (d == null || d.id != id) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final locale = l10n.localeName;
    final remote = d.remote;
    final released = d.releaseDate;
    final year = d.year ?? released?.year;
    final List<String?> facts;
    if (remote != null) {
      final name = ref.watch(
        remoteSourcesProvider.select((s) => s.nameOf(remote.installId)),
      );
      final date = released != null
          ? formatReleaseDate(released)
          : year?.toString();
      facts = [
        name == null ? null : l10n.playbackDeckSource(name),
        date == null ? null : l10n.playbackDeckPublished(date),
      ];
    } else {
      final last = d.lastPlayedAt;
      final genre = d.genre;
      final what = [
        if (year != null) l10n.playbackDeckYear('$year'),
        if (genre != null && genre.isNotEmpty) genre,
      ];
      facts = [
        last == null
            ? null
            : l10n.playbackDeckLastPlayed(_listenDay(l10n, last)),
        what.isEmpty ? null : what.join(' · '),
        l10n.playbackDeckAdded(formatInfoDay(d.addedAt, locale)),
      ];
    }
    return Column(
      children: [
        for (final fact in facts.nonNulls.take(widget.count))
          KDeckRow(text: fact),
      ],
    );
  }
}
