import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _style = KSeekSkinStyle(
  skin: KSeekSkin(baseline: 0.8, glow: 6),
  colours: KResolvedSkinColours(
    track: KSeekColors(a: Color(0xFFFF0000), b: Color(0xFF00FF00)),
  ),
);

Widget _wrap(Widget bar) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 320, height: seekBandHeight, child: bar),
  ),
);

void main() {
  testWidgets('squiggle and flat bars draw no layer without a skin', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        KSquiggleSeekBar(
          position: const Duration(seconds: 10),
          duration: const Duration(minutes: 3),
          onSeek: (_) {},
        ),
      ),
    );
    expect(find.byType(KSeekSkinLayer), findsNothing);
  });

  testWidgets('squiggle, flat and waveform bars host the layer in the band, '
      'inside the insets', (tester) async {
    final bars = <Widget>[
      KSquiggleSeekBar(
        position: const Duration(seconds: 10),
        duration: const Duration(minutes: 3),
        onSeek: (_) {},
        skin: _style,
      ),
      KFlatStyledSeekBar(
        position: const Duration(seconds: 10),
        duration: const Duration(minutes: 3),
        onSeek: (_) {},
        skin: _style,
      ),
      KWaveformSeekBar(
        position: const Duration(seconds: 10),
        duration: const Duration(minutes: 3),
        onSeek: (_) {},
        skin: _style,
      ),
    ];
    for (final bar in bars) {
      await tester.pumpWidget(_wrap(bar));
      await tester.pump();
      final layer = find.byType(KSeekSkinLayer);
      expect(layer, findsOneWidget, reason: '${bar.runtimeType}');
      final size = tester.getSize(layer);
      expect(size.height, seekBandHeight);
      // Band hosts give the layer the inner width; the waveform bar gives it
      // the whole band and passes the inset to the overlay.
      expect(
        size.width,
        bar is KWaveformSeekBar ? 320 : 320 - 2 * seekInset,
        reason: '${bar.runtimeType}',
      );
    }
  });
}
