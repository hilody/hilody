import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/playback/domain/sleep_policies.dart';
import 'package:kanaru/src/playback/state/album_key_cache.dart';

final _album = AlbumKey('ed sheeran', 'divide');

TrackInfo _info(int id, {AlbumKey? key}) => TrackInfo(
  id: TrackId(id),
  title: 'Song $id',
  status: TrackAvailability.present,
  relPath: 't$id.flac',
  albumKey: key,
);

void main() {
  late Map<TrackId, TrackInfo> loaded;
  late List<List<TrackId>> asked;
  late int answers;
  late Completer<List<TrackInfo>>? gate;
  late Future<List<TrackInfo>> Function(List<TrackId>) loader;
  late AlbumKeyCache cache;

  setUp(() {
    loaded = {};
    asked = [];
    answers = 0;
    gate = null;
    loader = (ids) async => [
      for (final id in ids) _info(id.value, key: _album),
    ];
    cache = AlbumKeyCache(
      loaded: () => loaded,
      load: (ids) {
        asked.add(ids);
        final g = gate;
        return g != null ? g.future : loader(ids);
      },
      onAnswer: () => answers++,
    );
  });

  AlbumKey? keyOf(int id) {
    final r = cache.lookup(TrackId(id));
    expect(r, isA<AlbumKnown>());
    return (r as AlbumKnown).key;
  }

  test('rows already in memory answer first and are not asked for', () {
    loaded[TrackId(1)] = _info(1, key: _album);
    expect(keyOf(1), _album);
    expect(asked, isEmpty);
  });

  test('an unknown id is asked once and answered', () async {
    expect(cache.lookup(TrackId(2)), isA<AlbumUnknown>());
    cache.want([TrackId(2)]);
    cache.want([TrackId(2)]);
    await pumpEventQueue();
    expect(asked, hasLength(1));
    expect(keyOf(2), _album);
    expect(answers, 1);
  });

  test('a track the database no longer has is an album of its own', () async {
    loader = (_) async => [];
    cache.want([TrackId(3)]);
    await pumpEventQueue();
    expect(keyOf(3), isNull);
  });

  test('a failed load leaves the key unknown and is not asked again', () async {
    loader = (_) async => throw StateError('db closed');
    cache.want([TrackId(4)]);
    await pumpEventQueue();
    expect(cache.lookup(TrackId(4)), isA<AlbumUnknown>());
    cache.want([TrackId(4)]);
    await pumpEventQueue();
    expect(asked, hasLength(1));
    expect(answers, 0);
  });

  test('reset forgets answers and drops requests still running', () async {
    final g = Completer<List<TrackInfo>>();
    gate = g;
    cache.want([TrackId(5)]);
    cache.reset();
    g.complete([_info(5, key: _album)]);
    await pumpEventQueue();
    expect(cache.lookup(TrackId(5)), isA<AlbumUnknown>());
    expect(answers, 0);

    gate = null;
    cache.want([TrackId(5)]);
    await pumpEventQueue();
    expect(asked, hasLength(2));
    expect(keyOf(5), _album);
  });

  test('past the limit only the oldest answers are evicted', () async {
    cache.want([for (var i = 100; i < 130; i++) TrackId(i)]);
    await pumpEventQueue();
    cache.want([for (var i = 200; i < 205; i++) TrackId(i)]);
    await pumpEventQueue();
    expect(asked, hasLength(2));

    // 35 answers against a bound of 32: the 3 oldest (100..102) are gone.
    for (var i = 100; i < 103; i++) {
      expect(cache.lookup(TrackId(i)), isA<AlbumUnknown>());
    }
    // The most recently requested keys survive, and so do older ones within
    // the bound.
    for (var i = 200; i < 205; i++) {
      expect(keyOf(i), _album);
    }
    expect(keyOf(103), _album);
    expect(keyOf(129), _album);

    // An evicted id is asked again; a surviving one is not.
    cache.want([TrackId(100), TrackId(129)]);
    await pumpEventQueue();
    expect(asked, hasLength(3));
    expect(asked.last, [TrackId(100)]);
    expect(keyOf(100), _album);
  });
}
