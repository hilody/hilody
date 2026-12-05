import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/detail/detail_key.dart';
import 'package:kanaru/src/online/state/detail/detail_loader.dart';
import 'package:kanaru/src/online/state/detail/detail_paging.dart';
import 'package:kanaru/src/online/state/detail/detail_state.dart';

import '../browse/browse_fixtures.dart' show browseScripts;
import 'detail_support.dart';

/// A loader on its own, with the state kept in a variable.
class _Rig {
  _Rig({DetailKey key = albumKey}) {
    loader = DetailLoader(
      client: client,
      scripts: browseScripts,
      key: key,
      readState: () => state,
      writeState: (s) => state = s,
      isMounted: () => true,
    );
  }

  final client = FakeDetailBrowse();
  DetailState state = const DetailLoading();
  late final DetailLoader loader;
}

void main() {
  test('a call that throws at once fails the page and settles', () async {
    final rig = _Rig(
      key: (browse: albumKey.browse, kind: OnlineCardKind.track, id: 't'),
    );
    rig.loader.loadFirst();
    await rig.loader.settled().timeout(const Duration(seconds: 2));
    final s = rig.state;
    expect(s, isA<DetailFailed>());
    expect((s as DetailFailed).failure.kind, OnlineFailureKind.internal);
  });

  test('an older load answering last is dropped', () async {
    final rig = _Rig();
    rig.client.ignoreCancel = true;
    rig.loader.loadFirst();
    await settle();
    rig.loader.loadFirst();
    await settle();
    expect(rig.client.details, hasLength(2));
    rig.client.details[1].answer(detailOk(tracks: ['new']));
    await settle();
    rig.client.details[0].answer(detailOk(tracks: ['old']));
    await settle();
    expect((rig.state as DetailLoaded).rows.single.id, 'new');
  });

  test('a disposed loader runs nothing when the page is seen again', () async {
    final rig = _Rig();
    rig.loader.pause();
    rig.loader.loadFirst();
    rig.loader.dispose();
    rig.loader.resume();
    await settle();
    expect(rig.client.calls, isEmpty);
    rig.loader.loadFirst();
    await settle();
    expect(rig.client.calls, isEmpty);
  });

  test('a section of albums sharing ids with tracks is still shown', () {
    final rows = [song('x')];
    final sections = [
      listSection([albumCard('x')]),
      listSection([song('x')]),
    ];
    final shown = shownSections(sections, rows);
    expect(shown, hasLength(1));
    expect(shown.single.cards.single.kind, OnlineCardKind.album);
  });
}
