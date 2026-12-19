import '../../../l10n/gen/app_localizations.dart';
import '../domain/conversation/parts.dart';
import 'source_tool_errors.dart';
import 'tool_result_rows.dart';

export 'source_tool_errors.dart';

/// Whether [name] is one of the three music-source tools.
bool isSourceTool(String name) =>
    name == 'list_sources' ||
    name == 'search_source' ||
    name == 'browse_source';

/// Whether [name] is one of the network-calling source read tools.
bool isSourceReadTool(String name) =>
    name == 'search_source' || name == 'browse_source';

/// Extracts the display title recorded on [sent]'s first run, if any.
String? sentItemTitle(SentPart? sent) {
  if (sent == null) return null;
  for (final run in sent.runs) {
    for (final f in run.fields) {
      if (f.label == 'title' && f.value.trim().isNotEmpty) {
        return f.value.trim();
      }
    }
  }
  return null;
}

/// Source display name for a source card, preferring [SentPart.source] and
/// falling back to the decoded result's `source` field.
String? resolvedSourceName(SentPart? sent, Map<String, Object?>? decoded) {
  final fromSent = sent?.source?.trim();
  if (fromSent != null && fromSent.isNotEmpty) return fromSent;
  final fromDecoded = decoded?['source'];
  if (fromDecoded is String && fromDecoded.trim().isNotEmpty) {
    return fromDecoded.trim();
  }
  return null;
}

/// Card title for a source tool call.
String sourceToolCardTitle(
  AppLocalizations l10n, {
  required String tool,
  String? source,
  String? page,
  String? genreTitle,
}) {
  final src = source?.trim();
  final hasSource = src != null && src.isNotEmpty;
  return switch (tool) {
    'list_sources' => l10n.aiChatToolListSources,
    'search_source' =>
      hasSource
          ? l10n.aiChatToolSearchSourceOn(src)
          : l10n.aiChatToolSearchSource,
    'browse_source' => _browseTitle(
      l10n,
      page: page,
      source: hasSource ? src : null,
      genre: genreTitle,
    ),
    _ => tool,
  };
}

String _browseTitle(
  AppLocalizations l10n, {
  String? page,
  String? source,
  String? genre,
}) {
  final cleanGenre = genre?.trim();
  final hasGenre = cleanGenre != null && cleanGenre.isNotEmpty;
  return switch (page) {
    'album' =>
      source != null
          ? l10n.aiChatToolBrowseAlbumOn(source)
          : l10n.aiChatToolBrowseAlbum,
    'artist' =>
      source != null
          ? l10n.aiChatToolBrowseArtistOn(source)
          : l10n.aiChatToolBrowseArtist,
    'playlist' =>
      source != null
          ? l10n.aiChatToolBrowsePlaylistOn(source)
          : l10n.aiChatToolBrowsePlaylist,
    'home' =>
      source != null
          ? l10n.aiChatToolBrowseHomeOn(source)
          : l10n.aiChatToolBrowseHome,
    'genres' =>
      source != null
          ? l10n.aiChatToolBrowseGenresOn(source)
          : l10n.aiChatToolBrowseGenres,
    'genre' =>
      hasGenre
          ? (source != null
                ? l10n.aiChatToolBrowseGenreOn(cleanGenre, source)
                : l10n.aiChatToolBrowseGenre(cleanGenre))
          : (source != null
                ? l10n.aiChatToolBrowseGenresOn(source)
                : l10n.aiChatToolBrowseGenres),
    'tab' =>
      source != null
          ? l10n.aiChatToolBrowseTabOn(source)
          : l10n.aiChatToolBrowseTab,
    'related' =>
      source != null
          ? l10n.aiChatToolBrowseRelatedOn(source)
          : l10n.aiChatToolBrowseRelated,
    _ =>
      source != null
          ? l10n.aiChatToolBrowseSourceOn(source)
          : l10n.aiChatToolBrowseSource,
  };
}

/// Running header title for a source tool card (`search_source` uses its own
/// "Đang tìm trên {source}…" wording; others use "Đang chạy: {name}").
String sourceToolRunningTitle(
  AppLocalizations l10n, {
  required String tool,
  String? source,
  String? page,
  String? genreTitle,
}) {
  if (tool == 'search_source') {
    final src = source?.trim();
    return src != null && src.isNotEmpty
        ? l10n.aiChatToolSearchSourceRunningOn(src)
        : l10n.aiChatToolSearchSourceRunning;
  }
  return l10n.aiChatToolRunning(
    sourceToolCardTitle(
      l10n,
      tool: tool,
      source: source,
      page: page,
      genreTitle: genreTitle,
    ),
  );
}

/// Lowercase phrase for `UnknownResultCard` title ("album trên YouTube").
String sourceToolUnknownPhrase(
  AppLocalizations l10n,
  ToolCallPart? call,
  SentPart? sent,
) {
  final tool = call?.name ?? '';
  final page = call?.args?['page'] is String
      ? call!.args!['page'] as String
      : null;
  final title = sourceToolCardTitle(
    l10n,
    tool: tool,
    source: sent?.source,
    page: page,
    genreTitle: sentItemTitle(sent),
  );
  if (title.isEmpty) return title;
  final first = String.fromCharCode(title.runes.first);
  return first.toLowerCase() + title.substring(first.length);
}

