import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/playing_cover_colors.dart';
import 'package:hilody/src/screens/settings/state/app_color_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The app colour comes from [kind], and reading the playing cover fails.
List<Override> appColorWithoutCover(AppColorKind kind) => [
  appColorConfigProvider.overrideWithBuild(
    (ref, notifier) => AppColorConfig(kind: kind),
  ),
  playingCoverColorsProvider.overrideWith(
    (ref) => throw StateError('the cover is not used'),
  ),
];

/// The [CoverTintBackground] at [finder] shows the colours of the app theme.
void expectAppColorTint(WidgetTester tester, Finder finder) {
  final tint = tester.widget<CoverTintBackground>(finder);
  final scheme = Theme.of(tester.element(finder)).colorScheme;
  expect(tint.palette, [scheme.primary, scheme.tertiary]);
  expect(tint.loading, isFalse);
}
