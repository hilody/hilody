import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/cover_colors.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/playing_cover_colors.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/screens/settings/state/app_color_settings.dart';
import 'package:hilody/src/shell/ui/mobile_player_panel_layers.dart';
import 'package:hilody/src/shell/ui/small_player_swap.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/app_color_tint.dart';
import '../support/app_harness.dart';
import 'support/bubble_support.dart';

const _palette = [Color(0xFFFF0000), Color(0xFF0000FF)];

final _cover = playingCoverColorsProvider.overrideWithValue(
  const PlayingCoverColorsFound(
    CoverColors(seed: 1, palette: [0xFFFF0000, 0xFF0000FF]),
  ),
);

Finder _groundIn(Type of) => find.descendant(
  of: find.byType(of),
  matching: find.byType(CoverTintBackground),
);

List<Color> _colors(WidgetTester tester, Finder ground) {
  final box = tester.widget<DecoratedBox>(
    find.descendant(of: ground, matching: find.byType(DecoratedBox)),
  );
  return ((box.decoration as BoxDecoration).gradient! as LinearGradient).colors;
}

class _Cover extends Notifier<PlayingCoverColors> {
  @override
  PlayingCoverColors build() => const PlayingCoverColorsPending();

  void show(PlayingCoverColors value) => state = value;
}

void main() {
  testWidgets('the card has the cover colours and the panel veil starts '
      'with the same gradient', (tester) async {
    await pumpHilodyApp(
      tester,
      width: 400,
      height: 800,
      overrides: [hasCurrentTrackProvider.overrideWith((ref) => true), _cover],
    );
    await tester.pumpAndSettle();
    final card = _groundIn(MiniPlayer);
    final ground = tester.widget<CoverTintBackground>(card);
    expect(ground.palette, _palette);
    final blended = [
      for (final c in _colors(tester, card)) Color.alphaBlend(c, ground.base!),
    ];

    final drag = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await drag.moveBy(const Offset(0, -20));
    await drag.moveBy(const Offset(0, -4));
    await tester.pump();
    // Not the page's ground, which is under the same layer.
    final veil = find.descendant(
      of: find.byType(PanelSurfaceLayer),
      matching: find.byWidgetPredicate(
        (w) => w is CoverTintBackground && w.blendedAlpha != null,
      ),
    );
    final layer = tester.widget<CoverTintBackground>(veil);
    expect(layer.palette, _palette);
    final colors = _colors(tester, veil);
    expect([for (final c in colors) c.withValues(alpha: 1)], blended);
    expect(
      colors.first.a,
      moreOrLessEquals(layer.blendedAlpha!, epsilon: 0.01),
    );
    await drag.up();
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('the pill and the flying block have the cover colours', (
    tester,
  ) async {
    await pumpBubbleApp(tester, place: 0.8, overrides: [_cover]);
    await tester.pumpAndSettle();
    expect(
      tester.widget<CoverTintBackground>(_groundIn(KFloatingPill)).palette,
      _palette,
    );
    // Holds walk the button sets until the card takes over.
    for (var i = 0; i < 3; i++) {
      await tester.longPressAt(
        pillBox(tester).centerLeft + const Offset(28, 0),
      );
      await tester.pump();
      if (_groundIn(SmallPlayerSwapFlight).evaluate().isNotEmpty) break;
      await tester.pumpAndSettle();
    }
    expect(
      tester
          .widget<CoverTintBackground>(_groundIn(SmallPlayerSwapFlight))
          .palette,
      _palette,
    );
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  test('a pending cover keeps the last palette, a settled none drops it', () {
    final cover = NotifierProvider<_Cover, PlayingCoverColors>(_Cover.new);
    final container = ProviderContainer(
      overrides: [
        playingCoverColorsProvider.overrideWith((ref) => ref.watch(cover)),
      ],
    );
    addTearDown(container.dispose);
    void show(PlayingCoverColors value) =>
        container.read(cover.notifier).show(value);
    expect(container.read(playingCoverTintProvider), (
      palette: null,
      loading: true,
    ));
    show(
      const PlayingCoverColorsFound(
        CoverColors(seed: 1, palette: [0xFFFF0000, 0xFF0000FF]),
      ),
    );
    expect(container.read(playingCoverTintProvider).palette, _palette);
    show(const PlayingCoverColorsPending());
    final pending = container.read(playingCoverTintProvider);
    expect(pending.palette, _palette);
    expect(pending.loading, isTrue);
    show(const PlayingCoverColorsNone());
    expect(container.read(playingCoverTintProvider), (
      palette: null,
      loading: false,
    ));
  });

  testWidgets('with a chosen app colour the card takes the scheme', (
    tester,
  ) async {
    await pumpHilodyApp(
      tester,
      width: 400,
      height: 800,
      overrides: [
        hasCurrentTrackProvider.overrideWith((ref) => true),
        // The shell itself follows the cover, whatever the app colour.
        _cover,
        appColorConfigProvider.overrideWithBuild(
          (ref, notifier) => const AppColorConfig(kind: AppColorKind.custom),
        ),
      ],
    );
    await tester.pumpAndSettle();
    expectAppColorTint(tester, _groundIn(MiniPlayer));
    await unmountApp(tester);
  });
}
