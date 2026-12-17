import 'package:flutter_riverpod/flutter_riverpod.dart'
    show AsyncError, AsyncValue;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_plugin_group.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'dart:ui' show Size;

import 'package:flutter_riverpod/misc.dart' show Override;

import '../../playback/support/seek_style_fixtures.dart';
import 'support/settings_host.dart';

const _tall = Size(400, 4000);

Future<SettingsHarness> _pump(
  WidgetTester tester,
  FakeInstalledSeekStyles installed, {
  List<Override> overrides = const [],
  double textScale = 1,
  Size size = _tall,
}) => pumpSettings(
  tester,
  location: SettingsPaths.seekBar,
  size: size,
  textScale: textScale,
  reduceMotion: true,
  overrides: [installed.asOverride, seekSkinNever, ...overrides],
);

List<KSeekStyleCard> _cards(WidgetTester tester) =>
    tester.widgetList<KSeekStyleCard>(find.byType(KSeekStyleCard)).toList();

/// Titles of the plugin cards (every card after the built-in ones).
List<String> _pluginTitles(WidgetTester tester) => [
  for (final c in _cards(tester).skip(SeekBarStyle.values.length)) c.title,
];

Finder _allRow(int n) => find.text('All styles from plugins ($n)');

List<InstalledSeekStyle> _all() => [
  for (final s in sampleSlugs()) sampleStyle(s),
];

