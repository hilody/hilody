import 'dart:convert';

import '../conversation/parts.dart';
import '../settings/tool_groups.dart';
import '../text/text_sanitizer.dart';
import 'ai_tool.dart';
import 'ai_tool_registry.dart';
import 'item_caps.dart';
import 'source_port.dart';
import 'source_refs.dart';
import 'tool_args.dart';
import 'tool_env.dart';
import 'tool_rows.dart';

/// The three online music-source read tools.
final AiToolProvider sourceToolProvider = BuiltinToolProvider(const [
  ListSourcesTool(),
  SearchSourceTool(),
  BrowseSourceTool(),
]);

/// Worst-case 18-digit track id string used when pre-budgeting rows before
/// inserting songs into the database.
const String worstCaseTrackIdPlaceholder = '999999999999999999';

/// Worst-case handle prefix width used when pre-budgeting before issuing real
/// row-id handles.
const int worstCaseHandleRowId = 999999999;

const int _headTextMaxRunes = 200;

/// How many rows of each section fit within [toolResultMaxBytes].
class SourceBudgetChoice {
  const SourceBudgetChoice({
    required this.songCount,
    required this.collectionCount,
    required this.genreCount,
    required this.tabCount,
    required this.cut,
  });

  final int songCount;
  final int collectionCount;
  final int genreCount;
  final int tabCount;
  final int cut;
}

/// Cleans a header string (`source`, `info.title`, `info.artist`) through
/// [sanitizeText] and clips it to [_headTextMaxRunes].
String sanitizeSourceHeadText(String value) {
  final clean = sanitizeText(value);
  return clean.runes.length <= _headTextMaxRunes
      ? clean
      : '${clipRunes(clean, _headTextMaxRunes - 1)}…';
}

/// Formats one song row: `trackId|title|artist|album|durationSec`.
String sourceSongRowText(
  Object trackId, {
  required String title,
  String? artist,
  String? album,
  int? durationSec,
}) => joinRow([trackId, title, artist, album, durationSec]);

/// Formats one collection row: `ref|kind|title|artist`.
String sourceCollectionRowText(
  String handle, {
  required String kind,
  required String title,
  String? artist,
}) => joinRow([handle, kind, title, artist]);

/// Formats one genre or tab row: `ref|title`.
String sourceNamedRefRowText(String handle, String title) =>
    joinRow([handle, title]);

Map<String, Object?>? _encodeInfo(SourceDetailInfo? info) {
  if (info == null) return null;
  return {
    'title': sanitizeSourceHeadText(info.title),
    if (info.artist != null) 'artist': sanitizeSourceHeadText(info.artist!),
    if (info.year != null) 'year': info.year,
    if (info.trackCount != null) 'trackCount': info.trackCount,
  };
}

Map<String, Object?> _buildSourcePayload({
  required String sourceName,
  required SourceDetailInfo? info,
  required List<String> items,
  required List<String> collections,
  required List<String> genres,
  required List<String> tabs,
  required int cut,
  required String? nextHandle,
}) => {
  'source': sanitizeSourceHeadText(sourceName),
  if (info != null) 'info': _encodeInfo(info),
  'items': items,
  if (collections.isNotEmpty) 'collections': collections,
  if (genres.isNotEmpty) 'genres': genres,
  if (tabs.isNotEmpty) 'tabs': tabs,
  'cut': cut,
  'next': ?nextHandle,
};

int _utf8JsonBytes(Map<String, Object?> payload) =>
    utf8.encode(jsonEncode(payload)).length;

