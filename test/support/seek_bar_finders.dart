import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

/// Finders and readers of the seek bar the app drew, by what it is and what it
/// was given, never by pixels. The hosts keep their identity across a style
/// switch (so a switch animates), so the style is read from their props.
KWaveformSeekBar waveBar(WidgetTester tester) =>
    tester.widget<KWaveformSeekBar>(find.byType(KWaveformSeekBar));

KSquiggleSeekBar squiggleBar(WidgetTester tester) =>
    tester.widget<KSquiggleSeekBar>(find.byType(KSquiggleSeekBar));

KFlatStyledSeekBar flatBar(WidgetTester tester) =>
    tester.widget<KFlatStyledSeekBar>(find.byType(KFlatStyledSeekBar));

/// The ★ tracks a wave bar shows while a song has no waveform.
KFlatSeekTrack fallbackFlat(WidgetTester tester) =>
    tester.widget<KFlatSeekTrack>(find.byType(KFlatSeekTrack));

KSquiggleTrack fallbackSquiggle(WidgetTester tester) =>
    tester.widget<KSquiggleTrack>(find.byType(KSquiggleTrack));

/// The skin layers on screen (a plugin ★ draws one of its own).
Finder get skinLayers => find.byType(KSeekSkinLayer);

/// No seek bar of any style is drawn (the band is held).
void expectNoSeekBar() {
  expect(find.byType(KWaveformSeekBar), findsNothing);
  expect(find.byType(KSquiggleSeekBar), findsNothing);
  expect(find.byType(KStrandsSeekBar), findsNothing);
  expect(find.byType(KFlatStyledSeekBar), findsNothing);
}