void main() {
  group('how many plugins', () {
    testWidgets('none: the empty state with a way to the store', (
      tester,
    ) async {
      await _pump(tester, FakeInstalledSeekStyles(const []));
      expect(find.text('Built-in'), findsOneWidget);
      expect(find.text('From plugins'), findsOneWidget);
      expect(find.text('No seek bar styles from plugins yet.'), findsOneWidget);
      expect(_cards(tester), hasLength(SeekBarStyle.values.length));
      final button = find.widgetWithText(KModalButton, 'Open the plugin store');
      expect(button, findsOneWidget);
      final groupRect = tester.getRect(find.byType(SeekBarPluginGroup));
      final buttonRect = tester.getRect(button);
      expect(
        buttonRect.right,
        moreOrLessEquals(groupRect.right - KSpace.x4, epsilon: 1),
      );
    });

    testWidgets('one: a single card, no row to the full list', (tester) async {
      await _pump(tester, FakeInstalledSeekStyles([sampleStyle('neon')]));
      expect(_pluginTitles(tester), ['Neon']);
      expect(find.textContaining('All styles from plugins'), findsNothing);
      expect(find.text('No seek bar styles from plugins yet.'), findsNothing);
    });

    testWidgets('six: six cards, still no row to the full list', (
      tester,
    ) async {
      await _pump(
        tester,
        FakeInstalledSeekStyles([
          for (final s in sampleSlugs().take(6)) sampleStyle(s),
        ]),
      );
      expect(_pluginTitles(tester), hasLength(6));
      expect(find.textContaining('All styles from plugins'), findsNothing);
    });

    testWidgets('seven: six cards by name, and the row says seven', (
      tester,
    ) async {
      final plugins = [for (final s in sampleSlugs().take(7)) sampleStyle(s)];
      await _pump(tester, FakeInstalledSeekStyles(plugins));
      final sorted = InstalledSeekStyles(plugins).list.map((p) => p.name);
      expect(_pluginTitles(tester), sorted.take(6).toList());
      expect(_allRow(7), findsOneWidget);
    });

    testWidgets('twenty-eight: six cards and the row says 28', (tester) async {
      await _pump(tester, FakeInstalledSeekStyles(_all()));
      expect(_pluginTitles(tester), hasLength(6));
      expect(_allRow(28), findsOneWidget);
    });
  });

  group('the chosen plugin is always among the cards', () {
    testWidgets('one past the sixth moves to the front', (tester) async {
      final list = InstalledSeekStyles(_all()).list;
      final last = list.last;
      final slug = sampleSlugs().firstWhere(
        (s) => sampleId(s) == last.installId,
      );
      await _pump(
        tester,
        FakeInstalledSeekStyles(_all()),
        overrides: [mainStyleIs(slug)],
      );
      final titles = _pluginTitles(tester);
      expect(titles, hasLength(6));
      expect(titles.first, last.name);
      expect(
        _cards(tester).skip(SeekBarStyle.values.length).first.selected,
        isTrue,
      );
      expect(_cards(tester).where((c) => c.selected), hasLength(1));
    });

    testWidgets('within the first six it keeps its place', (tester) async {
      final list = InstalledSeekStyles(_all()).list;
      final second = list[1];
      final slug = sampleSlugs().firstWhere(
        (s) => sampleId(s) == second.installId,
      );
      await _pump(
        tester,
        FakeInstalledSeekStyles(_all()),
        overrides: [mainStyleIs(slug)],
      );
      expect(_pluginTitles(tester).take(2).toList(), [
        list[0].name,
        second.name,
      ]);
      expect(
        _cards(tester).skip(SeekBarStyle.values.length).elementAt(1).selected,
        isTrue,
      );
    });
  });

  group('choosing', () {
    testWidgets('a tap on a plugin card writes plugin:<id>', (tester) async {
      final h = await _pump(
        tester,
        FakeInstalledSeekStyles([sampleStyle('neon')]),
      );
      await tester.tap(find.text('Neon'));
      await tester.pumpAndSettle();
      expect(
        h.store.read('playback.seek_bar_style'),
        'plugin:${sampleId('neon')}',
      );
      expect(_cards(tester).where((c) => c.selected), hasLength(1));
      expect(_cards(tester).last.selected, isTrue);
    });

    testWidgets('a tap on the chosen plugin card opens its sheet', (
      tester,
    ) async {
      await _pump(
        tester,
        FakeInstalledSeekStyles([sampleStyle('neon')]),
        overrides: [mainStyleIs('neon')],
      );
      await tester.tap(find.text('Neon'));
      await tester.pumpAndSettle();
      expect(find.text('Customise · Neon'), findsOneWidget);
    });

    testWidgets(
      'a long-press on an unselected plugin card opens its sheet without selecting it',
      (tester) async {
        final h = await _pump(
          tester,
          FakeInstalledSeekStyles([sampleStyle('neon')]),
        );
        await tester.longPress(find.text('Neon'));
        await tester.pumpAndSettle();
        expect(find.text('Customise · Neon'), findsOneWidget);
        expect(h.store.read('playback.seek_bar_style'), isNull);
      },
    );
  });

  group('the full list sheet', () {
    testWidgets('tap uses the style and the sheet stays open', (tester) async {
      final h = await _pump(
        tester,
        FakeInstalledSeekStyles(_all()),
        size: const Size(400, 900),
      );
      // The page is a lazy list: the first scroll can land short.
      for (var i = 0; i < 2; i++) {
        await tester.ensureVisible(_allRow(28));
        await tester.pumpAndSettle();
      }
      await tester.tap(_allRow(28));
      await tester.pumpAndSettle();
      expect(find.text('Styles from plugins (28)'), findsOneWidget);
      expect(
        find.text(
          'Tap to use now. Tap the style in use again or long-press any style to customise it.',
        ),
        findsOneWidget,
      );
      // The sheet builds only the rows near the top.
      final built = tester
          .widgetList<KSeekStyleCard>(find.byType(KSeekStyleCard))
          .length;
      expect(built, lessThan(SeekBarStyle.values.length + 6 + 28));
      expect(find.byType(KSeekStyleCard).evaluate().length, built);
      final first = InstalledSeekStyles(_all()).list.first;
      await tester.tap(find.text(first.name).last);
      await tester.pumpAndSettle();
      expect(
        h.store.read('playback.seek_bar_style'),
        'plugin:${first.installId}',
      );
      expect(find.text('Styles from plugins (28)'), findsOneWidget);
      // A second tap on the style in use opens its own sheet.
      await tester.tap(find.text(first.name).last);
      await tester.pumpAndSettle();
      expect(find.text('Customise · ${first.name}'), findsOneWidget);
    });
  });

  group('an unreadable plugin', () {
    final broken = sampleStyle('neon', unreadable: UnreadableReason.broken);

    testWidgets('chosen: Bars carries the mark, the card waits', (
      tester,
    ) async {
      await _pump(
        tester,
        FakeInstalledSeekStyles([broken]),
        overrides: [mainStyleIs('neon')],
      );
      final cards = _cards(tester);
      expect(cards.where((c) => c.selected).map((c) => c.title), ['Bars']);
      final card = cards.last;
      expect(card.title, 'Neon');
      expect(card.unreadable, isTrue);
      expect(card.selected, isFalse);
      expect(card.caption, 'Cannot be read · waiting');
    });

    testWidgets('not chosen: the caption does not say waiting', (tester) async {
      await _pump(tester, FakeInstalledSeekStyles([broken]));
      expect(_cards(tester).last.caption, 'Cannot be read');
    });

    testWidgets('the Xem trước says so and the value stays stored', (
      tester,
    ) async {
      final h = await _pump(
        tester,
        FakeInstalledSeekStyles([broken]),
        overrides: [mainStyleIs('neon')],
      );
      expect(
        find.text(
          'Neon cannot be read, so Bars is used. When the plugin can be read '
          'again, the bar goes back to Neon.',
        ),
        findsOneWidget,
      );
      expect(find.text('Bars'), findsWidgets);
      expect(h.store.read('playback.seek_bar_style'), isNull);
    });

    testWidgets('a tap opens its sheet and never chooses it', (tester) async {
      final h = await _pump(tester, FakeInstalledSeekStyles([broken]));
      await tester.tap(find.text('Neon'));
      await tester.pumpAndSettle();
      expect(find.text('Customise · Neon'), findsOneWidget);
      expect(find.text('The plugin cannot be read.'), findsOneWidget);
      expect(h.store.read('playback.seek_bar_style'), isNull);
    });

    testWidgets('a tap on the stand-in Bars writes bars, no sheet', (
      tester,
    ) async {
      final h = await _pump(
        tester,
        FakeInstalledSeekStyles([broken]),
        overrides: [mainStyleIs('neon')],
      );
      await tester.tap(find.text('Bars').first);
      await tester.pumpAndSettle();
      expect(h.store.read('playback.seek_bar_style'), 'bars');
      expect(find.textContaining('Customise ·'), findsNothing);
    });
  });

  group('while the installed plugins load', () {
    testWidgets('nothing of the group, no notice, a stored plugin pending', (
      tester,
    ) async {
      await _pump(
        tester,
        FakeInstalledSeekStyles(null),
        overrides: [mainStyleIs('neon')],
      );
      expect(find.text('From plugins'), findsNothing);
      expect(find.text('No seek bar styles from plugins yet.'), findsNothing);
      expect(find.textContaining('cannot be read'), findsNothing);
      // Nothing is chosen and the tune button cannot open anything.
      expect(_cards(tester).where((c) => c.selected), isEmpty);
    });
  });

  group('the ★ mark', () {
    testWidgets('a plugin ★ marks its card and not its base', (tester) async {
      await _pump(
        tester,
        FakeInstalledSeekStyles([sampleStyle('rocket')]),
        overrides: [starIs('rocket')],
      );
      final marked = _cards(tester).where((c) => c.fallback).toList();
      expect(marked.map((c) => c.title), ['Tàu vũ trụ']);
    });
  });

  testWidgets('200 % text: the group and the full list row do not overflow', (
    tester,
  ) async {
    await _pump(tester, FakeInstalledSeekStyles(_all()), textScale: 2);
    expect(tester.takeException(), isNull);
    expect(_allRow(28), findsOneWidget);
  });

  testWidgets(
    'a list that cannot be read shows no group, not the empty state',
    (tester) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        size: _tall,
        reduceMotion: true,
        overrides: [
          installedSeekStylesProvider.overrideWith(_Failing.new),
          seekSkinNever,
        ],
      );
      expect(find.text('From plugins'), findsNothing);
      expect(find.text('No seek bar styles from plugins yet.'), findsNothing);
      expect(find.text('Open the plugin store'), findsNothing);
      // The built-in cards still work.
      expect(_cards(tester), hasLength(SeekBarStyle.values.length));
    },
  );
}

class _Failing extends InstalledSeekStylesNotifier {
  @override
  AsyncValue<InstalledSeekStyles> build() =>
      AsyncError(StateError('list failed'), StackTrace.empty);
}