int _maxFittingPrefix(int total, bool Function(int count) fits) {
  if (total <= 0) return 0;
  if (fits(total)) return total;
  var low = 0;
  var high = total - 1;
  while (low < high) {
    final mid = (low + high + 1) >> 1;
    if (fits(mid)) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return low;
}

/// Picks prefixes of [songRows], [collectionRows], [tabRows], and [genreRows]
/// so the encoded JSON payload stays `<= maxBytes`. Shared between
/// `SourcePortImpl` (pre-insert with worst-case ids/handles) and
/// `SourceTools` (final formatting).
SourceBudgetChoice budgetSourceRows({
  required String sourceName,
  SourceDetailInfo? info,
  required List<String> songRows,
  required List<String> collectionRows,
  List<String> genreRows = const [],
  List<String> tabRows = const [],
  required int initialCut,
  String? nextHandle,
  int maxBytes = toolResultMaxBytes,
}) {
  final totalCards = songRows.length + collectionRows.length;

  int cutFor(int songs, int collections) =>
      initialCut + (totalCards - songs - collections);

  final keptSongs = _maxFittingPrefix(
    songRows.length,
    (n) =>
        _utf8JsonBytes(
          _buildSourcePayload(
            sourceName: sourceName,
            info: info,
            items: songRows.sublist(0, n),
            collections: const [],
            genres: const [],
            tabs: const [],
            cut: cutFor(n, 0),
            nextHandle: nextHandle,
          ),
        ) <=
        maxBytes,
  );
  final keptSongList = songRows.sublist(0, keptSongs);

  final keptCollections = _maxFittingPrefix(
    collectionRows.length,
    (n) =>
        _utf8JsonBytes(
          _buildSourcePayload(
            sourceName: sourceName,
            info: info,
            items: keptSongList,
            collections: collectionRows.sublist(0, n),
            genres: const [],
            tabs: const [],
            cut: cutFor(keptSongs, n),
            nextHandle: nextHandle,
          ),
        ) <=
        maxBytes,
  );
  final keptCollectionList = collectionRows.sublist(0, keptCollections);
  final finalCut = cutFor(keptSongs, keptCollections);

  final keptTabs = _maxFittingPrefix(
    tabRows.length,
    (n) =>
        _utf8JsonBytes(
          _buildSourcePayload(
            sourceName: sourceName,
            info: info,
            items: keptSongList,
            collections: keptCollectionList,
            genres: const [],
            tabs: tabRows.sublist(0, n),
            cut: finalCut,
            nextHandle: nextHandle,
          ),
        ) <=
        maxBytes,
  );
  final keptTabList = tabRows.sublist(0, keptTabs);

  final keptGenres = _maxFittingPrefix(
    genreRows.length,
    (n) =>
        _utf8JsonBytes(
          _buildSourcePayload(
            sourceName: sourceName,
            info: info,
            items: keptSongList,
            collections: keptCollectionList,
            genres: genreRows.sublist(0, n),
            tabs: keptTabList,
            cut: finalCut,
            nextHandle: nextHandle,
          ),
        ) <=
        maxBytes,
  );

  return SourceBudgetChoice(
    songCount: keptSongs,
    collectionCount: keptCollections,
    genreCount: keptGenres,
    tabCount: keptTabs,
    cut: finalCut,
  );
}

/// Validates and trims a search query (1-[sourceQueryMaxRunes] Unicode code
/// points). Returns null when invalid.
String? validateSourceQuery(String raw) {
  final trimmed = raw.trim();
  final len = trimmed.runes.length;
  if (len < 1 || len > sourceQueryMaxRunes) return null;
  return trimmed;
}

class ListSourcesTool extends AiTool {
  const ListSourcesTool();

  @override
  String get name => 'list_sources';

  @override
  String get description =>
      'Lists installed online music sources with their state and supported '
      'pages (no network). `items` rows are "sourceId|name|state|pages" '
      '(state is ready, locked, paused, needsSetup, or broken; paused includes '
      'retry seconds). `current` is the default sourceId when available.';

  @override
  AiToolGroup get group => AiToolGroup.onlineSources;

  @override
  Map<String, Object?> get parameters => objectSchema(const {});

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) async {
    final List<SourceInfo> list;
    try {
      list = await env.sources.sources();
    } on SourcePortUnavailable catch (e) {
      return ToolOutcome.error(e.message, sent: const ToolSent.nothing());
    }
    String? currentId;
    final rows = <String>[];
    for (final s in list) {
      if (s.current) currentId = s.id;
      final stateText = switch (s.state) {
        SourceState.paused
            when s.retryAfter != null && s.retryAfter!.inSeconds > 0 =>
          'paused (${s.retryAfter!.inSeconds}s)',
        _ => s.state.name,
      };
      rows.add(joinRow([s.id, s.name, stateText, s.pages.join(',')]));
    }
    final kept = _maxFittingPrefix(
      rows.length,
      (n) =>
          _utf8JsonBytes({
            if (currentId != null) 'current': sanitizeSourceHeadText(currentId),
            'items': rows.sublist(0, n),
            'format': 'sourceId|name|state|pages',
          }) <=
          toolResultMaxBytes,
    );
    return ToolOutcome.ok(
      jsonEncode({
        if (currentId != null) 'current': sanitizeSourceHeadText(currentId),
        'items': rows.sublist(0, kept),
        'format': 'sourceId|name|state|pages',
      }),
      sent: const ToolSent.nothing(),
    );
  }
}

