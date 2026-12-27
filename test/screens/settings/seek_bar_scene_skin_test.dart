import 'dart:ui' show Locale, Size;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Focus, FocusManager;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skin_actions.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_tuning.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../playback/support/seek_style_fixtures.dart';
import '../../support/icon_button_finders.dart';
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

Future<void> _pump(
  WidgetTester tester,
  InstalledSkinSeekStyle skin, {
  void Function(String id)? onRemove,
}) => pumpSettings(
  tester,
  location: SettingsPaths.seekBar,
  size: const Size(400, 3000),
  reduceMotion: true,
  scaffold: true,
  overrides: [
    FakeInstalledSeekStyles([skin]).asOverride,
    seekSkinNever,
    mainStyleIs('scene'),
    if (onRemove != null)
      seekBarSkinActionsProvider.overrideWithValue(
        SeekBarSkinActions(onRemoveSkin: (_, id) => onRemove(id)),
      ),
  ],
);

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  Finder inBlock(Finder matching) =>
      find.descendant(of: find.byType(SeekTuneSection), matching: matching);

  for (final (name, primary) in [
    ('own colours', const SkinRgbColor(0x112233)),
    ('role colours', null),
  ]) {
    testWidgets('a scene with $name has a sentence and remove, nothing to '
        'open', (tester) async {
      String? removed;
      await _pump(
        tester,
        _scene(primary: primary),
        onRemove: (id) => removed = id,
      );

      expect(
        inBlock(find.text(l10n.skinsSeekBarSceneNoTuning)),
        findsOneWidget,
      );
      expect(inBlock(find.byType(KDisclosureHead)), findsNothing);
      expect(
        inBlock(find.text(l10n.settingsSeekBarSheetColourRow)),
        findsNothing,
      );
      expect(inBlock(find.byType(KSegmentedRow<bool>)), findsNothing);
      await tester.tap(byIconButton(l10n.skinsSeekBarRemoveNamed('Lanterns')));
      expect(removed, sampleId('scene'));
    });
  }

  testWidgets('a second tap on a scene leaves no focus request behind for the '
      'next head', (tester) async {
    await _pump(tester, _scene());
    final card = find.byWidgetPredicate(
      (w) => w is KSeekStyleCard && w.title == 'Lanterns',
    );
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pumpAndSettle();
    Focus.of(
      tester.element(
        find.descendant(of: card, matching: find.text('Lanterns')),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    // Another style is in use and has a head; the focus stayed in the row.
    expect(inBlock(find.byType(KDisclosureHead)), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<KSeekStyleCard>(),
      isNotNull,
    );
  });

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
