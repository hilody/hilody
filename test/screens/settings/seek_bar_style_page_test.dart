import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/domain/waveform.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/playback/ui/seek_bar_look.dart' show seekColoursOf;
import 'package:hilody/src/screens/plugins/plugin_paths.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_preview_card.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_preview_clock.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_previews.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart'
    show IconButton, MaterialApp, Scaffold, Theme;

import '../../playback/support/seek_style_fixtures.dart';
import '../../support/icon_button_finders.dart';
import '../../support/memory_settings_store.dart';
import '../plugins/support/plugin_fixtures.dart';
import 'support/settings_host.dart';

/// The preview card labelled [label] that reports itself selected.
Finder _selected(String label) => find.byWidgetPredicate(
  (w) =>
      w is Semantics &&
      w.properties.label == label &&
      w.properties.selected == true,
  description: 'selected "$label"',
);

/// The semantics node labelled [label] that reports itself selected (a picker
/// icon row). Needs semantics enabled.
SemanticsFinder _semSelected(String label) =>
    find.semantics.byPredicate((node) {
      final data = node.getSemanticsData();
      return data.label.split('\n').contains(label) &&
          data.flagsCollection.isSelected == Tristate.isTrue;
    }, describeMatch: (_) => 'selected "$label"');

bool _isHelpButton(Widget w) => w is KHelpIcon;

const _names = {
  'bars': 'Bars',
  'dots': 'Dots',
  'line': 'Line',
  'mirror': 'Mirror',
  'squiggle': 'Squiggle',
  'strands': 'Strands',
  'flat': 'Flat bar',
};

