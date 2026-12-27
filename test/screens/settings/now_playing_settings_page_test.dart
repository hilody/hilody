import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/playback/domain/now_playing_cover.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody/src/screens/settings/ui/appearance/now_playing_settings_page.dart';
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

Future<void> _tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(_card(name));
  await tester.pumpAndSettle();
  await tester.tap(_card(name));
  await tester.pumpAndSettle();
}

/// The lyrics row is on screen, not below the fold.
bool _atLyrics(WidgetTester tester) =>
    tester.getTopLeft(find.text('Lyrics').first).dy < 200;

void main() {
  testWidgets('the appearance row says both choices and opens the page', (
    tester,
  ) async {
    await pumpSettings(tester, location: SettingsPaths.appearance);
    const value = 'Cover: Square · Lyrics: Under the cover';
    await tester.scrollUntilVisible(find.text(value), 100);
    await tester.ensureVisible(find.text(value));
    await tester.pumpAndSettle();
    await tester.tap(find.text(value));
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingSettingsPage), findsOneWidget);
    expect(_selected(tester, 'Square'), isTrue);
    expect(_selected(tester, 'Under the cover'), isTrue);
  });

  testWidgets('a card of either row applies at once', (tester) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.nowPlaying,
      size: const Size(400, 1000),
    );
    for (final (name, kind) in [
      ('Full bleed', NowPlayingCoverKind.bleed),
      ('Arc', NowPlayingCoverKind.arc),
      ('Record', NowPlayingCoverKind.disc),
      ('Turntable', NowPlayingCoverKind.turntable),
    ]) {
      await _tap(tester, name);
      expect(h.container.read(nowPlayingCoverProvider), kind);
      expect(_selected(tester, name), isTrue);
    }
    // Only the arc card draws the round edge.
    Finder edge(String name) => find.descendant(
      of: _card(name),
      matching: find.byType(ClipPath, skipOffstage: false),
    );
    await tester.ensureVisible(_card('Arc'));
    await tester.pumpAndSettle();
    expect(edge('Arc'), findsOneWidget);
    expect(edge('Full bleed'), findsNothing);

    for (final (name, place) in [
      ('On the cover', LyricsNowPlayingPlace.cover),
      ('Under the title', LyricsNowPlayingPlace.title),
    ]) {
      await _tap(tester, name);
      expect(h.container.read(lyricsNowPlayingPlaceProvider), place);
      expect(_selected(tester, name), isTrue);
    }
  });

  testWidgets('the small screen note shows only when the place is not the '
      'card', (tester) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.nowPlaying,
      size: const Size(400, 1400),
    );
    final note = find.textContaining('small screens');
    expect(find.text('On small screens, lyrics show as Card.'), findsOneWidget);
    await h.container
        .read(lyricsNowPlayingPlaceProvider.notifier)
        .set(LyricsNowPlayingPlace.card);
    await tester.pumpAndSettle();
    expect(note, findsNothing);
  });

  testWidgets('each card is one node with its place in the row', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpSettings(
      tester,
      location: SettingsPaths.nowPlaying,
      size: const Size(400, 1400),
    );
    final node = tester.getSemantics(find.bySemanticsLabel('Square, 1 of 5'));
    expect(node.flagsCollection.isSelected.toBoolOrNull(), isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();
  });

  testWidgets('the old locations lead here, the lyrics one at its row', (
    tester,
  ) async {
    final h = await pumpSettings(
      tester,
      location: '/settings/appearance/now-playing-cover',
      size: const Size(400, 600),
    );
    expect(find.byType(NowPlayingSettingsPage), findsOneWidget);
    expect(_atLyrics(tester), isFalse);
    h.router.go('/settings/lyrics/now-playing');
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingSettingsPage), findsOneWidget);
    expect(_atLyrics(tester), isTrue);
  });

  testWidgets('a desktop window has no row', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.appearance,
      size: const Size(1280, 800),
    );
    expect(find.textContaining('Cover: ', skipOffstage: false), findsNothing);
  });

  for (final locale in const [Locale('en'), Locale('vi')]) {
    for (final (width, scale) in [(360.0, 1.0), (320.0, 2.0)]) {
      testWidgets('$width wide, $locale ×$scale: nothing overflows', (
        tester,
      ) async {
        await pumpSettings(
          tester,
          location: SettingsPaths.nowPlaying,
          size: Size(width, 800),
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
