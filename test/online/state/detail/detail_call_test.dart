import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/plugins/data/run/run_cancel.dart';
import 'package:kanaru/src/online/state/detail/detail_call.dart';

import '../browse/browse_fixtures.dart' show browseScripts;
import 'detail_support.dart';

void main() {
  for (final (kind, role) in [
    (OnlineCardKind.album, 'album'),
    (OnlineCardKind.playlist, 'playlist'),
    (OnlineCardKind.artist, 'artist'),
  ]) {
    test('${kind.name} runs the $role script with its id and next', () {
      final client = FakeDetailBrowse();
      final cancel = RunCancel();
      detailRun(
        client,
        browseScripts,
        kind,
        'id-1',
        next: 'p2',
        cancel: cancel,
      );
      final call = client.details.single;
      expect(call.role, role);
      expect(call.id, 'id-1');
      expect(call.next, 'p2');
      expect(call.cancel, same(cancel));
    });
  }

  test('the first page has no next', () {
    final client = FakeDetailBrowse();
    detailRun(
      client,
      browseScripts,
      OnlineCardKind.album,
      'a',
      cancel: RunCancel(),
    );
    expect(client.details.single.next, isNull);
  });

  for (final kind in [OnlineCardKind.track]) {
    test('${kind.name} has no detail page: throws at once, runs nothing', () {
      final client = FakeDetailBrowse();
      expect(
        () => detailRun(client, browseScripts, kind, 'x', cancel: RunCancel()),
        throwsArgumentError,
      );
      expect(client.details, isEmpty);
    });
  }
}
