import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/playback/domain/waveform.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/platform/domain/system_accent.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/platform/state/system_accent_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_colour_section.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_system_accent.dart';
import '../../support/icon_button_finders.dart';
import '../../support/memory_settings_store.dart';
import 'support/settings_host.dart';

const _key = 'playback.seek_bar_paint';
const _red = SeekBoxCustom(0xFFE53935);
const _blue = SeekBoxCustom(0xFF3949AB);
const _resetTip = 'Reset colour: App colour · One colour';

/// One call of the fake colour dialog.
class _Call {
  _Call({
    required this.title,
    required this.initial,
    required this.appColor,
    required this.followsApp,
    required this.wallpaperColor,
    required this.toned,
  });

  final String title;
  final Color initial;
  final Color? appColor;
  final bool followsApp;
  final Color? wallpaperColor;
  final Color Function(Color)? toned;
}

/// A colour dialog that records how it was opened and answers [answer].
class _FakePicker {
  _FakePicker(this.answer);

  KColorChoice? answer;
  final calls = <_Call>[];

  Future<KColorChoice?> call(
    BuildContext context, {
    required String title,
    required Color initial,
    Color? appColor,
    bool followsApp = false,
    List<Color> suggestions = const [],
    Color? wallpaperColor,
    Color Function(Color)? toned,
    required KColorPickerLabels labels,
  }) async {
    calls.add(
      _Call(
        title: title,
        initial: initial,
        appColor: appColor,
        followsApp: followsApp,
        wallpaperColor: wallpaperColor,
        toned: toned,
      ),
    );
    return answer;
  }
}

