/// Asks a metadata plugin about one song and says, in the screen's terms, how
/// it ended. Nothing of the plugin's text is passed on but the candidates.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../plugins/data/run/plugin_runner.dart';
import '../../../plugins/data/run/run_admission.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/domain/package/plugin_manifest.dart';
import '../../../plugins/domain/run/run_fault.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import '../../../plugins/domain/run/run_request.dart';
import '../../domain/song_lookup/song_candidate.dart';
import '../../domain/song_lookup/song_match.dart';

final _log = Logger('library.song_lookup');

const _script = 'song';

/// The time limit of the script.
const songLookupTimeout = Duration(seconds: 30);

/// A source allows about one request a second, and a script may have sent one
/// just before it was cancelled.
const songLookupGap = Duration(seconds: 1);

/// The installed metadata plugins that have a `song` script, as in [plugins].
List<PluginRow> songPlugins(
  List<PluginRow> plugins,
  PluginManifest? Function(PluginRow) manifestOf,
) => [
  for (final row in plugins)
    if (row.kind == PluginKind.metadata.wire &&
        (manifestOf(row)?.scripts.containsKey(_script) ?? false))
      row,
];

/// The plugin a single lookup uses: the oldest of [songPlugins].
PluginRow? pickSongPlugin(
  List<PluginRow> plugins,
  PluginManifest? Function(PluginRow) manifestOf,
) => songPlugins(plugins, manifestOf).firstOrNull;

/// How one lookup ended.
sealed class SongLookupResult {
  const SongLookupResult();
}

/// The source knows these; never empty. [query] is what was sent, which the
/// match levels are judged by.
final class SongLookupFound extends SongLookupResult {
  const SongLookupFound(this.query, this.candidates);

  final SongQuery query;
  final List<SongCandidate> candidates;
}

/// The source was asked and has no such song.
final class SongLookupNotFound extends SongLookupResult {
  const SongLookupNotFound();
}

/// The setting is off, or was turned off while the lookup ran.
final class SongLookupOff extends SongLookupResult {
  const SongLookupOff();
}

/// No installed plugin can look a song up.
final class SongLookupNoPlugin extends SongLookupResult {
  const SongLookupNoPlugin();
}

/// The connection failed, or the source did not answer in time.
final class SongLookupNoConnection extends SongLookupResult {
  const SongLookupNoConnection({this.timedOut = false});

  final bool timedOut;
}

/// The source asked to wait until [until].
final class SongLookupServerBusy extends SongLookupResult {
  const SongLookupServerBusy(this.until);

  final DateTime until;
}

/// The app is running too many plugins; try again at once.
final class SongLookupAppBusy extends SongLookupResult {
  const SongLookupAppBusy();
}

/// The plugin was removed while the lookup ran.
final class SongLookupPluginRemoved extends SongLookupResult {
  const SongLookupPluginRemoved();
}

/// The plugin was updated or installed over while the lookup ran.
final class SongLookupPluginUpdated extends SongLookupResult {
  const SongLookupPluginUpdated();
}

/// Every other failure, unusable output included.
final class SongLookupPluginFailed extends SongLookupResult {
  const SongLookupPluginFailed();
}

/// The caller cancelled, or started another lookup: nothing to show.
final class SongLookupCancelled extends SongLookupResult {
  const SongLookupCancelled();
}

/// The sources asked at once. The runtime has one slot more, and an urgent run
/// gives up after a few seconds: that one stays free for lyrics.
const songLookupParallel = 3;

/// When each plugin's last run ended or was cancelled, and the slots of the
/// lookups. It outlives every client, so closing the sheet cannot shorten the
/// gap.
class SongLookupPacer {
  SongLookupPacer({this.now = DateTime.now});

  final DateTime Function() now;
  final slots = RunAdmission(slots: songLookupParallel);
  final _lastEnd = <String, DateTime>{};

  void ended(String installId) => _lastEnd[installId] = now();