class SearchSourceTool extends AiTool {
  const SearchSourceTool();

  @override
  String get name => 'search_source';

  @override
  String get description =>
      'Searches one installed online music source. Sends `query` to the '
      'source host. Song rows in `items` are '
      '"trackId|title|artist|album|durationSec" where `trackId` is a Hilody '
      'song id usable with play_tracks, queue_tracks, and playlist tools. '
      '`collections` rows are "ref|kind|title|artist" where `ref` is an '
      'app-issued handle to pass to browse_source. `cut` counts cards dropped '
      'past `limit`; copy `next` to fetch the next page.';

  @override
  AiToolGroup get group => AiToolGroup.onlineSources;

  @override
  Map<String, Object?> get parameters => objectSchema(
    {
      'query': {
        'type': 'string',
        'description': 'Search query (1-200 characters).',
      },
      'source': {
        'type': 'string',
        'description':
            'Optional sourceId or unique source name from list_sources. '
            'Defaults to the current source.',
      },
      'limit': limitProperty(
        sourcePageMax,
        description: 'Max total rows (songs + collections), 1-50, default 20.',
      ),
      'next': {
        'type': 'string',
        'description':
            'Optional next-page handle copied from a previous result.',
      },
    },
    required: const ['query'],
  );

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) async {
    final query = validateSourceQuery(args.string('query')!);
    if (query == null) {
      return const ToolOutcome.error(
        'query must be 1-200 characters',
        sent: ToolSent.nothing(),
      );
    }
    final limit = args.intOr('limit', sourcePageDefault);
    final sourceArg = args.string('source');
    final nextHandle = args.string('next');

    final List<SourceInfo> list;
    try {
      list = await env.sources.sources();
    } on SourcePortUnavailable catch (e) {
      return ToolOutcome.error(e.message, sent: const ToolSent.nothing());
    }

    final resolution = resolveSourceInfo(
      list,
      sourceArg == null
          ? const SourceTarget.current()
          : SourceTarget.named(sourceArg),
    );
    if (resolution is SourceNotResolved) {
      return ToolOutcome.error(
        resolution.reason,
        sent: const ToolSent.nothing(),
      );
    }
    final info = (resolution as SourceResolved).info;

    if (!info.pages.contains('search')) {
      return ToolOutcome.error(
        'page search is not supported by ${sanitizeSourceHeadText(info.name)}',
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }

    final capError = await _checkTurnCap(env, info);
    if (capError != null) return capError;

    String? nextToken;
    if (nextHandle != null) {
      final refs = await env.sourceRefs();
      nextToken = resolveSourceNextHandle(
        refs,
        installId: info.id,
        handle: nextHandle,
      );
      if (nextToken == null) {
        return ToolOutcome.error(
          refNotFromResultText,
          sent: ToolSent.nothing(installId: info.id, source: info.name),
        );
      }
    }

    final answer = await env.sources.search(
      SourceTarget.install(info.id),
      query,
      nextToken: nextToken,
      limit: limit,
      ctx: SourceCallCtx(cancelled: env.cancelled, recordSent: env.recordSent),
    );
    return _answerToOutcome(answer, limit: limit, rowId: env.callRowId);
  }
}

class BrowseSourceTool extends AiTool {
  const BrowseSourceTool();

  @override
  String get name => 'browse_source';

