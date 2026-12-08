import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/contract/script_call.dart';
import 'package:kanaru/src/online/state/browse/browse_queue.dart';
import 'package:kanaru/src/online/state/search/online_list_key.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/rows/online_section.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../packages/kanaru_ui/test/support/finders.dart'
    show byIconButton;
import '../results_test_support.dart' show songs;
import '../source/source_page_support.dart' show pageKey;

const _tooltip = 'Xem tất cả';

PageSection _section(
  String? title,
  int n, {
  SectionLayout layout = SectionLayout.list,
}) => PageSection(title: title, layout: layout, cards: songs(n));

/// Draws [section] the way a tab does and counts what `›` asks for.
Future<List<int>> _pump(
  WidgetTester tester,
  PageSection section, {
  int? maxListRows = browseListRows,
  bool wire = true,
}) async {
  final asked = <int>[];
  tester.view.physicalSize = const Size(412, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      ],
      child: MaterialApp(
        theme: buildKanaruTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => CustomScrollView(
              slivers: onlineSectionSlivers(
                context,
                section,
                listKey: BrowseListKey(pageKey, 0),
                page: null,
                onPlay: (_) {},
                maxListRows: maxListRows,
                onSeeAll: wire ? () => asked.add(asked.length) : null,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return asked;
}

void main() {
  testWidgets('a titled list cut to five has `›`; title and button open', (
    tester,
  ) async {
    final asked = await _pump(tester, _section('Hot', 6));
    expect(byIconButton(_tooltip), findsOneWidget);
    await tester.tap(byIconButton(_tooltip));
    await tester.tap(find.text('Hot'));
    expect(asked, hasLength(2));
  });

  testWidgets('the button reads "Xem tất cả: <title>" to a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, _section('Hot', 6));
    expect(find.bySemanticsLabel('Xem tất cả: Hot'), findsOneWidget);
    // The tappable title adds no second control.
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Xem tất cả: Hot'))
          .getSemanticsData()
          .flagsCollection
          .isButton,
      isTrue,
    );
    semantics.dispose();
  });

  testWidgets('a titled shelf has `›` however few cards it has', (
    tester,
  ) async {
    final asked = await _pump(
      tester,
      _section('Hot', 2, layout: SectionLayout.shelf),
      maxListRows: null,
    );
    expect(byIconButton(_tooltip), findsOneWidget);
    await tester.tap(byIconButton(_tooltip));
    await tester.tap(find.text('Hot'));
    expect(asked, hasLength(2));
  });

  testWidgets('a list with a `more` script has `›` even when short', (
    tester,
  ) async {
    await _pump(
      tester,
      PageSection(
        title: 'Hot',
        layout: SectionLayout.list,
        cards: songs(3),
        moreCall: const ScriptCall(
          installId: 'audius',
          script: 'tab.js',
          input: 'x',
        ),
      ),
    );
    expect(byIconButton(_tooltip), findsOneWidget);
  });

  testWidgets('Tab reaches `›` and Enter opens', (tester) async {
    final asked = await _pump(tester, _section('Hot', 6));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(asked, hasLength(1));
  });

  for (final (name, section, max) in <(String, PageSection, int?)>[
    ('five rows', _section('Hot', 5), browseListRows),
    ('an untitled section', _section(null, 9), browseListRows),
    (
      'an untitled shelf',
      _section(null, 9, layout: SectionLayout.shelf),
      browseListRows,
    ),
    (
      'a top section',
      _section('Hot', 9, layout: SectionLayout.top),
      browseListRows,
    ),
    (
      'a list that is not cut (search, album, playlist)',
      _section('Hot', 9),
      null,
    ),
  ]) {
    testWidgets('no `›` on $name', (tester) async {
      await _pump(tester, section, maxListRows: max);
      expect(byIconButton(_tooltip), findsNothing);
    });
  }

  testWidgets('no `›` when the owner gives no action', (tester) async {
    await _pump(tester, _section('Hot', 6), wire: false);
    expect(byIconButton(_tooltip), findsNothing);
  });
}
