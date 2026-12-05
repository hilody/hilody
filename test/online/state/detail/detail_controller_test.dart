import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/plugins/data/store/plugin_config_values.dart';
import 'package:kanaru/src/online/domain/contract/source_scripts.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/detail/detail_state.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';

import '../../ui/online_ui_support.dart' show audius, configStatus;
import '../browse/browse_fixtures.dart' show browseScripts;
import 'detail_support.dart';

OnlineFailed<T> fail<T>(OnlineFailureKind k, {Duration? retryAfter}) =>
    OnlineFailed(OnlineFailure(k, retryAfter: retryAfter));

void main() {
  group('when it runs', () {
    test('a key made from another install generation runs nothing', () async {
      final rig = DetailRig(row: audius().copyWith(installedAt: 5));
      rig.open();
      await settle();
      expect(rig.client.calls, isEmpty);
      expect(rig.state, isA<DetailLoading>());
    });

    test('scripts that are not ready run nothing, ready ones start', () async {
      final rig = DetailRig();
      rig.container.read(testScripts.notifier).set(const SourceLocked());
      rig.open();
      await settle();
      expect(rig.client.calls, isEmpty);
      rig.container.read(testScripts.notifier).set(SourceReady(browseScripts));
      await settle();
      expect(rig.client.details, hasLength(1));
    });

    test('a missing required setting runs nothing and says which', () async {
      final rig = DetailRig(configMissing: true);
      rig.open();
      await settle();
      expect(rig.client.calls, isEmpty);
      expect((rig.state as DetailNeedsConfig).fieldTitles, ['API key']);
    });

    test('filling the setting starts exactly one run', () async {
      final rig = DetailRig(configMissing: true);
      rig.open();
      await settle();
      rig.setConfig(AsyncData(configStatus()));
      await settle();
      expect(rig.client.details, hasLength(1));
      expect(rig.client.details.single.id, 'alb-1');
    });

    test('an album key calls album, an artist key calls artist', () async {
      final a = DetailRig()..open();
      final b = DetailRig(key: artistKey)..open();
      await settle();
      expect(a.client.details.single.role, 'album');
      expect(b.client.details.single.role, 'artist');
      expect(b.client.details.single.id, 'art-1');
    });
  });

  group('first page', () {
    test('an answer shows rows, header and sections without repeats', () async {
      final rig = DetailRig();
      await rig.openWith(
        detailOk(
          tracks: ['a', 'b', 'a'],
          sections: [
            listSection([song('a'), song('b')]), // only repeats the tracks
            listSection([song('c')]),
            const PageSection(layout: SectionLayout.shelf, cards: []),
          ],
        ),
      );
      final s = rig.loaded;
      expect(s.rows.map((c) => c.id), ['a', 'b']);
      expect(s.sections, hasLength(1));
      expect(s.sections.single.cards.single.id, 'c');
      expect(s.header.title, 'After Hours');
    });

    test('a failure is shown, a 429 keeps the end of the wait', () async {
      final rig = DetailRig();
      await rig.openWith(
        fail(
          OnlineFailureKind.rateLimited,
          retryAfter: const Duration(minutes: 1),
        ),
      );
      final s = rig.state as DetailFailed;
      expect(s.failure.kind, OnlineFailureKind.rateLimited);
      expect(s.retryAt, isNotNull);
    });

    test('an answer without a head is a failure', () async {
      final rig = DetailRig();
      await rig.openWith(detailOk(tracks: ['a'], head: false));
      expect(
        (rig.state as DetailFailed).failure.kind,
        OnlineFailureKind.invalidOutput,
      );
    });

    test('pluginChanged is retried once, silently', () async {
      final rig = DetailRig()..open();
      await settle();
      rig.client.details[0].answer(fail(OnlineFailureKind.pluginChanged));
      await settle();
      expect(rig.client.details, hasLength(2));
      expect(rig.state, isA<DetailLoading>());
      rig.client.details[1].answer(fail(OnlineFailureKind.pluginChanged));
      await settle();
      expect(rig.client.details, hasLength(2));
      expect(
        (rig.state as DetailFailed).failure.kind,
        OnlineFailureKind.pluginChanged,
      );
    });

    testWidgets('a settings change after a config failure retries the page', (
      tester,
    ) async {
      final rig = DetailRig();
      rig.open();
      await tester.pump();
      rig.client.details[0].answer(fail(OnlineFailureKind.authFailed));
      await tester.pump();
      rig.setConfig(
        AsyncData(
          configStatus(data: PluginConfigData(values: const {'key': 1})),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(rig.client.details, hasLength(2));
    });
  });

  group('retry', () {
    test('runs again and its future completes with the run', () async {
      final rig = DetailRig();
      await rig.openWith(fail(OnlineFailureKind.server));
      var done = false;
      final f = rig.controller.retry().then((_) => done = true);
      await settle();
      expect(rig.client.details, hasLength(2));
      expect(done, isFalse);
      rig.client.details[1].answer(detailOk(tracks: ['a']));
      await f;
      expect(rig.loaded.rows, hasLength(1));
    });

    test('a retry before the end of a 429 wait starts nothing', () async {
      final rig = DetailRig();
      await rig.openWith(
        fail(
          OnlineFailureKind.rateLimited,
          retryAfter: const Duration(minutes: 1),
        ),
      );
      await rig.controller.retry();
      expect(rig.client.details, hasLength(1));
    });

    test('with nothing failed it completes at once', () async {
      final rig = DetailRig();
      await rig.openWith(detailOk(tracks: ['a']));
      await rig.controller.retry();
      expect(rig.client.details, hasLength(1));
    });

    test('a retry pending when the page is disposed still completes', () async {
      final rig = DetailRig();
      await rig.openWith(fail(OnlineFailureKind.server));
      final f = rig.controller.retry();
      await settle();
      rig.close();
      rig.container.dispose();
      await f;
    });

    test('a failed later page is retried by retry, not by scrolling', () async {
      final rig = DetailRig();
      await rig.openWith(detailOk(tracks: ['a'], next: 'p2'));
      rig.controller.loadMore();
      await settle();
      rig.client.details[1].answer(fail(OnlineFailureKind.network));
      await settle();
      expect(rig.loaded.paging, isA<PagingFailed>());
      rig.controller.loadMore();
      await settle();
      expect(rig.client.details, hasLength(2));
      final f = rig.controller.retry();
      await settle();
      expect(rig.client.details, hasLength(3));
      expect(rig.client.details[2].next, 'p2');
      rig.client.details[2].answer(detailOk(tracks: ['b']));
      await f;
      expect(rig.loaded.rows.map((c) => c.id), ['a', 'b']);
    });
  });

  group('late answers and dispose', () {
    test(
      'an answer after dispose changes nothing and the run was cancelled',
      () async {
        final rig = DetailRig()..open();
        await settle();
        final call = rig.client.details.single;
        rig.close();
        await settle();
        expect(call.cancel.isCancelled, isTrue);
        call.answer(detailOk(tracks: ['a'])); // must not throw
        await settle();
      },
    );
  });
}
