import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Variable;

import '../../database/app_database.dart';
import '../../database/tables.dart' show SourceKind, TrackStatus;
import '../../media/domain/track_id.dart';
import '../../online/data/run/online_browse_client.dart';
import '../../online/data/run/streaming_run_client.dart';
import '../../online/data/tracks/online_track_writer.dart';
import '../../online/domain/contract/declared_scripts.dart';
import '../../online/domain/contract/genre_list.dart';
import '../../online/domain/contract/home_answer.dart';
import '../../online/domain/contract/online_capabilities.dart';
import '../../online/domain/contract/online_card.dart';
import '../../online/domain/contract/online_detail.dart';
import '../../online/domain/contract/online_page.dart';
import '../../online/domain/contract/script_call.dart';
import '../../online/domain/contract/source_scripts.dart';
import '../../online/domain/failure/online_failure.dart';
import '../../online/domain/source/source_list.dart';
import '../../online/state/actions/online_fetch_play.dart' show detailPlayCards;
import '../../plugins/data/run/plugin_pauses.dart';
import '../../plugins/data/run/run_cancel.dart';
import '../../plugins/data/store/plugin_config_store.dart';
import '../../plugins/data/store/plugin_config_values.dart';
import '../../plugins/data/store/plugin_row_types.dart';
import '../../plugins/data/store/plugin_rows.dart';
import '../../plugins/domain/config/config_required.dart';
import '../../plugins/domain/package/plugin_kind.dart';
import '../../plugins/domain/run/run_outcome.dart';
import '../../plugins/domain/run/run_request.dart';
import '../domain/conversation/parts.dart';
import '../domain/tools/ai_tool.dart';
import '../domain/tools/source_port.dart';
import '../domain/tools/source_refs.dart';
import '../domain/tools/source_tools.dart';

/// How long an AI source run waits for its per-install queue slot before
/// failing `busy` (S9).
const Duration aiSourceQueueMaxWait = Duration(seconds: 5);

/// How often [SourcePortImpl] polls `SourceCallCtx.cancelled` to forward
/// cancellation to the plugin runner's `RunCancel` (S4).
const Duration aiSourceCancelPollInterval = Duration(milliseconds: 250);

/// Live implementation of [SourcePort] over the online and plugins modules.
///
/// Dependencies are supplied as lazy readers so constructing `ToolEnv` never
/// eagerly opens the database or online clients when a call does not touch
/// sources.
class SourcePortImpl implements SourcePort {
  SourcePortImpl({
    required this.readSources,
    required this.readScripts,
    required this.readPauses,
    required this.readPluginRows,
    required this.readConfigStore,
    required this.readSearchClient,
    required this.readBrowseClient,
    required this.readTrackWriter,
    required this.readDb,
    DateTime Function()? now,
    this.cancelPollInterval = aiSourceCancelPollInterval,
    this.queueMaxWait = aiSourceQueueMaxWait,
  }) : _now = now ?? DateTime.now;

  final Future<OnlineSourcesView> Function() readSources;
  final Future<SourceScripts> Function(String installId) readScripts;
  final PluginPauses Function() readPauses;
  final PluginRows Function() readPluginRows;
  final PluginConfigStore Function() readConfigStore;
  final StreamingRunClient Function() readSearchClient;
  final OnlineBrowseClient Function() readBrowseClient;
  final OnlineTrackWriter Function() readTrackWriter;
  final AppDatabase Function() readDb;
  final DateTime Function() _now;
  final Duration cancelPollInterval;
  final Duration queueMaxWait;

  @override
  Future<List<SourceInfo>> sources() async {
    final view = await readSources();
    final pauses = readPauses();
    final pluginRows = readPluginRows();
    final configStore = readConfigStore();
    final out = <SourceInfo>[];
    for (final row in view.rows) {
      final (:state, :retryAfter) = await _stateOf(
        row,
        pauses: pauses,
        pluginRows: pluginRows,
        configStore: configStore,
      );
      out.add(
        SourceInfo(
          id: row.installId,
          name: row.name,
          state: state,
          retryAfter: retryAfter,
          pages: _pagesOf(row.capabilities),
          current: row.isCurrent,
        ),
      );
    }
    return out;
  }

