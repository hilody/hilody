import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Variable;

import '../../database/app_database.dart';
import '../../database/tables.dart' show SourceKind, TrackStatus;
import '../../library/data/search/source_kind_where.dart';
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
import '../../plugins/data/run/fetch_judgement.dart';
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
import 'tool_cancel_scope.dart';

part 'source_card_materializer.dart';
part 'source_page_reads.dart';
part 'source_seed_lookup.dart';
part 'source_sent_tracker.dart';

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
    final closed = await pluginsClosedToAi(readDb());
    final out = <SourceInfo>[];
    for (final row in view.rows) {
      // A view-only source has no song the AI could play.
      if (!row.playsMusic || closed.contains(row.installId)) continue;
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

  @override
  Future<SourceAnswer> search(
    SourceTarget target,
    String query, {
    String? nextToken,
    required int limit,
    required SourceCallCtx ctx,
  }) async {
    final deadlineAt = ctx.deadlineAt ?? _now().add(ctx.deadline);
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
      return SourceRefused(resolved.reason, sent: resolved.refusalSent);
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
    if (!deadlineAt.isAfter(_now())) {
      return SourceFailed(
        kind: SourceFailureKind.timeout,
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }

    return _withCancelScope(ctx, deadlineAt, (cancel, isTimedOut) async {
      final tracker = _SentTracker(
        installId: info.id,
        sourceName: info.name,
        ctx: ctx,
        isExpired: isTimedOut,
      );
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
    final deadlineAt = ctx.deadlineAt ?? _now().add(ctx.deadline);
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
        return SourceRefused(resolved.reason, sent: resolved.refusalSent);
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
        return SourceRefused(resolved.reason, sent: resolved.refusalSent);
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
    if (!deadlineAt.isAfter(_now())) {
      return SourceFailed(
        kind: SourceFailureKind.timeout,
        sent: ToolSent.nothing(installId: info.id, source: info.name),
      );
    }

    return _withCancelScope(ctx, deadlineAt, (cancel, isTimedOut) {
      final tracker = _SentTracker(
        installId: info.id,
        sourceName: info.name,
        ctx: ctx,
        isExpired: isTimedOut,
      );
      return _runBrowsePage(
        info: info,
        scripts: scripts,
        page: page,
        value: value,
        valueTitle: valueTitle,
        scriptRef: scriptRef,
        seed: seed,
        nextToken: nextToken,
        limit: clampedLimit,
        cancel: cancel,
        isTimedOut: isTimedOut,
        ctx: ctx,
        tracker: tracker,
      );
    });
  }
}
