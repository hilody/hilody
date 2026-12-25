import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/platform/state/system_audio_provider.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/ui/sound/sound_body.dart';
import 'package:hilody/src/playback/ui/sound/sound_heading.dart';
import 'package:hilody/src/playback/ui/sound/sound_output_section.dart';
import 'package:hilody/src/playback/ui/sound/sound_panel.dart';
import 'package:hilody/src/playback/ui/sound/sound_speed_field.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ui_host.dart';
import 'sound_test_host.dart';

/// The desktop sound panel: placement under its button, scrolling, focus on
/// open and close, Esc, and the sections at dropdown size.
void main() {
  setUpAll(() async {
    // The default test font has square glyphs and proves nothing about widths.
    final loader = FontLoader('Nunito');
    for (final f in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('assets/fonts/Nunito-$f.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  final buttonKey = GlobalKey();
  final returnNode = FocusNode(debugLabel: 'return');
  tearDownAll(returnNode.dispose);

  Widget opener({
    required bool viaKeyboard,
    bool withReturn = true,
    bool devices = false,
  }) => Align(
    alignment: Alignment.topLeft,
    // The opener is vertically centred in the header below the top bar.
    child: Padding(
      padding: const EdgeInsets.only(top: KLayout.minTargetDesktop + 12),
      child: Builder(
        builder: (context) => TextButton(
          key: buttonKey,
          focusNode: withReturn ? returnNode : null,
          onPressed: () => showSoundPanel(
            context,
            anchor: kAnchorRectOf(buttonKey)!,
            returnFocus: withReturn ? returnNode : null,
            viaKeyboard: viaKeyboard,
            output: devices
                ? Column(
                    children: [
                      const SoundHeading(title: 'Output'),
                      for (var i = 1; i <= 5; i++)
                        KListRow(
                          dense: true,
                          title: Text('Device $i'),
                          subtitle: const Text('USB audio'),
                        ),
                    ],
                  )
                : const SoundOutputSection(),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );

  Future<UiHost> pump(
    WidgetTester tester, {
    bool viaKeyboard = false,
    Size size = const Size(1200, 600),
    double textScale = 1,
    RecordingSystemAudio? audio,
    List<RouteBase> routes = const [],
    bool withReturn = true,
    bool devices = false,
  }) async {
    final host = await pumpWithPlayer(
      tester,
      opener(
        viaKeyboard: viaKeyboard,
        withReturn: withReturn,
        devices: devices,
      ),
      size: size,
      textScale: textScale,
      overrides: [
        if (audio != null) systemAudioProvider.overrideWithValue(audio),
      ],
      routes: routes,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await host.run(tester, () async {});
    await tester.pumpAndSettle();
    return host;
  }

  Finder panel() => find.byType(SoundBody);

  bool anyRing(WidgetTester tester) => tester
      .widgetList<KFocusRing>(find.byType(KFocusRing))
      .any((r) => r.visible);

  testWidgets('song speed follows the chips and toggles in place', (
    tester,
  ) async {
    final host = await pump(tester);
    await checkSongSpeedRow(tester, host, height: 40);
  });

  for (final scale in [1.0, 2.0]) {
    group('at ${scale * 100} % text', () {
      testWidgets('sits under its button and scrolls in a short window', (
        tester,
      ) async {
        await pump(tester, textScale: scale, devices: true);
        expect(find.textContaining('Device '), findsNWidgets(5));
        expect(tester.takeException(), isNull);
        final anchor = tester.getRect(find.byKey(buttonKey));
        final rect = tester.getRect(panel());
        expect(rect.top, greaterThanOrEqualTo(anchor.bottom));
        expect(rect.left, anchor.left.clamp(16, 1200));
        expect(rect.bottom, lessThanOrEqualTo(600 - 16 + 0.5));
        expect(rect.width, scale == 2 ? 360 : 320);
        final scroll = tester.state<ScrollableState>(
          find.byType(Scrollable).last,
        );
        expect(scroll.position.maxScrollExtent, greaterThan(0));
        // The title stays while the rest scrolls.
        final title = tester.getTopLeft(find.text('Sound')).dy;
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await tester.pump();
        expect(tester.getTopLeft(find.text('Sound')).dy, title);
        // The button stays visible, not covered by the panel.
        expect(rect.overlaps(anchor), isFalse);
        await tester.tapAt(anchor.center);
        await tester.pumpAndSettle();
        expect(panel(), findsNothing);
        expect(returnNode.hasPrimaryFocus, isTrue);
      });

      testWidgets(
        'the quick picks sit on one row at 100 %, two at most at 200 %',
        (tester) async {
          await pump(tester, textScale: scale);
          final chips = find.byType(KChip);
          expect(chips, findsNWidgets(5));
          final rows = {
            for (var i = 0; i < 5; i++) tester.getRect(chips.at(i)).top.round(),
          };
          expect(rows.length, scale == 1 ? 1 : lessThanOrEqualTo(2));
          if (scale == 1) {
            expect(tester.getRect(chips.first).height, 28);
          }
        },
      );
    });
  }

  testWidgets('title, then volume, speed and the ReplayGain row; nothing else '
      'on Linux', (tester) async {
    await pump(tester);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    final title = find.text('Sound');
    final style = tester.widget<Text>(title).style!;
    expect(
      style.fontSize,
      Theme.of(tester.element(title)).textTheme.titleSmall!.fontSize,
    );
    expect(style.fontWeight, FontWeight.w700);
    expect(top('Sound'), lessThan(top('Volume')));
    expect(top('Volume'), lessThan(top('Speed')));
    expect(top('Speed'), lessThan(top('ReplayGain · Off')));
    expect(find.text('Output'), findsNothing);
    expect(find.text('Only for this song'), findsOneWidget);
    expect(find.byType(KSwitch), findsOneWidget);
    expect(top('Speed'), lessThan(top('Only for this song')));
    expect(top('Only for this song'), lessThan(top('ReplayGain · Off')));
  });

  testWidgets('an Android output shows its row', (tester) async {
    await pump(tester, audio: RecordingSystemAudio());
    expect(find.text('Output'), findsOneWidget);
    expect(find.text('Phone speaker'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rows are 40 tall', (tester) async {
    await pump(tester);
    // The equalizer, then ReplayGain.
    final rows = find.byType(KListRow);
    expect(rows, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      expect(tester.getSize(rows.at(i)).height, KLayout.dropdownRowHeight);
    }
  });

  group('focus', () {
    testWidgets('opened by mouse: no ring, Esc closes, focus goes back', (
      tester,
    ) async {
      await pump(tester);
      expect(anyRing(tester), isFalse);
      final focused = FocusManager.instance.primaryFocus;
      expect(
        focused?.context == null ||
            find
                .ancestor(
                  of: find.byWidget(focused!.context!.widget),
                  matching: find.byType(KSlider),
                )
                .evaluate()
                .isEmpty,
        isTrue,
        reason: 'no slider holds the focus',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(panel(), findsNothing);
      expect(returnNode.hasPrimaryFocus, isTrue);
    });

    testWidgets(
      'opened by keyboard: the volume slider is focused, ring shown',
      (tester) async {
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(
          () => FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.automatic,
        );
        await pump(tester, viaKeyboard: true);
        final slider = find.byType(KSlider).first;
        expect(
          tester.getSemantics(slider),
          isSemantics(isSlider: true, isFocused: true),
        );
        expect(anyRing(tester), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(panel(), findsNothing);
        expect(returnNode.hasPrimaryFocus, isTrue);
      },
    );

    testWidgets('a tap outside closes it', (tester) async {
      await pump(tester);
      await tester.tapAt(const Offset(900, 400));
      await tester.pumpAndSettle();
      expect(panel(), findsNothing);
    });

    testWidgets('a return node that left the tree is left alone', (
      tester,
    ) async {
      await pump(tester, withReturn: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(panel(), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Esc while typing the speed ends the typing, the next closes', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byType(SoundSpeedField));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(panel(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(panel(), findsNothing);
  });

  testWidgets('the route is named Sound', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    expect(
      tester.getSemantics(find.byType(SoundBody)),
      isSemantics(label: 'Sound', scopesRoute: true, namesRoute: true),
    );
    handle.dispose();
  });

  testWidgets('ReplayGain closes the panel and Now Playing, goes once, and '
      'does not take focus back', (tester) async {
    var arrivals = 0;
    final host = await pump(
      tester,
      routes: [
        GoRoute(
          path: '/settings/playback',
          builder: (context, state) {
            arrivals++;
            return const Scaffold(body: Text('playback settings'));
          },
        ),
      ],
    );
    host.container.read(nowPlayingPanelProvider.notifier).open();
    final row = find.text('ReplayGain · Off');
    await tester.tap(row);
    await tester.tap(row, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(panel(), findsNothing);
    expect(find.text('playback settings'), findsOneWidget);
    expect(host.container.read(nowPlayingPanelProvider).open, isFalse);
    expect(arrivals, 1);
    expect(returnNode.hasPrimaryFocus, isFalse);
  });
}