/// Formats one source's state line for an open `list_sources` card.
String formatSourceListLine(AppLocalizations l10n, SourceListEntry entry) {
  final state = switch (entry.state) {
    'ready' => l10n.aiChatSourceStateReady,
    'locked' => l10n.aiChatSourceStateLocked,
    'needsSetup' => l10n.aiChatSourceStateNeedsSetup,
    'broken' => l10n.aiChatSourceStateBroken,
    final s when s == 'paused' || s.startsWith('paused') =>
      l10n.aiChatSourceStatePaused,
    final other => other,
  };
  return [
    entry.name,
    if (entry.isCurrent) l10n.aiChatSourceStateInUse,
    state,
  ].join(' · ');
}

/// Formats the metadata info line of an album / artist / playlist page.
String formatSourceInfoLine(AppLocalizations l10n, SourceInfoView info) => [
  info.title,
  if (info.artist != null) info.artist!,
  if (info.year != null) '${info.year}',
  if (info.trackCount != null) l10n.aiChatToolSummaryCount(info.trackCount!),
].join(' · ');

/// Header summary for `list_sources`, `search_source`, and `browse_source`.
String sourceToolSummary(
  AppLocalizations l10n, {
  required String tool,
  required String resultText,
  required Map<String, Object?>? decoded,
  ToolCallPart? call,
  SentPart? sent,
  bool isError = false,
}) {
  final text = resultText.trim();
  if (text.isEmpty) return '';
  final page = call?.args?['page'] is String
      ? call!.args!['page'] as String
      : null;
  if (isError || decoded == null) {
    return sourceErrorSummary(
      l10n,
      text: text,
      source: resolvedSourceName(sent, decoded),
      page: page,
    );
  }
  if (tool == 'list_sources') {
    final parsed = toolResultViewFromDecoded(tool, text, decoded);
    if (parsed is! ToolSourcesList) return l10n.aiChatToolSummaryDone;
    final current = parsed.entries
        .where((e) => e.isCurrent)
        .map((e) => e.name)
        .firstOrNull;
    return current == null
        ? l10n.aiChatSourceSummarySources(parsed.entries.length)
        : l10n.aiChatSourceSummarySourcesCurrent(
            parsed.entries.length,
            current,
          );
  }
  final parsed = toolResultViewFromDecoded(tool, text, decoded);
  if (parsed is! ToolSourceResult) return l10n.aiChatToolSummaryDone;
  return _sourceResultSummary(l10n, parsed, page: page, call: call, sent: sent);
}

String _sourceResultSummary(
  AppLocalizations l10n,
  ToolSourceResult parsed, {
  required String? page,
  required ToolCallPart? call,
  required SentPart? sent,
}) {
  final parts = <String>[];
  if (parsed.info != null) {
    parts.add(parsed.info!.title);
  } else if (page == 'tab') {
    final tabTitle = sentItemTitle(sent);
    if (tabTitle != null) parts.add(tabTitle);
  }
  if (parsed.tabs.isNotEmpty) {
    parts.add(l10n.aiChatSourceSummarySections(parsed.tabs.length));
  }
  if (parsed.genres.isNotEmpty) {
    parts.add(l10n.aiChatSourceSummaryGenres(parsed.genres.length));
  }
  if (parsed.songs.isNotEmpty) {
    parts.add(l10n.aiChatToolSummaryCount(parsed.songs.length));
  }
  var albums = 0, artists = 0, playlists = 0, other = 0;
  for (final c in parsed.collections) {
    switch (c.kind) {
      case 'album':
        albums++;
      case 'artist':
        artists++;
      case 'playlist':
        playlists++;
      default:
        other++;
    }
  }
  if (albums > 0) parts.add(l10n.aiChatSourceSummaryAlbums(albums));
  if (artists > 0) parts.add(l10n.aiChatSourceSummaryArtists(artists));
  if (playlists > 0) parts.add(l10n.aiChatSourceSummaryPlaylists(playlists));
  if (other > 0) parts.add(l10n.aiChatToolSummaryItemsCount(other));

  final hasCounts =
      parsed.tabs.isNotEmpty ||
      parsed.genres.isNotEmpty ||
      parsed.songs.isNotEmpty ||
      parsed.collections.isNotEmpty;
  if (!hasCounts) {
    parts.add(
      page == 'genres'
          ? l10n.aiChatSourceSummaryGenres(0)
          : page == 'home'
          ? l10n.aiChatSourceSummarySections(0)
          : l10n.aiChatToolSummaryCount(0),
    );
  }
  final isNext =
      call?.args?['next'] != null ||
      (sent?.runs.any((r) => r.fields.any((f) => f.label == 'next page')) ??
          false);
  if (isNext) parts.add(l10n.aiChatSourceSummaryNextPage);
  return parts.join(' · ');
}
