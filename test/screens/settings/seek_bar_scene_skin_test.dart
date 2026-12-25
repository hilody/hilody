import 'dart:ui' show Locale, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skin_sheet.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../playback/support/seek_style_fixtures.dart';
import 'support/settings_host.dart';

InstalledSkinSeekStyle _scene({SkinColor? primary}) => InstalledSkinSeekStyle(
  installId: sampleId('scene'),
  name: 'Lanterns',
  version: 1,
  sha256: '00',
  revision: 1,
  spec: SeekbarSpec(
    track: const SceneTrack(
      rest: 'assets/rest.png',
      played: 'assets/played.png',
      tileWidth: 112,
    ),
    primary: primary,
  ),
);

Future<void> _pump(WidgetTester tester, InstalledSkinSeekStyle skin) =>
    pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      size: const Size(400, 3000),
      reduceMotion: true,
      scaffold: true,
      overrides: [
        FakeInstalledSeekStyles([skin]).asOverride,
        seekSkinNever,
        mainStyleIs('scene'),
      ],
    );

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  Finder card() => find.byWidgetPredicate(
    (w) => w is KSeekStyleCard && w.title == 'Lanterns',
  );
  Finder inSheet(Finder matching) =>
      find.descendant(of: find.byType(SeekBarSkinSheet), matching: matching);

  Future<void> openSheet(WidgetTester tester) async {
    await tester.longPress(card());
    await tester.pumpAndSettle();
  }

  for (final (name, primary, own) in [
    ('own colours', const SkinRgbColor(0x112233), true),
    ('role colours', null, false),
  ]) {
    testWidgets('a scene with $name has a sentence and no options', (
      tester,
    ) async {
      await _pump(tester, _scene(primary: primary));
      await openSheet(tester);

      expect(
        inSheet(find.text(l10n.skinsSeekBarSceneNoTuning)),
        findsOneWidget,
      );
      expect(
        inSheet(find.text(l10n.skinsSeekBarColourRoleOnly)),
        own ? findsNothing : findsOneWidget,
      );
      expect(
        inSheet(find.text(l10n.settingsSeekBarSheetColourRow)),
        findsNothing,
      );
      expect(inSheet(find.text(l10n.settingsSeekBarColourMine)), findsNothing);
      expect(
        inSheet(find.text(l10n.skinsSeekBarLockedFlatEffect)),
        findsNothing,
      );
      expect(
        inSheet(
          find.text(l10n.skinsSeekBarSubline(l10n.skinsSeekBarBaseScene)),
        ),
        findsOneWidget,
      );
      expect(inSheet(find.byType(KSwitchRow)), findsOneWidget);
    });
  }

  testWidgets('the ★ picker names a scene skin as a scene', (tester) async {
    await _pump(tester, _scene());
    await tester.tap(find.text(l10n.settingsSeekBarFallbackRowTitle));
    await tester.pumpAndSettle();
    expect(
      find.text(l10n.skinsSeekBarFallbackSub(l10n.skinsSeekBarBaseScene)),
      findsOneWidget,
    );
  });

  testWidgets('fill by height does not warn about a scene', (tester) async {
    await _pump(tester, _scene());
    await tester.tap(find.text(l10n.settingsSeekBarFillHeight));
    await tester.pumpAndSettle();
    expect(find.text(l10n.settingsSeekBarFillHeightDesc), findsOneWidget);
  });
}
