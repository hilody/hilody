import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/now_playing_cover.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody/src/screens/settings/ui/appearance/now_playing_cover_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/settings_host.dart';

Finder _card(String name) => find.byWidgetPredicate(
  (w) => w is KSeekStyleCard && w.title == name,
  description: 'the card $name',
);

void main() {
  testWidgets('the row shows the kind, its page applies a tap at once', (
    tester,
  ) async {
    final h = await pumpSettings(tester, location: SettingsPaths.appearance);
    await tester.scrollUntilVisible(find.text('Now Playing cover'), 100);
    expect(find.text('Square'), findsOneWidget);
    await tester.ensureVisible(find.text('Now Playing cover'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Now Playing cover'));
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingCoverPage), findsOneWidget);
    expect(find.byType(KSeekStyleCard), findsNWidgets(5));
    expect(tester.widget<KSeekStyleCard>(_card('Square')).selected, isTrue);
    await tester.tap(_card('Full bleed'));
    await tester.pumpAndSettle();
    expect(
      h.container.read(nowPlayingCoverProvider),
      NowPlayingCoverKind.bleed,
    );
    expect(tester.widget<KSeekStyleCard>(_card('Full bleed')).selected, isTrue);
    await tester.ensureVisible(_card('Arc'));
    await tester.tap(_card('Arc'));
    await tester.pumpAndSettle();
    expect(h.container.read(nowPlayingCoverProvider), NowPlayingCoverKind.arc);
    expect(tester.widget<KSeekStyleCard>(_card('Arc')).selected, isTrue);
    // Only the arc card draws the round edge.
    Finder edge(String name) => find.descendant(
      of: _card(name),
      matching: find.byType(ClipPath, skipOffstage: false),
    );
    expect(edge('Arc'), findsOneWidget);
    expect(edge('Full bleed'), findsNothing);
    await tester.ensureVisible(_card('Record'));
    await tester.tap(_card('Record'));
    await tester.pumpAndSettle();
    expect(h.container.read(nowPlayingCoverProvider), NowPlayingCoverKind.disc);
    await tester.ensureVisible(_card('Turntable'));
    await tester.tap(_card('Turntable'));
    await tester.pumpAndSettle();
    expect(
      h.container.read(nowPlayingCoverProvider),
      NowPlayingCoverKind.turntable,
    );
  });

  testWidgets('a desktop window has no row', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.appearance,
      size: const Size(1280, 800),
    );
    expect(find.text('Now Playing cover', skipOffstage: false), findsNothing);
  });

  for (final locale in const [Locale('en'), Locale('vi')]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('360 wide, $locale ×$scale: nothing overflows', (
        tester,
      ) async {
        await pumpSettings(
          tester,
          location: SettingsPaths.nowPlayingCover,
          size: const Size(360, 800),
          textScale: scale,
          locale: locale,
        );
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