void main() {
  for (final (name, size) in [
    ('mobile', const Size(400, 900)),
    ('desktop', const Size(1400, 900)),
  ]) {
    group(name, () {
      testWidgets('six cards, bars chosen by default, no caption line', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: size,
          reduceMotion: true,
        );
        expect(
          find.text('Used in Now Playing and the lyrics screen.'),
          findsNothing,
        );
        for (final label in _names.values) {
          expect(find.text(label), findsOneWidget);
        }
        expect(_selected('Bars'), findsOneWidget);
        for (final label in _names.values.skip(1)) {
          expect(_selected(label), findsNothing);
        }
        semantics.dispose();
      });

      testWidgets('choosing each card writes playback.seek_bar_style', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final h = await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          size: size,
          reduceMotion: true,
        );
        // Bars is chosen first: tapping it again opens its options, so it goes last.
        final order = [..._names.entries.skip(1), _names.entries.first];
        for (final MapEntry(key: stored, value: label) in order) {
          // The page is a lazy list: items built while scrolling change its
          // estimated extent, so the first scroll can land short. Scroll
          // again once the new extent is laid out.
          await tester.ensureVisible(find.text(label));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text(label));
          await tester.pumpAndSettle();
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
          expect(h.store.read('playback.seek_bar_style'), stored);
          expect(_selected(label), findsOneWidget);
        }
        semantics.dispose();
      });

      testWidgets(
        'long-pressing an unselected card opens its customise sheet without switching style',
        (tester) async {
          final h = await pumpSettings(
            tester,
            location: SettingsPaths.seekBar,
            size: size,
            reduceMotion: true,
          );
          await tester.ensureVisible(find.text('Strands'));
          await tester.pumpAndSettle();
          await tester.longPress(find.text('Strands'));
          await tester.pumpAndSettle();
          expect(find.text('Customise · Strands'), findsOneWidget);
          expect(h.store.read('playback.seek_bar_style'), isNull);
        },
      );
    });
  }

  testWidgets('a style stored before the split shows bars, unchanged', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      reduceMotion: true,
    );
    await h.store.write('playback.seek_bar_style', 'waveform');
    await tester.pumpAndSettle();
    expect(_selected('Bars'), findsOneWidget);
    expect(h.store.read('playback.seek_bar_style'), 'waveform');
    semantics.dispose();
  });

  testWidgets('an unknown stored style shows bars', (tester) async {
    final semantics = tester.ensureSemantics();
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      reduceMotion: true,
    );
    await h.store.write('playback.seek_bar_style', 'sparkle');
    await tester.pumpAndSettle();
    expect(_selected('Bars'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('header back goes to Appearance when opened directly', (
    tester,
  ) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      reduceMotion: true,
    );
    await tester.tap(byIconButton('Back'));
    await tester.pumpAndSettle();
    expect(
      h.router.routerDelegate.currentConfiguration.last.matchedLocation,
      SettingsPaths.appearance,
    );
  });

  testWidgets('empty plugin group; one ⓘ, after the Style title only', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      reduceMotion: true,
      // The real list never leaves loading under the quiet plugin overrides.
      overrides: [FakeInstalledSeekStyles(const []).asOverride],
    );
    expect(find.text('Seek bar style'), findsOneWidget);
    expect(find.text('Built-in'), findsOneWidget);
    expect(find.text('From plugins'), findsOneWidget);
    expect(find.text('No seek bar styles from plugins yet.'), findsOneWidget);
    expect(find.text('Open the plugin store'), findsOneWidget);
    expect(byIconButton('About Seek bar style'), findsOneWidget);
    expect(find.byWidgetPredicate(_isHelpButton), findsOneWidget);
    expect(
      find.text('Tap or drag to try seeking · drag up to cancel'),
      findsOneWidget,
    );
  });

  testWidgets('the preview starts paused under reduced motion; its button '
      'toggles it', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      reduceMotion: true,
    );
    expect(_playPause('Play'), findsOneWidget);
    expect(_playPause('Pause'), findsNothing);
    await tester.tap(_playPause('Play'));
    await tester.pump();
    final clock = tester.widget<SeekDemoBar>(find.byType(SeekDemoBar)).clock;
    final at = clock.position;
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_playPause('Pause'), findsOneWidget);
    expect(clock.position, greaterThan(at));
    await tester.tap(_playPause('Pause'));
    await tester.pump();
    expect(_playPause('Play'), findsOneWidget);
  });

  testWidgets('the preview seeks its own clock and no player', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      reduceMotion: true,
    );
    final clock = tester.widget<SeekDemoBar>(find.byType(SeekDemoBar)).clock;
    final start = clock.position;
    await tester.tapAt(tester.getCenter(find.byType(SeekDemoBar)));
    await tester.pump();
    expect(clock.position, isNot(start));
  });

  group('fallback star and row', () {
    const rowTitle = 'While a track has no waveform';

    List<KSeekStyleCard> cards(WidgetTester tester) =>
        tester.widgetList<KSeekStyleCard>(find.byType(KSeekStyleCard)).toList();

    testWidgets('one passive ★ on Flat bar, nothing on a card toggles it', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        size: const Size(400, 1400),
      );
      expect(
        [
          for (final c in cards(tester))
            if (c.fallback) c.title,
        ],
        ['Flat bar'],
      );
      expect(
        find.descendant(
          of: find.byType(KSeekStyleCard),
          matching: find.byType(KIconButton),
        ),
        findsNothing,
      );
      expect(find.text('Use ★ Flat bar'), findsOneWidget);
    });

    testWidgets('the row opens a picker that moves ★ and keeps the style', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final h = await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        size: const Size(400, 1400),
      );
      await tester.ensureVisible(find.text(rowTitle));
      await tester.tap(find.text(rowTitle));
      await tester.pumpAndSettle();
      expect(find.text('Fallback style ★'), findsOneWidget);
      expect(
        find.textContaining('While a track has no waveform, wave styles'),
        findsOneWidget,
      );
      expect(find.text('No waveform needed'), findsNWidgets(3));
      // Chosen row: state through semantics, and no tick mark at all.
      expect(_semSelected('Flat bar'), findsOneWidget);
      expect(_semSelected('Squiggle'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SelectionRow),
          matching: find.byType(KCheckMark),
        ),
        findsNothing,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(SelectionRow),
          matching: find.text('Squiggle'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fallback style ★'), findsNothing, reason: 'closed');
      expect(h.store.read('playback.seek_bar_fallback'), 'squiggle');
      expect(h.store.read('playback.seek_bar_style'), isNull);
      expect(
        [
          for (final c in cards(tester))
            if (c.fallback) c.title,
        ],
        ['Squiggle'],
      );
      expect(_selected('Bars'), findsOneWidget);
      expect(find.text('Use ★ Squiggle'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('choosing the value already stored writes nothing', (
      tester,
    ) async {
      final h = await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        size: const Size(400, 1400),
      );
      await tester.ensureVisible(find.text(rowTitle));
      await tester.tap(find.text(rowTitle));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(SelectionRow),
          matching: find.text('Flat bar'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fallback style ★'), findsNothing);
      expect(h.store.read('playback.seek_bar_fallback'), isNull);
    });

    testWidgets('the shown value is marked, the stored one is compared on '
        'write', (tester) async {
      final semantics = tester.ensureSemantics();
      // Stored: Flat bar (default). Shown: Squiggle (a fake resolver).
      final h = await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        size: const Size(400, 1400),
        overrides: [
          resolvedSeekStyleProvider.overrideWithValue(
            resolveSeekStyle(
              const BuiltinSeekStyle(SeekBarStyle.bars),
              const BuiltinFallback(SeekBarFallback.squiggle),
              const {},
            ),
          ),
        ],
      );
      expect(
        [
          for (final c in cards(tester))
            if (c.fallback) c.title,
        ],
        ['Squiggle'],
      );
      expect(find.text('Use ★ Squiggle'), findsOneWidget);
      await tester.ensureVisible(find.text(rowTitle));
      await tester.tap(find.text(rowTitle));
      await tester.pumpAndSettle();
      expect(_semSelected('Squiggle'), findsOneWidget);
      // The shown row is chosen again: it differs from what is stored.
      await tester.tap(
        find.descendant(
          of: find.byType(SelectionRow),
          matching: find.text('Squiggle'),
        ),
      );
      await tester.pumpAndSettle();
      expect(h.store.read('playback.seek_bar_fallback'), 'squiggle');
      semantics.dispose();
    });
  });

  group('customise', () {
    testWidgets('only the chosen card carries the ⚙ and there is no button', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        size: const Size(400, 1400),
      );
      List<String> chosen() => [
        for (final c in tester.widgetList<KSeekStyleCard>(
          find.byType(KSeekStyleCard),
        ))
          if (c.selected) c.title,
      ];
      expect(chosen(), ['Bars']);
      expect(
        find.descendant(
          of: find.byType(KSeekStyleCard),
          matching: find.text('Customise'),
        ),
        findsNothing,
        reason: 'the cards carry only the mark; the button is under Xem trước',
      );
      await tester.tap(find.text('Dots'));
      await tester.pumpAndSettle();
      expect(chosen(), ['Dots']);
    });

    testWidgets('tapping the chosen card again opens its sheet', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        size: const Size(400, 1400),
      );
      await tester.tap(find.text('Flat bar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Customise ·'), findsNothing);
      await tester.tap(find.text('Flat bar'));
      await tester.pumpAndSettle();
      expect(find.text('Customise · Flat bar'), findsOneWidget);
      expect(find.text('Effect while playing'), findsOneWidget);
    });

    testWidgets('the chosen card is spoken as in use and customisable', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        size: const Size(400, 1400),
      );
      final card = find.byWidgetPredicate(
        (w) => w is KSeekStyleCard && w.title == 'Bars',
      );
      expect(
        tester.getSemantics(card).hint,
        startsWith('Bars, in use. Tap to customise'),
      );
      semantics.dispose();
    });
  });

  testWidgets('only the chosen card animates', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      reduceMotion: true,
      size: const Size(400, 1400),
    );
    await tester.tap(find.text('Squiggle'));
    await tester.pumpAndSettle();
    await tester.tap(_playPause('Play'));
    await tester.pump();
    final animating = [
      for (final p in tester.widgetList<SeekStylePreview>(
        find.byType(SeekStylePreview),
      ))
        if (p.animate) p.style,
    ];
    expect(animating, [SeekBarStyle.squiggle]);
    // A card that is not chosen draws the still frame whatever the clock does.
    final bars = tester.widgetList<KSquiggleSeekBar>(
      find.descendant(
        of: find.byType(KSeekStyleCard),
        matching: find.byType(KSquiggleSeekBar),
      ),
    );
    expect(bars.map((b) => b.playing), [true]);
  });

  testWidgets('the header store icon opens the plugin store for seek bars', (
    tester,
  ) async {
    final h = await pumpPlugins(
      tester,
      StoreFixture(),
      location: SettingsPaths.seekBar,
      reduceMotion: true,
    );
    await tester.tap(byIconButton('Find seek bar styles in the Plugin store'));
    await tester.pumpAndSettle();
    // Pushed on top of the page, with the seek bar filter in the query.
    final pushed =
        h.router.routerDelegate.currentConfiguration.last
            as ImperativeRouteMatch;
    expect(pushed.matches.uri.toString(), PluginPaths.storeForKind('seekbar'));
  });

  testWidgets('desktop: Tab goes header store, cards in order, then the row', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      size: const Size(1400, 1000),
      reduceMotion: true,
    );
    final semantics = tester.ensureSemantics();
    final focused = find.semantics.byPredicate(
      (node) =>
          node.getSemanticsData().flagsCollection.isFocused == Tristate.isTrue,
      describeMatch: (_) => 'focused node',
    );
    const tags = {
      'Find seek bar styles': 'store',
      'Bars': 'bars',
      'Dots': 'dots',
      'Squiggle': 'squiggle',
      'Flat bar': 'flat',
      'While a track': 'row',
    };
    final order = <String>[];
    for (var i = 0; i < 80 && !order.contains('row'); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      for (final node in focused.evaluate()) {
        final label = node.getSemanticsData().label;
        for (final e in tags.entries) {
          if (label.contains(e.key) &&
              (order.isEmpty || order.last != e.value)) {
            order.add(e.value);
          }
        }
      }
    }
    semantics.dispose();
    expect(order, ['store', 'bars', 'dots', 'squiggle', 'flat', 'row']);
  });

  testWidgets('a stored custom colour reaches the cards, the preview and '
      'the sheet preview', (tester) async {
    final store = MemorySettingsStore();
    await store.write(
      'playback.seek_bar_paint',
      const SeekPaint(
        mode: SeekPaintMode.gradient,
        a: SeekBoxCustom(0xFFE53935),
        b: SeekBoxCustom(0xFF3949AB),
      ).toJson(),
    );
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      size: const Size(1400, 3200),
      reduceMotion: true,
      store: store,
    );
    final scheme = Theme.of(tester.element(find.byType(SeekPreviewCard)))
        .colorScheme;
    final want = seekColoursOf(
      const SeekPaint(
        mode: SeekPaintMode.gradient,
        a: SeekBoxCustom(0xFFE53935),
        b: SeekBoxCustom(0xFF3949AB),
      ),
      scheme,
    )!;
    final cards = tester.widgetList<SeekStylePreview>(
      find.byType(SeekStylePreview),
    );
    expect(cards, hasLength(7));
    for (final card in cards) {
      expect(card.colors, want);
      expect(card.paint.mode, SeekPaintMode.gradient);
    }
    KSeekColors? lookOf(Finder within) => tester
        .widget<KWaveformSeekBar>(
          find.descendant(of: within, matching: find.byType(KWaveformSeekBar)),
        )
        .look
        .colors;
    expect(lookOf(find.byType(SeekPreviewCard)), want);
    await tester.tap(find.text('Bars'));
    await tester.pumpAndSettle();
    expect(lookOf(find.byType(KCustomiseSheetFrame)), want);
  });

  group('Xem trước footer and notices', () {
    List<Override> playing(WaveformView? view) => [
      nowPlayingProvider.overrideWith(
        (ref) => Stream.value(const NowPlaying(entryId: 7)),
      ),
      if (view != null)
        waveformProvider.overrideWith((ref) => Stream.value(view)),
    ];

    Finder noWaveNotice() => find.textContaining('has no waveform yet');
    Finder motionNotice() => find.textContaining('Reduce motion is on');
    SeekBarStyle drawn(WidgetTester tester) {
      final bar = tester.widget<SeekDemoBar>(
        find
            .descendant(
              of: find.byType(SeekPreviewCard),
              matching: find.byType(SeekDemoBar),
            )
            .first,
      );
      return bar.style ?? bar.draw!.base;
    }

    testWidgets('names the style in use and its button opens that sheet', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        size: const Size(400, 1500),
        reduceMotion: true,
        scaffold: true,
      );
      expect(find.text('In use: Bars'), findsOneWidget);
      expect(find.text('Customise · Bars'), findsNothing);
      await tester.tap(find.text('Customise'));
      await tester.pumpAndSettle();
      expect(find.text('Customise · Bars'), findsOneWidget);
      await tester.tap(byIconButton('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dots'));
      await tester.pumpAndSettle();
      expect(find.text('In use: Dots'), findsOneWidget);
      await tester.tap(find.text('Customise'));
      await tester.pumpAndSettle();
      expect(find.text('Customise · Dots'), findsOneWidget);
    });

    testWidgets('reduce motion shows its notice', (tester) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
      );
      expect(motionNotice(), findsOneWidget);
    });

    testWidgets('nothing playing: the sample, no notice', (tester) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
      );
      expect(drawn(tester), SeekBarStyle.bars);
      expect(noWaveNotice(), findsNothing);
    });

    testWidgets('a track with a waveform: no notice, the chosen style', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        overrides: playing(
          WaveformView(
            entryId: 7,
            status: WaveformStatus.ready,
            levels: Uint8List.fromList([1, 2, 3]),
          ),
        ),
      );
      expect(drawn(tester), SeekBarStyle.bars);
      expect(noWaveNotice(), findsNothing);
    });

    for (final (name, view) in const [
      (
        'still being computed',
        WaveformView(entryId: 7, status: WaveformStatus.computing),
      ),
      (
        'of another track',
        WaveformView(entryId: 3, status: WaveformStatus.none),
      ),
    ]) {
      testWidgets('a waveform $name: no notice, the chosen style', (
        tester,
      ) async {
        await pumpSettings(
          tester,
          location: SettingsPaths.seekBar,
          reduceMotion: true,
          overrides: playing(view),
        );
        expect(drawn(tester), SeekBarStyle.bars);
        expect(noWaveNotice(), findsNothing);
      });
    }

    testWidgets('a settled "no waveform" draws the ★ style and says so', (
      tester,
    ) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        overrides: playing(
          const WaveformView(entryId: 7, status: WaveformStatus.none),
        ),
      );
      expect(drawn(tester), SeekBarStyle.flat);
      expect(
        find.text(
          'This track has no waveform yet, so the fallback style ★ Flat bar '
          'is shown. Bars will show on a track with a waveform.',
        ),
        findsOneWidget,
      );
      // The footer still names the chosen style.
      expect(find.text('In use: Bars'), findsOneWidget);
    });

    testWidgets('the squiggle that follows the music is never replaced', (
      tester,
    ) async {
      final store = MemorySettingsStore();
      await store.write('playback.seek_bar_style', SeekBarStyle.squiggle.name);
      await store.write('playback.seek_bar_tuning', {
        'squiggle': {'motion': 'music'},
      });
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        store: store,
        overrides: playing(
          const WaveformView(entryId: 7, status: WaveformStatus.none),
        ),
      );
      expect(drawn(tester), SeekBarStyle.squiggle);
      expect(noWaveNotice(), findsNothing);
    });

    testWidgets('a style that needs no waveform has no such notice', (
      tester,
    ) async {
      final store = MemorySettingsStore();
      await store.write('playback.seek_bar_style', SeekBarStyle.flat.name);
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        reduceMotion: true,
        store: store,
        overrides: playing(
          const WaveformView(entryId: 7, status: WaveformStatus.none),
        ),
      );
      expect(drawn(tester), SeekBarStyle.flat);
      expect(noWaveNotice(), findsNothing);
    });
  });

  testWidgets('desktop content is 760 wide here and 720 on other pages', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      size: const Size(1600, 1000),
      reduceMotion: true,
    );
    final seek = tester.getSize(find.byType(PageHeader)).width;
    await pumpSettings(
      tester,
      location: SettingsPaths.appearance,
      size: const Size(1600, 1000),
      reduceMotion: true,
    );
    final other = tester.getSize(find.byType(PageHeader)).width;
    expect(seek - other, KLayout.settingsWide - KLayout.settings);
    expect(KLayout.settings, 720);
    expect(KLayout.settingsWide, 760);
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
      // Run post-frame callbacks from SeekScrubReporter.dispose().
      await tester.pump();

      expect(tester.takeException(), isNull);
      await gesture.up();
      await gesture.removePointer();
    },
  );
}

/// The filled play / pause button of the preview block, by its tooltip.
Finder _playPause(String tooltip) => find.byWidgetPredicate(
  (w) => w is IconButton && w.tooltip == tooltip,
  description: 'IconButton "$tooltip"',
);
