import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../extension/state/extension_providers.dart';
import '../../foundation/async/cancel_token.dart';
import '../../library/domain/cloud/cloud_lyrics.dart';
import '../../media/domain/track_id.dart';
import '../../platform/domain/network_cost.dart';
import '../../platform/state/network_cost_provider.dart';
import '../../playback/domain/playable.dart';
import '../../playback/domain/remote_origin.dart';
import '../../playback/state/playback_data_providers.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../data/local_lyrics_read.dart';
import '../data/lyrics_parse_jobs.dart';
import '../domain/lrc_parser.dart';
import '../domain/local_lyrics_pick.dart';
import '../domain/lyrics_facts.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_intro_gap.dart';
import '../domain/lyrics_status.dart';
import '../domain/online/online_cache_pick.dart';
import '../domain/online/lookup_outcome.dart' show minWake;
import '../domain/online/online_resolution.dart';
import '../domain/online/lyrics_source.dart';
import '../domain/online/playing_source_info.dart' show runFailureOf;
import '../domain/online/playing_source_row.dart';
import 'lyrics_facts_provider.dart';
import 'lyrics_loader_provider.dart';
import 'lyrics_choice_commands.dart';
import 'lyrics_settings.dart';
import 'online/lyrics_sources_provider.dart';
import 'online/online_lookup_providers.dart';
import 'online/playback_started_provider.dart';
import 'online/playing_source_provider.dart';
import 'online/search_once_provider.dart';
import 'online/word_times_refresh_provider.dart';

export 'lyrics_facts_provider.dart';

final _log = Logger('lyrics_state');

/// Riverpod 3 retries failed providers by default; a lyrics read that failed
/// is shown as "no lyrics" and tried again the next time it is watched.
Duration? _noRetry(int count, Object error) => null;

/// Cloud lyrics port. Inert by default; overridden at the composition root.
final cloudLyricsProvider = Provider<CloudLyrics>((_) => const NoCloudLyrics());

/// How long a track playing from a local copy waits for server lyrics: its
/// music is already running, unlike a stream over the same dead link.
final cloudLyricsCopyWaitProvider = Provider<Duration>(
  (_) => const Duration(seconds: 3),
);

const _maxPublishedCloudLyrics = 128;

class _PublishedCloudLyrics
    extends Notifier<Map<CloudLyricsItem, LocalLyricsRead>> {
  @override
  Map<CloudLyricsItem, LocalLyricsRead> build() => const {};

  void publish(CloudLyricsItem item, LocalLyricsRead read) {
    if (identical(state[item], read)) return;
    final next = Map<CloudLyricsItem, LocalLyricsRead>.of(state);
    next.remove(item);
    while (next.length >= _maxPublishedCloudLyrics) {
      next.remove(next.keys.first);
    }
    next[item] = read;
    state = next;
  }
}

final _publishedCloudLyricsProvider =
    NotifierProvider<
      _PublishedCloudLyrics,
      Map<CloudLyricsItem, LocalLyricsRead>
    >(_PublishedCloudLyrics.new);

Future<LocalLyricsRead> _readCloudLyrics(
  TrackId id,
  CloudLyrics cloudLyrics,
  CloudLyricsItem item,
  CancelToken cancel,
) async {
  final LyricsText? fetched;
  try {
    fetched = await cloudLyrics.fetch(
      item.sourceUid,
      item.locator,
      revision: item.revision,
      cancel: cancel,
    );
  } on Object catch (e) {
    _log.warning('track ${id.value}: cloud lyrics failed (${e.runtimeType})');
    return const LocalLyricsRead();
  }
  if (fetched == null || cancel.isCancelled) return const LocalLyricsRead();
  final origin = fetched.fromSidecar ? LyricsOrigin.lrc : LyricsOrigin.tag;
  final text = fetched.text;
  final Lyrics? parsed;
  try {
    parsed = text.length > lyricsIsolateThreshold
        ? await runInIsolate(() => parseLyricsText(text, origin))
        : parseLyricsText(text, origin);
  } on Object catch (e) {
    _log.warning(
      'track ${id.value}: cloud lyrics parse failed (${e.runtimeType})',
    );
    return const LocalLyricsRead();
  }
  if (parsed == null) return const LocalLyricsRead();
  return fetched.fromSidecar
      ? LocalLyricsRead(lrc: parsed)
      : LocalLyricsRead(tag: parsed);
}