  Future<({SourceState state, Duration? retryAfter})> _stateOf(
    SourceRowData row, {
    required PluginPauses pauses,
    required PluginRows pluginRows,
    required PluginConfigStore configStore,
  }) async {
    if (row.broken) return (state: SourceState.broken, retryAfter: null);
    if (row.locked) return (state: SourceState.locked, retryAfter: null);

    final pluginRow = await pluginRows.liveById(row.installId);
    final manifest = pluginRow == null
        ? null
        : pluginRows.manifestOf(pluginRow);
    if (pluginRow == null || manifest == null) {
      return (state: SourceState.broken, retryAfter: null);
    }
    if (manifest.config.any((f) => f.required)) {
      final stored = await configStore.read(row.installId);
      final values = resolveRunConfig(manifest.config, stored);
      if (missingRequiredConfig(manifest.config, values).isNotEmpty) {
        return (state: SourceState.needsSetup, retryAfter: null);
      }
    }

    final until = pauses.until(row.installId);
    if (until != null) {
      final remaining = until.difference(_now());
      if (remaining > Duration.zero) {
        return (state: SourceState.paused, retryAfter: remaining);
      }
    }
    return (state: SourceState.ready, retryAfter: null);
  }

  List<String> _pagesOf(OnlineCapabilities? caps) {
    if (caps == null) return const [];
    return [
      'search',
      if (caps.home) 'home',
      if (caps.genre) ...const ['genres', 'genre'],
      if (caps.album) 'album',
      if (caps.playlist) 'playlist',
      if (caps.artist) 'artist',
      if (caps.related) 'related',
    ];
  }

  @override
  Future<SeedTrackLookup> seedTrack(int trackId) async {
    final detail = await _lookupSeedTrack(trackId);
    return switch (detail) {
      _SeedFound(:final installId) => SeedTrackFound(installId: installId),
      _SeedNotOnline() => const SeedTrackNotOnline(),
      _SeedNotFound() => const SeedTrackNotFound(),
    };
  }

  Future<_SeedDetail> _lookupSeedTrack(int trackId) async {
    final rows = await readDb()
        .customSelect(
          'SELECT t.status, t.dup_hidden, t.locator, t.title, '
          's.kind AS source_kind, s.root AS source_root, '
          's.account AS source_account, s.deleted_at AS source_deleted_at '
          'FROM tracks t '
          'JOIN sources s ON s.id = t.source_id '
          'WHERE t.id = ?',
          variables: [Variable.withInt(trackId)],
        )
        .get();
    if (rows.isEmpty) return const _SeedNotFound();
    final r = rows.single;
    if (r.readNullable<int>('source_deleted_at') != null) {
      return const _SeedNotFound();
    }
    final status = r.read<String>('status');
    final dupHidden = r.read<int>('dup_hidden');
    if (status == TrackStatus.missing ||
        status == TrackStatus.hidden ||
        dupHidden != 0) {
      return const _SeedNotFound();
    }
    final sourceKind = r.read<String>('source_kind');
    final root = r.readNullable<String>('source_root');
    if (status != TrackStatus.remote ||
        sourceKind != SourceKind.plugin ||
        root == null) {
      return const _SeedNotOnline();
    }
    final account = r.readNullable<String>('source_account');
    final live = await readPluginRows().liveById(root);
    if (live == null ||
        live.kind != PluginKind.streaming.wire ||
        pluginSourceAccount(live) != account) {
      return const _SeedNotFound();
    }
    return _SeedFound(
      installId: root,
      itemId: r.read<String>('locator'),
      title: r.readNullable<String>('title'),
    );
  }