  @override
  String get description =>
      'Browses one page of an installed online music source: home, genres, '
      'genre, tab, album, playlist, artist, or related. Pass `ref` (handle '
      'copied from a previous result) for genre, tab, album, playlist, or '
      'artist; pass `trackId` (Hilody song id) for related. Song rows in '
      '`items` are "trackId|title|artist|album|durationSec" (`trackId` works '
      'with play_tracks, queue_tracks, and playlist tools). `collections` rows '
      'are "ref|kind|title|artist"; `genres` and `tabs` rows are "ref|title". '
      '`info` gives title, artist, year, trackCount. `cut` counts cards '
      'dropped past `limit`; copy `next` to fetch the next page.';

  @override
  AiToolGroup get group => AiToolGroup.onlineSources;

  @override
  Map<String, Object?> get parameters => objectSchema(
    {
      'page': {
        'type': 'string',
        'enum': const [
          'home',
          'genres',
          'genre',
          'tab',
          'album',
          'playlist',
          'artist',
          'related',
        ],
        'description': 'Page to browse.',
      },
      'source': {
        'type': 'string',
        'description':
            'Optional sourceId or unique source name from list_sources. '
            'Defaults to the current source (or the seed song source for '
            'related).',
      },
      'ref': {
        'type': 'string',
        'description':
            'Handle copied from a previous result; required for genre, tab, '
            'album, playlist, and artist.',
      },
      'trackId': {
        'type': 'integer',
        'minimum': 1,
        'description':
            'Hilody song id of an online song; required for related.',
      },
      'limit': limitProperty(
        sourcePageMax,
        description: 'Max total rows (songs + collections), 1-50, default 20.',
      ),
      'next': {
        'type': 'string',
        'description':
            'Optional next-page handle copied from a previous result.',
      },
    },
    required: const ['page'],
  );

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) async {
    final page = SourcePage.fromWire(args.string('page')!);
    if (page == null) {
      return const ToolOutcome.error(
        'page not supported',
        sent: ToolSent.nothing(),
      );
    }
    final sourceArg = args.string('source');
    final refHandle = args.string('ref');
    final trackId = args['trackId'] as int?;
    final nextHandle = args.string('next');
    final limit = args.intOr('limit', sourcePageDefault);

    final argError = _validateBrowsePageArgs(
      page,
      refHandle: refHandle,
      trackId: trackId,
      nextHandle: nextHandle,
    );
    if (argError != null) {
      return ToolOutcome.error(argError, sent: const ToolSent.nothing());
    }

    final SourceInfo info;
    if (page == SourcePage.related) {
      final seed = await env.sources.seedTrack(trackId!);
      final String seedInstallId;
      switch (seed) {
        case SeedTrackNotFound():
          return const ToolOutcome.error(
            'not found (online results expire after a day; search again)',
            sent: ToolSent.nothing(),
          );
        case SeedTrackNotOnline():
          return const ToolOutcome.error(
            'track is not from an online source',
            sent: ToolSent.nothing(),
          );
        case SeedTrackFound(:final installId):
          seedInstallId = installId;
      }

      final List<SourceInfo> list;
      try {
        list = await env.sources.sources();
      } on SourcePortUnavailable catch (e) {
        return ToolOutcome.error(e.message, sent: const ToolSent.nothing());
      }

      final resolution = resolveSourceInfo(
        list,
        sourceArg == null
            ? SourceTarget.install(seedInstallId)
            : SourceTarget.named(sourceArg),
      );
      if (resolution is SourceNotResolved) {
        return ToolOutcome.error(
          resolution.reason,
          sent: const ToolSent.nothing(),
        );
      }
      info = (resolution as SourceResolved).info;
      if (info.id != seedInstallId) {
        return ToolOutcome.error(
          'track does not belong to source ${sanitizeSourceHeadText(info.name)}',
          sent: ToolSent.nothing(installId: info.id, source: info.name),
        );
      }
    } else {
      final List<SourceInfo> list;
      try {
        list = await env.sources.sources();
      } on SourcePortUnavailable catch (e) {
        return ToolOutcome.error(e.message, sent: const ToolSent.nothing());
      }
      final resolution = resolveSourceInfo(
        list,
        sourceArg == null
            ? const SourceTarget.current()
            : SourceTarget.named(sourceArg),
      );
      if (resolution is SourceNotResolved) {
        return ToolOutcome.error(
          resolution.reason,
          sent: const ToolSent.nothing(),
        );
      }
      info = (resolution as SourceResolved).info;
    }

    if (!info.supportsPage(page)) {
      return ToolOutcome.error(
        'page ${page.wire} is not supported by '
        '${sanitizeSourceHeadText(info.name)}',
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }

    final capError = await _checkTurnCap(env, info);
    if (capError != null) return capError;

    // Read conversation handles at most once per tool call.
    SentHandle? resolvedRef;
    String? resolvedNext;
    if (refHandle != null || nextHandle != null) {
      final refs = await env.sourceRefs();
      if (refHandle != null) {
        resolvedRef = resolveSourceItemHandle(
          refs,
          installId: info.id,
          handle: refHandle,
          expectedKind: page.wire,
        );
        if (resolvedRef == null) {
          return ToolOutcome.error(
            refNotFromResultText,
            sent: ToolSent.nothing(installId: info.id, source: info.name),
          );
        }
      }
      if (nextHandle != null) {
        resolvedNext = resolveSourceNextHandle(
          refs,
          installId: info.id,
          handle: nextHandle,
        );
        if (resolvedNext == null) {
          return ToolOutcome.error(
            refNotFromResultText,
            sent: ToolSent.nothing(installId: info.id, source: info.name),
          );
        }
      }
    }

    final answer = await env.sources.browse(
      SourceTarget.install(info.id),
      page,
      value: resolvedRef?.value,
      valueTitle: resolvedRef?.title,
      seedTrackId: trackId,
      nextToken: resolvedNext,
      limit: limit,
      ctx: SourceCallCtx(cancelled: env.cancelled, recordSent: env.recordSent),
    );
    return _answerToOutcome(answer, limit: limit, rowId: env.callRowId);
  }
}

