import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('playing animates, paused shows play glyph ($name)', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const KEqualizerIcon(mark: KPlayMark.playing),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(find.byIcon(KIcons.play), findsNothing);
      expect(find.byIcon(KIcons.pause), findsNothing);
      expect(tester.hasRunningAnimations, isTrue);

      await tester.pumpWidget(
        host(
          const KEqualizerIcon(mark: KPlayMark.paused),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(find.byIcon(KIcons.play), findsOneWidget);
      expect(find.byIcon(KIcons.pause), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });
  }

  testWidgets('reduced motion draws still bars', (tester) async {
    await tester.pumpWidget(
      host(const KEqualizerIcon(mark: KPlayMark.playing), reduceMotion: true),
    );
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.byIcon(KIcons.play), findsNothing);
    expect(find.byIcon(KIcons.pause), findsNothing);
  });

  testWidgets('loading draws three still bars and schedules no frame', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(const KEqualizerIcon(mark: KPlayMark.loading)),
    );
    await tester.pump();
    expect(find.byIcon(KIcons.play), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);
    final bars = find.descendant(
      of: find.byType(KEqualizerIcon),
      matching: find.byType(CustomPaint),
    );
    expect(bars, findsOneWidget);
  });

  testWidgets('playing then loading stops the animation', (tester) async {
    await tester.pumpWidget(
      host(const KEqualizerIcon(mark: KPlayMark.playing)),
    );
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(
      host(const KEqualizerIcon(mark: KPlayMark.loading)),
    );
    expect(tester.hasRunningAnimations, isFalse);
  });
}
