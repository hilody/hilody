part of 'source_port_impl.dart';

extension _SourceCardMaterializer on SourcePortImpl {
  Future<SourceAnswer> _materializePage({
    required SourceInfo info,
    required OnlinePage page,
    List<SourceTabRow> tabs = const [],
    required int limit,
    required bool includeNext,
    required RunCancel cancel,
    required bool Function() isTimedOut,
    required SourceCallCtx ctx,
    required _SentTracker tracker,
  }) async {
    final seenTracks = <String>{};
    final seenCollections = <(OnlineCardKind, String)>{};
    final allCards = <OnlineCard>[];
    for (final s in page.sections) {
      if (s.lazy != null) continue;
      for (final c in s.cards) {
        if (c.kind == OnlineCardKind.track) {
          if (seenTracks.add(c.id)) allCards.add(c);
        } else if (seenCollections.add((c.kind, c.id))) {
          allCards.add(c);
        }
      }
    }

    final kept = allCards.length > limit
        ? allCards.sublist(0, limit)
        : allCards;
    final droppedByLimit = allCards.length - kept.length;
    final songCards = [
      for (final c in kept)
        if (c.kind == OnlineCardKind.track) c,
    ];
    final collectionCards = [
      for (final c in kept)
        if (c.kind != OnlineCardKind.track) c,
    ];

    return _budgetAndInsert(
      info: info,
      songCards: songCards,
      collectionCards: collectionCards,
      tabs: _withSectionTabs(info, tabs, page.sections),
      detailInfo: null,
      droppedByLimit: droppedByLimit,
      nextToken: includeNext ? page.next : null,
      cancel: cancel,
      isTimedOut: isTimedOut,
      ctx: ctx,
      tracker: tracker,
    );
  }

  Future<SourceAnswer> _materializeDetail({
    required SourceInfo info,
    required OnlineCardKind kind,
    required OnlineDetail detail,
    required int limit,
    required RunCancel cancel,
    required bool Function() isTimedOut,
    required SourceCallCtx ctx,
    required _SentTracker tracker,
  }) async {
    final allSongs = detailPlayCards(kind, detail);
    final seenCollections = <(OnlineCardKind, String)>{};
    final allCollections = <OnlineCard>[
      for (final s in detail.sections)
        if (s.lazy == null)
          for (final c in s.cards)
            if (c.kind != OnlineCardKind.track &&
                seenCollections.add((c.kind, c.id)))
              c,
    ];

    final keptSongs = allSongs.length > limit
        ? allSongs.sublist(0, limit)
        : allSongs;
    final remaining = limit - keptSongs.length;
    final keptCollections = allCollections.length > remaining
        ? allCollections.sublist(0, remaining)
        : allCollections;
    final droppedByLimit =
        (allSongs.length - keptSongs.length) +
        (allCollections.length - keptCollections.length);

    final header = detail.header;
    // An artist page's subtitle is a follower count, not a person, and it may
    // list no tracks: both fallbacks are for albums and playlists only.
    final collection = kind != OnlineCardKind.artist;
    final detailInfo = header == null
        ? null
        : SourceDetailInfo(
            title: header.title,
            // A playlist-backed album has no artists; its owner is the subtitle.
            artist: header.artists.isNotEmpty
                ? header.artists.map((a) => a.name).join(', ')
                : (collection ? header.subtitle : null),
            year: header.year,
            // Counted only when the page is the whole album (no next page).
            trackCount:
                header.trackCount ??
                (collection && detail.next == null && detail.tracks.isNotEmpty
                    ? detail.tracks.length
                    : null),
          );

    return _budgetAndInsert(
      info: info,
      songCards: keptSongs,
      collectionCards: keptCollections,
      tabs: _withSectionTabs(info, const [], detail.sections),
      detailInfo: detailInfo,
      droppedByLimit: droppedByLimit,
      nextToken: detail.next,
      cancel: cancel,
      isTimedOut: isTimedOut,
      ctx: ctx,
      tracker: tracker,
    );
  }

