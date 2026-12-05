import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/genre_list.dart';
import 'package:kanaru/src/online/domain/contract/source_scripts.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/genre/genre_list_state.dart';
import 'package:kanaru/src/plugins/data/store/plugin_config_values.dart';

import '../../ui/online_ui_support.dart' show audius, configStatus;
import '../browse/browse_fixtures.dart' show browseScripts, failed;
import 'genre_rig.dart';

OnlineResult<GenreListRead> _list() => genresOk([
  GenreGroup(genres: [genreOf('Lo-Fi')]),
]);

void main() {
  group('when it runs', () {
    test('a key made from another install generation runs nothing', () async {
      final rig = listRig(row: audius().copyWith(installedAt: 5))..open();
      await settle();
      expect(rig.client.calls, isEmpty);
      expect(rig.state, isA<GenreListLoading>());
    });

    test('scripts that are not ready run nothing, ready ones start', () async {
      final rig = listRig();
      rig.container.read(testScripts.notifier).set(const SourceLocked());
      rig.open();
      await settle();
      expect(rig.client.calls, isEmpty);
      rig.container.read(testScripts.notifier).set(SourceReady(browseScripts));
      await settle();
      expect(rig.client.genreLists, hasLength(1));
    });

    test('a missing required setting runs nothing and says which', () async {
      final rig = listRig(configMissing: true)..open();
      await settle();
      expect(rig.client.calls, isEmpty);
      expect((rig.state as GenreListNeedsConfig).fieldTitles, ['API key']);
    });

    test('filling the setting starts exactly one run', () async {
      final rig = listRig(configMissing: true)..open();
      await settle();
      rig.setConfig(AsyncData(configStatus()));
      await settle();
      expect(rig.client.genreLists, hasLength(1));
    });

    test('a filled page starts one run', () async {
      final rig = listRig()..open();
      await settle();
      expect(rig.client.genreLists, hasLength(1));
      expect(rig.state, isA<GenreListLoading>());
    });
  });

  group('answers', () {
    test('a list is kept in the plugin order', () async {
      final rig = listRig()..open();
      await settle();
      rig.client.genreLists.single.answer(
        genresOk([
          GenreGroup(genres: [genreOf('A')]),
          GenreGroup(title: 'Mood', genres: [genreOf('B')]),
        ]),
      );
      await settle();
      final groups = (rig.state as GenreListLoaded).list.groups;
      expect(groups.map((g) => g.title), [null, 'Mood']);
    });

    test('a failure is shown; a 429 keeps the end of the wait', () async {
      final rig = listRig()..open();
      await settle();
      rig.client.genreLists.single.answer(
        failed(
          OnlineFailureKind.rateLimited,
          retryAfter: const Duration(minutes: 1),
        ),
      );
      await settle();
      final s = rig.state as GenreListFailed;
      expect(s.failure.kind, OnlineFailureKind.rateLimited);
      expect(s.retryAt, isNotNull);
    });

    test('an empty list is the invalid failure the client reports', () async {
      final rig = listRig()..open();
      await settle();
      rig.client.genreLists.single.answer(
        failed(OnlineFailureKind.invalidOutput),
      );
      await settle();
      expect(
        (rig.state as GenreListFailed).failure.kind,
        OnlineFailureKind.invalidOutput,
      );
    });

    test('pluginChanged is retried once, silently', () async {
      final rig = listRig()..open();
      await settle();
      rig.client.genreLists[0].answer(failed(OnlineFailureKind.pluginChanged));
      await settle();
      expect(rig.client.genreLists, hasLength(2));
      expect(rig.state, isA<GenreListLoading>());
      rig.client.genreLists[1].answer(failed(OnlineFailureKind.pluginChanged));
      await settle();
      expect(rig.client.genreLists, hasLength(2));
      expect(rig.state, isA<GenreListFailed>());
    });

    testWidgets('a settings change after a config failure retries the list', (
      tester,
    ) async {
      final rig = listRig()..open();
      await tester.pump();
      rig.client.genreLists[0].answer(failed(OnlineFailureKind.authFailed));
      await tester.pump();
      rig.setConfig(
        AsyncData(
          configStatus(data: PluginConfigData(values: const {'key': 1})),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(rig.client.genreLists, hasLength(2));
    });
  });

  group('retry', () {
    test('runs again and its future completes with the run', () async {
      final rig = listRig()..open();
      await settle();
      rig.client.genreLists[0].answer(failed(OnlineFailureKind.server));
      await settle();
      var done = false;
      final f = rig.controller.retry().then((_) => done = true);
      await settle();
      expect(rig.client.genreLists, hasLength(2));
      expect(done, isFalse);
      rig.client.genreLists[1].answer(_list());
      await f;
      expect(rig.state, isA<GenreListLoaded>());
    });

    test('a retry before the end of a 429 wait starts nothing', () async {
      final rig = listRig()..open();
      await settle();
      rig.client.genreLists[0].answer(
        failed(
          OnlineFailureKind.rateLimited,
          retryAfter: const Duration(minutes: 1),
        ),
      );
      await settle();
      await rig.controller.retry();
      expect(rig.client.genreLists, hasLength(1));
    });

    test('with nothing failed it completes at once', () async {
      final rig = listRig()..open();
      await settle();
      rig.client.genreLists[0].answer(_list());
      await settle();
      await rig.controller.retry();
      expect(rig.client.genreLists, hasLength(1));
    });
  });

  group('dispose', () {
    test('cancels the run, and a late answer changes nothing', () async {
      final rig = listRig()..open();
      await settle();
      final call = rig.client.genreLists.single;
      rig.close();
      await settle();
      expect(call.cancel.isCancelled, isTrue);
      call.answer(_list()); // must not throw
      await settle();
      // The late answer starts nothing.
      expect(rig.client.genreLists, hasLength(1));
    });

    test('a retry pending at dispose still completes', () async {
      final rig = listRig()..open();
      await settle();
      rig.client.genreLists[0].answer(failed(OnlineFailureKind.server));
      await settle();
      final f = rig.controller.retry();
      await settle();
      rig.close();
      rig.container.dispose();
      await f;
      expect(rig.client.genreLists, hasLength(2));
    });
  });
}
