import '../../../plugins/data/run/plugin_runner.dart' show defaultRatePause;
import '../../../plugins/data/run/run_admission.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/online/lyrics_candidate.dart';
import '../../domain/online/lyrics_match.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/online_cache_pick.dart';
import '../../domain/online/online_search_state.dart';
import 'lyrics_run_client.dart';
import 'source_run.dart';

SourceSearchFailure _failureOf(SourceFailKind kind) => switch (kind) {
  SourceFailKind.network => SourceSearchFailure.network,
  SourceFailKind.server => SourceSearchFailure.server,
  SourceFailKind.rateLimited => SourceSearchFailure.rateLimited,
  SourceFailKind.invalid => SourceSearchFailure.invalid,
};

/// The manual search: the free text goes to every given source, a limited
/// number at a time in list order (a queued source has no run yet, so waiting
/// never counts against its time). Nothing here feeds the automatic backoff.
class OnlineSearch {
  OnlineSearch(this._client, {required DateTime Function() now}) : _now = now;

  final LyricsRunClient _client;
  final DateTime Function() _now;

  /// Asks every source of [sources] for [text], each holding one of [slots]
  /// while it runs; [onSource] gets each source's part as it finishes (not for
  /// a source [cancel]led by a newer search). The future ends when every
  /// source has.
  Future<void> search({
    required String text,
    required List<LyricsSource> sources,
    required RejectedResults rejected,
    required Duration? trackDuration,
    required RunCancel cancel,
    required RunAdmission slots,
    required void Function(String id, SourceSearch part) onSource,
  }) => Future.wait([
    for (final source in sources)
      () async {
        final slot = await slots.acquire(abort: cancel);
        if (slot == null) return;
        try {
          final part = await _searchOne(
            source.id,
            text,
            rejected,
            trackDuration,
            cancel,
          );
          if (part != null) onSource(source.id, part);
        } finally {
          slot.release();
        }
      }(),
  ]);

  Future<SourceSearch?> _searchOne(
    String id,
    String text,
    RejectedResults rejected,
    Duration? trackDuration,
    RunCancel cancel,
  ) async {
    final run = await _client.searchByText(id, text, cancel: cancel);
    switch (run) {
      case SourceOk(:final value):
        // No title in the query: the manual order, Δ against the song.
        final matches = rankCandidates(
          LyricsQuery(duration: trackDuration),
          value.candidates,
          rejected: rejected.refs,
          rejectedHashes: rejected.hashes,
          keepRejected: true,
        );
        return SourceSearch(
          matches.isEmpty ? SourceSearchPhase.empty : SourceSearchPhase.results,
          matches: matches,
        );
      // The runner pauses the plugin for this long: asking sooner would fail.
      case SourceFailed(
        kind: SourceFailKind.rateLimited,
        quota: false,
        :final retryAfter,
      ):
        return SourceSearch(
          SourceSearchPhase.paused,
          until: _now().add(retryAfter ?? defaultRatePause),
        );
      case SourceFailed(:final kind, :final quota):
        return SourceSearch(
          SourceSearchPhase.failed,
          failure: quota ? SourceSearchFailure.server : _failureOf(kind),
        );
      case SourceSkipped(:final reason, :final until):
        return switch (reason) {
          SourceSkip.needsConfig => const SourceSearch(
            SourceSearchPhase.needsConfig,
          ),
          SourceSkip.paused => SourceSearch(
            SourceSearchPhase.paused,
            until: until,
          ),
          SourceSkip.busy ||
          SourceSkip.pluginChanged ||
          SourceSkip.unavailable => const SourceSearch(
            SourceSearchPhase.failed,
            failure: SourceSearchFailure.server,
          ),
        };
      case SourceAbandoned():
        return null;
    }
  }

  /// The lyrics of [candidate]: its own when it came with them, else a
  /// `lyrics` run.
  Future<SourceRun<LyricsBody?>> fetchBody(
    LyricsCandidate candidate, {
    RunCancel? cancel,
  }) async {
    final own = candidate.body;
    if (own != null && own.isUsable) return SourceOk(own);
    return _client.fetchLyrics(
      candidate.providerId,
      candidate.remoteId,
      cancel: cancel,
    );
  }
}

/// The failure of a [SourceFailed] kind, for the picker.
SourceSearchFailure searchFailureOf(SourceFailKind kind) => _failureOf(kind);
