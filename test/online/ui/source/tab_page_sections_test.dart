import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/ui/rows/online_song_row.dart';
import 'package:material_ui/material_ui.dart' show Brightness;

import '../../../../packages/kanaru_ui/test/support/finders.dart'
    show byIconButton;
import 'source_page_support.dart';

PageSection _shelf(int n) => PageSection(
  title: 'Playlists',
  layout: SectionLayout.shelf,
  cards: [
    for (var i = 0; i < n; i++)
      OnlineCard(kind: OnlineCardKind.playlist, id: 'pl$i', title: 'Mix $i'),
  ],
);

void main() {
  testWidgets('a list section shows its first five rows only', (tester) async {
    await pumpTab(
      tester,
      readyPage(loadedSections([listSection('Hot', 7)])),
      height: 2000,
    );
    expect(find.text('Hot'), findsOneWidget);
    expect(find.byType(OnlineSongRow), findsNWidgets(5));
    expect(find.text('Levitating 4'), findsOneWidget);
    expect(find.text('Blinding Lights 5'), findsNothing);
  });

  testWidgets('a section with no cards is dropped', (tester) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections([
          const PageSection(
            title: 'Nothing here',
            layout: SectionLayout.list,
            cards: [],
          ),
          listSection('Hot', 2),
        ]),
      ),
    );
    expect(find.text('Nothing here'), findsNothing);
    expect(find.text('Hot'), findsOneWidget);
  });

  testWidgets('a tab with nothing to show says so', (tester) async {
    await pumpTab(tester, readyPage(loadedSections(const [])));
    expect(find.text('Tab này chưa có nội dung.'), findsOneWidget);
  });

  testWidgets('a ranked section numbers its rows', (tester) async {
    await pumpTab(
      tester,
      readyPage(loadedSections([listSection('Chart', 3, ranked: true)])),
    );
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('an unranked section shows no numbers', (tester) async {
    await pumpTab(tester, readyPage(loadedSections([listSection('Hot', 3)])));
    for (final n in ['1', '2', '3']) {
      expect(find.text(n), findsNothing);
    }
  });

  testWidgets('shelf arrows show on desktop for more than four cards', (
    tester,
  ) async {
    await pumpTab(tester, readyPage(loadedSections([_shelf(6)])), width: 1280);
    expect(byIconButton('Cuộn lùi'), findsOneWidget);
    expect(byIconButton('Cuộn tới'), findsOneWidget);
  });

  testWidgets('shelf arrows stay away for four cards', (tester) async {
    await pumpTab(tester, readyPage(loadedSections([_shelf(4)])), width: 1280);
    expect(byIconButton('Cuộn tới'), findsNothing);
  });

  testWidgets('shelf arrows stay away on mobile', (tester) async {
    await pumpTab(tester, readyPage(loadedSections([_shelf(6)])));
    expect(byIconButton('Cuộn tới'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets('long title at 200 % text, ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      await pumpTab(
        tester,
        readyPage(
          loadedSections([
            listSection(
              'Danh sách nhạc thịnh hành nhất tuần này trên Audius',
              3,
            ),
          ]),
        ),
        textScale: 2,
        brightness: dark ? Brightness.dark : Brightness.light,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(OnlineSongRow), findsWidgets);
    });
  }
}
