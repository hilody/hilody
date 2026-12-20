import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/actions/online_radio.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/ui/rows/online_top_result_card.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';

import '../state/browse/browse_fixtures.dart';
import 'menus/menu_support.dart' show settleMenu;
import 'online_ui_support.dart';
import 'results_test_support.dart';

class _FakeRadio implements OnlineRadio {
  final seeds = <String>[];
  final cancels = <RunCancel>[];
  OnlinePlayResult result = OnlinePlayResult.played;

  @override
  Future<OnlinePlayResult> start(
    String installId,
    DeclaredScripts scripts,
    OnlineCard seed,
    String sourceName, {
    required RunCancel cancel,
  }) async {
    seeds.add(seed.id);
    cancels.add(cancel);
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<(_FakeRadio, OnlineHarness)> _open(
  WidgetTester tester,
  OnlineSearchView view, {
  required bool related,
  bool album = false,
  OnlinePlayResult result = OnlinePlayResult.played,
}) async {
  final radio = _FakeRadio()..result = result;
  final h = await pumpOnline(
    tester,
    location: resultsLocation,
    search: FakeSearch(view, searchKey),
    overrides: [
      ...resultsOverrides(FakePlay()),
      onlineRadioProvider.overrideWithValue(radio),
      onlineSourceScriptsProvider(sourceId)
          .overrideWithValue(SourceReady(browseScripts)),
    ],
  );
  h.container
      .read(testCapabilities.notifier)
      .set(OnlineCapabilities(related: related, album: album));
  await tester.pumpAndSettle();
  return (radio, h);
}

AppLocalizations get _vi => lookupAppLocalizations(const Locale('vi'));

/// The ⋮ of the top card (the list rows below have their own).
final _topMore = find.descendant(
  of: find.byType(OnlineTopResultCard),
  matching: find.bySemanticsLabel(_vi.libraryMenuMore),
);

/// Opens the top card's song menu, enters Advanced, and chooses its radio row.
Future<void> _startRadio(WidgetTester tester) async {
  await tester.tap(_topMore);
  await settleMenu(tester);
  await tester.tap(find.text(_vi.libraryMenuAdvanced));
  await settleMenu(tester);
  await tester.tap(find.text(_vi.onlineStartRadio));
  await tester.pump();
}

void main() {
  testWidgets('the top card has no Radio button; its ⋮ menu starts one', (
    tester,
  ) async {
    final (radio, _) = await _open(tester, resultsOf(), related: true);
    expect(find.bySemanticsLabel('Radio'), findsNothing);
    await _startRadio(tester);
    expect(radio.seeds, ['top']);
  });

  testWidgets('no radio row without related', (tester) async {
    await _open(tester, resultsOf(), related: false);
    await tester.tap(_topMore);
    await settleMenu(tester);
    expect(find.text(_vi.onlineStartRadio), findsNothing);
    expect(find.text(_vi.libraryMenuAdvanced), findsNothing);
    expect(find.text('Phát'), findsOneWidget);
  });

  testWidgets('a top album card has no radio row in its menu', (tester) async {
    await _open(
      tester,
      SearchResults(
        sections: [
          PageSection(
            title: 'Top result',
            layout: SectionLayout.top,
            cards: [albumCard],
          ),
        ],
        pagingSection: 0,
        rowsLoaded: 0,
        paging: const PagingIdle(),
      ),
      related: true,
      album: true,
    );
    expect(find.bySemanticsLabel('Radio'), findsNothing);
    await tester.tap(_topMore);
    await settleMenu(tester);
    expect(find.text(_vi.onlineStartRadio), findsNothing);
  });

  testWidgets('a radio that fails says so', (tester) async {
    final (radio, _) = await _open(
      tester,
      resultsOf(),
      related: true,
      result: OnlinePlayResult.failed,
    );
    await _startRadio(tester);
    await tester.pumpAndSettle();
    expect(radio.seeds, ['top']);
    expect(find.text('Không phát được'), findsOneWidget);
  });

  testWidgets('leaving the page cancels the radio run', (tester) async {
    final (radio, h) = await _open(tester, resultsOf(), related: true);
    await _startRadio(tester);
    expect(radio.cancels.single.isCancelled, isFalse);
    h.router.go(OnlineLocations.root);
    await tester.pumpAndSettle();
    expect(radio.cancels.single.isCancelled, isTrue);
  });
}
