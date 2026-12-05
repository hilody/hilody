import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/data/tracks/online_track_writer.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/actions/online_favorite.dart';
import 'package:kanaru/src/online/state/actions/online_queue_actions.dart';

import '../../../support/fake_favorites.dart';

/// Records each upsert; ids count up from 1 across calls. [refuse] throws.
class _Writer implements OnlineTrackWriter {
  final calls = <List<String>>[];
  bool refuse = false;
  var _next = 1;

  @override
  Future<List<TrackId>> upsertCards(
    String installId,
    List<OnlineCard> cards,
  ) async {
    if (refuse) throw const OnlineWriteRefused('plugin gone');
    calls.add([for (final c in cards) c.id]);
    return [for (final _ in cards) TrackId(_next++)];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OnlineCard _track(String id) =>
    OnlineCard(kind: OnlineCardKind.track, id: id, title: id);

void main() {
  group('OnlineQueueActions.upsert', () {
    test('450 cards are written as 200, 200 and 50, in order', () async {
      final writer = _Writer();
      final cards = [for (var i = 0; i < 450; i++) _track('t$i')];
      final ids = await OnlineQueueActions(writer).upsert('src', cards);
      expect([for (final c in writer.calls) c.length], [200, 200, 50]);
      expect(
        [for (final c in writer.calls) ...c],
        [for (var i = 0; i < 450; i++) 't$i'],
      );
      expect(ids, [for (var i = 1; i <= 450; i++) TrackId(i)]);
    });

    test('a repeated id is written once, at its first place', () async {
      final writer = _Writer();
      await OnlineQueueActions(writer)
          .upsert('src', [_track('a'), _track('b'), _track('a')]);
      expect(writer.calls, [
        ['a', 'b'],
      ]);
    });

    test('cards that are not tracks are dropped', () async {
      final writer = _Writer();
      const album = OnlineCard(
        kind: OnlineCardKind.album,
        id: 'al',
        title: 'Album',
      );
      await OnlineQueueActions(writer).upsert('src', [album, _track('a')]);
      expect(writer.calls, [
        ['a'],
      ]);
    });

    test('no track means no write', () async {
      final writer = _Writer();
      final ids = await OnlineQueueActions(writer).upsert('src', const []);
      expect(ids, isEmpty);
      expect(writer.calls, isEmpty);
    });
  });

  group('OnlineFavoriteAction.set', () {
    test('the row is written first, then the favourite gets its id', () async {
      final writer = _Writer();
      final favorites = FakeFavorites(set: true);
      await OnlineFavoriteAction(
        writer,
        favorites,
      ).set('src', _track('a'), favorite: true);
      expect(writer.calls, [
        ['a'],
      ]);
      expect(favorites.calls, hasLength(1));
      expect(favorites.calls.single.$1, [TrackId(1)]);
      expect(favorites.calls.single.$2, isTrue);
    });

    test('a refused write never sets a favourite', () async {
      final writer = _Writer()..refuse = true;
      final favorites = FakeFavorites(set: true);
      await expectLater(
        OnlineFavoriteAction(
          writer,
          favorites,
        ).set('src', _track('a'), favorite: true),
        throwsA(isA<OnlineWriteRefused>()),
      );
      expect(favorites.calls, isEmpty);
    });
  });
}
