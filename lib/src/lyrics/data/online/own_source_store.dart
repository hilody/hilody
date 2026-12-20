import '../../domain/online/lyrics_candidate.dart';
import '../../domain/online/source_item.dart';
import '../lyrics_parse_jobs.dart';
import '../reading/ruby_json_codec.dart';
import 'online_cache_store.dart';
import 'store_result.dart';

/// Caches the lyrics the track's own source gave for [item]: true when a
/// found row was written. A body that is null, unusable (no text, no
/// instrumental flag) or too large is not stored; the caller then records a
/// miss with [putOwnMiss]. The one rule of the automatic job and the tapped
/// fetch.
Future<bool> storeOwnFound(
  OnlineCacheStore cache,
  SourceItem item,
  LyricsBody? body, {
  required int now,
  IsolateRunner run = runInIsolate,
  PreparedLyricsPayload? prepared,
}) async {
  if (prepared != null) {
    final stored = await cache.putFound(
      item.cacheKey,
      item.installId,
      remoteId: item.itemId,
      now: now,
      prepared: prepared,
    );
    return stored == StoreResult.stored;
  }
  if (body == null || !body.isUsable) return false;
  final stored = await cache.putFound(
    item.cacheKey,
    item.installId,
    remoteId: item.itemId,
    syncedText: body.syncedLrc,
    plainText: body.plain,
    instrumental: body.instrumental,
    romanizedText: body.romanizedText,
    romanizedLanguage: body.romanizedLanguage,
    rubyJson: encodeReadingRubyJson(body.reading),
    now: now,
    run: run,
  );
  return stored == StoreResult.stored;
}

/// Records that the own source has no lyrics for [item] (trusted 14 days).
Future<void> putOwnMiss(
  OnlineCacheStore cache,
  SourceItem item, {
  required int now,
}) => cache.putNotFound(item.cacheKey, item.installId, now: now);
