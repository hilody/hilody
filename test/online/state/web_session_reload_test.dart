import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/genre_list.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/detail/detail_state.dart';
import 'package:hilody/src/online/state/genre/genre_list_state.dart';
import 'package:hilody/src/online/state/paged/paged_page_state.dart';
import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/web_session_provider.dart';

import '../../lyrics/support/fake_plugin_runner.dart';
import '../search/search_test_support.dart' hide settle;
import '../ui/online_ui_support.dart' show audiusInstalled, sourceId;
import 'browse/browse_test_support.dart' show failed, flatPage, pageOk, settle;
import 'detail/detail_support.dart' show DetailRig, detailOk;
import 'genre/genre_rig.dart';

const _grant = (installedAt: 1, host: 'x.example.com');

WebSessionNotifier _grants(ProviderContainer c) =>
    c.read(webSessionProvider.notifier);

void main() {
  test('album page: signing in runs again, out drops the rows', () async {
    final rig = DetailRig();
    await rig.openWith(failed(OnlineFailureKind.authRequired));
    expect(rig.state, isA<DetailFailed>());

    await _grants(rig.container).allow(sourceId, _grant);
    await settle();
    expect(rig.client.details, hasLength(2));
    rig.client.details.last.answer(detailOk(tracks: ['mine']));
    await settle();
    expect(rig.state, isA<DetailLoaded>());

    await _grants(rig.container).revoke(sourceId);
    await settle();
    expect(rig.state, isA<DetailLoading>());
    expect(rig.client.details, hasLength(3));
  });

  test('genre list: signing in runs again, out drops the list', () async {
    final rig = listRig()..open();
    await settle();
    rig.client.genreLists.single.answer(failed(OnlineFailureKind.authRequired));
    await settle();

    await _grants(rig.container).allow(sourceId, _grant);
    await settle();
    expect(rig.client.genreLists, hasLength(2));
    rig.client.genreLists.last.answer(
      genresOk([
        GenreGroup(title: null, genres: [genreOf('Mine')]),
      ]),
    );
    await settle();
    expect(rig.state, isA<GenreListLoaded>());

    await _grants(rig.container).revoke(sourceId);
    await settle();
    expect(rig.state, isA<GenreListLoading>());
    expect(rig.client.genreLists, hasLength(3));
  });

  test('paged page: signing in runs again, out drops the rows', () async {
    final rig = PageRig()..open();
    await settle();
    rig.client.pages.single.answer(failed(OnlineFailureKind.authRequired));
    await settle();

    await _grants(rig.container).allow(sourceId, _grant);
    await settle();
    expect(rig.client.pages, hasLength(2));
    rig.client.pages.last.answer(pageOk(flatPage(['mine'])));
    await settle();
    expect(rig.state, isA<PagedPageLoaded>());

    await _grants(rig.container).revoke(sourceId);
    await settle();
    expect(rig.state, isA<PagedPageLoading>());
    expect(rig.client.pages, hasLength(3));
  });

  test('search: an update of the plugin drops the kept results', () async {
    final runner = FakePluginRunner()
      ..answer(install, 'music.search', pageJson(list: songs([1])));
    final rows = StreamController<List<PluginRow>>.broadcast();
    addTearDown(rows.close);
    final c = containerOver(
      runner,
      overrides: [installedPluginsProvider.overrideWith((ref) => rows.stream)],
    );
    final provider = onlineSourceSearchProvider((
      installId: install,
      query: 'Blinding Lights',
    ));
    var page = c.listen(provider, (_, _) {});
    await settle();
    final row = audiusInstalled().copyWith(installId: install, updatedAt: 1);
    rows.add([row]);
    await settle();
    // Only read late, not updated: asked once.
    expect(runner.callsOf(install, 'music.search'), 1);

    // Left the page: the results are kept, but not past an update.
    page.close();
    await settle();
    runner.answer(install, 'music.search', pageJson());
    rows.add([row.copyWith(version: 2, updatedAt: 2)]);
    await settle();
    page = c.listen(provider, (_, _) {});
    await settle();
    expect(page.read(), isA<SearchEmpty>());
    expect(runner.callsOf(install, 'music.search'), 2);

    // Removed, then installed again.
    runner.answer(install, 'music.search', pageJson(list: songs([2])));
    rows.add([]);
    await settle();
    rows.add([row.copyWith(version: 3, updatedAt: 3)]);
    await settle();
    expect(page.read(), isA<SearchResults>());
    expect(runner.callsOf(install, 'music.search'), 3);
  });

  test('search: signing in runs again, out drops the kept results', () async {
    const key = (installId: install, query: 'Blinding Lights');
    final runner = FakePluginRunner()
      ..answer(
        install,
        'music.search',
        const RunScriptError(RunErrorKind.auth, 'm'),
      );
    final c = containerOver(runner);
    final provider = onlineSourceSearchProvider(key);
    var page = c.listen(provider, (_, _) {});
    await settle();
    expect(page.read(), isA<SearchFailed>());

    runner.answer(install, 'music.search', pageJson(list: songs([1])));
    await _grants(c).allow(install, _grant);
    await settle();
    expect(page.read(), isA<SearchResults>());

    // Left the page: the results are kept, but not past a sign-out.
    page.close();
    await settle();
    runner.answer(install, 'music.search', pageJson());
    await _grants(c).revoke(install);
    await settle();
    page = c.listen(provider, (_, _) {});
    expect(page.read(), isNot(isA<SearchResults>()));
    await settle();
    expect(page.read(), isA<SearchEmpty>());
  });
}
