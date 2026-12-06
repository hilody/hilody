import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/declared_scripts.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/actions/online_radio.dart';
import 'package:kanaru/src/online/state/online_browse_providers.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/domain/contract/source_scripts.dart';
import 'package:kanaru/src/plugins/data/run/run_cancel.dart';

import '../state/browse/browse_fixtures.dart';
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

Future<_FakeRadio> _open(
  WidgetTester tester,
  OnlineSearchView view, {
  required bool related,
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
      .set(OnlineCapabilities(related: related));
  await tester.pumpAndSettle();
  return radio;
}

/// The Radio button, found by its label and button role.
final _radio = find.bySemanticsLabel('Radio');

void main() {
  testWidgets('the top track has Radio when the plugin has related', (
    tester,
  ) async {
    final radio = await _open(tester, resultsOf(), related: true);
    expect(_radio, findsOneWidget);
    await tester.tap(_radio);
    await tester.pump();
    expect(radio.seeds, ['top']);
  });

  testWidgets('no Radio without related', (tester) async {
    await _open(tester, resultsOf(), related: false);
    expect(_radio, findsNothing);
    expect(find.text('Phát'), findsOneWidget);
  });

  testWidgets('a top album has no Radio', (tester) async {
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
    );
    expect(_radio, findsNothing);
  });

  testWidgets('a radio that fails says so', (tester) async {
    final radio = await _open(
      tester,
      resultsOf(),
      related: true,
      result: OnlinePlayResult.failed,
    );
    await tester.tap(_radio);
    await tester.pumpAndSettle();
    expect(radio.seeds, ['top']);
    expect(find.text('Không phát được'), findsOneWidget);
  });

  testWidgets('leaving the page cancels the radio run', (tester) async {
    final radio = await _open(tester, resultsOf(), related: true);
    await tester.tap(_radio);
    await tester.pump();
    expect(radio.cancels.single.isCancelled, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(radio.cancels.single.isCancelled, isTrue);
  });
}