  Duration wait(String installId) {
    final last = _lastEnd[installId];
    if (last == null) return Duration.zero;
    final left = songLookupGap - now().difference(last);
    // The system clock may be set back or forward between two lookups.
    if (left <= Duration.zero) return Duration.zero;
    return left < songLookupGap ? left : songLookupGap;
  }
}

/// One lookup in flight.
class _Lookup {
  final cancel = RunCancel();

  /// Why it was stopped; its answer is then dropped.
  SongLookupResult? stopped;

  /// Whether the runner has it, so something may have been sent.
  var running = false;

  /// The plugin it asks, once known.
  PluginRow? plugin;
}

/// Where one source of a [SongLookupRound] stands.
sealed class SongSourceState {
  const SongSourceState();
}

/// Behind the others: nothing sent yet.
final class SongSourceWaiting extends SongSourceState {
  const SongSourceWaiting();
}

final class SongSourceAsking extends SongSourceState {
  const SongSourceAsking();
}

final class SongSourceDone extends SongSourceState {
  const SongSourceDone(this.result);

  final SongLookupResult result;
}

/// One query put to several plugins, [songLookupParallel] at a time in the
/// order they are asked. [cancel] is for closing the sheet: nothing is sent and
/// [states] stays as it is from then on.
class SongLookupRound {
  SongLookupRound._(this._client, this.query) {
    _unwatch = _client._watch(_pluginsChanged);
  }

  final SongLookupClient _client;

  /// What is sent, and what the answers are judged by.
  final SongQuery query;

  final _states = ValueNotifier<Map<String, SongSourceState>>(const {});
  final _lookups = <String, _Lookup>{};
  late final void Function() _unwatch;
  var _cancelled = false;

  /// By install id, in the order asked.
  ValueListenable<Map<String, SongSourceState>> get states => _states;

  /// Adds a source: one that is off, or one to try again. Does nothing while
  /// it waits or is being asked.
  void ask(String installId) {
    final now = _states.value[installId];
    if (_cancelled ||
        query.title.trim().isEmpty ||
        now is SongSourceWaiting ||
        now is SongSourceAsking) {
      return;
    }
    final lookup = _lookups[installId] = _Lookup();
    _set(installId, const SongSourceWaiting());
    unawaited(_ask(installId, lookup));
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final lookup in _lookups.values) {
      _client._stop(lookup, const SongLookupCancelled());
    }
    _unwatch();
  }

  Future<void> _ask(String installId, _Lookup lookup) async {
    SongLookupResult result;
    try {
      final rows = songPlugins(await _client._plugins(), _client._manifestOf);
      if (lookup.stopped != null) return;
      final row = lookup.plugin = rows
          .where((r) => r.installId == installId)
          .firstOrNull;
      if (row == null) {
        result = const SongLookupPluginRemoved();
      } else {
        // Before the slot: a source waiting out its gap must not hold one.
        await _client._gap(row, lookup);
        final slot = await _client._pacer.slots.acquire(abort: lookup.cancel);
        if (slot == null) return;
        try {
          // Stopped between the grant and here: it has had its say.
          if (lookup.stopped != null) return;
          _set(installId, const SongSourceAsking());
          result = await _client._send(query, row, lookup);
        } finally {
          slot.release();
        }
      }
    } on Object catch (error) {
      _log.warning('A song lookup failed: ${error.runtimeType}');
      result = const SongLookupPluginFailed();
    }
    // A stopped lookup has had its say.
    if (lookup.stopped == null) _set(installId, SongSourceDone(result));
  }

  void _set(String installId, SongSourceState state) {
    _states.value = Map.unmodifiable({..._states.value, installId: state});
  }

  void _pluginsChanged(List<PluginRow>? rows) {
    if (rows == null) return;
    for (final MapEntry(key: id, value: lookup) in _lookups.entries.toList()) {
      final picked = lookup.plugin;
      if (picked == null || _states.value[id] is SongSourceDone) continue;
      final why = _changeOf(picked, rows);
      if (why == null) continue;
      _client._stop(lookup, why);
      _set(id, SongSourceDone(why));
    }
  }
}

