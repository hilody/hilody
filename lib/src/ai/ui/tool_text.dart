import 'dart:convert';

import 'package:flutter/widgets.dart' show IconData;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/conversation/parts.dart';
import '../domain/loop/card_results.dart'
    show defaultToolTimeout, toolTimedOutText;
import 'source_tool_text.dart';
import 'tool_result_rows.dart';

export 'source_tool_text.dart';

/// What the user reads for the tool [name] on a tool card: the built-in tools
/// have a translated name, any other tool shows its own name.
String toolDisplayName(AppLocalizations l10n, String name) => switch (name) {
  'play_tracks' => l10n.aiChatToolPlayTracks,
  'queue_tracks' => l10n.aiChatToolQueueTracks,
  'remove_from_queue' => l10n.aiChatToolRemoveFromQueue,
  'list_playlists' => l10n.aiChatToolListPlaylists,
  'get_playlist_tracks' => l10n.aiChatToolGetPlaylistTracks,
  'get_lyrics' => l10n.aiChatToolGetLyrics,
  'get_listening_stats' => l10n.aiChatToolGetListeningStats,
  'create_playlist' => l10n.aiChatToolCreatePlaylist,
  'add_to_playlist' => l10n.aiChatToolAddToPlaylist,
  'remove_from_playlist' => l10n.aiChatToolRemoveFromPlaylist,
  'get_now_playing' => l10n.aiChatToolGetNowPlaying,
  'get_queue' => l10n.aiChatToolGetQueue,
  'search_library' => l10n.aiChatToolSearchLibrary,
  'get_library_overview' => l10n.aiChatToolGetLibraryOverview,
  'get_track_info' => l10n.aiChatToolGetTrackInfo,
  'list_sources' => l10n.aiChatToolListSources,
  'search_source' => l10n.aiChatToolSearchSource,
  'browse_source' => l10n.aiChatToolBrowseSource,
  _ => name,
};

/// Icon of the tool on its card. For `browse_source`, [page] picks the
/// matching page icon (`album`, `artist`, `playlist`, `genres`/`genre`, etc.).
IconData toolIcon(String name, {String? page}) => switch (name) {
  'search_library' || 'get_track_info' || 'search_source' => KIcons.search,
  'list_sources' => KIcons.online,
  'browse_source' => switch (page) {
    'album' => KIcons.album,
    'artist' => KIcons.artists,
    'playlist' => KIcons.playlists,
    'genres' || 'genre' => KIcons.genres,
    'related' => KIcons.songs,
    _ => KIcons.online,
  },
  'get_lyrics' => KIcons.lyrics,
  'get_queue' || 'queue_tracks' || 'remove_from_queue' => KIcons.queue,
  'get_now_playing' || 'play_tracks' => KIcons.play,
  'list_playlists' ||
  'get_playlist_tracks' ||
  'create_playlist' ||
  'add_to_playlist' ||
  'remove_from_playlist' => KIcons.playlists,
  'get_listening_stats' || 'get_library_overview' => KIcons.stats,
  _ => KIcons.advanced,
};

/// One line for the card header: "50 / 1,284 songs" ("items" for a tool
/// that does not list songs) for a list ("· the AI can look further" when the
/// total is larger than the rows returned), source counts for source tools,
/// else the first line.
String toolSummary(
  AppLocalizations l10n,
  String tool,
  String resultText, {
  ToolCallPart? call,
  SentPart? sent,
  bool isError = false,
}) => toolSummaryFromDecoded(
  l10n,
  tool,
  resultText,
  decodeToolResult(resultText),
  call: call,
  sent: sent,
  isError: isError,
);

/// Computes the header summary from an already-decoded JSON object [decoded]
/// without decoding [resultText] again (audit 09-18).
String toolSummaryFromDecoded(
  AppLocalizations l10n,
  String tool,
  String resultText,
  Map<String, Object?>? decoded, {
  ToolCallPart? call,
  SentPart? sent,
  bool isError = false,
}) {
  final text = resultText.trim();
  if (text.isEmpty) return '';
  if (isSourceTool(tool)) {
    return sourceToolSummary(
      l10n,
      tool: tool,
      resultText: text,
      decoded: decoded,
      call: call,
      sent: sent,
      isError: isError,
    );
  }
  final items = itemsOfDecodedResult(decoded);
  if (items != null) {
    final total = decoded?['total'];
    // "songs" only for the tools that list songs; a playlist list is not.
    final songs = isSongListTool(tool);
    if (total is! int) {
      return songs
          ? l10n.aiChatToolSummaryCount(items.length)
          : l10n.aiChatToolSummaryItemsCount(items.length);
    }
    final more = total > items.length;
    if (songs) {
      return more
          ? l10n.aiChatToolSummaryListMore(items.length, total)
          : l10n.aiChatToolSummaryList(items.length, total);
    }
    return more
        ? l10n.aiChatToolSummaryItemsMore(items.length, total)
        : l10n.aiChatToolSummaryItems(items.length, total);
  }
  // A JSON object that is not a list: a readable line, never the raw JSON.
  if (decoded != null) {
    if (tool == 'get_library_overview') {
      final songs = decoded['songs'];
      final albums = decoded['albums'];
      final artists = decoded['artists'];
      if (songs is int && albums is int && artists is int) {
        return l10n.aiChatToolSummaryOverview(songs, albums, artists);
      }
    }
    return l10n.aiChatToolSummaryDone;
  }
  if (text == toolTimedOutText) {
    return l10n.aiChatToolErrTimeout(defaultToolTimeout.inSeconds);
  }
  final first = text.split('\n').first;
  return first.length > 80 ? '${first.substring(0, 79)}…' : first;
}

/// Arguments of a call as the open card shows them.
String toolArgsPreview(Map<String, Object?>? args, String? rawArgs) {
  if (args != null) {
    if (args.isEmpty) return '';
    return const JsonEncoder.withIndent('  ').convert(args);
  }
  return rawArgs ?? '';
}
