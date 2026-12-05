import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_store.dart';
import 'package:kanaru/src/online/data/tracks/online_track_writer.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/actions/online_save_playlist.dart';

import '../detail/detail_support.dart' show albumCard, song;

class _Writer implements OnlineTrackWriter {
  final saved = <({String name, List<String> ids})>[];
  Object? failWith;

  @override
  Future<SavedOnlinePlaylist> saveAsNewPlaylist(
    String installId, {
    required String name,
    required List<OnlineCard> cards,
  }) async {
    if (failWith != null) throw failWith!;
    saved.add((name: name, ids: [for (final c in cards) c.id]));
    return SavedOnlinePlaylist(playlistUid: 'uid-1', trackCount: cards.length);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Store implements PlaylistStore {
  final deleted = <String>[];
  bool fail = false;

  @override
  Future<bool> deletePlaylist(String uid) async {
    if (fail) throw StateError('boom');
    deleted.add(uid);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Writer writer;
  late _Store store;
  late OnlineSavePlaylist save;

  setUp(() {
    writer = _Writer();
    store = _Store();
    save = OnlineSavePlaylist(writer, store);
  });

  Future<SavePlaylistResult> run(String title, List<OnlineCard> cards) => save
      .save('i', title: title, fallbackName: 'Album · Audius', cards: cards);

  test('saves the tracks once each under the cleaned name', () async {
    final result = await run('  After\u0007 Hours ', [
      song('a'),
      song('b'),
      song('a'),
      albumCard('x'),
    ]);
    final ok = result as PlaylistSaved;
    expect(ok.name, 'After Hours');
    expect(ok.count, 2);
    expect(writer.saved.single.ids, ['a', 'b']);
  });

  test('an empty name falls back to "<kind> · <source>"', () async {
    final result = await run(' \u0001 ', [song('a')]);
    expect((result as PlaylistSaved).name, 'Album · Audius');
  });

  test('a long name is cut to the playlist limit', () async {
    final result = await run('x' * 500, [song('a')]);
    expect((result as PlaylistSaved).name.length, 200);
  });

  test('at most 1000 tracks are written', () async {
    await run('t', [for (var i = 0; i < 1200; i++) song('t$i')]);
    expect(writer.saved.single.ids, hasLength(1000));
  });

  test('no track writes nothing', () async {
    expect(await run('t', [albumCard('x')]), isA<PlaylistNotSaved>());
    expect(writer.saved, isEmpty);
  });

  test('a refused or failed write is not saved and does not throw', () async {
    writer.failWith = const OnlineWriteRefused('gone');
    expect(await run('t', [song('a')]), isA<PlaylistNotSaved>());
    writer.failWith = StateError('db');
    expect(await run('t', [song('a')]), isA<PlaylistNotSaved>());
  });

  test('undo deletes the playlist only; a failure surfaces', () async {
    await save.undo('uid-1');
    expect(store.deleted, ['uid-1']);
    store.fail = true;
    await expectLater(save.undo('uid-1'), throwsStateError);
  });
}
