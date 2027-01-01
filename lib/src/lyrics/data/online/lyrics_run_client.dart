import '../../../plugins/data/run/plugin_runner.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import '../../../plugins/domain/run/run_request.dart';
import '../../../plugins/domain/run/source_lyrics_port.dart';
import '../../domain/online/candidate_reader.dart';
import '../../domain/online/lyrics_candidate.dart';
import '../lyrics_parse_jobs.dart';
import 'source_run.dart';

/// Base time limit of one lyrics script run.
const lyricsRunTimeout = Duration(seconds: 30);

/// Runs the `lyrics.search` and `lyrics.get` scripts of lyrics plugins and reads their
/// output. Only tags are ever sent: never a path, a uid or a file name.
class LyricsRunClient {
  LyricsRunClient(
    this._runner, {
    this._run = runInIsolate,
    this._sourceLyrics = const NoSourceLyrics(),
  });

  final PluginRunner _runner;
  final IsolateRunner _run;
  final SourceLyricsPort _sourceLyrics;

  /// Automatic lookup: `lyrics.search` by the song's tags (a missing tag is null).
  Future<SourceRun<SearchRead>> searchByTags(
    String installId, {
    required String? title,
    required String? artist,
    required List<String> artists,
    required String? album,
    required Duration? duration,
    RunCancel? cancel,
  }) => _search(installId, {
    'title': title,
    'artist': artist,
    'artists': artists.isEmpty ? null : artists,
    'album': album,
    'durationMs': duration?.inMilliseconds,
  }, cancel);

  /// Manual search: the free text only.
  Future<SourceRun<SearchRead>> searchByText(
    String installId,
    String text, {
    RunCancel? cancel,
  }) => _search(installId, {'text': text}, cancel);

  /// The lyrics of the result [remoteId]; null data is "no lyrics".
  Future<SourceRun<LyricsBody?>> fetchLyrics(
    String installId,
    String remoteId, {
    RunCancel? cancel,
  }) => _call<LyricsBody?>(
    installId,
    'lyrics.get',
    lyricsScriptInput(remoteId),
    cancel,
    (json) => _readLyricsText(_run, json, installId),
    (body) => body == null,
  );

  /// The lyrics of the track [itemId] of a streaming plugin (its
  /// `music.lyrics` script). Null data, and a script error that says the item is gone or
  /// cannot be served (`unavailable`, `unsupported`, `live`), are "no
  /// lyrics". A `restricted` item is a failure: it may have lyrics later.
  Future<SourceRun<LyricsBody?>> fetchSourceLyrics(
    String installId,
    String itemId, {
    String? account,
    CancelToken? cancel,
  }) async {
    final outcome = await _sourceLyrics.run(
      installId,
      itemId,
      account: account,
      cancel: cancel,
    );
    if (outcome is RunScriptError &&
        (outcome.kind == RunErrorKind.unavailable ||
            outcome.kind == RunErrorKind.unsupported ||
            outcome.kind == RunErrorKind.live)) {
      return const SourceOk<LyricsBody?>(null);
    }
    return _decide<LyricsBody?>(
      installId,
      'music.lyrics',
      outcome,
      (json) => _readLyricsText(_run, json, installId),
      (body) => body == null,
    );
  }

  Future<SourceRun<SearchRead>> _search(
    String installId,
    Map<String, Object?> input,
    RunCancel? cancel,
  ) => _call<SearchRead>(
    installId,
    'lyrics.search',
    input,
    cancel,
    (json) => _readSearchText(_run, json, installId),
    (read) => read.candidates.isEmpty,
  );

  Future<SourceRun<T>> _call<T>(
    String installId,
    String script,
    Object? input,
    RunCancel? cancel,
    Future<T> Function(String json) read,
    bool Function(T value) isEmpty,
  ) async {
    final outcome = await _runner.run(
      PluginRunRequest(
        installId: installId,
        script: script,
        input: input,
        timeout: lyricsRunTimeout,
        kinds: const {PluginKind.lyrics},
        // The AI has no lyrics call. A song it plays looks its lyrics up like
        // the user's own, and the AI can read what is stored.
        webSession: true,
      ),
      cancel: cancel,
    );
    return _decide(installId, script, outcome, read, isEmpty);
  }

  /// Turns a finished run into the lookup's answer; both plugin kinds share it.
  Future<SourceRun<T>> _decide<T>(
    String installId,
    String script,
    RunOutcome outcome,
    Future<T> Function(String json) read,
    bool Function(T value) isEmpty,
  ) async {
    switch (decideRun(outcome)) {
      case DecisionAbandoned():
        return const SourceAbandoned();
      case DecisionSkipped(:final reason, :final until):
        return SourceSkipped(reason, until: until);
      case DecisionFailed(:final failure):
        return failure;
      case DecisionData(:final json, :final sticky):
        final T value;
        try {
          value = await read(json);
        } on PluginOutputException catch (e) {
          _runner.reportRejectedOutput(installId, script, e.reason);
          return const SourceFailed(SourceFailKind.invalid);
        }
        if (value is SearchRead) {
          final summary = value.rejectionSummary;
          if (summary != null) {
            _runner.reportRejectedOutput(installId, script, summary);
          }
        }
        // An empty answer with a failure inside the run is a failure, never
        // "no lyrics"; a non-empty one counts.
        if (sticky != null && isEmpty(value)) {
          return sticky;
        }
        return SourceOk(value, partial: sticky != null);
    }
  }
}

// The isolate computations are built here, outside the client: a closure made
// inside a method would capture `this` (the client and its runner, with their
// futures and ports), which cannot be sent to an isolate. Only the answer text
// and the install id travel.
Future<LyricsBody?> _readLyricsText(
  IsolateRunner run,
  String json,
  String providerId,
) => json.length > lyricsIsolateThreshold
    ? run(() => readLyricsOutput(json, providerId: providerId))
    : Future.value(readLyricsOutput(json, providerId: providerId));

Future<SearchRead> _readSearchText(
  IsolateRunner run,
  String json,
  String providerId,
) => json.length > lyricsIsolateThreshold
    ? run(() => readLyricsSearchOutput(json, providerId: providerId))
    : Future.value(readLyricsSearchOutput(json, providerId: providerId));

/// The input of the `lyrics` script for a result id.
///
/// The lyrics plugins read `execute(id)` with `id` the bare id string of the
/// chosen search result, so the id travels as a JSON string, not an object.
/// This is the one place that knows the shape.
String lyricsScriptInput(String remoteId) => remoteId;