/// What happened to [picked] among the installed [rows]; null for nothing.
SongLookupResult? _changeOf(PluginRow picked, List<PluginRow> rows) {
  final now = rows.where((r) => r.installId == picked.installId);
  if (now.isEmpty) return const SongLookupPluginRemoved();
  return now.first.updatedAt != picked.updatedAt
      ? const SongLookupPluginUpdated()
      : null;
}

class SongLookupClient {
  SongLookupClient({
    required this._runner,
    required this._pacer,
    required this._enabled,
    required this._plugins,
    required this._manifestOf,
    required this._watch,
  });

  final PluginRunner _runner;
  final SongLookupPacer _pacer;
  final bool Function() _enabled;

  /// The installed plugins, oldest first.
  final Future<List<PluginRow>> Function() _plugins;
  final PluginManifest? Function(PluginRow) _manifestOf;

  /// Calls `onChange` when the setting or the installed plugins change (the
  /// list is null while unknown); returns how to stop.
  final void Function() Function(void Function(List<PluginRow>?) onChange)
  _watch;

  _Lookup? _current;

  /// Sends [query], and nothing else, to the plugin. A new call cancels the
  /// one before it; [cancel] is for closing the sheet. Never throws.
  Future<SongLookupResult> search(SongQuery query, {RunCancel? cancel}) async {
    _stop(_current, const SongLookupCancelled());
    final lookup = _current = _Lookup();
    final unlisten = cancel?.listen(
      () => _stop(lookup, const SongLookupCancelled()),
    );
    try {
      return await _search(query, lookup);
    } on Object catch (error) {
      _log.warning('A song lookup failed: ${error.runtimeType}');
      return lookup.stopped ?? const SongLookupPluginFailed();
    } finally {
      unlisten?.call();
      if (identical(_current, lookup)) _current = null;
    }
  }

  SongLookupRound? _round;

  /// Asks the plugins [installIds], in that order, and nothing but [query]
  /// goes to them. A new round cancels the one before. No setting is checked:
  /// calling this is the user asking.
  SongLookupRound ask(SongQuery query, List<String> installIds) {
    _round?.cancel();
    final round = _round = SongLookupRound._(
      this,
      SongQuery(title: _capped(query.title), artist: _capped(query.artist)),
    );
    installIds.forEach(round.ask);
    return round;
  }

  static String _capped(String text) =>
      String.fromCharCodes(text.runes.take(maxSongText));

  /// Cancels the lookups in flight, if any.
  void dispose() {
    _stop(_current, const SongLookupCancelled());
    _round?.cancel();
  }

  void _stop(_Lookup? lookup, SongLookupResult why) {
    if (lookup == null || lookup.stopped != null) return;
    lookup.stopped = why;
    // The gap counts from the cancel, not from when the runner gets back.
    if (lookup.running) _pacer.ended(lookup.plugin!.installId);
    lookup.cancel.cancel();
  }

  Future<SongLookupResult> _search(SongQuery query, _Lookup lookup) async {
    // Watched before the first read: a change during any wait is not missed.
    final unwatch = _watch((rows) {
      if (!_enabled()) {
        _stop(lookup, const SongLookupOff());
        return;
      }
      final picked = lookup.plugin;
      if (picked == null || rows == null) return;
      final why = _changeOf(picked, rows);
      if (why != null) _stop(lookup, why);
    });
    try {
      if (!_enabled()) return const SongLookupOff();
      final row = lookup.plugin = pickSongPlugin(await _plugins(), _manifestOf);
      if (row == null) return lookup.stopped ?? const SongLookupNoPlugin();
      return await _send(
        query,
        row,
        lookup,
        refused: () => _enabled() ? null : const SongLookupOff(),
      );
    } finally {
      unwatch();
    }
  }