/// What the local sources hold for one track. Re-runs only when the file
/// identity changes (revisions, `.lrc` locator), never on a choice write or a
/// setting flip. Playability comes only from the playback resolver; a track
/// without a local file is answered without any I/O or network work.
final localLyricsReadProvider = FutureProvider.family<LocalLyricsRead, TrackId>(
  (ref, id) async {
    final loader = ref.read(lyricsLoaderProvider);
    // A tag read still waiting when this provider goes away is not wanted.
    final cancel = LoadCancel();
    ref.onDispose(cancel.cancel);
    final resolver = ref.read(playableResolverProvider);
    final key = await ref.watch(
      lyricsFactsProvider(id).selectAsync((f) => f?.readKey),
    );
    final playable = (await resolver.resolve([id]))[id];
    switch (playable) {
      case LocalFile(:final path):
        final locator = key?.$2;
        try {
          return await loader.load(
            LyricsRequest(
              trackId: id,
              audioPath: path,
              trackRevision: key?.$1,
              lrcPath: locator == null ? null : lrcPathBeside(path, locator),
            ),
            cancel: cancel,
          );
        } on LyricsSuperseded {
          // Only our own cancel (the provider is disposed) drops a read;
          // nobody consumes this value, so never complete.
          if (!cancel.isCancelled) rethrow;
          return await Completer<LocalLyricsRead>().future;
        }
      // A remote track has no local file, so it has no local lyrics: the
      // order goes on to cloud file lyrics (when lookup is enabled), the cache
      // and online lookup. A `remote` failure of the resolver is transient
      // (timeout, proxy not ready) and reads the same. A song of a blocked
      // source shows the lyrics that are stored in the same way.
      case RemoteStream():
      case Unplayable(
        reason: UnplayableReason.remote ||
            UnplayableReason.sourceNotRegistered ||
            UnplayableReason.sourceLocked,
      ):
        return const LocalLyricsRead();
      case Unplayable(:final reason):
        return LocalLyricsRead.unavailable(reason);
      case null:
        return const LocalLyricsRead.unavailable(UnplayableReason.unknownTrack);
    }
  },
  isAutoDispose: true,
  retry: _noRetry,
);

/// Network-backed file-tier lyrics for a live cloud track (Subsonic lyrics or
/// WebDAV `.lrc` sidecar). Only watched by lookup-enabled views; completed
/// results are published separately so stored views can observe them without
/// keeping a network provider alive.
final cloudLyricsReadProvider = FutureProvider.family<LocalLyricsRead, TrackId>(
  (ref, id) async {
    final cloudLyrics = ref.read(cloudLyricsProvider);
    final resolver = ref.read(playableResolverProvider);
    final cloudCancel = CancelToken();
    ref.onDispose(cloudCancel.cancel);
    final cloudItem = await ref.watch(
      lyricsFactsProvider(id).selectAsync((f) => f?.cloudItem),
    );
    if (cloudItem == null || cloudCancel.isCancelled) {
      return const LocalLyricsRead();
    }
    final playable = (await resolver.resolve([id]))[id];
    if (cloudCancel.isCancelled) return const LocalLyricsRead();
    // A cloud track keeps its server lyrics when it plays from a local copy.
    // With no network there is nothing to wait for, until it comes back.
    Duration? wait;
    switch (playable) {
      case RemoteStream(:final origin) when origin is CloudOrigin:
        break;
      case LocalCopy():
        // A lapsed licence opens the copy only, not the server.
        if (ref.watch(cloudSourceBlockProvider(cloudItem.kind)) != null) {
          return const LocalLyricsRead();
        }
        final cost = ref.read(networkCostProvider);
        if (cost.current == NetworkCostLevel.offline) {
          final back = cost.changes.listen((level) {
            if (level != NetworkCostLevel.offline) ref.invalidateSelf();
          });
          ref.onDispose(back.cancel);
          return const LocalLyricsRead();
        }
        wait = ref.read(cloudLyricsCopyWaitProvider);
      default:
        return const LocalLyricsRead();
    }
    var read = _readCloudLyrics(id, cloudLyrics, cloudItem, cloudCancel);
    if (wait != null) {
      read = read.timeout(
        wait,
        onTimeout: () {
          cloudCancel.cancel();
          return const LocalLyricsRead();
        },
      );
    }
    final result = await read;
    if (!cloudCancel.isCancelled &&
        ref.mounted &&
        (result.lrc != null || result.tag != null)) {
      ref
          .read(_publishedCloudLyricsProvider.notifier)
          .publish(cloudItem, result);
    }
    return result;
  },
  isAutoDispose: true,
  retry: _noRetry,
);

