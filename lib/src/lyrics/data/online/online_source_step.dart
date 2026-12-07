import '../../../library/domain/scan/artist_split.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/online/lookup_target.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/online_cache_pick.dart';
import 'lyrics_run_client.dart';
import 'run_online_lookup.dart';
import 'source_run.dart';

/// One question to one source for [target]: a lyrics plugin is searched by
/// the tags ([runOnlineLookup]); the track's own source (the one with an
/// item) is asked for the item's lyrics by its id. Nothing is written here.
Future<SourceLookup> askSource({
  required LyricsRunClient client,
  required LyricsSource source,
  required LookupTarget target,
  required RejectedResults rejected,
  required RunCancel cancel,
  required ArtistSplitRules artistRules,
}) async {
  final item = source.item;
  if (item == null) {
    return runOnlineLookup(
      client: client,
      installId: source.id,
      target: target,
      rejected: rejected,
      cancel: cancel,
      artistRules: artistRules,
    );
  }
  final run = await client.fetchSourceLyrics(
    item.installId,
    item.itemId,
    account: item.account,
    cancel: cancel,
  );
  return switch (run) {
    SourceOk(:final value) => LookupOwnBody(value),
    SourceFailed(:final kind, :final retryAfter) => LookupSourceFailed(
      kind,
      retryAfter: retryAfter,
    ),
    SourceSkipped(:final reason, :final until) => LookupSourceSkipped(
      reason,
      until: until,
    ),
    SourceAbandoned() => const LookupAbandoned(),
  };
}

/// The wait that follows a source left unasked without a failure. Busy,
/// being switched or unavailable: look again after [retry]. A missing setting
/// began after the sources snapshot: look again later too, a change of the
/// source's problem resets sooner. A pause: wait for its end.
SourceBackoff skippedBackoff(
  SourceSkip reason,
  DateTime? until, {
  required DateTime now,
  required Duration retry,
}) => switch (reason) {
  SourceSkip.busy => SourceBackoff(until: now.add(retry), network: true),
  SourceSkip.pluginChanged ||
  SourceSkip.unavailable ||
  SourceSkip.needsConfig => SourceBackoff(
    until: now.add(retry),
    network: false,
  ),
  SourceSkip.paused => SourceBackoff(
    until: until ?? now.add(retry),
    network: true,
  ),
};
