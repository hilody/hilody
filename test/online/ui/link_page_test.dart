import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/selection/selection_inset.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/link/link_open_controller.dart';
import 'package:hilody/src/online/state/link/link_open_state.dart';
import 'package:hilody/src/online/ui/states/results_skeleton.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'link_page_support.dart';
import 'online_ui_support.dart';
import 'results_test_support.dart';

void main() {
  testWidgets('checking shows the skeleton under the "Từ link" header', (
    tester,
  ) async {
    await openLink(tester, const LinkChecking());
    expect(find.byType(ResultsSkeleton), findsOneWidget);
    expect(find.text('Từ link'), findsOneWidget);
    // No chips and no "Kết quả cho" heading.
    expect(find.textContaining('Kết quả cho'), findsNothing);
  });

  testWidgets('a track shows the source line and one row that plays alone', (
    tester,
  ) async {
    final card = song('t1', 'Blinding Lights');
    final (_, _, play) = await openLink(
      tester,
      LinkResolved(card, 'youtu.be/x'),
    );
    // Header title plus the section title.
    expect(find.text('Từ link'), findsNWidgets(2));
    expect(find.text('Audius · youtu.be/x'), findsOneWidget);
    expect(find.text('Blinding Lights'), findsOneWidget);
    await tester.tap(find.text('Blinding Lights'));
    await tester.pumpAndSettle();
    expect(play.calls, hasLength(1));
    expect(play.calls.single.cards, [card]);
    expect(play.calls.single.tapped, 0);
  });

  testWidgets('the source line stays one line at 200 % text', (tester) async {
    final long = 'youtube.com/watch?v=${'a' * 200}';
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openLink(tester, LinkResolved(song('t1', 'Blinding Lights'), long));
    final line = tester.widget<Text>(find.text('Audius · $long'));
    expect(line.maxLines, 1);
    expect(line.overflow, TextOverflow.ellipsis);
  });

  testWidgets('a playlist is one card in a grid and opens its page', (
    tester,
  ) async {
    final card = OnlineCard(
      kind: OnlineCardKind.playlist,
      id: 'pl1',
      title: "Today's Top Hits",
    );
    final (h, _, _) = await openLink(tester, LinkResolved(card, 'youtu.be/x'));
    h.container
        .read(testCapabilities.notifier)
        .set(const OnlineCapabilities(playlist: true));
    await tester.pumpAndSettle();
    expect(find.text("Today's Top Hits"), findsOneWidget);
    await tester.tap(find.text("Today's Top Hits"));
    await tester.pumpAndSettle();
    expect(h.location, contains('/playlist/'));
  });

  testWidgets('no match: message, hint and a button to the plugin store', (
    tester,
  ) async {
    final h = await _noMatch(tester);
    expect(find.text('Không nguồn nào mở được link này.'), findsOneWidget);
    expect(
      find.text('Cài plugin nguồn nhạc của trang đó rồi dán lại link.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Tìm trong kho plugin'));
    await tester.pumpAndSettle();
    expect(h.locationWithQuery, '/settings/plugins?kind=streaming');
  });

  testWidgets('a failure shows the search failure view and retries', (
    tester,
  ) async {
    final (_, link, _) = await openLink(
      tester,
      const LinkFailed(OnlineFailure(OnlineFailureKind.network)),
    );
    expect(find.text('Thử lại'), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    expect(link.retries, 1);
  });

  testWidgets('a link that is gone: own message and Thử lại, no store', (
    tester,
  ) async {
    final (_, link, _) = await openLink(
      tester,
      const LinkFailed(OnlineFailure(OnlineFailureKind.gone)),
    );
    expect(find.text('Link này không còn trên Audius.'), findsOneWidget);
    expect(find.textContaining('Cài plugin'), findsNothing);
    expect(find.text('Tìm trong kho plugin'), findsNothing);
    await tester.tap(find.text('Thử lại'));
    expect(link.retries, 1);
  });

  for (final (kind, title, hint) in [
    (
      OnlineFailureKind.restricted,
      'Audius không cho bạn mở link này.',
      'Có thể do vùng hoặc gói trả phí.',
    ),
    (
      OnlineFailureKind.live,
      'Link này đang phát trực tiếp.',
      'Hilody chưa phát được nội dung trực tiếp.',
    ),
  ]) {
    testWidgets('a ${kind.name} link: its own two lines, no store', (
      tester,
    ) async {
      final (_, link, _) = await openLink(
        tester,
        LinkFailed(OnlineFailure(kind)),
      );
      expect(find.text(title), findsOneWidget);
      expect(find.text(hint), findsOneWidget);
      expect(find.textContaining('Cài plugin'), findsNothing);
      await tester.tap(find.text('Thử lại'));
      expect(link.retries, 1);
    });
  }

  testWidgets('unreadable data on a link shows the shared failure band', (
    tester,
  ) async {
    await openLink(
      tester,
      const LinkFailed(OnlineFailure(OnlineFailureKind.invalidOutput)),
    );
    expect(find.text('Audius trả về dữ liệu không đọc được'), findsOneWidget);
    expect(find.text('Link này không còn trên Audius.'), findsNothing);
    expect(find.textContaining('Cài plugin'), findsNothing);
  });

  testWidgets('a plugin that is gone leaves the link page', (tester) async {
    final (h, _, _) = await openLink(
      tester,
      const LinkFailed(OnlineFailure(OnlineFailureKind.pluginMissing)),
    );
    expect(h.location, '/online');
    expect(find.text('Từ link'), findsNothing);
  });

  testWidgets('a plugin gone under a dialog leaves once it closes, to the page '
      'below', (tester) async {
    late FakeLink link;
    final h = await pumpOnline(
      tester,
      overrides: [
        ...resultsOverrides(FakePlay()),
        linkOpenProvider.overrideWith2(
          (k) => link = FakeLink(k, const LinkChecking()),
        ),
      ],
    );
    unawaited(h.router.push(linkLocation));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    unawaited(
      showDialog<void>(
        context: tester.element(find.text('Từ link')),
        builder: (_) => const AlertDialog(content: Text('on top')),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    link.emit(const LinkFailed(OnlineFailure(OnlineFailureKind.pluginMissing)));
    await tester.pumpAndSettle();
    expect(find.text('on top'), findsOneWidget);
    expect(find.text('Từ link', skipOffstage: false), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId');
  });

  testWidgets('the selection inset is there only with a result', (
    tester,
  ) async {
    final (_, link, _) = await openLink(tester, const LinkChecking());
    final inset = find.byType(SelectionInsetSliver, skipOffstage: false);
    expect(inset, findsNothing);
    link.emit(LinkResolved(song('t1', 'Blinding Lights'), 'youtu.be/x'));
    await tester.pumpAndSettle();
    expect(inset, findsOneWidget);
  });

  testWidgets('the settings being fixed retries a config failure once', (
    tester,
  ) async {
    final (h, link, _) = await openLink(
      tester,
      const LinkFailed(OnlineFailure(OnlineFailureKind.needsConfig)),
    );
    void status(AsyncValue<PluginConfigStatus?> v) =>
        h.container.read(testConfigStatus.notifier).set(v);
    status(AsyncData(configStatus(missing: ['API key'])));
    await tester.pump();
    expect(link.retries, 0);
    status(AsyncData(configStatus()));
    await tester.pump();
    expect(link.retries, 1);
  });

  testWidgets('a settings change does not retry a failure it cannot fix', (
    tester,
  ) async {
    final (h, link, _) = await openLink(
      tester,
      const LinkFailed(OnlineFailure(OnlineFailureKind.network)),
    );
    h.container
        .read(testConfigStatus.notifier)
        .set(AsyncData(configStatus(missing: ['API key'])));
    await tester.pump();
    h.container.read(testConfigStatus.notifier).set(AsyncData(configStatus()));
    await tester.pump(const Duration(seconds: 2));
    expect(link.retries, 0);
  });

  testWidgets('the source line is announced as one label', (tester) async {
    final handle = tester.ensureSemantics();
    await openLink(
      tester,
      LinkResolved(song('t1', 'Blinding Lights'), 'youtu.be/x'),
    );
    expect(find.bySemanticsLabel('Audius · youtu.be/x'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a link page reads no search provider', (tester) async {
    CountingSearch.builds = 0;
    await pumpOnline(
      tester,
      location: linkLocation,
      extraRoutes: pluginPageRoutes(),
      search: CountingSearch(searchKey),
    );
    expect(CountingSearch.builds, 0);
    expect(find.text('Từ link'), findsOneWidget);
  });
}

Future<OnlineHarness> _noMatch(WidgetTester tester) async {
  final (h, _, _) = await _openNoMatch(tester);
  return h;
}

Future<(OnlineHarness, FakeLink, FakePlay)> _openNoMatch(
  WidgetTester tester,
) async {
  final play = FakePlay();
  late FakeLink link;
  final h = await pumpOnline(
    tester,
    location: linkLocation,
    extraRoutes: pluginPageRoutes(),
    overrides: [
      ...resultsOverrides(play),
      linkOpenProvider.overrideWith2(
        (k) => link = FakeLink(k, const LinkNoMatch()),
      ),
    ],
  );
  return (h, link, play);
}