/// The lyrics state of one track: loading until facts and files are read,
/// then the selection order applied (`resolveTrackLyrics`: the user's choice,
/// a kept online copy, the local lyrics, a cached online result, the lookup
/// state). Reading is local and free for every track; only the playing track
/// whose resolution needs a lookup starts one. A change of the
/// `lyrics.local_first` setting or of the choice recomputes this without any
/// read.
final trackLyricsProvider = Provider.family<TrackLyrics, TrackId>(
  (ref, id) => resolveLyricsState(ref, id, lookup: true),
  isAutoDispose: true,
);

/// "Thử lại" for the playing track: lifts the wait of every source and looks
/// the track up again. A track that found every source still waiting has no
/// job and no recorded end to drop, and its state only reads the waits, so it
/// is recomputed here.
final lyricsRetryProvider = Provider<void Function(TrackId)>(
  (ref) => (id) {
    ref.read(onlineLookupsProvider).retryAll();
    ref.invalidate(trackLyricsProvider(id));
  },
);

/// The body of [trackLyricsProvider] and `storedTrackLyricsProvider`. With
/// [lookup] false nothing is ever started: no lookup driver is watched, no
/// retry timer is armed and the playing track is not special, so the result is
/// only what is stored (a lookup still running for Now Playing reads as
/// `LyricsNone(notPlaying)` until its result is cached).
TrackLyrics resolveLyricsState(Ref ref, TrackId id, {required bool lookup}) {
  final facts = ref.watch(lyricsFactsProvider(id));
  final read = ref.watch(localLyricsReadProvider(id));
  final first = ref.watch(lyricsLocalFirstProvider);
  if (facts.isLoading && !facts.hasValue) return const LyricsLoading();
  // A refresh of the same track keeps what it shows (the family is per id).
  if (read.isLoading && !read.hasValue) return const LyricsLoading();
  final result = read.value;
  if (result == null) {
    _log.warning('track ${id.value}: lyrics read failed');
    return const LyricsNone();
  }
  final f = facts.value;
  final pin = ref.watch(lyricsPinProvider(id));
  LocalLyricsRead? cloudResult;
  final cloudItem = f?.cloudItem;
  final cloudEligible =
      f != null && cloudItem != null && result.unavailable == null;
  if (cloudEligible) {
    if (lookup && !f.off && !f.file && pin.isLoading && !pin.hasValue) {
      return const LyricsLoading();
    }
    final wantsCloudFetch = lookup && !f.off && (pin.value == null || f.file);
    if (wantsCloudFetch) {
      final cloudRead = ref.watch(cloudLyricsReadProvider(id));
      // Lyrics embedded in a local copy show without waiting for the server.
      final embedded = result.tag != null || result.lrc != null;
      if (cloudRead.isLoading && !cloudRead.hasValue && !embedded) {
        return const LyricsLoading();
      }
      cloudResult = cloudRead.value;
    } else {
      cloudResult = ref.watch(
        _publishedCloudLyricsProvider.select((m) => m[cloudItem]),
      );
    }
  }
  // A local copy can have both: the embedded tag stays unless only the
  // server's is timed.
  final embeddedTag = result.tag;
  final serverTag = cloudResult?.tag;
  final useServerTag =
      embeddedTag == null ||
      (!embeddedTag.synced && (serverTag?.synced ?? false));
  final pick = pickLocalLyrics(
    tag: useServerTag ? serverTag : embeddedTag,
    lrc: result.lrc ?? cloudResult?.lrc,
    first: first,
  );
  // The track's own streaming source, when it has one with lyrics.
  final own = ref.watch(playingSourceProvider(id));
  final target = f == null ? null : lookupTargetOf(f, own);
  final key = target?.cacheKey ?? '';
  final item = f?.item;
  final cache = ref.watch(onlineCacheEntriesProvider(key));
  // Cached lyrics of the own source are read before the first state, or every
  // replay would show another source for a moment and then swap.
  final ownCache = item == null
      ? null
      : ref.watch(onlineCacheEntriesProvider(item.cacheKey));
  final rejects = ref.watch(lyricsRejectsProvider(id));
  for (final online in [pin, cache, ?ownCache, rejects]) {
    if (online.isLoading && !online.hasValue) return const LyricsLoading();
  }
  // The track's own source must know its manifest before the list is
  // known: else a lyrics plugin could be asked first for lyrics the source has.
  final ownKnown =
      item == null ||
      !ref.watch(pluginConfigStatusProvider(item.installId)).isLoading;
  final sourcesLoaded = ref.watch(lyricsSourcesLoadedProvider) && ownKnown;
  final outcome = ref.watch(
    lookupOutcomesProvider.select((m) => m[target?.jobKey ?? '']),
  );
  final playing =
      lookup && ref.watch(playingTrackIdProvider.select((p) => p == id));
  final started = ref.watch(playbackStartedProvider.select((p) => p == id));
  final now = DateTime.fromMillisecondsSinceEpoch(
    ref.read(lyricsClockProvider)(),
  );
  // Stored view only: a removed own plugin still names the lyrics it cached
  // (never asked: disabled), in the row's place of the user's order. Now Playing and the modal keep
  // today's rule, a removed plugin is not a source.
  final removedOwn = lookup || own != null
      ? null
      : ref.watch(removedPlayingSourceProvider(id));
  final keepsRemoved =
      removedOwn != null &&
      (ownCache?.value ?? const []).any(
        (e) => e.providerId == removedOwn.id && e.hasResult,
      );
  final sourceList = sourcesLoaded
      ? sourcesForTrack(
          ref.watch(lyricsSourceListProvider),
          own,
          removed: keepsRemoved ? removedOwn : null,
        )
      : const <LyricsSource>[];
  // The user may ask for one song while the automatic search is off. The
  // stored view starts nothing, so it does not know about that.
  final autoOn =
      ref.watch(lyricsAutoSearchProvider) ||
      (lookup &&
          ref.watch(lyricsSearchOnceProvider.select((s) => s.contains(id))));
  final resolution = resolveTrackLyrics(
    choice: f == null
        ? null
        : f.off
        ? LyricsChoice.off
        : f.file
        ? LyricsChoice.file
        : null,
    pin: pin.value,
    local: pick.shown,
    cache: [...?cache.value, ...?ownCache?.value],
    sources: sourceList,
    autoOn: autoOn,
    autoSearchable: target?.searchable ?? false,
    now: now,
    started: started,
    trackDuration: f?.duration,
    backoff: ref.read(onlineBackoffProvider).snapshot(),
    // Read from the same object (a read, like the snapshot): a rest changes
    // no recompute, the end that records it does.
    resting: ref
        .read(onlineBackoffProvider)
        .restingOf(target?.jobKey ?? '')
        .keys
        .toSet(),
    lookup: outcome,
    rejected: rejects.value ?? const RejectedResults(),
    sourcesLoaded: sourcesLoaded,
    // A read, like the backoff: the run's failure changes no recompute.
    ownAskedBefore: _ownAskedBefore(ref, sourceList),
  );
  final state = resolution.state;
  if (playing) _notePassOver(ref, sourceList, resolution);
  // A track whose streaming plugin was removed has no file to read and no
  // reason to be "unreadable": the stored view shows what it kept. A lookup
  // view keeps the reason.
  final unavailable =
      !lookup && result.unavailable == UnplayableReason.sourceRemoved
      ? null
      : result.unavailable;
  if (unavailable != null &&
      state is! LyricsShown &&
      state is! LyricsInstrumental &&
      state is! LyricsOff) {
    return LyricsUnavailable(unavailable);
  }
  if (resolution.needsLookup && target != null && unavailable == null) {
    if (!playing) {
      // Only the playing track is looked up (and only by a caller that wants
      // lookups); the others show what is stored. Lyrics on screen stay.
      if (state is LyricsSearching) {
        return const LyricsNone(reason: LyricsNoneReason.notPlaying);
      }
    } else {
      ref.watch(lookupDriverProvider(target));
      // The one rule: when the resolution asks for a source, its job runs or
      // is scheduled (a covered view, an end that ran out, a lost walk).
      ref.read(onlineLookupsProvider).startIfIdle(target.jobKey);
    }
  }
  if (playing) {
    _armWake(ref, resolution.wakeAt, now);
    wantWordTimes(
      ref,
      id,
      target: target,
      resolution: resolution,
      cache: [...?cache.value, ...?ownCache?.value],
      autoOn: autoOn,
      started: started,
      rejected: rejects.value ?? const RejectedResults(),
    );
  }
  return switch (state) {
    LyricsShown(:final lyrics) => LyricsShown(
      _withGap(lyrics),
      searching:
          playing &&
          unavailable == null &&
          target != null &&
          (resolution.needsLookup || resolution.held),
    ),
    _ => state,
  };
}

