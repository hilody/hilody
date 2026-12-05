import 'dart:ui' show Size;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/screens/settings/settings_routes.dart';

import '../../playback/support/seek_style_fixtures.dart';
import 'support/settings_host.dart';

String _key(String slug) => 'plugin:${sampleId(slug)}';

Future<void> _pump(
  WidgetTester tester,
  String slug, {
  List<Override> overrides = const [],
}) async {
  await pumpSettings(
    tester,
    location: SettingsPaths.seekBar,
    size: const Size(400, 3000),
    reduceMotion: true,
    overrides: [
      FakeInstalledSeekStyles([sampleStyle(slug)]).asOverride,
      seekSkinNever,
      mainStyleIs(slug),
      ...overrides,
    ],
  );
}

void main() {
  // The colour choice of a plugin lives in its own sheet; the page's Màu
  // section says nothing about it.
  for (final (name, mine) in [
    ('the plugin\'s colour', false),
    ('mine', true),
  ]) {
    testWidgets('Neon with $name: the Màu section has no notice', (
      tester,
    ) async {
      await _pump(
        tester,
        'neon',
        overrides: [
          if (mine) tuningOf(_key('neon'), {'colour': 'mine'}),
        ],
      );
      expect(find.textContaining('own colours'), findsNothing);
      expect(find.textContaining('colours below'), findsNothing);
      expect(find.text('Use the colours below for Neon'), findsNothing);
      expect(find.text('Give Neon its plugin colours back'), findsNothing);
    });
  }
}
