import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/contract/script_call.dart';
import 'package:hilody/src/online/state/browse/tab_state.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/source/tab_body_slivers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';

import '../online_ui_support.dart' show sourceId;
import '../../state/browse/browse_test_support.dart' show browseKey;

const _lazy = PageSection(
  title: 'Later',
  layout: SectionLayout.list,
  cards: [],
  lazy: ScriptCall(installId: 'x', script: 'music.home', input: 'more'),
);

PageSection _list(String title) => PageSection(
  title: title,
  layout: SectionLayout.list,
  cards: [
    OnlineCard(kind: OnlineCardKind.track, id: '$title-1', title: '$title 1'),
  ],
);

Future<void> _pump(WidgetTester tester, List<PageSection> sections) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => CustomScrollView(
              slivers: tabBodySlivers(
                context,
                TabLoaded(content: TabSections(sections), rowsLoaded: 0),
                listKey: BrowseListKey(browseKey, 0),
                page: null,
                installId: sourceId,
                sourceName: 'Audius',
                title: 'Khám phá',
                emptyMessage: 'Nothing here',
                onPlay: (_) {},
                onPlayAll: () {},
                onShuffle: () {},
                onRetry: () {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('without lazy callbacks a lazy section is skipped, the rest '
      'is drawn', (tester) async {
    await _pump(tester, [_lazy, _list('Hot'), _lazy, _list('New')]);
    expect(find.text('Hot'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Later'), findsNothing);
    expect(find.text('Nothing here'), findsNothing);
  });

  testWidgets('only lazy sections and no callbacks: the empty message', (
    tester,
  ) async {
    await _pump(tester, [_lazy]);
    expect(find.text('Nothing here'), findsOneWidget);
  });
}