String? _validateBrowsePageArgs(
  SourcePage page, {
  required String? refHandle,
  required int? trackId,
  required String? nextHandle,
}) {
  switch (page) {
    case SourcePage.home:
    case SourcePage.genres:
      if (refHandle != null) return '${page.wire} does not take ref';
      if (trackId != null) return '${page.wire} does not take trackId';
      if (nextHandle != null) return '${page.wire} does not support next';
      return null;
    case SourcePage.genre:
    case SourcePage.tab:
    case SourcePage.album:
    case SourcePage.playlist:
    case SourcePage.artist:
      if (refHandle == null || refHandle.trim().isEmpty) {
        return '${page.wire} requires ref from a previous result';
      }
      if (trackId != null) return '${page.wire} does not take trackId';
      return null;
    case SourcePage.related:
      if (trackId == null) return 'related requires trackId';
      if (refHandle != null) return 'related does not take ref';
      return null;
  }
}

Future<ToolOutcome?> _checkTurnCap(ToolEnv env, SourceInfo info) async {
  final usage = await env.turnUsage();
  if (usage.isSourceRateLimited(info.id)) {
    return ToolOutcome.error(
      'source was rate-limited this turn; do not retry this turn',
      sent: ToolSent.nothing(installId: info.id, source: info.name),
    );
  }
  if (!usage.canRunSource(info.id)) {
    final reason = usage.sourceRuns >= maxSourceRunsPerTurn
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
      return _formatSourceOk(answer, limit: limit, rowId: rowId);
  }
}

ToolOutcome _formatSourceOk(
  SourceOk ok, {
  required int limit,
  required int rowId,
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
  final candidateNextHandle = ok.nextToken == null ? null : 'n$rowId';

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
  final finalNext = ok.nextToken == null
      ? null
      : issuer.issueNext(ok.nextToken!);

  final payload = _buildSourcePayload(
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
    runs: ok.sent.runs,
    handles: {...ok.sent.handles, ...issuer.handles},
    rateLimited: ok.sent.rateLimited,
  );
  return ToolOutcome.ok(jsonEncode(payload), sent: finalSent);
}
