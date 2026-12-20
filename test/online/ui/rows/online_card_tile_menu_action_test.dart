import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../menus/menu_support.dart';
import '../online_ui_support.dart' show sourceId;

const _list = SearchListKey((installId: sourceId, query: 'q'));

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

OnlineCard _card(OnlineCardKind kind) =>
    OnlineCard(kind: kind, id: 'id-${kind.name}', title: 'Title ${kind.name}');

/// The custom action the screen reader offers on the card, by its label.
VoidCallback? _action(WidgetTester tester) {
  final data = tester.getSemantics(find.byType(KGridCard)).getSemanticsData();
  final actions = data.customSemanticsActionIds ?? const <int>[];
  for (final id in actions) {
    final action = CustomSemanticsAction.getAction(id);
    if (action?.label == _en.libraryMenuMore) {
      return () => tester.semantics.performAction(
        find.semantics.byPredicate(
          (n) =>
              n.getSemanticsData().customSemanticsActionIds?.contains(id) ??
              false,
        ),
        SemanticsAction.customAction,
        args: id,
      );
    }
  }
  return null;
}

Widget _tile(OnlineCard card) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: 160,
    height: 260,
    child: OnlineCardTile(card: card, listKey: _list),
  ),
);

void main() {
  const all = OnlineCapabilities(album: true, playlist: true, artist: true);

  for (final kind in OnlineCardKind.values) {
    testWidgets('a ${kind.name} card offers the named menu action and it opens '
        'its menu', (tester) async {
      final handle = tester.ensureSemantics();
      await MenuRig(capabilities: all).pump(tester, _tile(_card(kind)));
      final perform = _action(tester);
      expect(perform, isNotNull);
      expect(find.text(_en.libraryShuffle), findsNothing);
      expect(byMenuAction(_en.libraryFavoriteAdd), findsNothing);
      perform!();
      await settleMenu(tester);
      // Only the card menu has Shuffle; only the song menu has the sticky
      // action bar with the favourite slot. Neither is on screen before the
      // action is performed.
      if (kind == OnlineCardKind.track) {
        expect(byMenuAction(_en.libraryFavoriteAdd), findsOneWidget);
        expect(find.text(_en.libraryShuffle), findsNothing);
      } else {
        expect(find.text(_en.libraryShuffle), findsOneWidget);
        expect(byMenuAction(_en.libraryFavoriteAdd), findsNothing);
      }
      handle.dispose();
    });
  }

  for (final kind in [
    OnlineCardKind.album,
    OnlineCardKind.playlist,
    OnlineCardKind.artist,
  ]) {
    testWidgets('a ${kind.name} card whose plugin lacks the page has no menu '
        'action', (tester) async {
      final handle = tester.ensureSemantics();
      await MenuRig(capabilities: const OnlineCapabilities())
          .pump(tester, _tile(_card(kind)));
      expect(_action(tester), isNull);
      handle.dispose();
    });
  }
}