/// Keeps what the screen showed about the own source: "not found" while it
/// was open is noted, so asking it later does not turn the screen back to
/// "searching". It is forgotten when lyrics show: the source's own answer
/// arrives in the cache after its run ended, so forgetting at the run's end
/// would let a spinner through in between.
void _notePassOver(Ref ref, List<LyricsSource> sources, LyricsResolution r) {
  final own = _ownSource(sources);
  if (own == null) return;
  final runs = ref.read(playingSourceRunsProvider);
  if (r.ownPassedOver) {
    runs.passOver(own);
  } else if (r.state is LyricsShown || r.state is LyricsInstrumental) {
    runs.forgetPassedOver(own);
  }
}

/// The track's own source in [sources], with its item.
LyricsSource? _ownSource(List<LyricsSource> sources) {
  for (final s in sources) {
    if (s.item != null) return s;
  }
  return null;
}

/// Whether the track's own source was asked before on the value it has now:
/// its last run failed, or "not found" was shown while it was open (a read of
/// the plain runs, never a watch).
bool _ownAskedBefore(Ref ref, List<LyricsSource> sources) {
  final own = _ownSource(sources);
  final item = own?.item;
  if (own == null || item == null) return false;
  final runs = ref.read(playingSourceRunsProvider);
  return runFailureOf(own, runs.of(item.cacheKey)) != null ||
      runs.wasPassedOver(own);
}

/// [lyrics] with the intro gap of `withIntroGap`, keeping the online source.
Lyrics _withGap(Lyrics lyrics) {
  final gapped = withIntroGap(lyrics);
  if (identical(gapped, lyrics)) return lyrics;
  return Lyrics(
    lines: gapped.lines,
    synced: gapped.synced,
    origin: lyrics.origin,
    online: lyrics.online,
  );
}

/// A lookup that ended with a retry time (a failed, paused or missed source,
/// or a source above a cached result that could not be asked) is tried again
/// when that time comes, though nothing else changes by then: one timer
/// recomputes the state, which by then no longer holds the old end, so the
/// source is asked again or has a new future time. Cancelled when the state
/// is recomputed or disposed.
void _armWake(Ref ref, DateTime? at, DateTime now) {
  if (at == null) return;
  // A time already past (a pause that has not notified yet) is not waited on
  // at zero: that could spin.
  final wait = at.isAfter(now)
      ? at.difference(now) + const Duration(milliseconds: 1)
      : minWake;
  final timer = ref.read(lyricsWakeTimerProvider)(wait, ref.invalidateSelf);
  ref.onDispose(timer.cancel);
}
