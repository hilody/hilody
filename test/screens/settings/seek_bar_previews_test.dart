import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_preview_card.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_preview_clock.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_previews.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/memory_settings_store.dart';

void main() {
  for (final style in SeekBarStyle.values) {
    testWidgets('the ${style.name} preview draws and schedules no frames', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: SeekStylePreview(style: style),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      final size = tester.getSize(find.byType(SeekStylePreview));
      expect(size.width, 300);
      expect(size.height, seekPreviewHeight);
      expect(
        tester.binding.hasScheduledFrame,
        isFalse,
        reason: 'a settings preview must stay still',
      );
    });
  }

  for (final style in [
    SeekBarStyle.squiggle,
    SeekBarStyle.strands,
    SeekBarStyle.flat,
  ]) {
    testWidgets('a playing ${style.name} preview stands still when covered or '
        'under reduced motion', (tester) async {
      for (final (covered, reduce) in [(true, false), (false, true)]) {
        await tester.pumpWidget(
          TickerMode(
            enabled: !covered,
            child: MaterialApp(
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(disableAnimations: reduce),
                  child: Scaffold(
                    body: SizedBox(
                      width: 300,
                      child: SeekStylePreview(style: style, playing: true),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(
          tester.binding.hasScheduledFrame,
          isFalse,
          reason: 'covered: $covered, reduced motion: $reduce',
        );
      }
    });
  }

  for (final style in SeekBarStyle.values) {
    testWidgets('the ${style.name} preview draws the colours it is given', (
      tester,
    ) async {
      const colors = KSeekColors(a: Color(0xFFE53935), b: Color(0xFF3949AB));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: SeekStylePreview(
                style: style,
                paint: const SeekPaint(mode: SeekPaintMode.gradient),
                colors: colors,
              ),
            ),
          ),
        ),
      );
      final got = switch (style) {
        SeekBarStyle.flat =>
          tester
              .widget<KFlatStyledSeekBar>(find.byType(KFlatStyledSeekBar))
              .look
              .colors,
        SeekBarStyle.squiggle =>
          tester
              .widget<KSquiggleSeekBar>(find.byType(KSquiggleSeekBar))
              .look
              .colors,
        SeekBarStyle.strands =>
          tester
              .widget<KStrandsSeekBar>(find.byType(KStrandsSeekBar))
              .look
              .colors,
        _ =>
          tester
              .widget<KWaveformSeekBar>(find.byType(KWaveformSeekBar))
              .look
              .colors,
      };
      expect(got, colors);
    });
  }

  testWidgets('a preview takes no input and has no semantics', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: SeekStylePreview(style: SeekBarStyle.bars),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel(RegExp('.+')), findsNothing);
    handle.dispose();
  });

  Widget playing({required bool animate}) => MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: 300,
        child: Column(
          children: [
            SeekStylePreview(
              style: SeekBarStyle.squiggle,
              playing: true,
              animate: animate,
            ),
            SeekStylePreview(
              style: SeekBarStyle.strands,
              playing: true,
              animate: animate,
            ),
            SeekStylePreview(
              style: SeekBarStyle.flat,
              playing: true,
              animate: animate,
            ),
          ],
        ),
      ),
    ),
  );

  testWidgets('a preview that may not animate is still while playing', (
    tester,
  ) async {
    await tester.pumpWidget(playing(animate: false));
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<KSquiggleSeekBar>(find.byType(KSquiggleSeekBar)).playing,
      isFalse,
    );
    expect(
      tester
          .widget<KFlatStyledSeekBar>(find.byType(KFlatStyledSeekBar))
          .playing,
      isFalse,
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(playing(animate: true));
    expect(
      tester.widget<KSquiggleSeekBar>(find.byType(KSquiggleSeekBar)).playing,
      isTrue,
    );
  });

  testWidgets(
    'unmounting SeekDemoBar mid-drag throws no error on post-frame scrub clear',
    (tester) async {
      final clock = SeekPreviewClock(vsync: const TestVSync());
      addTearDown(clock.dispose);
      final show = ValueNotifier<bool>(true);
      addTearDown(show.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: show,
                builder: (context, visible, _) => visible
                    ? SeekDemoBar(clock: clock, style: SeekBarStyle.flat)
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
      final barRect = tester.getRect(find.byType(KFlatStyledSeekBar));
      final gesture = await tester.startGesture(
        Offset(barRect.left + 20, barRect.center.dy),
      );
      await gesture.moveTo(Offset(barRect.left + 100, barRect.center.dy));
      await tester.pump();

      show.value = false;
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      await gesture.up();
      await gesture.removePointer();
    },
  );
}
