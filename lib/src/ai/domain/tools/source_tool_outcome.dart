part of 'source_tools.dart';

ToolOutcome? _checkTurnCap(TurnItemUsage usage, SourceInfo info) {
  if (usage.isSourceRateLimited(info.id)) {
    return ToolOutcome.error(
      'source was rate-limited this turn; do not retry this turn',
      sent: ToolSent.nothing(installId: info.id, source: info.name),
    );
  }
  if (!usage.canRunSource(info.id)) {
    final reason = usage.namedSourceRuns >= maxSourceRunsPerTurn
        ? 'source call limit ($maxSourceRunsPerTurn) reached for this turn'
        : 'per-source call limit ($maxSourceRunsPerSource) reached for this '
              'turn';
    return ToolOutcome.error(
      reason,
      sent: ToolSent.nothing(installId: info.id, source: info.name),
    );
  }
  return null;
}

ToolOutcome _answerToOutcome(
  SourceAnswer answer, {
  required int limit,
  required int rowId,
  SourceNextOrigin? nextOrigin,
}) {
  switch (answer) {
    case SourceRefused(:final reason, :final sent):
      return ToolOutcome.error(reason, sent: sent);
    case SourceFailed(:final kind, :final retryAfter, :final sent):
      return ToolOutcome.error(
        sourceFailureText(kind, retryAfter: retryAfter),
        sent: sent,
      );
    case SourceOk():
      return _formatSourceOk(
        answer,
        limit: limit,
        rowId: rowId,
        nextOrigin: nextOrigin,
      );
  }
}

ToolOutcome _formatSourceOk(
  SourceOk ok, {
  required int limit,
  required int rowId,
  SourceNextOrigin? nextOrigin,
}) {
  final maxSongs = ok.songs.length > limit ? limit : ok.songs.length;
  final songsLimited = ok.songs.sublist(0, maxSongs);
  final remaining = limit - songsLimited.length;
  final maxCollections = ok.collections.length > remaining
      ? remaining
      : ok.collections.length;
  final collectionsLimited = ok.collections.sublist(0, maxCollections);
  final droppedByLimit =
      (ok.songs.length - songsLimited.length) +
      (ok.collections.length - collectionsLimited.length);

  final songRows = [
    for (final s in songsLimited)
      sourceSongRowText(
        s.trackId,
        title: s.title,
        artist: s.artist,
        album: s.album,
        durationSec: s.durationSec,
        plays: s.plays,
      ),
  ];
  final collectionRows = [
    for (var i = 0; i < collectionsLimited.length; i++)
      sourceCollectionRowText(
        'a$rowId.$i',
        kind: collectionsLimited[i].kind,
        title: collectionsLimited[i].title,
        artist: collectionsLimited[i].artist,
      ),
  ];
  final genreRows = [
    for (var i = 0; i < ok.genres.length; i++)
      sourceNamedRefRowText('g$rowId.$i', ok.genres[i].title),
  ];
  final tabRows = [
    for (var i = 0; i < ok.tabs.length; i++)
      sourceNamedRefRowText('t$rowId.$i', ok.tabs[i].title),
  ];
  final candidateNextHandle = ok.nextToken == null || nextOrigin == null
      ? null
      : 'n$rowId';

  final choice = budgetSourceRows(
    sourceName: ok.sourceName,
    info: ok.info,
    songRows: songRows,
    collectionRows: collectionRows,
    genreRows: genreRows,
    tabRows: tabRows,
    initialCut: ok.cut + droppedByLimit,
    nextHandle: candidateNextHandle,
  );

  final issuer = SourceRefIssuer(rowId);
  final finalCollections = <String>[
    for (var i = 0; i < choice.collectionCount; i++)
      sourceCollectionRowText(
        issuer.issueCollection(
          kind: collectionsLimited[i].kind,
          value: collectionsLimited[i].value,
          title: collectionsLimited[i].title,
        ),
        kind: collectionsLimited[i].kind,
        title: collectionsLimited[i].title,
        artist: collectionsLimited[i].artist,
      ),
  ];
  final finalGenres = <String>[
    for (var i = 0; i < choice.genreCount; i++)
      sourceNamedRefRowText(
        issuer.issueGenre(value: ok.genres[i].value, title: ok.genres[i].title),
        ok.genres[i].title,
      ),
  ];
  final finalTabs = <String>[
    for (var i = 0; i < choice.tabCount; i++)
      sourceNamedRefRowText(
        issuer.issueTab(value: ok.tabs[i].value, title: ok.tabs[i].title),
        ok.tabs[i].title,
      ),
  ];
  final finalNext = ok.nextToken == null || nextOrigin == null
      ? null
      : issuer.issueNext(ok.nextToken!, origin: nextOrigin);

  final payload = buildSourcePayload(
    sourceName: ok.sourceName,
    info: ok.info,
    items: songRows.sublist(0, choice.songCount),
    collections: finalCollections,
    genres: finalGenres,
    tabs: finalTabs,
    cut: choice.cut,
    nextHandle: finalNext,
  );

  final finalSent = ToolSent(
    state: ok.sent.state,
    installId: ok.sent.installId,
    source: ok.sent.source,
    hosts: ok.sent.hosts,
    hostsMore: ok.sent.hostsMore,
    runs: ok.sent.runs,
    handles: {...ok.sent.handles, ...issuer.handles},
    rateLimited: ok.sent.rateLimited,
  );
  return ToolOutcome.ok(jsonEncode(payload), sent: finalSent);
}
