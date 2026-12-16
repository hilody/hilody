import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/state/system_audio_provider.dart';
import 'package:hilody/src/playback/state/playback_settings_providers.dart';
import 'package:hilody/src/playback/ui/sound/now_playing_sound_bar.dart';
import 'package:hilody/src/playback/ui/sound/sound_sheet.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../../support/ui_host.dart';
import 'sound_test_host.dart';

/// The bar the way the page holds it: in the tiles' column, 12 outside it.
Widget _bar() => const Padding(
  padding: EdgeInsets.symmetric(horizontal: 24 - NowPlayingSoundBar.overhang),
  child: NowPlayingSoundBar(),
);

Future<UiHost> _pump(
  WidgetTester tester, {
  Size size = const Size(412, 900),
  double textScale = 1,
  RecordingSystemAudio? audio,
  Widget? child,
}) => pumpWithPlayer(
  tester,
  child ?? _bar(),
  size: size,
  textScale: textScale,
  overrides: [if (audio != null) systemAudioProvider.overrideWithValue(audio)],
);

Finder get _options => byIconButton('Open Sound');

int _volume(UiHost host) => host.container.read(volumeSettingProvider);

/// Drags the strip sideways by [dx] dp in small steps, in real time so the
/// controller runs. The first [_slop] dp only start the drag.
Future<void> _drag(WidgetTester tester, UiHost host, double dx) async {
  final box = tester.getRect(find.byType(KSlider));
  await tester.runAsync(() async {
    final g = await tester.startGesture(box.center);
    for (var moved = 0.0; moved < _slop + dx; moved += 2) {
      await g.moveBy(const Offset(2, 0));
    }
    await host.h.settle();
    await g.up();
    await host.h.settle();
  });
  await tester.pump();
}

const double _slop = 20;

