import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/lyrics/lyrics_now_playing_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/settings_host.dart';

/// The card titled [name], with its selected state.
Finder _card(String name) => find.byWidgetPredicate(
  (w) => w is KSeekStyleCard && w.title == name,
  description: 'the card $name',
);

bool _selected(WidgetTester tester, String name) =>
    tester.widget<KSeekStyleCard>(_card(name)).selected;

void main() {
  testWidgets('the lyrics row shows the place and opens its page', (
    tester,
  ) async {
    final h = await pumpSettings(tester, location: SettingsPaths.lyrics);
    await tester.scrollUntilVisible(find.text('Lyrics in Now Playing'), 100);
    expect(find.text('Under the cover'), findsOneWidget);
    await tester.tap(find.text('Lyrics in Now Playing'));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsNowPlayingPage), findsOneWidget);
    expect(_selected(tester, 'Under the cover'), isTrue);
    expect(_selected(tester, 'Card'), isFalse);
    expect(find.byType(KSeekStyleCard), findsNWidgets(4));
    expect(find.text('Tap the cover to see the lyrics'), findsOneWidget);

    await tester.tap(_card('On the cover'));
    await tester.pumpAndSettle();
    expect(
      h.container.read(lyricsNowPlayingPlaceProvider),
      LyricsNowPlayingPlace.cover,
    );

    await tester.tap(_card('Under the title'));
    await tester.pumpAndSettle();
    expect(
      h.container.read(lyricsNowPlayingPlaceProvider),
      LyricsNowPlayingPlace.title,
    );
    expect(_selected(tester, 'Under the title'), isTrue);
    expect(_selected(tester, 'Under the cover'), isFalse);
  });

  testWidgets('each card is one node with its selected state', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSettings(tester, location: SettingsPaths.lyricsNowPlaying);
    final node = tester.getSemantics(find.bySemanticsLabel('Under the cover'));
    expect(node.flagsCollection.isSelected.toBoolOrNull(), isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();
  });

  testWidgets('a desktop window has no row', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.lyrics,
      size: const Size(1280, 800),
    );
    expect(
      find.text('Lyrics in Now Playing', skipOffstage: false),
      findsNothing,
    );
  });

  for (final locale in const [Locale('en'), Locale('vi')]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('360 wide, $locale ×$scale: nothing overflows', (
        tester,
      ) async {
        await pumpSettings(
          tester,
          location: SettingsPaths.lyricsNowPlaying,
          size: const Size(360, 800),
          textScale: scale,
          locale: locale,
        );
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