  /// One run of [row]'s script, after its gap. [refused] is asked just before.
  Future<SongLookupResult> _send(
    SongQuery query,
    PluginRow row,
    _Lookup lookup, {
    SongLookupResult? Function()? refused,
  }) async {
    await _gap(row, lookup);
    final stopped = lookup.stopped ?? refused?.call();
    if (stopped != null) return stopped;

    lookup.running = true;
    final RunOutcome outcome;
    try {
      outcome = await _runner.run(
        PluginRunRequest(
          installId: row.installId,
          script: _script,
          input: {'title': query.title, 'artist': query.artist},
          timeout: songLookupTimeout,
          kinds: const {PluginKind.metadata},
          urgent: true,
          logInput: false,
          logText: false,
          persistStorage: false,
          // Not the update that lands while the run waits for its slot.
          expectedVersion: row.version,
          expectedInstalledAt: row.installedAt,
        ),
        cancel: lookup.cancel,
      );
    } finally {
      // A cancelled run was noted when it was cancelled.
      if (lookup.stopped == null) _pacer.ended(row.installId);
    }
    return lookup.stopped ?? _read(query, row.installId, outcome);
  }

  /// Waits out the gap of [row]'s plugin.
  Future<void> _gap(PluginRow row, _Lookup lookup) async {
    final wait = _pacer.wait(row.installId);
    if (wait > Duration.zero) await _delay(wait, lookup.cancel);
  }

  /// [time] passing, or [cancel].
  Future<void> _delay(Duration time, RunCancel cancel) async {
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    final timer = Timer(time, finish);
    final unlisten = cancel.listen(finish);
    await done.future;
    timer.cancel();
    unlisten();
  }

  SongLookupResult _read(
    SongQuery query,
    String installId,
    RunOutcome outcome,
  ) {
    switch (outcome) {
      // Not through classifyFault: it calls every run that saw a 503 busy,
      // results or not.
      case RunOk(:final outputJson, :final fetchFailure):
        final SongAnswer answer;
        try {
          answer = readSongCandidates(outputJson);
        } on SongOutputException catch (e) {
          _runner.reportRejectedOutput(
            installId,
            _script,
            [e.reason, ...e.dropped].join('; '),
          );
          return const SongLookupPluginFailed();
        }
        if (answer.dropped.isNotEmpty) {
          _runner.reportRejectedOutput(
            installId,
            _script,
            answer.dropped.join('; '),
          );
        }
        if (answer.candidates.isNotEmpty) {
          return SongLookupFound(query, answer.candidates);
        }
        return fetchFailure == null
            ? const SongLookupNotFound()
            : _failure(fetchFault(fetchFailure));
      case RunScriptError() || RunFailed():
        final fault = classifyFault(outcome);
        return fault == null ? const SongLookupPluginFailed() : _failure(fault);
      case RunPaused(:final until):
        return SongLookupServerBusy(until);
      case RunBusy():
        return const SongLookupAppBusy();
      // The switch got here before the list did.
      case RunCancelled(reason: RunCancelReason.pluginChanged):
        return const SongLookupPluginUpdated();
      case RunUnavailable(reason: RunUnavailableReason.notInstalled):
        return const SongLookupPluginRemoved();
      // No config is allowed on a metadata plugin. A stopped lookup never gets
      // here, so a cancel by the caller means the runtime was reset.
      case RunCancelled(reason: RunCancelReason.caller) ||
          RunUnavailable() ||
          RunNeedsConfig():
        return const SongLookupPluginFailed();
    }
  }

  SongLookupResult _failure(RunFault fault) => switch (fault.kind) {
    RunFaultKind.rateLimited => SongLookupServerBusy(
      _pacer.now().add(fault.retryAfter ?? defaultRatePause),
    ),
    RunFaultKind.network => const SongLookupNoConnection(),
    RunFaultKind.timeout => const SongLookupNoConnection(timedOut: true),
    RunFaultKind.quota ||
    RunFaultKind.server ||
    RunFaultKind.blockedHost ||
    RunFaultKind.notConsented ||
    RunFaultKind.invalidRequest ||
    RunFaultKind.auth ||
    RunFaultKind.gone ||
    RunFaultKind.unsupported ||
    RunFaultKind.invalidOutput ||
    RunFaultKind.internal => const SongLookupPluginFailed(),
  };
}