void main() {
  testWidgets('at 1x: the options glyph, no speed text, 48 high', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    expect(find.byIcon(KIcons.customise), findsOneWidget);
    expect(find.textContaining('×'), findsNothing);
    expect(find.bySemanticsLabel('Open Sound'), findsOneWidget);
    expect(tester.getSize(find.byType(NowPlayingSoundBar)).height, 48);
    expect(tester.getSize(find.byType(NowPlayingSoundBar)).width, 412 - 24);
    final speaker = tester.getRect(find.byIcon(KIcons.volume));
    // The glyph sits on the column edge (24 in), as the tiles do.
    expect(speaker.left, 24);
    handle.dispose();
  });

  testWidgets('at 1.25x the speed text shows in primary and is announced', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final host = await _pump(tester);
    await host.run(tester, () => host.h.c.setSpeed(1.25));
    expect(find.text('1.25×'), findsOneWidget);
    expect(find.byIcon(KIcons.customise), findsNothing);
    final style = tester.widget<Text>(find.text('1.25×')).style!;
    expect(
      style.color,
      Theme.of(tester.element(find.text('1.25×'))).colorScheme.primary,
    );
    expect(style.fontWeight, FontWeight.w500);
    expect(find.bySemanticsLabel('Open Sound, speed 1.25×'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a speed with two decimals is not rounded: 1.1x', (tester) async {
    final host = await _pump(tester);
    await host.run(tester, () => host.h.c.setSpeed(1.1));
    expect(find.text('1.10×'), findsOneWidget);
  });

  testWidgets('the decimal separator follows the language', (tester) async {
    final host = await pumpSound(tester, _bar(), locale: 'vi');
    await host.run(tester, () => host.h.c.setSpeed(1.25));
    expect(find.text('1,25×'), findsOneWidget);
  });

  testWidgets('the strip is as wide with the speed text as without it', (
    tester,
  ) async {
    final host = await _pump(tester);
    final before = tester.getSize(find.byType(KSlider)).width;
    await host.run(tester, () => host.h.c.setSpeed(1.25));
    expect(tester.getSize(find.byType(KSlider)).width, before);
    await host.run(tester, () => host.h.c.setSpeed(0.75));
    expect(tester.getSize(find.byType(KSlider)).width, before);
  });

  testWidgets('narrow (320) and 200 % text: no overflow; the icon replaces '
      'the speed text', (tester) async {
    final host = await _pump(tester, size: const Size(320, 700), textScale: 2);
    await host.run(tester, () => host.h.c.setSpeed(1.25));
    expect(find.text('1.25×'), findsNothing);
    expect(find.byIcon(KIcons.speed), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(NowPlayingSoundBar)).height, 48);
    await host.run(tester, () => host.h.c.setSpeed(1));
    expect(find.byIcon(KIcons.customise), findsOneWidget);
  });

  testWidgets('at 150 % text the speed is still text, scaled down to fit', (
    tester,
  ) async {
    final host = await _pump(tester, textScale: 1.5);
    await host.run(tester, () => host.h.c.setSpeed(1.25));
    expect(find.text('1.25×'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('muted: the strip shows 0 and continues from the old level', (
    tester,
  ) async {
    final host = await _pump(tester);
    await host.run(tester, () => host.h.c.setVolume(80));
    await host.tap(tester, byIconButton('Mute'));
    expect(find.byIcon(KIcons.volumeOff), findsOneWidget);
    expect(sliderOf(tester).value, 0);
    expect(sliderOf(tester).stepFrom, 80);
    expect(sliderOf(tester).drag, KSliderDrag.relativeSideways);
    await host.tap(tester, byIconButton('Unmute'));
    expect(_volume(host), 80);
    expect(sliderOf(tester).value, 80);
  });

  testWidgets('muted at 80, a small drag right makes 85 (app volume)', (
    tester,
  ) async {
    final host = await _pump(tester);
    await host.run(tester, () => host.h.c.setVolume(80));
    await host.tap(tester, byIconButton('Mute'));
    final width = tester.getSize(find.byType(KSlider)).width - 20;
    await _drag(tester, host, width * 0.05);
    expect(_volume(host), inInclusiveRange(84, 86));
    expect(find.byIcon(KIcons.volume), findsOneWidget, reason: 'sound is on');
  });

  testWidgets('muted at 80 %, a small drag right goes up from 80 (system)', (
    tester,
  ) async {
    final audio = RecordingSystemAudio(index: 12, max: 15);
    final host = await _pump(tester, audio: audio);
    await host.run(tester, () async {});
    await host.tap(tester, byIconButton('Mute'));
    final width = tester.getSize(find.byType(KSlider)).width - 20;
    await _drag(tester, host, width * 0.07);
    expect(audio.calls.last, startsWith('set:'));
    final level = int.parse(audio.calls.last.substring(4));
    expect(level, inInclusiveRange(12, 14), reason: 'from the level before');
  });

  testWidgets('a tap on the strip changes nothing', (tester) async {
    final host = await _pump(tester);
    await host.run(tester, () => host.h.c.setVolume(40));
    final box = tester.getRect(find.byType(KSlider));
    await tester.runAsync(() async {
      await tester.tapAt(Offset(box.right - 30, box.center.dy));
      await host.h.settle();
    });
    await tester.pump();
    expect(_volume(host), 40);
  });

  testWidgets('a vertical drag from the strip scrolls the enclosing view', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final host = await _pump(
      tester,
      child: SingleChildScrollView(
        controller: controller,
        child: Column(
          children: [
            const SizedBox(height: 300),
            _bar(),
            const SizedBox(height: 1200),
          ],
        ),
      ),
    );
    await host.run(tester, () => host.h.c.setVolume(40));
    await tester.drag(find.byType(KSlider), const Offset(0, -150));
    await tester.pump();
    expect(controller.offset, greaterThan(100));
    expect(_volume(host), 40);
  });

  testWidgets('a fixed-volume output looks as any other and takes no input', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final audio = RecordingSystemAudio(fixed: true);
    final host = await _pump(tester, audio: audio);
    await host.run(tester, () async {});
    final scheme = Theme.of(tester.element(find.byType(KSlider))).colorScheme;
    // Not dimmed: the speaker keeps its normal glyph colour and stays live.
    expect(glyphColorOf(tester, byIconButton('Mute')), scheme.onSurfaceVariant);
    expect(
      tester.widget<KIconButton>(byIconButton('Mute')).onPressed,
      isNotNull,
    );
    expect(sliderOf(tester).onChanged, isNotNull, reason: 'strip not dimmed');
    // The strip takes no finger and no focus.
    final strip = find.ancestor(
      of: find.byType(KSlider),
      matching: find.byType(IgnorePointer),
    );
    expect(tester.widget<IgnorePointer>(strip.first).ignoring, isTrue);
    expect(
      tester
          .widget<ExcludeFocus>(
            find
                .ancestor(
                  of: find.byType(KSlider),
                  matching: find.byType(ExcludeFocus),
                )
                .first,
          )
          .excluding,
      isTrue,
    );
    // The reader hears the level and is offered no step.
    final node = tester.getSemantics(find.bySemanticsLabel('Volume'));
    final data = node.getSemanticsData();
    expect(data.value, '53 %');
    expect(data.hasAction(SemanticsAction.increase), isFalse);
    expect(data.hasAction(SemanticsAction.decrease), isFalse);
    // A drag and a tap on the speaker change nothing, and nothing moves.
    await _drag(tester, host, 60);
    await host.tap(tester, find.byIcon(KIcons.volume));
    expect(audio.calls, isEmpty);
    expect(sliderOf(tester).value, 8, reason: 'the thumb never left');
    handle.dispose();
  });

  testWidgets('an ordinary output offers the reader steps and takes focus', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final host = await _pump(tester, audio: RecordingSystemAudio());
    await host.run(tester, () async {});
    final data = tester
        .getSemantics(find.bySemanticsLabel('Volume'))
        .getSemanticsData();
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    final excludes = tester.widgetList<ExcludeFocus>(
      find.ancestor(
        of: find.byType(KSlider),
        matching: find.byType(ExcludeFocus),
      ),
    );
    expect(excludes.every((e) => !e.excluding), isTrue);
    handle.dispose();
  });

  testWidgets('the strip is a bar strip: no wheel, no focus on click, the '
      'facade step, a name', (tester) async {
    await _pump(tester);
    final slider = sliderOf(tester);
    expect(slider.wheel, isFalse);
    expect(slider.focusOnClick, isFalse);
    expect(slider.keyStep, 5);
    expect(slider.semanticLabel, 'Volume');
    expect(slider.valueToText!(53), '53 %');
  });

  testWidgets('the bar paints in a layer of its own', (tester) async {
    await _pump(tester);
    final boundary = find.descendant(
      of: find.byType(NowPlayingSoundBar),
      matching: find.byType(RepaintBoundary),
    );
    expect(boundary, findsWidgets);
    expect(
      tester.getRect(boundary.first),
      tester.getRect(find.byType(NowPlayingSoundBar)),
    );
  });

  testWidgets('before the level is known the bar keeps its size and draws '
      'no strip or crossed speaker', (tester) async {
    final silent = RecordingSystemAudio(silent: true);
    await _pump(tester, audio: silent);
    expect(find.byIcon(KIcons.volume), findsOneWidget);
    expect(find.byIcon(KIcons.volumeOff), findsNothing);
    expect(find.text('0 %'), findsNothing);
    expect(tester.getSize(find.byType(NowPlayingSoundBar)).height, 48);
    final opacity = tester.widget<Opacity>(
      find.descendant(
        of: find.byType(NowPlayingSoundBar),
        matching: find.byType(Opacity),
      ),
    );
    expect(opacity.opacity, 0);
    // No keyboard reaches the strip that is not drawn.
    final excluded = tester.widget<ExcludeFocus>(
      find
          .ancestor(
            of: find.byType(KSlider),
            matching: find.byType(ExcludeFocus),
          )
          .first,
    );
    expect(excluded.excluding, isTrue);
    // 388 wide, less the two 60 dp buttons.
    expect(tester.getSize(find.byType(KSlider)).width, 388 - 120);
  });

  testWidgets('the options button opens the sheet and focus comes back', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(_options);
    await tester.pumpAndSettle();
    expect(find.byType(SoundSheet), findsOneWidget);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.byType(SoundSheet), findsNothing);
    final focused = FocusManager.instance.primaryFocus;
    expect(focused?.debugLabel, 'NowPlayingSoundBar');
  });

  testWidgets('the focus ring of the options button clears the speed text', (
    tester,
  ) async {
    final host = await _pump(tester);
    await host.run(tester, () => host.h.c.setSpeed(1.15));
    final button = tester.getRect(byIconButton('Open Sound'));
    final text = tester.getRect(find.text('1.15×'));
    final glyphBefore = text;
    final ringBox = find.descendant(
      of: byIconButton('Open Sound'),
      matching: find.byWidgetPredicate(
        (w) => w is DecoratedBox && w.position == DecorationPosition.foreground,
      ),
    );
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    tester
        .widget<KIconButton>(byIconButton('Open Sound'))
        .focusNode!
        .requestFocus();
    await tester.pump();
    final ring = tester.getRect(ringBox);
    expect(ring, button);
    expect(ring.size, const Size(60, 48));
    expect(
      ring.contains(text.topLeft) && ring.contains(text.bottomRight),
      isTrue,
    );
    expect(
      text.left - ring.left,
      greaterThanOrEqualTo(2),
      reason: 'air between the ring and the text',
    );
    expect(tester.getRect(find.text('1.15×')), glyphBefore, reason: 'no move');
    // The speaker rings the same way: its whole 60 x 48 target.
    final speaker = tester.getRect(byIconButton('Mute'));
    expect(speaker.size, const Size(60, 48));
    final speakerRing = find.descendant(
      of: byIconButton('Mute'),
      matching: find.byWidgetPredicate(
        (w) => w is DecoratedBox && w.position == DecorationPosition.foreground,
      ),
    );
    expect(tester.getRect(speakerRing), speaker);
  });
}
