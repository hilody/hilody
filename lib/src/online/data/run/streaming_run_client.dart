import '../../../foundation/async/isolate_runner.dart';
import '../../../plugins/data/run/plugin_runner.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import '../../../plugins/domain/run/run_request.dart';
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/contract/stream_answer.dart';
import '../../domain/failure/online_failure.dart';
import '../contract/autocomplete_reader.dart';
import 'ai_run_options.dart';
import 'install_run_queue.dart';
import 'run_finish.dart';
import 'run_reads.dart';

export 'ai_run_options.dart' show AiRunOptions;

const autocompleteTimeout = Duration(seconds: 5);
const pageRunTimeout = Duration(seconds: 20);
const streamRunTimeout = Duration(seconds: 20);

/// How long a `music.stream` call waits for its turn.
const streamQueueWait = Duration(seconds: 5);

/// How long a source `music.lyrics` call waits for its turn (and again after a cut).
const lyricsQueueWait = Duration(seconds: 10);

/// The only way the online module runs a streaming plugin's scripts.
///
/// `music.search` and `music.stream` run one at a time per install (a stream goes
/// ahead of waiting searches and, by default, cuts a search or browse run in
/// flight of the same install; the cut run starts over). `music.suggest`
/// runs outside that queue with empty storage that is never saved, and a
/// newer suggestion run cancels the older one.
/// Inputs are never written to the run log: they hold what the user typed.
class StreamingRunClient {
  StreamingRunClient(
    this._runner, {
    IsolateRunner run = runInIsolate,
    InstallRunQueue? queue,
    this._refreshAlbums,
    Duration streamWait = streamQueueWait,
    this._lockedIds,
    this._onStreamQueued,
  }) : _isolate = run,
       _queueWait = streamWait,
       _queue = queue ?? InstallRunQueue();

  final RefreshAlbums? _refreshAlbums;
  final PluginRunner _runner;
  final IsolateRunner _isolate;
  final InstallRunQueue _queue;
  final Duration _queueWait;
  final Future<Set<String>> Function()? _lockedIds;

  /// Told of a `music.stream` call before it waits for its turn: one that gives
  /// up there never reaches the runner.
  final void Function(PluginRunRequest request)? _onStreamQueued;
  final _autocompletes = <String, RunCancel>{};

  Future<OnlineResult<PageRead>> search(
    String installId,
    String query, {
    String? next,
    String? filter,
    RunCancel? cancel,
    required AiRunOptions? aiOptions,
    bool pausesOnRateLimit = true,
  }) async {
    final request = PluginRunRequest(
      installId: installId,
      script: 'music.search',
      input: {'query': checkedQuery(query), 'next': ?next, 'filter': ?filter},
      timeout: pageRunTimeout,
      kinds: const {PluginKind.streaming},
      logInput: false,
      pausesOnRateLimit: pausesOnRateLimit || query == 'q',
      webSession: aiOptions == null,
    );
    return runQueuedOnline<PageRead>(
      queue: _queue,
      runner: _runner,
      installId: installId,
      request: request,
      lockedIds: _lockedIds,
      cancel: cancel,
      aiOptions: aiOptions,
      finish: (outcome) => finishOnlineRun<PageRead>(
        _runner,
        installId,
        'music.search',
        outcome,
        OnlineScriptRole.page,
        (json) => readSearchIn(_isolate, json, next),
        isEmpty: pageReadIsEmpty,
        refreshAlbums: (aiOptions?.refreshAlbums ?? true)
            ? _refreshAlbums
            : null,
        notes: (read) => read.rejectionSummary,
      ),
    );
  }

  /// A playable answer, or [StreamUnsupported] (returned as `OnlineOk`: the
  /// caller maps it to the item-level cause and keeps the media type).
  /// [urgent] (the current track) cuts a search or browse run in flight of
  /// the same install; a prefetch passes false. A `music.stream` is never cut.
  /// [maxWait] overrides how long the call waits for its turn.
  /// An urgent call may take the slot reserved for playback: a link that is
  /// not fetched to be played (a download) passes `urgent: false`.
  Future<OnlineResult<StreamRead>> stream(
    String installId,
    String itemId, {
    bool fresh = false,
    RunCancel? cancel,
    bool urgent = true,
    Duration? maxWait,
  }) async {
    if (itemId.isEmpty) throw ArgumentError('itemId must not be empty');
    return _queued<StreamRead>(
      installId,
      PluginRunRequest(
        installId: installId,
        script: 'music.stream',
        input: {'id': itemId, if (fresh) 'fresh': true},
        timeout: streamRunTimeout,
        kinds: const {PluginKind.streaming},
        logInput: false,
        urgent: urgent,
        forPlayback: urgent,
        // Playback and downloads of the user; the AI has no `music.stream` call.
        webSession: true,
      ),
      urgent: urgent,
      cancel: cancel,
      maxWait: maxWait ?? _queueWait,
      finish: (outcome) => finishOnlineRun<StreamRead>(
        _runner,
        installId,
        'music.stream',
        outcome,
        OnlineScriptRole.stream,
        (json) => readStreamIn(_isolate, json),
      ),
    );
  }