  @override
  Future<SourceAnswer> search(
    SourceTarget target,
    String query, {
    String? nextToken,
    required int limit,
    required SourceCallCtx ctx,
  }) async {
    final trimmed = validateSourceQuery(query);
    if (trimmed == null) {
      return const SourceRefused('query must be 1-200 characters');
    }
    final clampedLimit = limit.clamp(1, sourcePageMax);

    final List<SourceInfo> list;
    try {
      list = await sources();
    } on SourcePortUnavailable catch (e) {
      return SourceRefused(e.message);
    }

    final resolved = resolveSourceInfo(list, target);
    if (resolved is SourceNotResolved) {
      return SourceRefused(resolved.reason);
    }
    final info = (resolved as SourceResolved).info;
    if (!info.pages.contains('search')) {
      return SourceRefused(
        'page search is not supported by ${sanitizeSourceHeadText(info.name)}',
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }
    if (ctx.cancelled()) {
      return SourceRefused(
        'cancelled',
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }

    final tracker = _SentTracker(
      installId: info.id,
      sourceName: info.name,
      ctx: ctx,
    );
    return _withCancelScope(ctx, (cancel, isTimedOut) async {
      final OnlineResult<PageRead> result;
      try {
        result = await readSearchClient().search(
          info.id,
          trimmed,
          next: nextToken,
          cancel: cancel,
          aiOptions: tracker.options(pageLabel: null, maxWait: queueMaxWait),
        );
      } on ArgumentError {
        return SourceRefused(
          'query must be 1-200 characters',
          sent: tracker.finish(),
        );
      }
      return switch (result) {
        OnlineOk(:final value) => _materializePage(
          info: info,
          page: value.page,
          limit: clampedLimit,
          includeNext: true,
          cancel: cancel,
          isTimedOut: isTimedOut,
          ctx: ctx,
          tracker: tracker,
        ),
        OnlineFailed(:final failure) => _failedFromOnline(failure, tracker),
        OnlineAbandoned() => _abandoned(
          isTimedOut: isTimedOut,
          ctx: ctx,
          tracker: tracker,
        ),
      };
    });
  }

  @override
  Future<SourceAnswer> browse(
    SourceTarget target,
    SourcePage page, {
    String? value,
    String? valueTitle,
    int? seedTrackId,
    String? nextToken,
    required int limit,
    required SourceCallCtx ctx,
  }) async {
    final clampedLimit = limit.clamp(1, sourcePageMax);

    _SeedFound? seed;
    final SourceInfo info;
    if (page == SourcePage.related) {
      if (seedTrackId == null) {
        return const SourceRefused('related requires trackId');
      }
      final lookup = await _lookupSeedTrack(seedTrackId);
      switch (lookup) {
        case _SeedNotFound():
          return const SourceRefused(
            'not found (online results expire after a day; search again)',
          );
        case _SeedNotOnline():
          return const SourceRefused('track is not from an online source');
        case _SeedFound():
          seed = lookup;
      }
      final List<SourceInfo> list;
      try {
        list = await sources();
      } on SourcePortUnavailable catch (e) {
        return SourceRefused(e.message);
      }
      final resolved = resolveSourceInfo(
        list,
        target is CurrentSourceTarget
            ? SourceTarget.install(seed.installId)
            : target,
      );
      if (resolved is SourceNotResolved) {
        return SourceRefused(resolved.reason);
      }
      info = (resolved as SourceResolved).info;
      if (info.id != seed.installId) {
        return SourceRefused(
          'track does not belong to source ${sanitizeSourceHeadText(info.name)}',
          sent: ToolSent.nothing(installId: info.id, source: info.name),
        );
      }
    } else {
      final List<SourceInfo> list;
      try {
        list = await sources();
      } on SourcePortUnavailable catch (e) {
        return SourceRefused(e.message);
      }
      final resolved = resolveSourceInfo(list, target);
      if (resolved is SourceNotResolved) {
        return SourceRefused(resolved.reason);
      }
      info = (resolved as SourceResolved).info;
    }

    if (!info.supportsPage(page)) {
      return SourceRefused(
        'page ${page.wire} is not supported by '
        '${sanitizeSourceHeadText(info.name)}',
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }

    ({String script, String input})? scriptRef;
    switch (page) {
      case SourcePage.genre:
      case SourcePage.tab:
        scriptRef = decodeScriptCallHandleValue(value);
        if (scriptRef == null) {
          return SourceRefused(
            refNotFromResultText,
            sent: ToolSent.nothing(installId: info.id, source: info.name),
          );
        }
      case SourcePage.album:
      case SourcePage.playlist:
      case SourcePage.artist:
        if (value == null || value.isEmpty) {
          return SourceRefused(
            refNotFromResultText,
            sent: ToolSent.nothing(installId: info.id, source: info.name),
          );
        }
      case SourcePage.home:
      case SourcePage.genres:
      case SourcePage.related:
        break;
    }

    final scriptsState = await readScripts(info.id);
    final DeclaredScripts scripts;
    switch (scriptsState) {
      case SourceScriptsLoading():
        return SourceRefused(
          'source list not ready, try again',
          sent: ToolSent.nothing(installId: info.id, source: info.name),
        );
      case SourceNotInstalled():
        return SourceRefused(
          'unknown source; call list_sources',
          sent: ToolSent.nothing(installId: info.id, source: info.name),
        );
      case SourceUnreadable():
        return SourceRefused(
          'source is broken',
          sent: ToolSent.nothing(installId: info.id, source: info.name),
        );
      case SourceLocked():
        return SourceRefused(
          'source is locked (Free allows 2 sources)',
          sent: ToolSent.nothing(installId: info.id, source: info.name),
        );
      case SourceReady(scripts: final s):
        scripts = s;
    }

    if (ctx.cancelled()) {
      return SourceRefused(
        'cancelled',
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }

    final tracker = _SentTracker(
      installId: info.id,
      sourceName: info.name,
      ctx: ctx,
    );
    return _withCancelScope(ctx, (cancel, isTimedOut) async {
      final client = readBrowseClient();
      switch (page) {
        case SourcePage.home:
          return _runHome(
            info: info,
            scripts: scripts,
            client: client,
            limit: clampedLimit,
            cancel: cancel,
            isTimedOut: isTimedOut,
            ctx: ctx,
            tracker: tracker,
          );
        case SourcePage.genres:
          final result = await client.genres(
            scripts,
            cancel: cancel,
            aiOptions: tracker.options(
              pageLabel: 'genres',
              maxWait: queueMaxWait,
            ),
          );
          return switch (result) {
            OnlineOk(:final value) => _materializeGenres(
              info: info,
              read: value,
              tracker: tracker,
            ),
            OnlineFailed(:final failure) => _failedFromOnline(failure, tracker),
            OnlineAbandoned() => _abandoned(
              isTimedOut: isTimedOut,
              ctx: ctx,
              tracker: tracker,
            ),
          };
        case SourcePage.genre:
        case SourcePage.tab:
          final call = ScriptCall(
            installId: scripts.installId,
            script: scriptRef!.script,
            input: scriptRef.input,
          );
          final OnlineResult<PageRead> result;
          try {
            result = await client.page(
              scripts,
              call,
              next: nextToken,
              cancel: cancel,
              aiOptions: tracker.options(
                pageLabel: page.wire,
                itemTitle: valueTitle,
                maxWait: queueMaxWait,
              ),
            );
          } on ArgumentError {
            return SourceRefused(refNotFromResultText, sent: tracker.finish());
          }
          return switch (result) {
            OnlineOk(:final value) => _materializePage(
              info: info,
              page: value.page,
              limit: clampedLimit,
              includeNext: true,
              cancel: cancel,
              isTimedOut: isTimedOut,
              ctx: ctx,
              tracker: tracker,
            ),
            OnlineFailed(:final failure) => _failedFromOnline(failure, tracker),
            OnlineAbandoned() => _abandoned(
              isTimedOut: isTimedOut,
              ctx: ctx,
              tracker: tracker,
            ),
          };
        case SourcePage.album:
        case SourcePage.playlist:
        case SourcePage.artist:
          final OnlineResult<DetailRead> result;
          try {
            final opts = tracker.options(
              pageLabel: page.wire,
              itemTitle: valueTitle,
              maxWait: queueMaxWait,
            );
            result = switch (page) {
              SourcePage.album => await client.album(
                scripts,
                value!,
                next: nextToken,
                albumTitle: valueTitle,
                cancel: cancel,
                aiOptions: opts,
              ),
              SourcePage.playlist => await client.playlist(
                scripts,
                value!,
                next: nextToken,
                cancel: cancel,
                aiOptions: opts,
              ),
              SourcePage.artist => await client.artist(
                scripts,
                value!,
                next: nextToken,
                cancel: cancel,
                aiOptions: opts,
              ),
              _ => throw StateError('unreachable'),
            };
          } on ArgumentError {
            return SourceRefused(
              'invalid source item id',
              sent: tracker.finish(),
            );
          }
          final cardKind = switch (page) {
            SourcePage.album => OnlineCardKind.album,
            SourcePage.playlist => OnlineCardKind.playlist,
            SourcePage.artist => OnlineCardKind.artist,
            _ => throw StateError('unreachable'),
          };
          return switch (result) {
            OnlineOk(:final value) => _materializeDetail(
              info: info,
              kind: cardKind,
              detail: value.detail,
              limit: clampedLimit,
              cancel: cancel,
              isTimedOut: isTimedOut,
              ctx: ctx,
              tracker: tracker,
            ),
            OnlineFailed(:final failure) => _failedFromOnline(failure, tracker),
            OnlineAbandoned() => _abandoned(
              isTimedOut: isTimedOut,
              ctx: ctx,
              tracker: tracker,
            ),
          };
        case SourcePage.related:
          final OnlineResult<PageRead> result;
          try {
            result = await client.related(
              scripts,
              seed!.itemId,
              next: nextToken,
              cancel: cancel,
              aiOptions: tracker.options(
                pageLabel: 'related',
                itemTitle: seed.title,
                maxWait: queueMaxWait,
              ),
            );
          } on ArgumentError {
            return SourceRefused(
              'invalid source item id',
              sent: tracker.finish(),
            );
          }
          return switch (result) {
            OnlineOk(:final value) => _materializePage(
              info: info,
              page: value.page,
              limit: clampedLimit,
              includeNext: true,
              cancel: cancel,
              isTimedOut: isTimedOut,
              ctx: ctx,
              tracker: tracker,
            ),
            OnlineFailed(:final failure) => _failedFromOnline(failure, tracker),
            OnlineAbandoned() => _abandoned(
              isTimedOut: isTimedOut,
              ctx: ctx,
              tracker: tracker,
            ),
          };
      }
    });
  }

  Future<SourceAnswer> _runHome({
    required SourceInfo info,
    required DeclaredScripts scripts,
    required OnlineBrowseClient client,
    required int limit,
    required RunCancel cancel,
    required bool Function() isTimedOut,
    required SourceCallCtx ctx,
    required _SentTracker tracker,
  }) async {
    final result = await client.home(
      scripts,
      cancel: cancel,
      aiOptions: tracker.options(pageLabel: 'home', maxWait: queueMaxWait),
    );
    switch (result) {
      case OnlineFailed(:final failure):
        return _failedFromOnline(failure, tracker);
      case OnlineAbandoned():
        return _abandoned(isTimedOut: isTimedOut, ctx: ctx, tracker: tracker);
      case OnlineOk(:final value):
        switch (value.answer) {
          case HomePage(:final page):
            return _materializePage(
              info: info,
              page: page,
              limit: limit,
              includeNext: false,
              cancel: cancel,
              isTimedOut: isTimedOut,
              ctx: ctx,
              tracker: tracker,
            );
          case HomeTabs(:final tabs):
            final tabRows = [
              for (final t in tabs)
                SourceTabRow(
                  value: encodeScriptCallHandleValue(
                    script: t.call.script,
                    input: t.call.input,
                  ),
                  title: t.title,
                ),
            ];
            if (tabs.isEmpty) {
              return SourceOk(
                sourceName: info.name,
                tabs: const [],
                sent: tracker.finish(),
              );
            }
            if (ctx.cancelled() || cancel.isCancelled) {
              return _abandoned(
                isTimedOut: isTimedOut,
                ctx: ctx,
                tracker: tracker,
              );
            }
            final first = tabs.first;
            final OnlineResult<PageRead> tabResult;
            try {
              tabResult = await client.page(
                scripts,
                first.call,
                cancel: cancel,
                aiOptions: tracker.options(
                  pageLabel: 'tab',
                  itemTitle: first.title,
                  maxWait: queueMaxWait,
                ),
              );
            } on ArgumentError {
              return SourceOk(
                sourceName: info.name,
                tabs: tabRows,
                sent: tracker.finish(),
              );
            }
            switch (tabResult) {
              case OnlineOk(:final value):
                return _materializePage(
                  info: info,
                  page: value.page,
                  tabs: tabRows,
                  limit: limit,
                  includeNext: false,
                  cancel: cancel,
                  isTimedOut: isTimedOut,
                  ctx: ctx,
                  tracker: tracker,
                );
              case OnlineFailed(:final failure):
                final rateLimited =
                    failure.kind == OnlineFailureKind.rateLimited ||
                    failure.kind == OnlineFailureKind.paused;
                return SourceOk(
                  sourceName: info.name,
                  tabs: tabRows,
                  sent: tracker.finish(rateLimited: rateLimited),
                );
              case OnlineAbandoned():
                if (ctx.cancelled() || isTimedOut()) {
                  return _abandoned(
                    isTimedOut: isTimedOut,
                    ctx: ctx,
                    tracker: tracker,
                  );
                }
                return SourceOk(
                  sourceName: info.name,
                  tabs: tabRows,
                  sent: tracker.finish(),
                );
            }
        }
    }
  }

  SourceAnswer _materializeGenres({
    required SourceInfo info,
    required GenreListRead read,
    required _SentTracker tracker,
  }) {
    final genres = <SourceGenreRow>[
      for (final group in read.list.groups)
        for (final g in group.genres)
          SourceGenreRow(
            value: encodeScriptCallHandleValue(
              script: g.call.script,
              input: g.call.input,
            ),
            title: g.title,
          ),
    ];
    return SourceOk(
      sourceName: info.name,
      genres: genres,
      sent: tracker.finish(),
    );
  }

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
    final detailInfo = header == null
        ? null
        : SourceDetailInfo(
            title: header.title,
            artist: header.artists.isEmpty
                ? null
                : header.artists.map((a) => a.name).join(', '),
            year: header.year,
            trackCount: header.trackCount,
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

    if (ctx.cancelled() || cancel.isCancelled) {
      return _abandoned(isTimedOut: isTimedOut, ctx: ctx, tracker: tracker);
    }

    final List<SourceSongRow> songRows;
    if (keptSongs.isEmpty) {
      songRows = const [];
    } else {
      final List<TrackId> ids;
      try {
        ids = await readTrackWriter().insertMissingCards(info.id, keptSongs);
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

  Future<SourceAnswer> _withCancelScope(
    SourceCallCtx ctx,
    Future<SourceAnswer> Function(RunCancel cancel, bool Function() isTimedOut)
    body,
  ) async {
    final cancel = RunCancel();
    var timedOut = false;
    // shortcut: polls the tool's cancel flag, replace with a cancel token on ToolEnv if a second network tool needs it
    final poll = Timer.periodic(cancelPollInterval, (_) {
      if (ctx.cancelled()) cancel.cancel();
    });
    final deadline = Timer(ctx.deadline, () {
      timedOut = true;
      cancel.cancel();
    });
    try {
      return await body(cancel, () => timedOut);
    } finally {
      poll.cancel();
      deadline.cancel();
    }
  }

  SourceAnswer _failedFromOnline(OnlineFailure failure, _SentTracker tracker) {
    final isRateLimited =
        failure.kind == OnlineFailureKind.rateLimited ||
        failure.kind == OnlineFailureKind.paused;
    final retryAfter = switch (failure.kind) {
      OnlineFailureKind.paused when failure.until != null =>
        failure.until!.difference(_now()),
      _ => failure.retryAfter,
    };
    final kind = switch (failure.kind) {
      OnlineFailureKind.network => SourceFailureKind.network,
      OnlineFailureKind.busy => SourceFailureKind.busy,
      OnlineFailureKind.timeout => SourceFailureKind.timeout,
      OnlineFailureKind.rateLimited => SourceFailureKind.rateLimited,
      OnlineFailureKind.paused => SourceFailureKind.paused,
      OnlineFailureKind.needsConfig => SourceFailureKind.needsSetup,
      OnlineFailureKind.authFailed ||
      OnlineFailureKind.authRequired => SourceFailureKind.needsSetup,
      OnlineFailureKind.invalidOutput => SourceFailureKind.invalidOutput,
      OnlineFailureKind.gone => SourceFailureKind.notFound,
      OnlineFailureKind.unsupported => SourceFailureKind.unsupported,
      OnlineFailureKind.noScript => SourceFailureKind.lockedOrUnavailable,
      OnlineFailureKind.pluginChanged => SourceFailureKind.sourceChanged,
      OnlineFailureKind.server => SourceFailureKind.server,
      OnlineFailureKind.blockedHost ||
      OnlineFailureKind.pluginMissing ||
      OnlineFailureKind.internal => SourceFailureKind.broken,
    };
    return SourceFailed(
      kind: kind,
      retryAfter: retryAfter != null && retryAfter > Duration.zero
          ? retryAfter
          : null,
      sent: tracker.finish(rateLimited: isRateLimited),
    );
  }

  SourceAnswer _abandoned({
    required bool Function() isTimedOut,
    required SourceCallCtx ctx,
    required _SentTracker tracker,
  }) {
    final kind = isTimedOut()
        ? SourceFailureKind.timeout
        : ctx.cancelled()
        ? SourceFailureKind.cancelled
        : SourceFailureKind.aborted;
    return SourceFailed(kind: kind, sent: tracker.finish());
  }
}

String? _cardArtist(OnlineCard card) {
  if (card.artist != null && card.artist!.isNotEmpty) return card.artist;
  if (card.artists.isEmpty) return null;
  return card.artists.map((a) => a.name).join(', ');
}

sealed class _SeedDetail {
  const _SeedDetail();
}

final class _SeedFound extends _SeedDetail {
  const _SeedFound({required this.installId, required this.itemId, this.title});

  final String installId;
  final String itemId;
  final String? title;
}

final class _SeedNotOnline extends _SeedDetail {
  const _SeedNotOnline();
}

final class _SeedNotFound extends _SeedDetail {
  const _SeedNotFound();
}

/// Tracks committed starts, contacted hosts, and rate-limit state for one
/// source tool call (including multi-run `home` + first tab and priority-cut
/// queue retries).
class _SentTracker {
  _SentTracker({
    required this.installId,
    required this.sourceName,
    required this.ctx,
  });

  final String installId;
  final String sourceName;
  final SourceCallCtx ctx;

  final List<SentRun> _committedRuns = [];
  final List<String> _hosts = [];
  bool _rateLimited = false;

  AiRunOptions options({
    required String? pageLabel,
    String? itemTitle,
    required Duration maxWait,
  }) => AiRunOptions(
    yieldsToPriority: true,
    maxWait: maxWait,
    refreshAlbums: false,
    onStart: (request) async {
      if (ctx.cancelled()) return false;
      final run = _sentRunFromRequest(
        request,
        pageLabel: pageLabel,
        itemTitle: itemTitle,
      );
      final candidate = [..._committedRuns, run];
      final accepted = await ctx.recordSent(
        ToolSent(
          state: SentState.started,
          installId: installId,
          source: sourceName,
          runs: candidate,
        ),
      );
      if (!accepted) return false;
      _committedRuns.add(run);
      if (ctx.cancelled()) return false;
      return true;
    },
    onFinish: (outcome) {
      for (final host in outcome.contactedHosts) {
        if (!_hosts.contains(host)) _hosts.add(host);
      }
      if (outcome is RunPaused ||
          (outcome is RunScriptError &&
              outcome.kind == RunErrorKind.rateLimited) ||
          (outcome is RunOk && outcome.rateLimitSeen != null)) {
        _rateLimited = true;
      }
    },
  );

  ToolSent finish({bool rateLimited = false}) {
    if (_committedRuns.isEmpty) {
      return ToolSent.nothing(installId: installId, source: sourceName);
    }
    return ToolSent(
      state: SentState.finished,
      installId: installId,
      source: sourceName,
      hosts: List<String>.unmodifiable(_hosts),
      runs: List<SentRun>.unmodifiable(_committedRuns),
      rateLimited: _rateLimited || rateLimited,
    );
  }
}

SentRun _sentRunFromRequest(
  PluginRunRequest request, {
  required String? pageLabel,
  String? itemTitle,
}) {
  final fields = <SentField>[];
  final rawInput = request.input;
  if (rawInput is Map) {
    if (rawInput.isEmpty) {
      if (pageLabel != null) {
        fields.add(SentField(label: 'page', value: pageLabel));
      }
    } else {
      for (final entry in rawInput.entries) {
        final key = '${entry.key}';
        final raw = entry.value;
        final value = raw is String ? raw : jsonEncode(raw);
        final label = switch (key) {
          'query' => 'query',
          'next' => 'next page',
          'id' => switch (request.script) {
            'album' => 'album id',
            'playlist' => 'playlist id',
            'artist' => 'artist id',
            'related' => 'seed id',
            _ => 'id',
          },
          'input' => switch (pageLabel) {
            'genre' => 'genre',
            _ => 'page',
          },
          _ => key,
        };
        fields.add(SentField(label: label, value: value));
      }
      if (itemTitle != null && itemTitle.isNotEmpty) {
        fields.add(SentField(label: 'title', value: itemTitle));
      }
    }
  } else if (rawInput != null) {
    fields.add(
      SentField(
        label: 'input',
        value: rawInput is String ? rawInput : jsonEncode(rawInput),
      ),
    );
  } else if (pageLabel != null) {
    fields.add(SentField(label: 'page', value: pageLabel));
  }
  return SentRun(script: request.script, fields: fields);
}
