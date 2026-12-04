import 'dart:ui' show Size;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/plugin_seek_style.dart';
import 'package:kanaru/src/screens/settings/settings_routes.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../playback/support/seek_style_fixtures.dart';
import 'support/settings_host.dart';

String _key(String slug) => 'plugin:${sampleId(slug)}';

Future<SettingsHarness> _pump(
  WidgetTester tester,
  List<InstalledSeekStyle> installed, {
  List<Override> overrides = const [],
}) => pumpSettings(
  tester,
  location: SettingsPaths.seekBar,
  size: const Size(400, 3000),
  reduceMotion: true,
  overrides: [
    FakeInstalledSeekStyles(installed).asOverride,
    seekSkinNever,
    ...overrides,
  ],
);

Future<void> _openPicker(WidgetTester tester) async {
  await tester.ensureVisible(find.text('While a track has no waveform'));
  await tester.tap(find.text('While a track has no waveform'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('eligible plugins follow Squiggle and Flat bar', (tester) async {
    await _pump(tester, [
      sampleStyle('rocket'),
      sampleStyle('runner'),
      // A wave base cannot be ★.
      sampleStyle('neon'),
    ]);
    await _openPicker(tester);
    expect(find.text('Tàu vũ trụ'), findsWidgets);
    expect(find.text('Người chạy'), findsWidgets);
    expect(find.text('Plugin · based on Squiggle'), findsOneWidget);
    expect(find.text('Plugin · based on Flat bar'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SelectionRow),
        matching: find.text('Neon'),
      ),
      findsNothing,
    );
  });

  testWidgets('choosing a plugin writes it and leaves the style alone', (
    tester,
  ) async {
    final h = await _pump(tester, [sampleStyle('rocket')]);
    await _openPicker(tester);
    await tester.tap(find.text('Tàu vũ trụ').last);
    await tester.pumpAndSettle();
    expect(h.store.read('playback.seek_bar_fallback'), _key('rocket'));
    expect(h.store.read('playback.seek_bar_style'), isNull);
    expect(find.text('Use ★ Tàu vũ trụ'), findsOneWidget);
  });

  testWidgets('an unreadable ★: a dimmed row, the row line says so, and the '
      'shown Flat bar row repairs the stored value', (tester) async {
    final h = await _pump(
      tester,
      [sampleStyle('rocket', unreadable: UnreadableReason.broken)],
      overrides: [starIs('rocket')],
    );
    expect(
      find.text('Use ★ Flat bar (Tàu vũ trụ cannot be read)'),
      findsOneWidget,
    );
    await _openPicker(tester);
    // The unreadable plugin is listed, dimmed, and cannot be chosen.
    expect(find.text('Cannot be read'), findsWidgets);
    expect(find.byIcon(KIcons.errorCircle), findsWidgets);
    await tester.tap(find.text('Tàu vũ trụ').last);
    await tester.pumpAndSettle();
    expect(h.store.read('playback.seek_bar_fallback'), isNull);
    // Tapping the shown Flat bar row writes flat: it differs from the stored.
    await tester.tap(find.text('Flat bar').last);
    await tester.pumpAndSettle();
    expect(h.store.read('playback.seek_bar_fallback'), 'flat');
  });

  testWidgets('pending ★: no wrong row is marked', (tester) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      size: const Size(400, 3000),
      reduceMotion: true,
      overrides: [
        FakeInstalledSeekStyles(null).asOverride,
        seekSkinNever,
        starIs('rocket'),
      ],
    );
    expect(h.store.read('playback.seek_bar_fallback'), isNull);
    expect(
      tester
          .widgetList<KSeekStyleCard>(find.byType(KSeekStyleCard))
          .where((c) => c.fallback),
      isEmpty,
    );
  });
}
