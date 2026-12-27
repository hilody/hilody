import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody/src/playback/domain/waveform.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_preview_card.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_tuning.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        DecoratedBox,
        Dialog,
        FocusManager,
        SafeArea,
        Scrollable,
        ScrollableState,
        ScrollPosition,
        ShapeDecoration,
        Widget;

import '../../support/icon_button_finders.dart';
import '../../support/memory_settings_store.dart';
import 'support/settings_host.dart';

final _head = find.byType(KDisclosureHead);

Finder _card(String title) => find.byWidgetPredicate(
  (w) => w is KSeekStyleCard && w.title == title,
  description: 'the card $title',
);

bool _open(WidgetTester tester) => tester.widget<KDisclosureHead>(_head).open;

Future<SettingsHarness> _pump(
  WidgetTester tester, {
  SeekBarStyle style = SeekBarStyle.bars,
  Size size = const Size(400, 1500),
  double textScale = 1,
  bool reduceMotion = true,
  String location = SettingsPaths.seekBar,
  List<Object> overrides = const [],
  bool settle = true,
  Widget Function(Widget child)? shellWrap,
}) async {
  final store = MemorySettingsStore();
  await store.write('playback.seek_bar_style', style.name);
  return pumpSettings(
    tester,
    location: location,
    size: size,
    textScale: textScale,
    reduceMotion: reduceMotion,
    scaffold: true,
    store: store,
    overrides: overrides.cast(),
    settle: settle,
    shellWrap: shellWrap,
  );
}

ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

/// Brings [target] to the middle: the held preview covers what is scrolled
/// right under the top edge.
Future<void> _middle(WidgetTester tester, Finder target) async {
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
}

Future<void> _tapHead(WidgetTester tester) async {
  await _middle(tester, _head);
  await tester.tap(_head);
  await tester.pumpAndSettle();
}

/// The page with [style] in use and its options open.
Future<SettingsHarness> _opened(
  WidgetTester tester,
  SeekBarStyle style, {
  Size size = const Size(400, 1500),
  double textScale = 1,
  Widget Function(Widget child)? shellWrap,
}) async {
  final h = await _pump(
    tester,
    style: style,
    size: size,
    textScale: textScale,
    shellWrap: shellWrap,
  );
  await _tapHead(tester);
  return h;
}

/// A row's choice: the Màu section of the page has words of its own.
Finder _choice(String label) => find.descendant(
  of: find.byType(SeekPreviewCard),
  matching: find.text(label),
);

Future<void> _pick(WidgetTester tester, String label) async {
  await _middle(tester, _choice(label));
  await tester.tap(_choice(label));
  await tester.pumpAndSettle();
}

