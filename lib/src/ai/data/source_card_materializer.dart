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
      tabs: tabs,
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
      tabs: const [],
      detailInfo: detailInfo,
      droppedByLimit: droppedByLimit,
      nextToken: detail.next,
      cancel: cancel,
      isTimedOut: isTimedOut,
      ctx: ctx,
      tracker: tracker,
    );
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
    // Pick rows with worst-case id and handle widths so only songs that fit in
    // the 16 KiB tool result are inserted into the database.
    final songPlaceholders = [
      for (final c in songCards)
        sourceSongRowText(
          worstCaseTrackIdPlaceholder,
          title: c.title,
          artist: _cardArtist(c),
          album: c.album?.name,
          durationSec: c.duration?.inSeconds,
        ),
    ];
    final collectionPlaceholders = [
      for (var i = 0; i < collectionCards.length; i++)
        sourceCollectionRowText(
          'a$worstCaseHandleRowId.$i',
          kind: collectionCards[i].kind.name,
          title: collectionCards[i].title,
          artist: _cardArtist(collectionCards[i]),
        ),
    ];
    final tabPlaceholders = [
      for (var i = 0; i < tabs.length; i++)
        sourceNamedRefRowText('t$worstCaseHandleRowId.$i', tabs[i].title),
    ];

    final choice = budgetSourceRows(
      sourceName: info.name,
      info: detailInfo,
      songRows: songPlaceholders,
      collectionRows: collectionPlaceholders,
      tabRows: tabPlaceholders,
      initialCut: droppedByLimit,
      nextHandle: nextToken == null ? null : 'n$worstCaseHandleRowId',
    );

    final keptSongs = songCards.sublist(0, choice.songCount);
    final keptCollections = collectionCards.sublist(0, choice.collectionCount);
    final keptTabs = tabs.sublist(0, choice.tabCount);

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
          SourceSongRow(
            trackId: ids[i].value,
            title: keptSongs[i].title,
            artist: _cardArtist(keptSongs[i]),
            album: keptSongs[i].album?.name,
            durationSec: keptSongs[i].duration?.inSeconds,
          ),
      ];
    }

    final collectionRows = [
      for (final c in keptCollections)
        SourceCollectionRow(
          kind: c.kind.name,
          value: c.id,
          title: c.title,
          artist: _cardArtist(c),
        ),
    ];

    return SourceOk(
      sourceName: info.name,
      songs: songRows,
      collections: collectionRows,
      tabs: keptTabs,
      info: detailInfo,
      cut: choice.cut,
      nextToken: nextToken,
      sent: tracker.finish(),
    );
  }
}

String? _cardArtist(OnlineCard card) {
  if (card.artist != null && card.artist!.isNotEmpty) return card.artist;
  if (card.artists.isEmpty) return null;
  return card.artists.map((a) => a.name).join(', ');
}
