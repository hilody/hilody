import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/ui/track_row_cover.dart';

Widget _cover({
  required bool current,
  bool selecting = false,
  bool selected = false,
  bool playing = true,
}) => ProviderScope(
  overrides: [isPlayingProvider.overrideWithValue(playing)],
  child: MaterialApp(
    theme: buildKanaruTheme(brightness: Brightness.light),
    home: Scaffold(
      body: Center(
        child: SizedBox.square(
          dimension: 56,
          child: TrackRowCover(
            picture: const SizedBox.expand(),
            current: current,
            selecting: selecting,
            selected: selected,
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('the current row shows the mark', (tester) async {
    await tester.pumpWidget(_cover(current: true));
    expect(find.byType(KPlayingOverlay), findsOneWidget);
  });

  testWidgets('no mark when the track is not current', (tester) async {
    for (final (selecting, selected) in [
      (false, false),
      (true, false),
      (true, true),
    ]) {
      await tester.pumpWidget(
        _cover(current: false, selecting: selecting, selected: selected),
      );
      expect(find.byType(KPlayingOverlay), findsNothing);
    }
  });

  testWidgets('while selecting or selected the mark gives way to the check', (
    tester,
  ) async {
    await tester.pumpWidget(_cover(current: true, selecting: true));
    expect(find.byType(KPlayingOverlay), findsNothing);
    await tester.pumpWidget(
      _cover(current: true, selecting: true, selected: true),
    );
    expect(find.byType(KPlayingOverlay), findsNothing);
  });

  testWidgets('bars while playing, the play glyph while paused, always white', (
    tester,
  ) async {
    await tester.pumpWidget(_cover(current: true));
    var icon = tester.widget<KEqualizerIcon>(find.byType(KEqualizerIcon));
    expect(icon.mark, KPlayMark.playing);
    expect(icon.color, Colors.white);
    await tester.pumpWidget(_cover(current: true, playing: false));
    icon = tester.widget<KEqualizerIcon>(find.byType(KEqualizerIcon));
    expect(icon.mark, KPlayMark.paused);
    expect(icon.color, Colors.white);
  });
}