  /// Runs the install's `music.lyrics` script for [itemId] and returns the raw
  /// outcome (the lyrics module reads it). Not priority and not urgent: any
  /// waiting `music.stream` cuts it once (it runs again), a second cut or a wait
  /// over [lyricsQueueWait] is [RunBusy]; a search is never cut by it. The
  /// input is never logged and a rate limit does not pause the plugin.
  /// [guard] runs inside the turn: a non-null answer ends the call with it
  /// and nothing is run. A throwing [guard] throws from here.
  Future<RunOutcome> lyrics(
    String installId,
    String itemId, {
    CancelToken? cancel,
    Future<RunOutcome?> Function()? guard,
  }) async {
    if (itemId.isEmpty) throw ArgumentError('itemId must not be empty');
    final request = PluginRunRequest(
      installId: installId,
      script: 'music.lyrics',
      input: {'id': itemId},
      timeout: pageRunTimeout,
      kinds: const {PluginKind.streaming},
      logInput: false,
      pausesOnRateLimit: false,
      // The AI has no lyrics call. A song it plays looks its lyrics up like
      // the user's own, and the AI can read what is stored.
      webSession: true,
    );
    try {
      final result = await _queue.run<RunOutcome>(
        installId,
        (turn) async =>
            await guard?.call() ?? await _runner.run(request, cancel: turn),
        preemptedIf: endedByCaller,
        yieldsToPriority: true,
        cancel: cancel,
        maxWait: lyricsQueueWait,
      );
      return switch (result) {
        QueueRan(:final value) => value,
        // Only the caller's own cancel gets here: a cut is run again.
        QueueCancelled() => const RunCancelled(RunCancelReason.caller),
        QueuePreempted() => const RunBusy(),
      };
    } on QueueWaitExceeded {
      return const RunBusy();
    }
  }

  /// Writes a proxy-side stream failure to the plugin's run log.
  void reportProxyFailure(
    String installId, {
    required String kind,
    required String message,
  }) => _runner.reportProxyFailure(installId, kind: kind, message: message);

  Future<OnlineResult<List<String>>> autocomplete(
    String installId,
    String query,
  ) async {
    final text = query.trim();
    if (text.isEmpty) return const OnlineOk(<String>[]);
    if (text.runes.length > maxQueryRunes) {
      throw ArgumentError('query must be at most $maxQueryRunes code points');
    }
    _autocompletes.remove(installId)?.cancel();
    final cancel = RunCancel();
    _autocompletes[installId] = cancel;
    try {
      final outcome = await _runner.run(
        PluginRunRequest(
          installId: installId,
          script: 'music.suggest',
          input: {'query': text},
          timeout: autocompleteTimeout,
          kinds: const {PluginKind.streaming},
          logInput: false,
          persistStorage: false,
          // The user's own typing.
          webSession: true,
        ),
        cancel: cancel,
      );
      if (cancel.isCancelled) return const OnlineAbandoned();
      return await finishOnlineRun<List<String>>(
        _runner,
        installId,
        'music.suggest',
        outcome,
        OnlineScriptRole.page,
        (json) => Future.value(readAutocompleteOutput(json)),
        isEmpty: (list) => list.isEmpty,
        // A broken autocomplete only shows no suggestions: never reported.
        report: false,
      );
    } finally {
      if (identical(_autocompletes[installId], cancel)) {
        _autocompletes.remove(installId);
      }
    }
  }

  /// Cancels the install's running autocomplete (it returns `OnlineAbandoned`).
  void cancelAutocomplete(String id) => _autocompletes.remove(id)?.cancel();

  /// Queues a priority `music.stream` run of [request]; past [maxWait] the call is
  /// `busy`.
  Future<OnlineResult<T>> _queued<T>(
    String installId,
    PluginRunRequest request, {
    bool urgent = false,
    RunCancel? cancel,
    Duration? maxWait,
    required Future<OnlineResult<T>> Function(RunOutcome outcome) finish,
  }) async {
    _onStreamQueued?.call(request);
    final QueueResult<RunOutcome> result;
    try {
      result = await _queue.run<RunOutcome>(
        installId,
        (turn) => _runner.run(request, cancel: turn),
        priority: true,
        urgent: urgent,
        cancel: cancel,
        maxWait: maxWait,
      );
    } on QueueWaitExceeded {
      return const OnlineFailed(OnlineFailure(OnlineFailureKind.busy));
    }
    return finishQueued(result, finish);
  }
}
