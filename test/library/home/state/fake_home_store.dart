import 'dart:async';

import 'package:kanaru/src/library/domain/browse/browse_items.dart';
import 'package:kanaru/src/library/domain/home/home_store.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';

TrackInfo fakeInfo(int id) => TrackInfo(
  id: TrackId(id),
  title: 'Secret title $id',
  status: TrackAvailability.present,
  relPath: 'f$id.flac',
);

AlbumSummary fakeAlbum(String key) => AlbumSummary(
  key: key,
  title: 'Album $key',
  artist: null,
  year: null,
  trackCount: 1,
  durationMs: 1000,
  coverKey: null,
  addedAt: 0,
);

ArtistSummary fakeArtist(String key) => ArtistSummary(
  key: key,
  name: 'Artist $key',
  trackCount: 1,
  albumCount: 1,
  durationMs: 1000,
  coverKey: null,
);

/// A [HomeStore] with canned answers, a call log and two switches: [hold] makes
/// every read wait, [failWith] makes every read throw.
class FakeHomeStore implements HomeStore {
  List<TrackId> recent = [];
  List<TrackId> memories = [];
  List<TrackId> added = [];
  List<String> albumKeys = [];
  List<String> artistKeys = [];
  bool hasTracksValue = true;
  int? newest;
  ({int first, int last})? bounds;

  /// Days a song was added; `addedDays` answers those of the asked window.
  List<DateTime> addedOn = [];
  Set<int> goneTracks = {};
  Set<String> goneKeys = {};

  /// Every read, by name, with its arguments.
  final calls = <String>[];
  Completer<void>? hold;

  /// Every read takes this long (fake time inside `testWidgets`).
  Duration delay = Duration.zero;
  Object? failWith;

  final plays = StreamController<void>.broadcast(sync: true);
  final tracks = StreamController<void>.broadcast(sync: true);

  int get reads => calls.length;

  Future<T> _answer<T>(String call, T Function() value) async {
    calls.add(call);
    if (delay > Duration.zero) {
      // A timer on the test's clock (fake inside `testWidgets`).
      final done = Completer<void>();
      Timer(delay, done.complete);
      await done.future;
    }
    final gate = hold;
    if (gate != null) await gate.future;
    final error = failWith;
    if (error != null) throw error;
    return value();
  }

  static List<TrackId> ids(int from, int count) => [
    for (var i = 0; i < count; i++) TrackId(from + i),
  ];

  @override
  Future<List<TrackId>> recentTrackIds(int limit) =>
      _answer('recent $limit', () => recent.take(limit).toList());

  @override
  Future<List<TrackId>> memoryTrackIds(int start, int end, int limit) =>
      _answer(
        'memories $start $end $limit',
        () => memories.take(limit).toList(),
      );

  @override
  Future<List<TrackId>> addedTrackIds({
    int? since,
    int? until,
    required int limit,
  }) => _answer('added $since $until $limit', () => added.take(limit).toList());

  @override
  Future<({int first, int last})?> addedBounds() =>
      _answer('bounds', () => bounds);

  @override
  Future<Set<DateTime>> addedDays(int start, int end) => _answer(
    'days $start $end',
    () => {
      for (final d in addedOn)
        if (d.millisecondsSinceEpoch >= start && d.millisecondsSinceEpoch < end)
          DateTime(d.year, d.month, d.day),
    },
  );

  @override
  Future<int?> newestAddedAt() => _answer('newest', () => newest);

  @override
  Future<bool> hasTracks() => _answer('hasTracks', () => hasTracksValue);

  @override
  Future<List<String>> recentAlbumKeys(int limit) =>
      _answer('albums $limit', () => albumKeys.take(limit).toList());

  @override
  Future<List<String>> recentArtistKeys(int limit) =>
      _answer('artists $limit', () => artistKeys.take(limit).toList());

  @override
  Future<List<TrackInfo>> trackInfos(List<TrackId> ids) => _answer(
    'infos ${ids.length}',
    () => [
      for (final id in ids)
        if (!goneTracks.contains(id.value)) fakeInfo(id.value),
    ],
  );

  @override
  Future<List<AlbumSummary>> albumSummaries(List<String> keys) => _answer(
    'albumRows ${keys.length}',
    () => [
      for (final k in keys)
        if (!goneKeys.contains(k)) fakeAlbum(k),
    ],
  );

  @override
  Future<List<ArtistSummary>> artistSummaries(List<String> keys) => _answer(
    'artistRows ${keys.length}',
    () => [
      for (final k in keys)
        if (!goneKeys.contains(k)) fakeArtist(k),
    ],
  );

  @override
  Stream<void> watchPlays() => plays.stream;

  @override
  Stream<void> watchTracks() => tracks.stream;

  Future<void> close() async {
    await plays.close();
    await tracks.close();
  }
}