/// Pumps only the section on a window with a [Scaffold] (snack bars).
Future<MemorySettingsStore> _pumpSection(
  WidgetTester tester, {
  SeekColourPicker? picker,
  Map<String, Object?> stored = const {},
  double textScale = 1,
  Brightness brightness = Brightness.light,
  List<Override> overrides = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 900);
  addTearDown(tester.view.reset);
  final store = MemorySettingsStore();
  for (final e in stored.entries) {
    await store.write(e.key, e.value);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [settingsStoreProvider.overrideWithValue(store), ...overrides],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SeekBarColourSection(
              pickColour: picker ?? _FakePicker(null).call,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

Map<String, Object?> _paint(
  String mode, {
  String a = 'app',
  String b = 'app',
}) => {'mode': mode, 'a': a, 'b': b};

Finder _box(String label) => find.bySemanticsLabel(RegExp('^$label, '));

Future<void> _tapBox(WidgetTester tester, String label) async {
  await tester.tap(_box(label));
  await tester.pumpAndSettle();
}

Finder _resetButton() => byIconButton(_resetTip);

void main() {
  group('states', () {
    testWidgets('defaults: one box on the app colour, no reset, no note', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpSection(tester);
      expect(find.text('Fill style'), findsOneWidget);
      for (final label in ['One colour', 'Gradient', 'By height']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(_box('Colour'), findsOneWidget);
      expect(find.text('App colour · From cover art'), findsOneWidget);
      expect(_box('Start'), findsNothing);
      expect(_resetButton(), findsNothing);
      expect(find.textContaining('Your colour is made'), findsNothing);
      semantics.dispose();
    });

    testWidgets('the boxes follow the fill style: one, Start/End, Low/High', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final store = await _pumpSection(tester);
      await tester.tap(find.text('Gradient'));
      await tester.pumpAndSettle();
      expect(store.read(_key), containsPair('mode', 'gradient'));
      expect(_box('Start'), findsOneWidget);
      expect(_box('End'), findsOneWidget);
      expect(_box('Colour'), findsNothing);
      await tester.tap(find.text('By height'));
      await tester.pumpAndSettle();
      expect(_box('Low'), findsOneWidget);
      expect(_box('High'), findsOneWidget);
      expect(
        find.text('Low bars take the low colour, tall bars the high colour.'),
        findsOneWidget,
      );
      await tester.tap(find.text('One colour'));
      await tester.pumpAndSettle();
      expect(_box('Colour'), findsOneWidget);
      expect(_box('Low'), findsNothing);
      semantics.dispose();
    });

    testWidgets('a picked colour shows its code and the toned dot', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpSection(tester, stored: {_key: _paint('solid', a: '#E53935')});
      expect(find.text('#E53935'), findsOneWidget);
      final field = tester.widget<KColorField>(find.byType(KColorField));
      expect(field.value, const KColorChoice.custom(Color(0xFFE53935)));
      expect(
        field.shown,
        seekToneOf(const Color(0xFFE53935), Brightness.light),
      );
      semantics.dispose();
    });

    testWidgets('200 % text stacks the two boxes', (tester) async {
      await _pumpSection(
        tester,
        stored: {_key: _paint('gradient')},
        textScale: 2,
      );
      final first = tester.getRect(find.byType(KColorField).first);
      final second = tester.getRect(find.byType(KColorField).last);
      expect(second.top, greaterThanOrEqualTo(first.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('two boxes in a row are equally tall when one line wraps', (
      tester,
    ) async {
      // Box A is a short code, box B the longer app source line.
      await _pumpSection(
        tester,
        stored: {_key: _paint('gradient', a: '#E53935')},
        textScale: 1.5,
      );
      final first = tester.getSize(find.byType(KColorField).first);
      final second = tester.getSize(find.byType(KColorField).last);
      expect(first.height, second.height);
    });

    testWidgets('side by side below 200 % text', (tester) async {
      await _pumpSection(tester, stored: {_key: _paint('gradient')});
      final first = tester.getRect(find.byType(KColorField).first);
      final second = tester.getRect(find.byType(KColorField).last);
      expect(second.left, greaterThan(first.right));
      expect((second.top - first.top).abs(), lessThan(1));
    });
  });

  group('reset', () {
    testWidgets('shows after any change, a hidden box B included', (
      tester,
    ) async {
      await _pumpSection(tester, stored: {_key: _paint('solid', b: '#3949AB')});
      // B is not on screen in One colour, yet the paint is not the default.
      expect(find.byType(KColorField), findsOneWidget);
      expect(_resetButton(), findsOneWidget);
    });

    testWidgets('shows for another fill style alone', (tester) async {
      await _pumpSection(tester, stored: {_key: _paint('height')});
      expect(_resetButton(), findsOneWidget);
    });

    testWidgets('keeps the heading row height while it comes and goes', (
      tester,
    ) async {
      final store = await _pumpSection(tester);
      double height() => tester
          .getSize(
            find
                .ancestor(
                  of: find.text('Colour').first,
                  matching: find.byType(Row),
                )
                .first,
          )
          .height;
      final hidden = height();
      await tester.tap(find.text('Gradient'));
      await tester.pumpAndSettle();
      expect(_resetButton(), findsOneWidget);
      expect(height(), hidden);
      expect(store.read(_key), isNotNull);
    });

    testWidgets('writes the defaults and Undo brings the exact paint back', (
      tester,
    ) async {
      final stored = _paint('gradient', a: '#E53935', b: '#3949AB');
      final store = await _pumpSection(tester, stored: {_key: stored});
      await tester.tap(_resetButton());
      await tester.pumpAndSettle();
      expect(store.read(_key), _paint('solid'));
      expect(_resetButton(), findsNothing);
      expect(find.text('Colour reset.'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(store.read(_key), stored);
      expect(_box('Start'), findsOneWidget);
      expect(find.text('#E53935'), findsOneWidget);
      expect(find.text('#3949AB'), findsOneWidget);
    });
  });

  group('late answers', () {
    testWidgets('Undo does nothing after a later change', (tester) async {
      final store = await _pumpSection(
        tester,
        stored: {_key: _paint('gradient', a: '#E53935')},
      );
      await tester.tap(_resetButton());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gradient'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(store.read(_key), _paint('gradient'));
    });

    testWidgets('a dialog answer after the page is gone writes nothing', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final pending = Completer<KColorChoice?>();
      final store = await _pumpSection(
        tester,
        picker: (
          context, {
          required title,
          required initial,
          appColor,
          followsApp = false,
          suggestions = const [],
          wallpaperColor,
          toned,
          required labels,
        }) => pending.future,
      );
      await tester.tap(_box('Colour'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      pending.complete(KColorChoice.custom(Color(_red.argb)));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(store.read(_key), isNull);
      semantics.dispose();
    });
  });

  for (final (kind, line) in [
    ('wallpaper', 'App colour · From device wallpaper'),
    ('custom', 'App colour · Custom'),
  ]) {
    testWidgets('a box on the app colour names its source: $kind', (
      tester,
    ) async {
      await _pumpSection(
        tester,
        stored: {
          'app.color_source': {'kind': kind},
        },
      );
      expect(find.text(line), findsOneWidget);
    });
  }

  group('colour dialog', () {
    for (final (name, accent, colour) in [
      ('given', SystemAccentAvailable(0xFF4F7FC4), const Color(0xFF4F7FC4)),
      (
        'none',
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.unsupported,
        ),
        null,
      ),
    ]) {
      testWidgets('the wallpaper colour is suggested: $name', (tester) async {
        final semantics = tester.ensureSemantics();
        final source = FakeSystemAccent(accent);
        addTearDown(source.dispose);
        final picker = _FakePicker(null);
        await _pumpSection(
          tester,
          picker: picker.call,
          // A colour stored by an earlier launch is not offered.
          stored: {'app.wallpaperSeed': 0xFF112233},
          overrides: [systemAccentSourceProvider.overrideWithValue(source)],
        );
        await _tapBox(tester, 'Colour');
        expect(picker.calls.single.wallpaperColor, colour);
        semantics.dispose();
      });
    }

    testWidgets('opens on the app colour with the app tile chosen', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final picker = _FakePicker(null);
      await _pumpSection(
        tester,
        picker: picker.call,
        stored: {_key: _paint('gradient')},
      );
      await _tapBox(tester, 'End');
      final scheme = Theme.of(tester.element(find.byType(KColorField).first))
          .colorScheme;
      final call = picker.calls.single;
      expect(call.title, 'End colour');
      expect(call.followsApp, isTrue);
      expect(call.appColor, scheme.tertiary);
      expect(call.initial, scheme.tertiary);
      semantics.dispose();
    });

    testWidgets('titles and app colours follow the fill style', (tester) async {
      final semantics = tester.ensureSemantics();
      final picker = _FakePicker(null);
      await _pumpSection(
        tester,
        picker: picker.call,
        stored: {_key: _paint('height')},
      );
      final scheme = Theme.of(tester.element(find.byType(KColorField).first))
          .colorScheme;
      await _tapBox(tester, 'Low');
      await _tapBox(tester, 'High');
      expect(picker.calls.map((c) => c.title), ['Low colour', 'High colour']);
      expect(picker.calls.map((c) => c.appColor), [
        scheme.tertiary,
        scheme.primary,
      ]);
      semantics.dispose();
    });

    testWidgets('a picked colour reopens as picked, toned for the dot', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final picker = _FakePicker(null);
      await _pumpSection(
        tester,
        picker: picker.call,
        stored: {_key: _paint('solid', a: '#E53935')},
      );
      await _tapBox(tester, 'Colour');
      final call = picker.calls.single;
      expect(call.followsApp, isFalse);
      expect(call.initial, const Color(0xFFE53935));
      expect(
        call.toned!(const Color(0xFFE53935)),
        seekToneOf(const Color(0xFFE53935), Brightness.light),
      );
      semantics.dispose();
    });

    testWidgets('boxes are independent: A custom, B stays on the app', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final picker = _FakePicker(KColorChoice.custom(Color(_red.argb)));
      final store = await _pumpSection(
        tester,
        picker: picker.call,
        stored: {_key: _paint('gradient')},
      );
      await _tapBox(tester, 'Start');
      expect(store.read(_key), _paint('gradient', a: '#E53935'));
      picker.answer = KColorChoice.custom(Color(_blue.argb));
      await _tapBox(tester, 'End');
      expect(store.read(_key), _paint('gradient', a: '#E53935', b: '#3949AB'));
      picker.answer = const KColorChoice.app();
      await _tapBox(tester, 'Start');
      expect(store.read(_key), _paint('gradient', b: '#3949AB'));
      semantics.dispose();
    });

    testWidgets('a cancelled dialog changes nothing', (tester) async {
      final semantics = tester.ensureSemantics();
      final picker = _FakePicker(null);
      final store = await _pumpSection(tester, picker: picker.call);
      await _tapBox(tester, 'Colour');
      expect(picker.calls, hasLength(1));
      expect(store.read(_key), isNull);
      expect(_resetButton(), findsNothing);
      semantics.dispose();
    });

    testWidgets('the real dialog: Màu app tile then Chọn puts the box back on '
        'the app colour', (tester) async {
      final semantics = tester.ensureSemantics();
      final store = MemorySettingsStore();
      await store.write(_key, _paint('solid', a: '#E53935'));
      final h = await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        size: const Size(1400, 3200),
        reduceMotion: true,
        scaffold: true,
        store: store,
      );
      expect(h.store.read(_key), _paint('solid', a: '#E53935'));
      final box = find.byType(KColorField);
      await tester.ensureVisible(box);
      await tester.pumpAndSettle();
      await tester.tap(box);
      await tester.pumpAndSettle();
      expect(find.text('Colour code'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('App colour').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose'));
      await tester.pumpAndSettle();
      expect(store.read(_key), _paint('solid'));
      expect(find.text('App colour · From cover art'), findsOneWidget);
      semantics.dispose();
    });
  });

  group('notes', () {
    final redNote = {_key: _paint('solid', a: '#E53935')};

    testWidgets('dark theme, toning changed the colour: lighter', (
      tester,
    ) async {
      await _pumpSection(tester, stored: redNote, brightness: Brightness.dark);
      expect(
        find.text(
          'Your colour is made lighter to read clearly on a dark background.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('light theme, toning changed the colour: darker', (
      tester,
    ) async {
      final toned = seekToneOf(const Color(0xFFE53935), Brightness.light);
      await _pumpSection(tester, stored: {_key: _paint('solid', a: '#E53935')});
      expect(toned.toARGB32(), isNot(0xFFE53935));
      expect(
        find.text(
          'Your colour is made darker to read clearly on a light background.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('toning left the colour as it was: the general line', (
      tester,
    ) async {
      final toned = seekToneOf(const Color(0xFFE53935), Brightness.light);
      final tonedHex = formatHexColor(toned.toARGB32());
      // Re-toning a toned colour must be a no-op for this variant to exist.
      expect(seekToneOf(toned, Brightness.light).toARGB32(), toned.toARGB32());
      await _pumpSection(tester, stored: {_key: _paint('solid', a: tonedHex)});
      expect(
        find.text(
          'Your colour is made darker or lighter by the theme so it stays '
          'easy to read.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a custom box that is hidden adds no note', (tester) async {
      await _pumpSection(
        tester,
        stored: {_key: _paint('solid', b: '#E53935')},
        brightness: Brightness.dark,
      );
      expect(find.textContaining('Your colour is made'), findsNothing);
    });

    testWidgets('a visible custom box B adds the note', (tester) async {
      await _pumpSection(
        tester,
        stored: {_key: _paint('gradient', b: '#E53935')},
        brightness: Brightness.dark,
      );
      expect(
        find.textContaining('Your colour is made lighter'),
        findsOneWidget,
      );
    });
  });

  group('height line', () {
    const flatNote = 'has no height, so it is filled like Gradient.';

    testWidgets('the drawn style is named when it has no height', (
      tester,
    ) async {
      await _pumpSection(
        tester,
        stored: {
          _key: _paint('height'),
          'playback.seek_bar_style': SeekBarStyle.flat.name,
        },
      );
      expect(find.textContaining('Flat bar $flatNote'), findsOneWidget);
    });

    testWidgets('a wave style names ★ while the track has no waveform', (
      tester,
    ) async {
      await _pumpSection(
        tester,
        stored: {
          _key: _paint('height'),
          'playback.seek_bar_style': SeekBarStyle.bars.name,
          'playback.seek_bar_fallback': SeekBarFallback.squiggle.name,
        },
        overrides: [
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
      expect(find.textContaining('Squiggle $flatNote'), findsOneWidget);
      expect(find.textContaining('Bars $flatNote'), findsNothing);
    });

    testWidgets('a wave style with a waveform has no such line', (
      tester,
    ) async {
      await _pumpSection(
        tester,
        stored: {_key: _paint('height')},
        overrides: [
          nowPlayingProvider.overrideWith(
            (ref) => Stream.value(const NowPlaying(entryId: 7)),
          ),
          waveformProvider.overrideWith(
            (ref) => Stream.value(
              WaveformView(
                entryId: 7,
                status: WaveformStatus.ready,
                levels: Uint8List.fromList([1, 2, 3]),
              ),
            ),
          ),
        ],
      );
      expect(find.textContaining(flatNote), findsNothing);
      expect(
        find.text('Low bars take the low colour, tall bars the high colour.'),
        findsOneWidget,
      );
    });

    testWidgets('nothing playing keeps the chosen wave style', (tester) async {
      await _pumpSection(
        tester,
        stored: {_key: _paint('height')},
        overrides: [
          nowPlayingProvider.overrideWith(
            (ref) => Stream.value(NowPlaying.none),
          ),
          waveformProvider.overrideWith(
            (ref) => Stream.value(WaveformView.none),
          ),
        ],
      );
      expect(find.textContaining(flatNote), findsNothing);
    });
  });
}
