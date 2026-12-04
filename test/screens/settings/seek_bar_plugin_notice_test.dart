import 'dart:ui' show Size;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/plugin_seek_style.dart';
import 'package:kanaru/src/screens/settings/settings_routes.dart';

import '../../playback/support/seek_style_fixtures.dart';
import 'support/settings_host.dart';

String _key(String slug) => 'plugin:${sampleId(slug)}';

Future<SettingsHarness> _pump(
  WidgetTester tester,
  String slug, {
  List<Override> overrides = const [],
  UnreadableReason? unreadable,
}) => pumpSettings(
  tester,
  location: SettingsPaths.seekBar,
  size: const Size(400, 3000),
  reduceMotion: true,
  overrides: [
    FakeInstalledSeekStyles([sampleStyle(slug, unreadable: unreadable)])
        .asOverride,
    seekSkinNever,
    mainStyleIs(slug),
    ...overrides,
  ],
);

const _own =
    'Neon uses its own colours from the plugin, so the colours below do not '
    'apply to it yet.';
const _mine = 'Neon uses the colours below instead of the plugin\'s.';

void main() {
  testWidgets('own colours: the notice and the action write colour: mine', (
    tester,
  ) async {
    final h = await _pump(tester, 'neon');
    expect(find.text(_own), findsOneWidget);
    await tester.tap(find.text('Use the colours below for Neon'));
    await tester.pumpAndSettle();
    expect(h.store.read('playback.seek_bar_tuning'), {
      _key('neon'): {'colour': 'mine'},
    });
    expect(find.text(_mine), findsOneWidget);
    expect(find.text(_own), findsNothing);
  });

  testWidgets('mine: the action gives the plugin colours back', (tester) async {
    final h = await _pump(
      tester,
      'neon',
      overrides: [
        tuningOf(_key('neon'), {'colour': 'mine', 'density': 'mid'}),
      ],
    );
    expect(find.text(_mine), findsOneWidget);
    await tester.tap(find.text('Give Neon its plugin colours back'));
    await tester.pumpAndSettle();
    // Only the colour key leaves; the other change stays.
    expect(h.store.read('playback.seek_bar_tuning'), {
      _key('neon'): {'density': 'mid'},
    });
    expect(find.text(_own), findsOneWidget);
  });

  testWidgets('a plugin with roles only has no notice', (tester) async {
    await _pump(tester, 'runner');
    expect(find.textContaining('own colours'), findsNothing);
    expect(find.textContaining('colours below'), findsNothing);
  });

  testWidgets('no notice for a built-in style', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      size: const Size(400, 3000),
      reduceMotion: true,
      overrides: [FakeInstalledSeekStyles(const []).asOverride],
    );
    expect(find.textContaining('colours below'), findsNothing);
  });

  testWidgets('an unreadable plugin has none either (Bars is drawn)', (
    tester,
  ) async {
    await _pump(tester, 'neon', unreadable: UnreadableReason.broken);
    expect(find.text(_own), findsNothing);
    expect(find.text(_mine), findsNothing);
  });

  testWidgets('pending: no notice', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      size: const Size(400, 3000),
      reduceMotion: true,
      overrides: [
        FakeInstalledSeekStyles(null).asOverride,
        seekSkinNever,
        mainStyleIs('neon'),
      ],
    );
    expect(find.text(_own), findsNothing);
  });

  testWidgets('the Màu fill-height line names the plugin without height', (
    tester,
  ) async {
    await _pump(
      tester,
      'runner',
      overrides: [
        // Theo độ cao stored on the page.
      ],
    );
    await tester.tap(find.text('By height'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Người chạy has no height'), findsOneWidget);
  });
}