Future<void> _reset(WidgetTester tester, String name) async {
  await _middle(tester, _head);
  await tester.tap(byIconButton('Reset $name to default'));
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, size) in [
    ('mobile', const Size(400, 1500)),
    ('desktop', const Size(1400, 1500)),
  ]) {
    group(name, () {
      testWidgets('the wave group shows its three rows and writes at once', (
        tester,
      ) async {
        final h = await _opened(tester, SeekBarStyle.mirror, size: size);
        for (final row in ['Density', 'Unplayed part', 'Seek feedback']) {
          expect(find.text(row), findsOneWidget);
        }
        await _pick(tester, 'Dense');
        await _pick(tester, 'Outline');
        await _pick(tester, 'Jelly');
        expect(
          waveOptionsOf(
            h.container.read(seekStyleTuningProvider),
            SeekBarStyle.mirror,
          ),
          const WaveSeekOptions(
            density: WaveDensity.dense,
            rest: WaveRest.outline,
            feedback: WaveFeedback.jelly,
          ),
        );
        expect(h.store.read('playback.seek_bar_tuning'), {
          'mirror': {
            'density': 'dense',
            'rest': 'outline',
            'feedback': 'jelly',
          },
        });
      });

      testWidgets('the squiggle group shows its rows and the drift note only '
          'while the motion follows the music', (tester) async {
        final h = await _opened(tester, SeekBarStyle.squiggle, size: size);
        for (final row in ['Wave height', 'Wave length', 'Motion', 'Thumb']) {
          expect(_choice(row), findsOneWidget);
        }
        const note = 'A track with no waveform drifts steadily.';
        expect(find.text(note), findsNothing);
        await _pick(tester, 'Follow music');
        expect(find.text(note), findsOneWidget);
        await _pick(tester, 'Still');
        expect(find.text(note), findsNothing);
        await _pick(tester, 'High');
        await _pick(tester, 'Long');
        await _pick(tester, 'Dot');
        expect(
          squiggleOptionsOf(
            h.container.read(seekStyleTuningProvider),
            SeekBarStyle.squiggle,
          ),
          const SquiggleSeekOptions(
            amplitude: SquiggleAmplitude.high,
            wavelength: SquiggleWavelength.long,
            motion: SquiggleMotion.still,
            thumb: SeekThumb.dot,
          ),
        );
      });

      testWidgets('the flat group shows its rows and writes at once', (
        tester,
      ) async {
        final h = await _opened(tester, SeekBarStyle.flat, size: size);
        for (final row in [
          'Thickness',
          'Stroke',
          'Thumb',
          'Effect while playing',
        ]) {
          expect(find.text(row), findsOneWidget);
        }
        await _pick(tester, 'Thin');
        await _pick(tester, 'None');
        await _pick(tester, 'Comet');
        expect(
          flatOptionsOf(
            h.container.read(seekStyleTuningProvider),
            SeekBarStyle.flat,
          ),
          const FlatSeekOptions(
            thickness: FlatThickness.thin,
            thumb: SeekThumb.none,
            effect: FlatEffect.comet,
          ),
        );
      });
    });
  }

  testWidgets('closed at first; the head opens and closes it', (tester) async {
    await _pump(tester);
    expect(_open(tester), isFalse);
    expect(find.text('Density'), findsNothing);
    await tester.tap(_head);
    await tester.pumpAndSettle();
    expect(_open(tester), isTrue);
    expect(find.text('Density'), findsOneWidget);
    await tester.tap(_head);
    await tester.pumpAndSettle();
    expect(find.text('Density'), findsNothing);
  });

  testWidgets('it stays open over see all and is forgotten on leaving', (
    tester,
  ) async {
    final h = await _pump(tester, location: SettingsPaths.appearance);
    Future<void> enter() async {
      await tester.ensureVisible(find.text('Seek bar'));
      await tester.tap(find.text('Seek bar'));
      await tester.pumpAndSettle();
    }

    await enter();
    await tester.tap(_head);
    await tester.pumpAndSettle();
    await tester.tap(byIconButton('See all'));
    await tester.pumpAndSettle();
    expect(_head, findsNothing);
    await tester.tap(byIconButton('Back'));
    await tester.pumpAndSettle();
    expect(_open(tester), isTrue);

    await tester.ensureVisible(find.byType(PageHeader));
    await tester.pumpAndSettle();
    await tester.tap(byIconButton('Back'));
    await tester.pumpAndSettle();
    expect(
      h.router.routerDelegate.currentConfiguration.last.matchedLocation,
      SettingsPaths.appearance,
    );
    await enter();
    expect(_open(tester), isFalse);
  });

  testWidgets('long press in see all uses the style, goes back and opens it', (
    tester,
  ) async {
    final h = await _pump(tester);
    await tester.tap(byIconButton('See all'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_card('Flat bar'));
    await tester.pumpAndSettle();
    await tester.longPress(_card('Flat bar'));
    await tester.pumpAndSettle();
    expect(find.text('All seek bar styles'), findsNothing);
    expect(h.store.read('playback.seek_bar_style'), 'flat');
    expect(_open(tester), isTrue);
    expect(find.text('Stroke'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(h.store.read('playback.seek_bar_style'), 'bars');
  });

  testWidgets('a long press or a second tap brings the preview back to the '
      'top, opens it and takes the focus to its head', (tester) async {
    final handle = tester.ensureSemantics();
    final h = await _pump(tester, size: const Size(400, 640));
    final position = _position(tester);
    await tester.ensureVisible(_card('Bars'));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    await tester.tap(_card('Bars'));
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    expect(_open(tester), isTrue);
    expect(h.store.read('playback.seek_bar_style'), 'bars');
    expect(
      tester.getSemantics(_head).getSemanticsData().flagsCollection.isFocused,
      Tristate.isTrue,
    );
    handle.dispose();
  });

  testWidgets('the preview stays on screen while the options scroll', (
    tester,
  ) async {
    await _opened(tester, SeekBarStyle.squiggle, size: const Size(400, 640));
    final bar = find.byType(SeekDemoBar);
    final position = _position(tester);
    position.jumpTo(0);
    await tester.pumpAndSettle();
    final at = tester.getTopLeft(bar).dy;
    position.jumpTo(250);
    await tester.pumpAndSettle();
    // Held just under the top edge of the list, under the room of the time
    // bubble, not carried off by 250.
    final held = tester.getTopLeft(bar).dy;
    expect(held, lessThan(at));
    expect(held, KSeekTimeBubble.reachOf(tester.element(bar)));
    // Scrolling on does not rebuild it.
    final widget = tester.widget(bar);
    position.jumpTo(260);
    await tester.pump();
    expect(tester.widget(bar), same(widget));
    expect(tester.takeException(), isNull);
  });

  for (final (from, to) in [
    (SeekBarStyle.bars, SeekBarStyle.flat),
    (SeekBarStyle.flat, SeekBarStyle.bars),
  ]) {
    testWidgets('the row of styles does not move when ${from.name} gives way '
        'to ${to.name} with the options open', (tester) async {
      final h = await _opened(tester, from, size: const Size(400, 640));
      final row = find.text('Seek bar style', skipOffstage: false);
      await _middle(tester, row);
      final before = tester.getTopLeft(row).dy;
      final at = _position(tester).pixels;
      await h.container
          .read(seekStyleChoiceProvider.notifier)
          .set(BuiltinSeekStyle(to));
      // The very first frame: no jump that the next one repairs.
      await tester.pump();
      expect(tester.getTopLeft(row).dy, moreOrLessEquals(before, epsilon: 1));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(row).dy, moreOrLessEquals(before, epsilon: 1));
      expect(_position(tester).pixels, isNot(at));
    });
  }

  testWidgets('with no scroll left the row slides to its new place', (
    tester,
  ) async {
    // Tall window: nothing to scroll, so the whole change is visible.
    final h = await _pump(
      tester,
      style: SeekBarStyle.flat,
      size: const Size(400, 3000),
      reduceMotion: false,
      settle: false,
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    await tester.tap(_head);
    await settle();
    final row = find.text('Seek bar style', skipOffstage: false);
    final before = tester.getTopLeft(row).dy;
    await h.container
        .read(seekStyleChoiceProvider.notifier)
        .set(const BuiltinSeekStyle(SeekBarStyle.bars));
    await tester.pump();
    await tester.pump();
    expect(tester.getTopLeft(row).dy, moreOrLessEquals(before, epsilon: 2));
    await settle();
    expect(tester.getTopLeft(row).dy, lessThan(before - 20));
  });

  testWidgets('a track with no waveform: open shows the chosen style over the '
      'sample and says what will play', (tester) async {
    await _pump(
      tester,
      overrides: [
        playerCreatedProvider.overrideWithValue(true),
        nowPlayingProvider.overrideWith(
          (ref) => Stream.value(const NowPlaying(entryId: 7)),
        ),
        waveformProvider.overrideWith(
          (ref) => Stream.value(
            const WaveformView(entryId: 7, status: WaveformStatus.none),
          ),
        ),
      ],
    );
    SeekBarStyle drawn() =>
        tester.widget<SeekDemoBar>(find.byType(SeekDemoBar)).draw!.base;
    const sample =
        'Drawn over a sample waveform. This track has none yet, so playing it '
        'shows ★ Flat bar.';
    expect(drawn(), SeekBarStyle.flat);
    expect(find.text(sample), findsNothing);
    await tester.tap(_head);
    await tester.pumpAndSettle();
    expect(drawn(), SeekBarStyle.bars);
    expect(find.text(sample), findsOneWidget);
    expect(find.textContaining('has no waveform yet'), findsNothing);
  });

  testWidgets('reset shows only while open and changed, resets all', (
    tester,
  ) async {
    final h = await _opened(tester, SeekBarStyle.bars);
    final reset = byIconButton('Reset Bars to default');
    expect(reset, findsNothing);
    await _pick(tester, 'Outline');
    expect(reset, findsOneWidget);
    await _tapHead(tester);
    expect(reset, findsNothing);
    await _tapHead(tester);
    await _reset(tester, 'Bars');
    expect(h.container.read(seekStyleTuningProvider), SeekStyleTuning.empty);
    // Reset asks nothing and closes nothing.
    expect(_open(tester), isTrue);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('reset leaves the options of the other styles alone', (
    tester,
  ) async {
    final h = await _opened(tester, SeekBarStyle.bars);
    await h.container
        .read(seekStyleTuningProvider.notifier)
        .update(
          (t) => t
              .withValue('squiggle', 'motion', 'still')
              .withValue('flat', 'effect', 'sparks')
              .withValue('dots', 'density', 'loose'),
        );
    await _pick(tester, 'Dense');
    await _reset(tester, 'Bars');
    final tuning = h.container.read(seekStyleTuningProvider);
    expect(waveOptionsOf(tuning, SeekBarStyle.bars), WaveSeekOptions.defaults);
    expect(
      squiggleOptionsOf(tuning, SeekBarStyle.squiggle),
      const SquiggleSeekOptions(motion: SquiggleMotion.still),
    );
    expect(
      flatOptionsOf(tuning, SeekBarStyle.flat),
      const FlatSeekOptions(effect: FlatEffect.sparks),
    );
    expect(
      waveOptionsOf(tuning, SeekBarStyle.dots).density,
      WaveDensity.loose,
      reason: 'Chấm keeps its own tuning',
    );
    expect(find.text('Bars set to default.'), findsOneWidget);
  });

  testWidgets('picking the origin value again hides the reset', (tester) async {
    final h = await _opened(tester, SeekBarStyle.bars);
    await _pick(tester, 'Dense');
    expect(byIconButton('Reset Bars to default'), findsOneWidget);
    await _pick(tester, 'Medium');
    expect(byIconButton('Reset Bars to default'), findsNothing);
    expect(h.container.read(seekStyleTuningProvider), SeekStyleTuning.empty);
  });

  testWidgets('Undo puts the exact previous values back', (tester) async {
    final h = await _opened(tester, SeekBarStyle.bars);
    await _pick(tester, 'Dense');
    await _pick(tester, 'Outline');
    final before = h.store.read('playback.seek_bar_tuning');
    await _reset(tester, 'Bars');
    expect(h.container.read(seekStyleTuningProvider), SeekStyleTuning.empty);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(h.store.read('playback.seek_bar_tuning'), before);
  });

  testWidgets('Undo is skipped when the user edited after the reset', (
    tester,
  ) async {
    final h = await _opened(tester, SeekBarStyle.bars);
    await _pick(tester, 'Dense');
    await _reset(tester, 'Bars');
    await _pick(tester, 'Outline');
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(h.store.read('playback.seek_bar_tuning'), {
      'bars': {'rest': 'outline'},
    });
  });

  testWidgets('the flat bar has a Stroke row, the others do not; no ★ switch '
      'and no reset text', (tester) async {
    final h = await _opened(tester, SeekBarStyle.flat);
    for (final label in ['Solid', 'Dots', 'Dashes']) {
      expect(_choice(label), findsOneWidget);
    }
    await _pick(tester, 'Dots');
    expect(h.store.read('playback.seek_bar_tuning'), {
      'flat': {'stroke': 'dots'},
    });
    expect(find.textContaining('Back to default'), findsNothing);
    expect(find.text('Fallback style ★'), findsNothing);
    await tester.ensureVisible(_card('Squiggle'));
    await tester.tap(_card('Squiggle'));
    await tester.pumpAndSettle();
    expect(find.text('Stroke'), findsNothing);
  });

  testWidgets('the preview follows a changed row', (tester) async {
    await _opened(tester, SeekBarStyle.bars);
    KWaveLook look() => tester
        .widget<KWaveformSeekBar>(
          find.descendant(
            of: find.byType(SeekDemoBar),
            matching: find.byType(KWaveformSeekBar),
          ),
        )
        .look;
    expect(look().density, KWaveDensity.mid);
    await _pick(tester, 'Dense');
    expect(look().density, KWaveDensity.dense);
  });

  testWidgets('one line at 400, under the name at 320, all rows alike', (
    tester,
  ) async {
    bool inline() {
      final shapes = tester
          .widgetList<KSegmentedRow<Object?>>(
            find.byWidgetPredicate(
              (w) => w is KSegmentedRow && w.inline != null,
            ),
          )
          .map((r) => r.inline)
          .toSet();
      expect(shapes, hasLength(1));
      return shapes.single!;
    }

    await _opened(tester, SeekBarStyle.flat);
    expect(inline(), isTrue);
    tester.view.physicalSize = const Size(320, 1500);
    await tester.pumpAndSettle();
    expect(inline(), isFalse);
    expect(tester.takeException(), isNull);
  });

  for (final style in SeekBarStyle.values) {
    testWidgets('${style.name} at 320 and 200 % text does not overflow, its '
        'last row is reachable', (tester) async {
      await _opened(tester, style, size: const Size(320, 640), textScale: 2);
      final position = _position(tester);
      for (var at = 0.0; at < position.maxScrollExtent; at += 300) {
        position.jumpTo(at);
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      final last = find
          .descendant(
            of: find.byType(SeekTuneSection, skipOffstage: false),
            matching: find.byWidgetPredicate(
              (w) => w is KSegmentedRow,
              skipOffstage: false,
            ),
            skipOffstage: false,
          )
          .last;
      // ensureVisible would scroll short, by the height of the held preview.
      final target = position.pixels + tester.getRect(last).bottom - 640;
      expect(target, lessThanOrEqualTo(position.maxScrollExtent));
      position.jumpTo(target);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(last).bottom,
        greaterThan(tester.getRect(find.byType(SeekDemoBar)).bottom),
      );
    });
  }

  for (final scale in [1.0, 2.0]) {
    for (final inset in [0.0, 40.0]) {
      testWidgets('the time bubble of the held preview is whole at '
          '$scale text, top inset $inset', (tester) async {
        // As the phone shell: the pages, and their overlay, inside a SafeArea
        // that cuts what is painted above it.
        tester.view.padding = FakeViewPadding(top: inset);
        await _opened(
          tester,
          SeekBarStyle.squiggle,
          size: const Size(400, 640),
          textScale: scale,
          shellWrap: (child) => SafeArea(child: child),
        );
        _position(tester).jumpTo(250);
        await tester.pumpAndSettle();
        final bar = tester.getRect(find.byType(SeekDemoBar));
        final gesture = await tester.startGesture(
          Offset(bar.center.dx, bar.top + seekBandHeight / 2),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        final bubble = find.ancestor(
          of: find.textContaining(RegExp(r'^\d:\d\d$')),
          matching: find.byWidgetPredicate(
            (w) => w is DecoratedBox && w.decoration is ShapeDecoration,
          ),
        );
        expect(bubble, findsOneWidget);
        expect(
          tester.getTopLeft(bubble).dy,
          greaterThanOrEqualTo(inset - 0.01),
        );
        await gesture.up();
        await tester.pumpAndSettle();
      });
    }
  }

  for (final size in [
    const Size(400, 640),
    const Size(800, 393),
    const Size(1400, 420),
  ]) {
    testWidgets('Tab goes through every option, both ways, none hidden, at '
        '$size', (tester) async {
      final semantics = tester.ensureSemantics();
      await _opened(tester, SeekBarStyle.flat, size: size);
      String label() {
        final found = find.semantics
            .byPredicate(
              (n) =>
                  n.getSemanticsData().flagsCollection.isFocused ==
                  Tristate.isTrue,
              describeMatch: (_) => 'focused node',
            )
            .evaluate();
        return found.isEmpty
            ? ''
            : found.first.getSemanticsData().label.split('\n').first;
      }

      bool inBlock() {
        final context = FocusManager.instance.primaryFocus?.context;
        return context != null &&
            context.findAncestorWidgetOfExactType<SeekTuneSection>() != null;
      }

      // Walks from the focused item until the focus leaves the block.
      Future<List<String>> walk({required bool back}) async {
        final seen = <String>[];
        while (inBlock() && seen.length < 40) {
          final rect = FocusManager.instance.primaryFocus!.rect;
          final held = tester.getRect(find.byType(SeekDemoBar)).bottom;
          expect(rect.top, greaterThanOrEqualTo(held), reason: label());
          expect(rect.bottom, lessThanOrEqualTo(size.height), reason: label());
          seen.add(label());
          if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pumpAndSettle();
        }
        return seen;
      }

      for (var i = 0; i < 40 && !inBlock(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      final forward = await walk(back: false);
      // Head, then 3 + 2 + 3 + 4 choices.
      expect(forward.first, 'Customise Flat bar');
      expect(forward, containsAll(['Thin', 'None', 'Comet']));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(await walk(back: true), forward.reversed.toList());
      final options = tester
          .widgetList<KSegmentedRow<Object?>>(
            find.byWidgetPredicate((w) => w is KSegmentedRow),
          )
          .where((r) => r.inline != null)
          .fold(0, (sum, r) => sum + r.segments.length);
      expect(forward.length, options + 1);
      semantics.dispose();
    });
  }

  testWidgets('keyboard: the head, then reset, then the rows', (tester) async {
    final semantics = tester.ensureSemantics();
    await _opened(tester, SeekBarStyle.squiggle, size: const Size(1400, 1500));
    await _pick(tester, 'Still');
    final focused = find.semantics.byPredicate(
      (n) => n.getSemanticsData().flagsCollection.isFocused == Tristate.isTrue,
      describeMatch: (_) => 'focused node',
    );
    String label() => focused.evaluate().isEmpty
        ? ''
        : focused.evaluate().first.getSemanticsData().label.split('\n').first;
    final order = <String>[];
    for (var i = 0; i < 200; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final l = label();
      if (l.isNotEmpty && (order.isEmpty || order.last != l)) order.add(l);
      if (l == 'Still') break;
    }
    final head = order.indexOf('Customise Squiggle');
    expect(head, isNonNegative);
    expect(order[head + 1], 'Reset Squiggle to default');
    expect(order[head + 2], 'Low');
    semantics.dispose();
  });
}
