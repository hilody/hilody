import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/ui/genre/online_genres_button.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../state/browse/browse_test_support.dart'
    show homePage, homeTabs, flatPage;
import '../online_source_root_support.dart';
import '../online_ui_support.dart';
import 'genre_support.dart';

Finder get _genres => iconButton(KIcons.genres);

Finder get _inBar =>
    find.descendant(of: find.byType(KSecondaryTabBar), matching: _genres);

Finder get _inHeader =>
    find.descendant(of: find.byType(PageHeader), matching: _genres);

Future<RootEnv> _root(
  WidgetTester tester, {
  OnlineCapabilities caps = genreCaps,
  SourceScripts? scripts,
}) async {
  final env = await pumpRoot(tester, scripts: scripts);
  env.container.read(testCapabilities.notifier).set(caps);
  await tester.pump();
  return env;
}

/// Whether the primary focus sits inside the Thể loại icon.
bool _focused() {
  var found = false;
  FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
    final w = e.widget;
    found = w is KIconButton && w.icon == KIcons.genres;
    return !found;
  });
  return found;
}

void main() {
  testWidgets('two tabs and genre.js: the icon is in the bar only', (
    tester,
  ) async {
    final env = await _root(tester);
    env.client.homes.single.answer(homeTabs(['Hot', 'New']));
    await tester.pumpAndSettle();
    expect(_inBar, findsOneWidget);
    expect(_inHeader, findsNothing);
  });

  testWidgets('one tab and genre.js: the icon is in the header only', (
    tester,
  ) async {
    final env = await _root(tester);
    env.client.homes.single.answer(homePage(flatPage(['a'])));
    await tester.pumpAndSettle();
    expect(find.byType(KSecondaryTabBar), findsNothing);
    expect(_inHeader, findsOneWidget);
    // Before the search button.
    expect(
      tester.getTopLeft(_genres).dx,
      lessThan(tester.getTopLeft(searchButton).dx),
    );
  });

  testWidgets('no home and genre.js: the icon is in the header', (
    tester,
  ) async {
    await _root(tester, scripts: onlyScripts(['music.search', 'music.genre']));
    expect(_inHeader, findsOneWidget);
  });

  testWidgets('no genre.js: no icon anywhere', (tester) async {
    final env = await _root(tester, caps: const OnlineCapabilities(home: true));
    expect(_genres, findsNothing);
    env.client.homes.single.answer(homeTabs(['Hot', 'New']));
    await tester.pumpAndSettle();
    expect(_genres, findsNothing);
  });

  testWidgets('while the page loads there is no icon, then it appears', (
    tester,
  ) async {
    final env = await _root(tester);
    expect(_genres, findsNothing);
    env.client.homes.single.answer(homePage(flatPage(['a'])));
    await tester.pumpAndSettle();
    expect(_genres, findsOneWidget);
  });

  test('the header rule: no icon while blocked, loading or under a bar', () {
    bool rule({
      bool genre = true,
      bool blocked = false,
      bool loading = false,
      bool hasPage = true,
      int tabs = 1,
    }) => genresInHeader(
      genre: genre,
      blocked: blocked,
      loading: loading,
      hasPage: hasPage,
      tabs: tabs,
    );
    expect(rule(), isTrue);
    expect(rule(hasPage: false, tabs: 0), isTrue);
    expect(rule(genre: false), isFalse);
    expect(rule(blocked: true), isFalse); // 🔍 hidden: offline, first load
    expect(rule(hasPage: false, loading: true), isFalse);
    expect(rule(tabs: 0), isFalse); // page not ready yet
    expect(rule(tabs: 2), isFalse); // the bar carries it
  });

  testWidgets('it has the tooltip "Thể loại" and Tab reaches it', (
    tester,
  ) async {
    final env = await _root(tester);
    env.client.homes.single.answer(homePage(flatPage(['a'])));
    await tester.pumpAndSettle();
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Thể loại'), findsOneWidget);
    handle.dispose();
    // Keyboard: Tab until the icon has the focus, Enter opens the page.
    for (var i = 0; i < 12 && !_focused(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(_focused(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(env.client.genreLists, hasLength(1));
  });

  testWidgets('a tap opens the Thể loại page', (tester) async {
    final env = await _root(tester);
    env.client.homes.single.answer(homePage(flatPage(['a'])));
    await tester.pumpAndSettle();
    await tester.tap(_genres);
    await tester.pumpAndSettle();
    expect(env.client.genreLists, hasLength(1));
  });
}