  /// [tabs] plus one tab per titled section that can be opened in full (its
  /// "see all" or lazy call). `browse` refuses `tab` on a source without it.
  List<SourceTabRow> _withSectionTabs(
    SourceInfo info,
    List<SourceTabRow> tabs,
    List<PageSection> sections,
  ) {
    if (!info.supportsPage(SourcePage.tab)) return tabs;
    final byValue = {for (final t in tabs) t.value: t};
    for (final s in sections) {
      final title = s.title;
      final call = s.moreCall ?? s.lazy;
      if (title == null || call == null) continue;
      final value = encodeScriptCallHandleValue(
        script: call.script,
        input: call.input,
      );
      byValue.putIfAbsent(
        value,
        () => SourceTabRow(value: value, title: title),
      );
    }
    return byValue.values.toList();
  }

  Future<SourceAnswer> _budgetAndInsert({
    required SourceInfo info,
    required List<OnlineCard> songCards,
    required List<OnlineCard> collectionCards,
    required List<SourceTabRow> tabs,
    required SourceDetailInfo? detailInfo,
    required int droppedByLimit,
    required String? nextToken,
    required RunCancel cancel,
    required bool Function() isTimedOut,
    required SourceCallCtx ctx,
    required _SentTracker tracker,
  }) async {
    final allCollectionRows = [
      for (final c in collectionCards)
        SourceCollectionRow(
          kind: c.kind.name,
          value: c.id,
          title: c.title,
          artist: _cardArtist(c),
        ),
    ];
    // Ask before storing: only the songs the answer keeps go into the database.
    final kept = ctx.pickRows(
      sourceName: info.name,
      info: detailInfo,
      songs: [for (final c in songCards) _songRow(0, c)],
      collections: allCollectionRows,
      tabs: tabs,
      dropped: droppedByLimit,
      hasNext: nextToken != null,
    );

    final keptSongs = songCards.sublist(0, kept.songs);
    final keptTabs = tabs.sublist(0, kept.tabs);

    if (ctx.cancelled() || cancel.isCancelled || isTimedOut()) {
      return _abandoned(isTimedOut: isTimedOut, ctx: ctx, tracker: tracker);
    }

    final List<SourceSongRow> songRows;
    if (keptSongs.isEmpty) {
      songRows = const [];
    } else {
      final List<TrackId> ids;
      try {
        ids = await readTrackWriter().insertMissingCards(
          info.id,
          keptSongs,
          cancelled: () =>
              ctx.cancelled() || cancel.isCancelled || isTimedOut(),
        );
      } on OnlineWriteCancelled {
        return _abandoned(isTimedOut: isTimedOut, ctx: ctx, tracker: tracker);
      } on OnlineWriteRefused {
        return SourceFailed(
          kind: SourceFailureKind.sourceChanged,
          sent: tracker.finish(),
        );
      } on ArgumentError {
        return SourceFailed(
          kind: SourceFailureKind.sourceChanged,
          sent: tracker.finish(),
        );
      }
      songRows = [
        for (var i = 0; i < keptSongs.length; i++)
          _songRow(ids[i].value, keptSongs[i]),
      ];
    }

    return SourceOk(
      sourceName: info.name,
      songs: songRows,
      collections: allCollectionRows.sublist(0, kept.collections),
      tabs: keptTabs,
      info: detailInfo,
      cut: kept.cut,
      nextToken: nextToken,
      sent: tracker.finish(),
    );
  }
}

SourceSongRow _songRow(int trackId, OnlineCard card) => SourceSongRow(
  trackId: trackId,
  title: card.title,
  artist: _cardArtist(card),
  album: card.album?.name,
  durationSec: card.duration?.inSeconds,
  plays: card.plays,
);

String? _cardArtist(OnlineCard card) {
  if (card.artist != null && card.artist!.isNotEmpty) return card.artist;
  if (card.artists.isEmpty) return null;
  return card.artists.map((a) => a.name).join(', ');
}
